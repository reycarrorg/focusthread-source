import Foundation

public enum FocusTimerKind: String, Codable, CaseIterable, Sendable {
    case countdown
    case stopwatch
}

public enum FocusTimerPhase: String, Codable, CaseIterable, Sendable {
    case idle
    case running
    case paused
    case completed
}

/// A wall-clock timer that can be persisted and reconstructed without a background task.
public struct FocusTimer: Codable, Equatable, Sendable {
    public var kind: FocusTimerKind
    public var phase: FocusTimerPhase
    public var duration: TimeInterval?
    public var accumulatedElapsed: TimeInterval
    public var runningSince: Date?
    public var completedAt: Date?

    public init(
        kind: FocusTimerKind = .countdown,
        phase: FocusTimerPhase = .idle,
        duration: TimeInterval? = 25 * 60,
        accumulatedElapsed: TimeInterval = 0,
        runningSince: Date? = nil,
        completedAt: Date? = nil
    ) {
        self.kind = kind
        self.phase = phase
        self.duration = duration
        self.accumulatedElapsed = accumulatedElapsed
        self.runningSince = runningSince
        self.completedAt = completedAt
        normalize()
    }

    public mutating func normalize() {
        accumulatedElapsed = max(0, accumulatedElapsed.isFinite ? accumulatedElapsed : 0)
        if kind == .countdown {
            let safeDuration = duration.flatMap { $0.isFinite ? $0 : nil } ?? 25 * 60
            duration = max(1, safeDuration)
            accumulatedElapsed = min(accumulatedElapsed, duration ?? accumulatedElapsed)
        } else {
            duration = nil
        }
        if phase != .running {
            runningSince = nil
        } else if runningSince == nil {
            phase = accumulatedElapsed > 0 ? .paused : .idle
        }
        if phase != .completed {
            completedAt = nil
        }
    }

    public func elapsed(at date: Date) -> TimeInterval {
        let liveElapsed: TimeInterval
        if phase == .running, let runningSince {
            liveElapsed = max(0, date.timeIntervalSince(runningSince))
        } else {
            liveElapsed = 0
        }
        let value = max(0, accumulatedElapsed + liveElapsed)
        if kind == .countdown, let duration {
            return min(value, duration)
        }
        return value
    }

    public func remaining(at date: Date) -> TimeInterval? {
        guard kind == .countdown, let duration else { return nil }
        return max(0, duration - elapsed(at: date))
    }

    public func effectivePhase(at date: Date) -> FocusTimerPhase {
        if phase == .running, kind == .countdown, remaining(at: date) == 0 {
            return .completed
        }
        return phase
    }

    public mutating func startCountdown(duration: TimeInterval, at date: Date) {
        kind = .countdown
        self.duration = max(1, duration.isFinite ? duration : 25 * 60)
        accumulatedElapsed = 0
        runningSince = date
        completedAt = nil
        phase = .running
    }

    public mutating func startStopwatch(at date: Date) {
        kind = .stopwatch
        duration = nil
        accumulatedElapsed = 0
        runningSince = date
        completedAt = nil
        phase = .running
    }

    public mutating func pause(at date: Date) {
        guard phase == .running else { return }
        accumulatedElapsed = elapsed(at: date)
        runningSince = nil
        if kind == .countdown, let duration, accumulatedElapsed >= duration {
            phase = .completed
            completedAt = date
        } else {
            phase = .paused
        }
    }

    public mutating func resume(at date: Date) {
        guard phase == .paused else { return }
        runningSince = date
        completedAt = nil
        phase = .running
    }

    public mutating func toggle(at date: Date) {
        switch effectivePhase(at: date) {
        case .idle:
            if kind == .countdown {
                startCountdown(duration: duration ?? 25 * 60, at: date)
            } else {
                startStopwatch(at: date)
            }
        case .running:
            pause(at: date)
        case .paused:
            resume(at: date)
        case .completed:
            if kind == .countdown {
                startCountdown(duration: duration ?? 25 * 60, at: date)
            } else {
                startStopwatch(at: date)
            }
        }
    }

    public mutating func reset() {
        accumulatedElapsed = 0
        runningSince = nil
        completedAt = nil
        phase = .idle
    }

    /// Adjusts a countdown while preserving whether it was actively running.
    public mutating func addTime(_ interval: TimeInterval, at date: Date) {
        guard kind == .countdown, interval.isFinite, let oldDuration = duration else { return }
        let wasRunning = phase == .running
        let elapsedNow = elapsed(at: date)
        duration = min(max(1, oldDuration + interval), 7 * 86_400)
        accumulatedElapsed = min(elapsedNow, duration ?? elapsedNow)
        completedAt = nil

        if accumulatedElapsed >= duration ?? .greatestFiniteMagnitude {
            phase = .completed
            runningSince = nil
            completedAt = date
        } else if wasRunning {
            phase = .running
            runningSince = date
        } else if phase == .completed {
            phase = .paused
            runningSince = nil
        }
    }

    /// Materializes time-dependent completion so the state can be saved deterministically.
    @discardableResult
    public mutating func reconcile(at date: Date) -> Bool {
        guard effectivePhase(at: date) == .completed, phase != .completed else { return false }
        accumulatedElapsed = duration ?? elapsed(at: date)
        runningSince = nil
        completedAt = date
        phase = .completed
        return true
    }
}

public enum FocusTimerMath {
    public static func clockComponents(for seconds: TimeInterval) -> (hours: Int, minutes: Int, seconds: Int) {
        let whole = max(0, Int(seconds.rounded(.down)))
        return (whole / 3_600, (whole % 3_600) / 60, whole % 60)
    }

    public static func clockString(for seconds: TimeInterval, alwaysShowHours: Bool = false) -> String {
        let parts = clockComponents(for: seconds)
        if alwaysShowHours || parts.hours > 0 {
            return String(format: "%d:%02d:%02d", parts.hours, parts.minutes, parts.seconds)
        }
        return String(format: "%02d:%02d", parts.minutes, parts.seconds)
    }
}

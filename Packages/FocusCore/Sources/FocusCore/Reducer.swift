import Foundation

public enum FocusAction: Equatable, Sendable {
    case setFocus(text: String, detail: String? = nil)
    case completeFocus
    case completeCurrentAndAdvance
    case clearFocus
    case enqueueFocus(text: String, detail: String? = nil)
    case removeQueuedFocus(UUID)
    case promoteQueuedFocus(UUID)
    case setDisplayMode(FocusDisplayMode)
    case startCountdown(duration: TimeInterval)
    case startStopwatch
    case pauseTimer
    case resumeTimer
    case toggleTimer
    case resetTimer
    case addTimerTime(TimeInterval)
    case upsertPulse(PulseItem)
    case removePulse(UUID)
    case replacePulses([PulseItem])
    case advancePulse
    case setPulseRotation(enabled: Bool, interval: TimeInterval? = nil)
    case clearHistory
    case setPrefix(String)
    case setSuffix(String)
    case setLightTextColor(String)
    case setDarkTextColor(String)
    case togglePrivacyCurtain
    case setPreferences(FocusPreferences)
    case reconcileClock
}

public enum FocusEvent: Equatable, Sendable {
    case focusCompleted(FocusHistoryEntry)
    case timerCompleted
}

public struct FocusReduction: Equatable, Sendable {
    public var didChange: Bool
    public var events: [FocusEvent]

    public init(didChange: Bool, events: [FocusEvent] = []) {
        self.didChange = didChange
        self.events = events
    }
}

/// The single mutation boundary used by the app, widget, shortcuts, and tests.
public enum FocusReducer {
    @discardableResult
    public static func reduce(
        _ state: inout FocusState,
        action: FocusAction,
        at date: Date = Date()
    ) -> FocusReduction {
        let original = state
        var events: [FocusEvent] = []

        switch action {
        case .setFocus(let text, let detail):
            let normalizedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedDetail = detail?.trimmedOrNil
            if normalizedText != state.focusText {
                archiveCurrentIfNeeded(in: &state, outcome: .replaced, at: date)
                state.focusStartedAt = normalizedText.isEmpty ? nil : date
            }
            state.focusText = normalizedText
            state.detailText = normalizedDetail
            state.isFocusCompleted = false

        case .completeFocus:
            completeCurrent(in: &state, at: date, events: &events)

        case .completeCurrentAndAdvance:
            let hadCurrent = !state.focusText.isEmpty && !state.isFocusCompleted
            completeCurrent(in: &state, at: date, events: &events)
            if hadCurrent {
                promoteFirstQueued(in: &state, at: date)
            }

        case .clearFocus:
            archiveCurrentIfNeeded(in: &state, outcome: .cleared, at: date)
            state.focusText = ""
            state.detailText = nil
            state.focusStartedAt = nil
            state.isFocusCompleted = false

        case .enqueueFocus(let text, let detail):
            guard state.upNext.count < state.preferences.queueLimit else { break }
            let item = FocusQueueItem(text: text, detail: detail, createdAt: date)
            if item.isValid { state.upNext.append(item) }

        case .removeQueuedFocus(let id):
            state.upNext.removeAll { $0.id == id }

        case .promoteQueuedFocus(let id):
            guard let index = state.upNext.firstIndex(where: { $0.id == id }) else { break }
            archiveCurrentIfNeeded(in: &state, outcome: .replaced, at: date)
            let item = state.upNext.remove(at: index)
            state.focusText = item.text
            state.detailText = item.detail
            state.focusStartedAt = date
            state.isFocusCompleted = false

        case .setDisplayMode(let mode):
            state.displayMode = mode

        case .startCountdown(let duration):
            state.timer.startCountdown(duration: duration, at: date)
            state.displayMode = .countdown

        case .startStopwatch:
            state.timer.startStopwatch(at: date)
            state.displayMode = .stopwatch

        case .pauseTimer:
            state.timer.pause(at: date)

        case .resumeTimer:
            state.timer.resume(at: date)

        case .toggleTimer:
            state.timer.toggle(at: date)

        case .resetTimer:
            state.timer.reset()

        case .addTimerTime(let interval):
            state.timer.addTime(interval, at: date)

        case .upsertPulse(let item):
            state.pulse.upsert(item)

        case .removePulse(let id):
            state.pulse.remove(id: id)

        case .replacePulses(let items):
            state.pulse.items = items
            state.pulse.normalize()

        case .advancePulse:
            state.pulse.advance(at: date)

        case .setPulseRotation(let enabled, let interval):
            state.pulse.automaticallyRotates = enabled
            if let interval { state.pulse.rotationInterval = interval }
            state.pulse.lastAdvancedAt = enabled ? date : nil

        case .clearHistory:
            state.history.removeAll()

        case .setPrefix(let prefix):
            state.preferences.prefix = prefix

        case .setSuffix(let suffix):
            state.preferences.suffix = suffix

        case .setLightTextColor(let hex):
            state.preferences.lightTextHex = hex

        case .setDarkTextColor(let hex):
            state.preferences.darkTextHex = hex

        case .togglePrivacyCurtain:
            state.preferences.privacyCurtain.toggle()

        case .setPreferences(var preferences):
            preferences.normalize()
            state.preferences = preferences

        case .reconcileClock:
            let completedNow = state.timer.reconcile(at: date)
            _ = state.pulse.reconcileRotation(at: date)
            if completedNow {
                events.append(.timerCompleted)
            }
        }

        state.normalize()
        let changed = state != original
        if changed {
            state.revision = original.revision &+ 1
            state.updatedAt = date
        }
        return FocusReduction(didChange: changed, events: events)
    }

    private static func completeCurrent(
        in state: inout FocusState,
        at date: Date,
        events: inout [FocusEvent]
    ) {
        guard !state.focusText.isEmpty, !state.isFocusCompleted else { return }
        state.isFocusCompleted = true
        if state.preferences.recordsHistory {
            let entry = FocusHistoryEntry(
                text: state.focusText,
                startedAt: state.focusStartedAt ?? state.updatedAt,
                completedAt: date
            )
            state.history.insert(entry, at: 0)
            events.append(.focusCompleted(entry))
        }
    }

    private static func archiveCurrentIfNeeded(
        in state: inout FocusState,
        outcome: FocusHistoryOutcome,
        at date: Date
    ) {
        guard state.preferences.recordsHistory,
              !state.focusText.isEmpty,
              !state.isFocusCompleted else { return }
        state.history.insert(
            FocusHistoryEntry(
                text: state.focusText,
                startedAt: state.focusStartedAt ?? state.updatedAt,
                completedAt: date,
                outcome: outcome
            ),
            at: 0
        )
    }

    private static func promoteFirstQueued(in state: inout FocusState, at date: Date) {
        guard !state.upNext.isEmpty else { return }
        let item = state.upNext.removeFirst()
        state.focusText = item.text
        state.detailText = item.detail
        state.focusStartedAt = date
        state.isFocusCompleted = false
    }
}

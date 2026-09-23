import Foundation

/// The content presented in the compact status surface.
public enum FocusDisplayMode: String, Codable, CaseIterable, Sendable {
    case focus
    case countdown
    case stopwatch
    case pulse
    case ticker
}

public enum FocusFontWidth: String, Codable, CaseIterable, Sendable {
    case compressed
    case condensed
    case standard
    case expanded
}

public enum FocusGlobalShortcut: String, Codable, CaseIterable, Sendable {
    case disabled
    case controlOptionSpace
    case controlCommandSpace
    case commandShiftO
}

public struct FocusPreferences: Codable, Equatable, Sendable {
    public var emptyPlaceholder: String
    public var prefix: String
    public var suffix: String
    public var maximumStatusLength: Int
    public var maximumStatusWidth: Double
    public var hideEditorWhenInactive: Bool
    public var privacyCurtain: Bool
    public var timerSoundEnabled: Bool
    public var compactTimer: Bool
    public var lightTextHex: String
    public var darkTextHex: String
    public var fontWidth: FocusFontWidth
    public var verticalOffset: Double
    public var globalShortcut: FocusGlobalShortcut
    public var clipboardShortcut: FocusGlobalShortcut
    public var showsTimerIcon: Bool
    public var showsCompletedFocus: Bool
    public var recordsHistory: Bool
    public var historyLimit: Int
    public var queueLimit: Int

    public init(
        emptyPlaceholder: String = "One thing",
        prefix: String = "",
        suffix: String = "",
        maximumStatusLength: Int = 42,
        maximumStatusWidth: Double = 280,
        hideEditorWhenInactive: Bool = false,
        privacyCurtain: Bool = false,
        timerSoundEnabled: Bool = true,
        compactTimer: Bool = false,
        lightTextHex: String = "#1C1C1E",
        darkTextHex: String = "#F2F2F7",
        fontWidth: FocusFontWidth = .standard,
        verticalOffset: Double = 0,
        globalShortcut: FocusGlobalShortcut = .disabled,
        clipboardShortcut: FocusGlobalShortcut = .disabled,
        showsTimerIcon: Bool = true,
        showsCompletedFocus: Bool = false,
        recordsHistory: Bool = true,
        historyLimit: Int = 100,
        queueLimit: Int = 50
    ) {
        self.emptyPlaceholder = emptyPlaceholder
        self.prefix = prefix
        self.suffix = suffix
        self.maximumStatusLength = maximumStatusLength
        self.maximumStatusWidth = maximumStatusWidth
        self.hideEditorWhenInactive = hideEditorWhenInactive
        self.privacyCurtain = privacyCurtain
        self.timerSoundEnabled = timerSoundEnabled
        self.compactTimer = compactTimer
        self.lightTextHex = lightTextHex
        self.darkTextHex = darkTextHex
        self.fontWidth = fontWidth
        self.verticalOffset = verticalOffset
        self.globalShortcut = globalShortcut
        self.clipboardShortcut = clipboardShortcut
        self.showsTimerIcon = showsTimerIcon
        self.showsCompletedFocus = showsCompletedFocus
        self.recordsHistory = recordsHistory
        self.historyLimit = historyLimit
        self.queueLimit = queueLimit
    }

    public mutating func normalize() {
        emptyPlaceholder = emptyPlaceholder.trimmedOrNil ?? "One thing"
        prefix = String(prefix.prefix(24))
        suffix = String(suffix.prefix(24))
        maximumStatusLength = min(max(maximumStatusLength, 8), 160)
        maximumStatusWidth = min(max(maximumStatusWidth.isFinite ? maximumStatusWidth : 280, 80), 1_200)
        lightTextHex = Self.normalizedHex(lightTextHex, fallback: "#1C1C1E")
        darkTextHex = Self.normalizedHex(darkTextHex, fallback: "#F2F2F7")
        verticalOffset = min(max(verticalOffset.isFinite ? verticalOffset : 0, -20), 20)
        historyLimit = min(max(historyLimit, 0), 1_000)
        queueLimit = min(max(queueLimit, 0), 200)
    }

    private static func normalizedHex(_ value: String, fallback: String) -> String {
        var raw = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if raw.hasPrefix("#") { raw.removeFirst() }
        guard raw.count == 6, raw.allSatisfy(\.isHexDigit) else { return fallback }
        return "#" + raw
    }

    private enum CodingKeys: String, CodingKey {
        case emptyPlaceholder, prefix, suffix, maximumStatusLength, maximumStatusWidth
        case hideEditorWhenInactive, privacyCurtain, timerSoundEnabled, compactTimer
        case lightTextHex, darkTextHex, fontWidth, verticalOffset, globalShortcut, clipboardShortcut
        case showsTimerIcon, showsCompletedFocus, recordsHistory, historyLimit, queueLimit
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            emptyPlaceholder: try container.decodeIfPresent(String.self, forKey: .emptyPlaceholder) ?? "One thing",
            prefix: try container.decodeIfPresent(String.self, forKey: .prefix) ?? "",
            suffix: try container.decodeIfPresent(String.self, forKey: .suffix) ?? "",
            maximumStatusLength: try container.decodeIfPresent(Int.self, forKey: .maximumStatusLength) ?? 42,
            maximumStatusWidth: try container.decodeIfPresent(Double.self, forKey: .maximumStatusWidth) ?? 280,
            hideEditorWhenInactive: try container.decodeIfPresent(Bool.self, forKey: .hideEditorWhenInactive) ?? false,
            privacyCurtain: try container.decodeIfPresent(Bool.self, forKey: .privacyCurtain) ?? false,
            timerSoundEnabled: try container.decodeIfPresent(Bool.self, forKey: .timerSoundEnabled) ?? true,
            compactTimer: try container.decodeIfPresent(Bool.self, forKey: .compactTimer) ?? false,
            lightTextHex: try container.decodeIfPresent(String.self, forKey: .lightTextHex) ?? "#1C1C1E",
            darkTextHex: try container.decodeIfPresent(String.self, forKey: .darkTextHex) ?? "#F2F2F7",
            fontWidth: try container.decodeIfPresent(FocusFontWidth.self, forKey: .fontWidth) ?? .standard,
            verticalOffset: try container.decodeIfPresent(Double.self, forKey: .verticalOffset) ?? 0,
            globalShortcut: try container.decodeIfPresent(FocusGlobalShortcut.self, forKey: .globalShortcut) ?? .disabled,
            clipboardShortcut: try container.decodeIfPresent(FocusGlobalShortcut.self, forKey: .clipboardShortcut) ?? .disabled,
            showsTimerIcon: try container.decodeIfPresent(Bool.self, forKey: .showsTimerIcon) ?? true,
            showsCompletedFocus: try container.decodeIfPresent(Bool.self, forKey: .showsCompletedFocus) ?? false,
            recordsHistory: try container.decodeIfPresent(Bool.self, forKey: .recordsHistory) ?? true,
            historyLimit: try container.decodeIfPresent(Int.self, forKey: .historyLimit) ?? 100,
            queueLimit: try container.decodeIfPresent(Int.self, forKey: .queueLimit) ?? 50
        )
    }
}

public enum FocusHistoryOutcome: String, Codable, Sendable {
    case completed
    case replaced
    case cleared
}

public struct FocusHistoryEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var text: String
    public var startedAt: Date
    public var completedAt: Date
    public var outcome: FocusHistoryOutcome

    public init(
        id: UUID = UUID(),
        text: String,
        startedAt: Date,
        completedAt: Date,
        outcome: FocusHistoryOutcome = .completed
    ) {
        self.id = id
        self.text = text
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.outcome = outcome
    }

    private enum CodingKeys: String, CodingKey {
        case id, text, startedAt, completedAt, outcome
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        text = try container.decode(String.self, forKey: .text)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        completedAt = try container.decode(Date.self, forKey: .completedAt)
        outcome = try container.decodeIfPresent(FocusHistoryOutcome.self, forKey: .outcome) ?? .completed
    }
}

public struct FocusQueueItem: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var text: String
    public var detail: String?
    public var createdAt: Date

    public init(id: UUID = UUID(), text: String, detail: String? = nil, createdAt: Date = Date()) {
        self.id = id
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.detail = detail?.trimmedOrNil
        self.createdAt = createdAt
    }

    public var isValid: Bool { !text.isEmpty }
}

public struct FocusState: Codable, Equatable, Sendable {
    public var focusText: String
    public var detailText: String?
    public var focusStartedAt: Date?
    public var isFocusCompleted: Bool
    public var displayMode: FocusDisplayMode
    public var timer: FocusTimer
    public var pulse: PulseState
    public var upNext: [FocusQueueItem]
    public var history: [FocusHistoryEntry]
    public var preferences: FocusPreferences
    public var revision: UInt64
    public var updatedAt: Date

    public init(
        focusText: String = "",
        detailText: String? = nil,
        focusStartedAt: Date? = nil,
        isFocusCompleted: Bool = false,
        displayMode: FocusDisplayMode = .focus,
        timer: FocusTimer = FocusTimer(),
        pulse: PulseState = PulseState(),
        upNext: [FocusQueueItem] = [],
        history: [FocusHistoryEntry] = [],
        preferences: FocusPreferences = FocusPreferences(),
        revision: UInt64 = 0,
        updatedAt: Date = Date()
    ) {
        self.focusText = focusText
        self.detailText = detailText
        self.focusStartedAt = focusStartedAt
        self.isFocusCompleted = isFocusCompleted
        self.displayMode = displayMode
        self.timer = timer
        self.pulse = pulse
        self.upNext = upNext
        self.history = history
        self.preferences = preferences
        self.revision = revision
        self.updatedAt = updatedAt
        normalize()
    }

    /// Restores invariants after decoding untrusted or older local data.
    public mutating func normalize() {
        focusText = focusText.trimmingCharacters(in: .whitespacesAndNewlines)
        detailText = detailText?.trimmedOrNil
        preferences.normalize()
        timer.normalize()
        pulse.normalize()
        var queueIDs = Set<UUID>()
        upNext = upNext.filter { $0.isValid && queueIDs.insert($0.id).inserted }
        if upNext.count > preferences.queueLimit {
            upNext.removeLast(upNext.count - preferences.queueLimit)
        }
        if focusText.isEmpty {
            isFocusCompleted = false
            focusStartedAt = nil
        }
        history = history
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.completedAt > $1.completedAt }
        if history.count > preferences.historyLimit {
            history.removeLast(history.count - preferences.historyLimit)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case focusText, detailText, focusStartedAt, isFocusCompleted, displayMode, timer, pulse
        case upNext, history, preferences, revision, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            focusText: try container.decodeIfPresent(String.self, forKey: .focusText) ?? "",
            detailText: try container.decodeIfPresent(String.self, forKey: .detailText),
            focusStartedAt: try container.decodeIfPresent(Date.self, forKey: .focusStartedAt),
            isFocusCompleted: try container.decodeIfPresent(Bool.self, forKey: .isFocusCompleted) ?? false,
            displayMode: try container.decodeIfPresent(FocusDisplayMode.self, forKey: .displayMode) ?? .focus,
            timer: try container.decodeIfPresent(FocusTimer.self, forKey: .timer) ?? FocusTimer(),
            pulse: try container.decodeIfPresent(PulseState.self, forKey: .pulse) ?? PulseState(),
            upNext: try container.decodeIfPresent([FocusQueueItem].self, forKey: .upNext) ?? [],
            history: try container.decodeIfPresent([FocusHistoryEntry].self, forKey: .history) ?? [],
            preferences: try container.decodeIfPresent(FocusPreferences.self, forKey: .preferences) ?? FocusPreferences(),
            revision: try container.decodeIfPresent(UInt64.self, forKey: .revision) ?? 0,
            updatedAt: try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date(timeIntervalSince1970: 0)
        )
    }
}

extension String {
    var trimmedOrNil: String? {
        let result = trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? nil : result
    }
}

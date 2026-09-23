import AppIntents
import FocusCore
import WidgetKit

enum IntentTextTarget: String, AppEnum {
    case focus
    case prefix
    case suffix

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Text Target")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .focus: "Focus",
        .prefix: "Prefix",
        .suffix: "Suffix"
    ]
}

enum IntentColorTarget: String, AppEnum {
    case lightBackground
    case darkBackground

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Menu Bar Appearance")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .lightBackground: "Light Background",
        .darkBackground: "Dark Background"
    ]
}

private enum FocusIntentError: LocalizedError {
    case invalidHexColor

    var errorDescription: String? {
        "Enter a six-digit hexadecimal color such as #4A3BFF."
    }
}

struct SetFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Focus"
    static let description = IntentDescription("Sets the one focus shown by FocusThread. The text remains local.")
    static let openAppWhenRun = false

    @Parameter(title: "Focus") var text: String
    @Parameter(title: "Supporting Note") var detail: String?

    func perform() async throws -> some IntentResult & ProvidesDialog {
        _ = try await SharedStateAccess.apply([.setFocus(text: String(text.prefix(2_000)), detail: detail)])
        WidgetCenter.shared.reloadAllTimelines()
        return .result(dialog: "Focus updated.")
    }
}

struct GetFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Current Focus"
    static let description = IntentDescription("Returns the current local FocusThread text.")

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: try await SharedStateAccess.load().focusText)
    }
}

struct SetFocusTextPartIntent: AppIntent {
    static let title: LocalizedStringResource = "Set FocusThread Text"
    static let description = IntentDescription("Sets the focus, prefix, or suffix in the local FocusThread document.")

    @Parameter(title: "Target") var target: IntentTextTarget
    @Parameter(title: "Text") var text: String

    func perform() async throws -> some IntentResult {
        switch target {
        case .focus:
            _ = try await SharedStateAccess.apply([.setFocus(text: String(text.prefix(2_000)))])
        case .prefix:
            _ = try await SharedStateAccess.apply([.setPrefix(String(text.prefix(24)))])
        case .suffix:
            _ = try await SharedStateAccess.apply([.setSuffix(String(text.prefix(24)))])
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct GetFocusTextPartIntent: AppIntent {
    static let title: LocalizedStringResource = "Get FocusThread Text"

    @Parameter(title: "Target") var target: IntentTextTarget

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let state = try await SharedStateAccess.load()
        let value = switch target {
        case .focus: state.focusText
        case .prefix: state.preferences.prefix
        case .suffix: state.preferences.suffix
        }
        return .result(value: value)
    }
}

struct SetFocusTextColorIntent: AppIntent {
    static let title: LocalizedStringResource = "Set FocusThread Text Color"

    @Parameter(title: "Appearance") var target: IntentColorTarget
    @Parameter(title: "Hex Color") var hexColor: String

    func perform() async throws -> some IntentResult {
        var raw = hexColor.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if raw.hasPrefix("#") { raw.removeFirst() }
        guard raw.count == 6, raw.allSatisfy(\.isHexDigit) else {
            throw FocusIntentError.invalidHexColor
        }
        if target == .lightBackground {
            _ = try await SharedStateAccess.apply([.setLightTextColor("#" + raw)])
        } else {
            _ = try await SharedStateAccess.apply([.setDarkTextColor("#" + raw)])
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct GetFocusTextColorIntent: AppIntent {
    static let title: LocalizedStringResource = "Get FocusThread Text Color"

    @Parameter(title: "Appearance") var target: IntentColorTarget

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let preferences = try await SharedStateAccess.load().preferences
        return .result(value: target == .lightBackground ? preferences.lightTextHex : preferences.darkTextHex)
    }
}

struct ClearFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Clear Focus"
    static let description = IntentDescription("Clears the current focus without deleting history.")

    func perform() async throws -> some IntentResult {
        _ = try await SharedStateAccess.apply([.clearFocus])
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct CompleteFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Complete Focus"
    static let description = IntentDescription("Marks the current focus complete and records it only when local history is enabled.")

    func perform() async throws -> some IntentResult {
        _ = try await SharedStateAccess.apply([.completeFocus])
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct AddUpNextIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Up Next"

    @Parameter(title: "Focus") var text: String

    func perform() async throws -> some IntentResult {
        _ = try await SharedStateAccess.apply([.enqueueFocus(text: String(text.prefix(2_000)))])
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct StartFocusTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Focus Timer"

    @Parameter(title: "Minutes", inclusiveRange: (1, 1_440)) var minutes: Int

    func perform() async throws -> some IntentResult {
        _ = try await SharedStateAccess.apply([.startCountdown(duration: Double(minutes * 60))])
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct ToggleFocusTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause or Resume Focus Timer"

    func perform() async throws -> some IntentResult {
        _ = try await SharedStateAccess.apply([.toggleTimer])
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct AddFiveMinutesIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Five Minutes"

    func perform() async throws -> some IntentResult {
        _ = try await SharedStateAccess.addTime(5 * 60)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

enum IntentDisplayMode: String, AppEnum {
    case focus
    case countdown
    case stopwatch
    case pulse
    case ticker

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "FocusThread Display")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .focus: "Focus",
        .countdown: "Countdown",
        .stopwatch: "Stopwatch",
        .pulse: "Pulse",
        .ticker: "Stock Ticker"
    ]
}

struct SetDisplayModeIntent: AppIntent {
    static let title: LocalizedStringResource = "Set FocusThread Display"

    @Parameter(title: "Display") var mode: IntentDisplayMode

    func perform() async throws -> some IntentResult {
        let coreMode = FocusDisplayMode(rawValue: mode.rawValue) ?? .focus
        _ = try await SharedStateAccess.apply([.setDisplayMode(coreMode)])
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct UpdatePulseIntent: AppIntent {
    static let title: LocalizedStringResource = "Update Local Pulse"
    static let description = IntentDescription("Stores a short metric or stock-style snapshot locally. FocusThread does not fetch it.")

    @Parameter(title: "Label or Symbol") var titleText: String
    @Parameter(title: "Value") var value: String
    @Parameter(title: "Change") var change: String?
    @Parameter(title: "Source") var source: String?
    @Parameter(title: "Treat as Stock") var isStock: Bool

    func perform() async throws -> some IntentResult {
        let title = String(titleText.prefix(100))
        let existing = try await SharedStateAccess.load().pulse.items.first {
            $0.title.caseInsensitiveCompare(title) == .orderedSame || $0.symbol?.caseInsensitiveCompare(title) == .orderedSame
        }
        let trend: PulseTrend = change?.hasPrefix("+") == true ? .up
            : (change?.hasPrefix("-") == true || change?.hasPrefix("−") == true ? .down : .unknown)
        let item = PulseItem(
            id: existing?.id ?? UUID(),
            kind: isStock ? .stock : .metric,
            title: title,
            symbol: isStock ? title.uppercased() : nil,
            value: String(value.prefix(100)),
            change: change.map { String($0.prefix(100)) },
            trend: trend,
            sourceLabel: source.map { String($0.prefix(100)) } ?? "Shortcut"
        )
        _ = try await SharedStateAccess.apply([.upsertPulse(item)])
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct TogglePresentationPrivacyIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Presentation Privacy"

    func perform() async throws -> some IntentResult {
        _ = try await SharedStateAccess.apply([.togglePrivacyCurtain])
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct FocusThreadShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SetFocusIntent(),
            phrases: ["Set my focus in \(.applicationName)", "Update \(.applicationName)"],
            shortTitle: "Set Focus",
            systemImageName: "scope"
        )
        AppShortcut(
            intent: GetFocusIntent(),
            phrases: ["Get my focus from \(.applicationName)"],
            shortTitle: "Get Focus",
            systemImageName: "text.quote"
        )
        AppShortcut(
            intent: StartFocusTimerIntent(),
            phrases: ["Start a focus timer in \(.applicationName)"],
            shortTitle: "Start Timer",
            systemImageName: "timer"
        )
        AppShortcut(
            intent: UpdatePulseIntent(),
            phrases: ["Update a pulse in \(.applicationName)"],
            shortTitle: "Update Pulse",
            systemImageName: "waveform.path.ecg"
        )
    }
}

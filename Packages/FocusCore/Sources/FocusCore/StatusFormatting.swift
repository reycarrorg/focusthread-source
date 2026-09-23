import Foundation

public struct FocusStatus: Equatable, Sendable {
    public var text: String
    public var accessibilityLabel: String
    public var mode: FocusDisplayMode
    public var isPlaceholder: Bool
    public var timerPhase: FocusTimerPhase?

    public init(
        text: String,
        accessibilityLabel: String,
        mode: FocusDisplayMode,
        isPlaceholder: Bool = false,
        timerPhase: FocusTimerPhase? = nil
    ) {
        self.text = text
        self.accessibilityLabel = accessibilityLabel
        self.mode = mode
        self.isPlaceholder = isPlaceholder
        self.timerPhase = timerPhase
    }
}

public enum FocusStatusFormatter {
    public static func status(for state: FocusState, at date: Date = Date()) -> FocusStatus {
        let raw: String
        let accessibility: String
        let placeholder: Bool
        var timerPhase: FocusTimerPhase?

        switch state.displayMode {
        case .focus:
            if state.preferences.privacyCurtain {
                raw = "Focus"
                accessibility = "Focus text hidden for privacy"
                placeholder = false
            } else if state.focusText.isEmpty || (state.isFocusCompleted && !state.preferences.showsCompletedFocus) {
                raw = state.preferences.emptyPlaceholder
                accessibility = raw
                placeholder = true
            } else {
                raw = state.focusText
                accessibility = state.detailText.map { "\(state.focusText). \($0)" } ?? state.focusText
                placeholder = false
            }

        case .countdown:
            let phase = state.timer.effectivePhase(at: date)
            timerPhase = phase
            let time = FocusTimerMath.clockString(for: state.timer.remaining(at: date) ?? 0)
            let icon = state.preferences.showsTimerIcon && !state.preferences.compactTimer ? "◷ " : ""
            raw = phase == .completed ? "Done" : icon + time
            accessibility = phase == .completed ? "Countdown complete" : "Countdown \(time) remaining, \(phase.rawValue)"
            placeholder = false

        case .stopwatch:
            let phase = state.timer.effectivePhase(at: date)
            timerPhase = phase
            let time = FocusTimerMath.clockString(for: state.timer.elapsed(at: date))
            let icon = state.preferences.showsTimerIcon && !state.preferences.compactTimer ? "◷ " : ""
            raw = icon + time
            accessibility = "Stopwatch \(time), \(phase.rawValue)"
            placeholder = false

        case .pulse:
            if state.preferences.privacyCurtain {
                raw = "Pulse hidden"
                accessibility = "Pulse value hidden for privacy"
                placeholder = false
            } else if let item = state.pulse.current {
                raw = item.compactLabel
                accessibility = "\(item.title), \(item.value)\(item.unit ?? "")" + (item.change.map { ", change \($0)" } ?? "")
                placeholder = false
            } else {
                raw = "No pulse"
                accessibility = "No Pulse values configured"
                placeholder = true
            }

        case .ticker:
            let item = tickerItem(in: state.pulse)
            if state.preferences.privacyCurtain {
                raw = "Ticker hidden"
                accessibility = "Ticker value hidden for privacy"
                placeholder = false
            } else if let item {
                raw = item.compactLabel
                accessibility = "\(item.symbol ?? item.title), \(item.value)" + (item.change.map { ", change \($0)" } ?? "")
                placeholder = false
            } else {
                raw = "No ticker"
                accessibility = "No local ticker values configured"
                placeholder = true
            }
        }

        let decorated = singleLine(state.preferences.prefix + raw + state.preferences.suffix)
        return FocusStatus(
            text: truncate(decorated, maximumLength: state.preferences.maximumStatusLength),
            accessibilityLabel: accessibility,
            mode: state.displayMode,
            isPlaceholder: placeholder,
            timerPhase: timerPhase
        )
    }

    private static func tickerItem(in pulse: PulseState) -> PulseItem? {
        if pulse.current?.kind == .stock { return pulse.current }
        return pulse.items.first { $0.kind == .stock }
    }

    public static func truncate(_ string: String, maximumLength: Int) -> String {
        let maximumLength = max(1, maximumLength)
        guard string.count > maximumLength else { return string }
        if maximumLength == 1 { return "…" }
        return String(string.prefix(maximumLength - 1)) + "…"
    }

    private static func singleLine(_ string: String) -> String {
        string
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}

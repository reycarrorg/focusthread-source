import Foundation

public struct PulseDraft: Equatable, Sendable {
    public var kind: PulseKind
    public var title: String
    public var symbol: String?
    public var value: String
    public var unit: String?
    public var change: String?

    public init(
        kind: PulseKind = .metric,
        title: String,
        symbol: String? = nil,
        value: String,
        unit: String? = nil,
        change: String? = nil
    ) {
        self.kind = kind
        self.title = title
        self.symbol = symbol
        self.value = value
        self.unit = unit
        self.change = change
    }

    public func makeItem(at date: Date = Date()) -> PulseItem {
        let trend: PulseTrend
        if change?.hasPrefix("+") == true {
            trend = .up
        } else if change?.hasPrefix("-") == true || change?.hasPrefix("−") == true {
            trend = .down
        } else {
            trend = .unknown
        }
        return PulseItem(
            kind: kind,
            title: title,
            symbol: symbol,
            value: value,
            unit: unit,
            change: change,
            trend: trend,
            sourceLabel: "Local command",
            updatedAt: date
        )
    }
}

public enum FocusCommand: Equatable, Sendable {
    case setFocus(text: String, detail: String? = nil)
    case startTimedFocus(text: String, detail: String? = nil, duration: TimeInterval)
    case completeFocus(advance: Bool)
    case clearFocus
    case enqueueFocus(text: String, detail: String? = nil)
    case setMode(FocusDisplayMode)
    case startCountdown(TimeInterval)
    case startStopwatch
    case pauseTimer
    case resumeTimer
    case toggleTimer
    case resetTimer
    case addPulse(PulseDraft, showAsTicker: Bool)
    case advancePulse
    case showHelp

    public func actions(at date: Date = Date()) -> [FocusAction] {
        switch self {
        case .setFocus(let text, let detail): [.setFocus(text: text, detail: detail)]
        case .startTimedFocus(let text, let detail, let duration): [
            .setFocus(text: text, detail: detail),
            .startCountdown(duration: duration)
        ]
        case .completeFocus(let advance): [advance ? .completeCurrentAndAdvance : .completeFocus]
        case .clearFocus: [.clearFocus]
        case .enqueueFocus(let text, let detail): [.enqueueFocus(text: text, detail: detail)]
        case .setMode(let mode): [.setDisplayMode(mode)]
        case .startCountdown(let duration): [.startCountdown(duration: duration)]
        case .startStopwatch: [.startStopwatch]
        case .pauseTimer: [.pauseTimer]
        case .resumeTimer: [.resumeTimer]
        case .toggleTimer: [.toggleTimer]
        case .resetTimer: [.resetTimer]
        case .addPulse(let draft, let showAsTicker): [
            .upsertPulse(draft.makeItem(at: date)),
            .setDisplayMode(showAsTicker ? .ticker : .pulse)
        ]
        case .advancePulse: [.advancePulse]
        case .showHelp: []
        }
    }
}

public enum LocalCommandError: Error, Equatable, LocalizedError {
    case emptyInput
    case unknownCommand(String)
    case missingArgument(String)
    case invalidDuration(String)
    case durationOutOfRange
    case invalidMode(String)
    case invalidPulse

    public var errorDescription: String? {
        switch self {
        case .emptyInput: "Enter a focus or a local command."
        case .unknownCommand(let command): "Unknown command: \(command). Try /help."
        case .missingArgument(let command): "\(command) needs a value."
        case .invalidDuration(let duration): "Invalid duration: \(duration). Try 25m or 1h 30m."
        case .durationOutOfRange: "Timer duration must be between 1 second and 7 days."
        case .invalidMode(let mode): "Unknown mode: \(mode)."
        case .invalidPulse: "Use /pulse SYMBOL VALUE [CHANGE], or /pulse Title | Value | Unit | Change."
        }
    }
}

/// Parses commands without shell execution, scripting, networking, or other side effects.
public enum LocalCommandParser {
    public static let helpText = """
    Plain text sets the current focus.
    25m Write introduction — set a focus and start a 25-minute timer
    !45 Review pull request — set a focus and start a 45-minute timer
    /focus TEXT — set the current focus
    /queue TEXT — add to Up Next
    /done — complete; /next — complete and promote Up Next
    /timer 25m — start a countdown; /stopwatch — start counting up
    /pause, /resume, /toggle, /reset — control the timer
    /mode focus|countdown|stopwatch|pulse|ticker — change the status view
    /pulse SYMBOL VALUE [CHANGE] — add a local ticker value
    /pulse Title | Value | Unit | Change — add a local metric
    /ticker SYMBOL VALUE [CHANGE] — add and show a local stock value
    /advance — rotate Pulse
    /clear — clear the current focus
    """

    public static func parse(_ input: String) throws -> FocusCommand {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LocalCommandError.emptyInput }
        guard trimmed.hasPrefix("/") else {
            if let shorthand = try parseTimedFocusShorthand(trimmed) {
                return shorthand
            }
            return .setFocus(text: trimmed)
        }

        let body = trimmed.dropFirst()
        let split = body.firstIndex(where: { $0.isWhitespace })
        let command = String(split.map { body[..<$0] } ?? body[...]).lowercased()
        let argument = split.map { String(body[$0...]).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""

        switch command {
        case "focus", "one", "thing":
            guard !argument.isEmpty else { throw LocalCommandError.missingArgument("/focus") }
            let parsed = parseTextAndDetail(argument)
            return .setFocus(text: parsed.0, detail: parsed.1)
        case "queue", "later", "upnext":
            guard !argument.isEmpty else { throw LocalCommandError.missingArgument("/queue") }
            let parsed = parseTextAndDetail(argument)
            return .enqueueFocus(text: parsed.0, detail: parsed.1)
        case "done", "complete":
            return .completeFocus(advance: false)
        case "next":
            return .completeFocus(advance: true)
        case "clear":
            return .clearFocus
        case "timer", "countdown":
            guard !argument.isEmpty else { throw LocalCommandError.missingArgument("/timer") }
            return .startCountdown(try parseDuration(argument))
        case "stopwatch", "countup":
            return .startStopwatch
        case "pause":
            return .pauseTimer
        case "resume":
            return .resumeTimer
        case "toggle":
            return .toggleTimer
        case "reset":
            return .resetTimer
        case "mode", "show":
            guard !argument.isEmpty else { throw LocalCommandError.missingArgument("/mode") }
            guard let mode = mode(named: argument) else { throw LocalCommandError.invalidMode(argument) }
            return .setMode(mode)
        case "pulse":
            return .addPulse(try parsePulse(argument, forceStock: false), showAsTicker: false)
        case "ticker", "stock":
            if argument.isEmpty { return .setMode(.ticker) }
            return .addPulse(try parsePulse(argument, forceStock: true), showAsTicker: true)
        case "advance", "rotate":
            return .advancePulse
        case "help", "?":
            return .showHelp
        default:
            throw LocalCommandError.unknownCommand("/" + command)
        }
    }

    public static func parseDuration(_ input: String) throws -> TimeInterval {
        let text = input.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw LocalCommandError.invalidDuration(input) }

        if text.contains(":") {
            let values = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard (2...3).contains(values.count),
                  values.allSatisfy({ Double($0) != nil }),
                  let last = Double(values[values.count - 1]), last < 60,
                  let middle = Double(values[values.count - 2]), middle < 60 else {
                throw LocalCommandError.invalidDuration(input)
            }
            let total: TimeInterval
            if values.count == 2 {
                total = middle * 60 + last
            } else {
                total = (Double(values[0]) ?? 0) * 3_600 + middle * 60 + last
            }
            return try validatedDuration(total)
        }

        if let bareMinutes = Double(text) {
            return try validatedDuration(bareMinutes * 60)
        }

        var total: TimeInterval = 0
        var number = ""
        var unit = ""
        var found = false

        func consume() throws -> TimeInterval {
            guard let value = Double(number), value >= 0, !unit.isEmpty else {
                throw LocalCommandError.invalidDuration(input)
            }
            let multiplier: TimeInterval
            switch unit {
            case "d", "day", "days": multiplier = 86_400
            case "h", "hr", "hrs", "hour", "hours": multiplier = 3_600
            case "m", "min", "mins", "minute", "minutes": multiplier = 60
            case "s", "sec", "secs", "second", "seconds": multiplier = 1
            default: throw LocalCommandError.invalidDuration(input)
            }
            return value * multiplier
        }

        for character in text + " " {
            if character.isNumber || character == "." {
                if !unit.isEmpty {
                    total += try consume()
                    found = true
                    number = ""
                    unit = ""
                }
                number.append(character)
            } else if character.isLetter {
                unit.append(character)
            } else if character.isWhitespace {
                if !number.isEmpty, !unit.isEmpty {
                    total += try consume()
                    found = true
                    number = ""
                    unit = ""
                } else if number.isEmpty, unit.isEmpty {
                    continue
                }
            } else {
                throw LocalCommandError.invalidDuration(input)
            }
        }
        guard found, number.isEmpty, unit.isEmpty else { throw LocalCommandError.invalidDuration(input) }
        return try validatedDuration(total)
    }

    private static func validatedDuration(_ duration: TimeInterval) throws -> TimeInterval {
        guard duration.isFinite, duration >= 1, duration <= 7 * 86_400 else {
            throw LocalCommandError.durationOutOfRange
        }
        return duration
    }

    private static func parseTextAndDetail(_ argument: String) -> (String, String?) {
        let components = argument.split(separator: "|", maxSplits: 1).map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return (components[0], components.count > 1 ? components[1].trimmedOrNil : nil)
    }

    /// Recognizes only an unambiguous single duration token followed by focus text.
    /// Examples: `25m Write introduction` and `!45 Review pull request`.
    private static func parseTimedFocusShorthand(_ input: String) throws -> FocusCommand? {
        guard let separator = input.firstIndex(where: \.isWhitespace) else { return nil }
        let token = String(input[..<separator])
        let remainder = String(input[separator...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !remainder.isEmpty else { return nil }

        let duration: TimeInterval
        if token.hasPrefix("!") {
            let minutes = token.dropFirst()
            guard !minutes.isEmpty, minutes.allSatisfy(\.isNumber) else { return nil }
            duration = try parseDuration(String(minutes))
        } else {
            let lowercased = token.lowercased()
            guard let unit = lowercased.last, "smhd".contains(unit) else { return nil }
            let number = lowercased.dropLast()
            guard !number.isEmpty,
                  number.filter({ $0 == "." }).count <= 1,
                  number.allSatisfy({ $0.isNumber || $0 == "." }),
                  Double(number) != nil else {
                return nil
            }
            duration = try parseDuration(lowercased)
        }

        let parsed = parseTextAndDetail(remainder)
        return .startTimedFocus(text: parsed.0, detail: parsed.1, duration: duration)
    }

    private static func mode(named input: String) -> FocusDisplayMode? {
        return switch input.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) {
        case "focus", "text", "thing": .focus
        case "countdown", "timer": .countdown
        case "stopwatch", "countup": .stopwatch
        case "pulse", "metric": .pulse
        case "ticker", "stock": .ticker
        default: nil
        }
    }

    private static func parsePulse(_ argument: String, forceStock: Bool) throws -> PulseDraft {
        guard !argument.isEmpty else { throw LocalCommandError.invalidPulse }
        if argument.contains("|") {
            let parts = argument.split(separator: "|", omittingEmptySubsequences: false).map {
                String($0).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard parts.count >= 2, !parts[0].isEmpty, !parts[1].isEmpty else {
                throw LocalCommandError.invalidPulse
            }
            let stock = forceStock
            return PulseDraft(
                kind: stock ? .stock : .metric,
                title: parts[0],
                symbol: stock ? parts[0] : nil,
                value: parts[1],
                unit: parts.count > 2 ? parts[2].trimmedOrNil : nil,
                change: parts.count > 3 ? parts[3].trimmedOrNil : nil
            )
        }

        let parts = argument.split(whereSeparator: \.isWhitespace).map(String.init)
        guard parts.count >= 2 else { throw LocalCommandError.invalidPulse }
        let symbol = parts[0].uppercased()
        return PulseDraft(
            kind: .stock,
            title: symbol,
            symbol: symbol,
            value: parts[1],
            change: parts.count > 2 ? parts.dropFirst(2).joined(separator: " ") : nil
        )
    }
}

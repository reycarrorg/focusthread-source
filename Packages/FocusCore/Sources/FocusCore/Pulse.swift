import Foundation

public enum PulseKind: String, Codable, CaseIterable, Sendable {
    case note
    case metric
    case stock
    case deadline
}

public enum PulseTrend: String, Codable, CaseIterable, Sendable {
    case up
    case down
    case flat
    case unknown
}

/// A compact, locally sourced value suitable for rotation in the menu bar.
public struct PulseItem: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var kind: PulseKind
    public var title: String
    public var symbol: String?
    public var value: String
    public var unit: String?
    public var change: String?
    public var trend: PulseTrend
    public var sourceLabel: String?
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        kind: PulseKind = .metric,
        title: String,
        symbol: String? = nil,
        value: String,
        unit: String? = nil,
        change: String? = nil,
        trend: PulseTrend = .unknown,
        sourceLabel: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.symbol = symbol?.trimmedOrNil?.uppercased()
        self.value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        self.unit = unit?.trimmedOrNil
        self.change = change?.trimmedOrNil
        self.trend = trend
        self.sourceLabel = sourceLabel?.trimmedOrNil
        self.updatedAt = updatedAt
    }

    public var compactLabel: String {
        let name = symbol ?? title
        let measuredValue = unit.map { value + $0 } ?? value
        return [name, measuredValue, change]
            .compactMap { $0?.trimmedOrNil }
            .joined(separator: " ")
    }

    public var isValid: Bool {
        !title.isEmpty && !value.isEmpty
    }
}

public struct PulseState: Codable, Equatable, Sendable {
    public var items: [PulseItem]
    public var selectedIndex: Int
    public var automaticallyRotates: Bool
    public var rotationInterval: TimeInterval
    public var lastAdvancedAt: Date?

    public init(
        items: [PulseItem] = [],
        selectedIndex: Int = 0,
        automaticallyRotates: Bool = false,
        rotationInterval: TimeInterval = 10,
        lastAdvancedAt: Date? = nil
    ) {
        self.items = items
        self.selectedIndex = selectedIndex
        self.automaticallyRotates = automaticallyRotates
        self.rotationInterval = rotationInterval
        self.lastAdvancedAt = lastAdvancedAt
        normalize()
    }

    public var current: PulseItem? {
        guard items.indices.contains(selectedIndex) else { return items.first }
        return items[selectedIndex]
    }

    public mutating func normalize() {
        var seen = Set<UUID>()
        items = items.filter { $0.isValid && seen.insert($0.id).inserted }
        rotationInterval = min(max(rotationInterval.isFinite ? rotationInterval : 10, 2), 3_600)
        if items.isEmpty {
            selectedIndex = 0
        } else {
            selectedIndex = min(max(selectedIndex, 0), items.count - 1)
        }
    }

    public mutating func upsert(_ item: PulseItem) {
        guard item.isValid else { return }
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
        } else {
            items.append(item)
        }
        normalize()
    }

    public mutating func remove(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items.remove(at: index)
        if selectedIndex > index {
            selectedIndex -= 1
        }
        normalize()
    }

    public mutating func advance(at date: Date) {
        guard !items.isEmpty else { return }
        selectedIndex = (selectedIndex + 1) % items.count
        lastAdvancedAt = date
    }

    /// Advances only when automatic rotation is enabled and its interval has elapsed.
    @discardableResult
    public mutating func reconcileRotation(at date: Date) -> Bool {
        guard automaticallyRotates, items.count > 1 else { return false }
        guard let lastAdvancedAt else {
            self.lastAdvancedAt = date
            return false
        }
        guard date.timeIntervalSince(lastAdvancedAt) >= rotationInterval else { return false }

        let elapsedIntervals = max(1, Int(date.timeIntervalSince(lastAdvancedAt) / rotationInterval))
        selectedIndex = (selectedIndex + elapsedIntervals) % items.count
        self.lastAdvancedAt = lastAdvancedAt.addingTimeInterval(Double(elapsedIntervals) * rotationInterval)
        return true
    }
}

public enum PulseImportFormat: Sendable {
    case csv
    case json
    case automatic
}

public struct PulseImportWarning: Equatable, Sendable {
    public var row: Int
    public var message: String

    public init(row: Int, message: String) {
        self.row = row
        self.message = message
    }
}

public struct PulseImportReport: Equatable, Sendable {
    public var items: [PulseItem]
    public var warnings: [PulseImportWarning]

    public init(items: [PulseItem], warnings: [PulseImportWarning] = []) {
        self.items = items
        self.warnings = warnings
    }
}

public enum PulseImportError: Error, Equatable, LocalizedError {
    case unreadableText
    case invalidJSON
    case missingCSVHeader
    case missingRequiredFields
    case tooManyRows(maximum: Int)

    public var errorDescription: String? {
        switch self {
        case .unreadableText: "The import is not valid UTF-8 text."
        case .invalidJSON: "The JSON must be an array, or an object containing an items array."
        case .missingCSVHeader: "The CSV file has no header row."
        case .missingRequiredFields: "Each pulse needs a title or symbol and a value."
        case .tooManyRows(let maximum): "An import can contain at most \(maximum) rows."
        }
    }
}

/// Strictly local CSV/JSON import. It performs no networking and preserves string precision.
public enum PulseImporter {
    public static let maximumRows = 5_000

    public static func importData(
        _ data: Data,
        format: PulseImportFormat = .automatic,
        importedAt: Date = Date()
    ) throws -> PulseImportReport {
        switch format {
        case .csv:
            return try importCSV(data, importedAt: importedAt)
        case .json:
            return try importJSON(data, importedAt: importedAt)
        case .automatic:
            guard let text = String(data: data, encoding: .utf8) else {
                throw PulseImportError.unreadableText
            }
            if text.trimmingCharacters(in: .whitespacesAndNewlines).first.map({ $0 == "[" || $0 == "{" }) == true {
                return try importJSON(data, importedAt: importedAt)
            }
            return try importCSV(data, importedAt: importedAt)
        }
    }

    private static func importCSV(_ data: Data, importedAt: Date) throws -> PulseImportReport {
        guard let text = String(data: data, encoding: .utf8) else {
            throw PulseImportError.unreadableText
        }
        let rows = CSVParser.parse(text)
        guard let headerRow = rows.first else { throw PulseImportError.missingCSVHeader }
        let headers = headerRow.map(canonicalHeader)
        guard !headers.allSatisfy(\.isEmpty) else { throw PulseImportError.missingCSVHeader }
        guard rows.count - 1 <= maximumRows else { throw PulseImportError.tooManyRows(maximum: maximumRows) }

        var result: [PulseItem] = []
        var warnings: [PulseImportWarning] = []
        for (offset, row) in rows.dropFirst().enumerated() {
            let rowNumber = offset + 2
            if row.allSatisfy({ $0.trimmedOrNil == nil }) { continue }
            var fields: [String: String] = [:]
            for (index, value) in row.enumerated() where index < headers.count && !headers[index].isEmpty {
                fields[headers[index]] = value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let item = makeItem(fields: fields, importedAt: importedAt) {
                result.append(item)
            } else {
                warnings.append(PulseImportWarning(row: rowNumber, message: "Skipped: title/symbol and value are required."))
            }
        }
        guard !result.isEmpty || !warnings.isEmpty else { throw PulseImportError.missingRequiredFields }
        return PulseImportReport(items: result, warnings: warnings)
    }

    private static func importJSON(_ data: Data, importedAt: Date) throws -> PulseImportReport {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw PulseImportError.invalidJSON
        }
        let rawRows: [Any]
        if let array = object as? [Any] {
            rawRows = array
        } else if let dictionary = object as? [String: Any], let array = dictionary["items"] as? [Any] {
            rawRows = array
        } else {
            throw PulseImportError.invalidJSON
        }
        guard rawRows.count <= maximumRows else { throw PulseImportError.tooManyRows(maximum: maximumRows) }

        var result: [PulseItem] = []
        var warnings: [PulseImportWarning] = []
        for (index, rawRow) in rawRows.enumerated() {
            guard let rawFields = rawRow as? [String: Any] else {
                warnings.append(PulseImportWarning(row: index + 1, message: "Skipped: expected a JSON object."))
                continue
            }
            var fields: [String: String] = [:]
            for (key, value) in rawFields {
                fields[canonicalHeader(key)] = stringify(value)
            }
            if let item = makeItem(fields: fields, importedAt: importedAt) {
                result.append(item)
            } else {
                warnings.append(PulseImportWarning(row: index + 1, message: "Skipped: title/symbol and value are required."))
            }
        }
        guard !result.isEmpty || !warnings.isEmpty else { throw PulseImportError.missingRequiredFields }
        return PulseImportReport(items: result, warnings: warnings)
    }

    private static func makeItem(fields: [String: String], importedAt: Date) -> PulseItem? {
        let symbol = fields["symbol"]?.trimmedOrNil?.uppercased()
        let title = fields["title"]?.trimmedOrNil ?? symbol
        guard let title, let value = fields["value"]?.trimmedOrNil else { return nil }

        let kind = fields["kind"].flatMap { PulseKind(rawValue: $0.lowercased()) }
            ?? (symbol == nil ? .metric : .stock)
        let explicitTrend = fields["trend"].flatMap { PulseTrend(rawValue: $0.lowercased()) }
        let change = fields["change"]?.trimmedOrNil
        let trend = explicitTrend ?? inferredTrend(from: change)
        let date = fields["updatedat"].flatMap(parseDate) ?? importedAt
        let id = fields["id"].flatMap(UUID.init(uuidString:)) ?? UUID()

        return PulseItem(
            id: id,
            kind: kind,
            title: title,
            symbol: symbol,
            value: value,
            unit: fields["unit"],
            change: change,
            trend: trend,
            sourceLabel: fields["source"],
            updatedAt: date
        )
    }

    private static func canonicalHeader(_ header: String) -> String {
        let raw = header.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .filter { $0.isLetter || $0.isNumber }
        return switch raw {
        case "name", "label": "title"
        case "ticker": "symbol"
        case "price", "amount", "metric": "value"
        case "delta", "percentchange", "percentagechange": "change"
        case "updated", "date", "timestamp": "updatedat"
        case "sourcelabel": "source"
        default: raw
        }
    }

    private static func stringify(_ value: Any) -> String {
        if value is NSNull { return "" }
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return String(describing: value)
    }

    private static func inferredTrend(from change: String?) -> PulseTrend {
        guard let change = change?.trimmedOrNil else { return .unknown }
        if change.hasPrefix("+") { return .up }
        if change.hasPrefix("-") || change.hasPrefix("−") { return .down }
        if Double(change.filter { $0.isNumber || $0 == "." || $0 == "-" }) == 0 { return .flat }
        return .unknown
    }

    private static func parseDate(_ string: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: string) ?? ISO8601DateFormatter().date(from: string)
    }
}

private enum CSVParser {
    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var index = text.startIndex

        func finishField() {
            row.append(field)
            field = ""
        }
        func finishRow() {
            finishField()
            rows.append(row)
            row = []
        }

        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            if inQuotes {
                if character == "\"" {
                    if next < text.endIndex, text[next] == "\"" {
                        field.append("\"")
                        index = text.index(after: next)
                        continue
                    }
                    inQuotes = false
                } else {
                    field.append(character)
                }
            } else {
                switch character {
                case "\"" where field.isEmpty:
                    inQuotes = true
                case ",":
                    finishField()
                case "\n":
                    finishRow()
                case "\r":
                    if next >= text.endIndex || text[next] != "\n" {
                        finishRow()
                    }
                default:
                    field.append(character)
                }
            }
            index = next
        }
        if !field.isEmpty || !row.isEmpty {
            finishRow()
        }
        return rows
    }
}

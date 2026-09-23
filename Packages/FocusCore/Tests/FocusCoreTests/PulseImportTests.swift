import XCTest
@testable import FocusCore

final class PulseImportTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_000)

    func testCSVImportsAliasesAndInfersStockTrend() throws {
        let csv = "ticker,price,percent_change,source\nAAPL,214.35,+1.2%,Manual\n"
        let report = try PulseImporter.importData(Data(csv.utf8), format: .csv, importedAt: date)

        XCTAssertEqual(report.items.count, 1)
        XCTAssertEqual(report.items[0].symbol, "AAPL")
        XCTAssertEqual(report.items[0].kind, .stock)
        XCTAssertEqual(report.items[0].value, "214.35")
        XCTAssertEqual(report.items[0].trend, .up)
        XCTAssertEqual(report.items[0].sourceLabel, "Manual")
        XCTAssertTrue(report.warnings.isEmpty)
    }

    func testCSVHandlesQuotedCommasAndEscapedQuotes() throws {
        let csv = "title,value,unit\n\"Build, ship\",\"He said \"\"yes\"\"\",tasks\n"
        let report = try PulseImporter.importData(Data(csv.utf8), format: .csv, importedAt: date)
        XCTAssertEqual(report.items[0].title, "Build, ship")
        XCTAssertEqual(report.items[0].value, "He said \"yes\"")
    }

    func testCSVSkipsInvalidRowsWithWarnings() throws {
        let csv = "title,value\nWater,6\nMissing,\n"
        let report = try PulseImporter.importData(Data(csv.utf8), format: .csv, importedAt: date)
        XCTAssertEqual(report.items.count, 1)
        XCTAssertEqual(report.warnings, [.init(row: 3, message: "Skipped: title/symbol and value are required.")])
    }

    func testJSONImportsArrayAndPreservesNumberAsText() throws {
        let json = """
        [{"title":"Steps","value":12345,"unit":" steps","trend":"up"}]
        """
        let report = try PulseImporter.importData(Data(json.utf8), format: .json, importedAt: date)
        XCTAssertEqual(report.items[0].value, "12345")
        XCTAssertEqual(report.items[0].unit, "steps")
        XCTAssertEqual(report.items[0].trend, .up)
    }

    func testJSONImportsItemsEnvelopeAndAliases() throws {
        let json = """
        {"items":[{"name":"Apple","ticker":"aapl","price":"200","delta":"-2"}]}
        """
        let report = try PulseImporter.importData(Data(json.utf8), format: .automatic, importedAt: date)
        XCTAssertEqual(report.items[0].title, "Apple")
        XCTAssertEqual(report.items[0].symbol, "AAPL")
        XCTAssertEqual(report.items[0].trend, .down)
    }

    func testJSONDuplicateAliasesDoNotCrash() throws {
        let json = """
        [{"title":"Canonical","name":"Alias","value":"1"}]
        """
        let report = try PulseImporter.importData(Data(json.utf8), format: .json, importedAt: date)
        XCTAssertEqual(report.items.count, 1)
        XCTAssertFalse(report.items[0].title.isEmpty)
    }

    func testAutomaticDetectsCSV() throws {
        let csv = "title,value\nWater,6\n"
        let report = try PulseImporter.importData(Data(csv.utf8), importedAt: date)
        XCTAssertEqual(report.items.first?.title, "Water")
    }

    func testMalformedJSONIsRejected() {
        XCTAssertThrowsError(try PulseImporter.importData(Data("{".utf8), format: .json)) { error in
            XCTAssertEqual(error as? PulseImportError, .invalidJSON)
        }
    }

    func testPulseStateRemovesDuplicateIDsAndClampsSelection() {
        let id = UUID()
        let first = PulseItem(id: id, title: "A", value: "1", updatedAt: date)
        let duplicate = PulseItem(id: id, title: "B", value: "2", updatedAt: date)
        let state = PulseState(items: [first, duplicate], selectedIndex: 20, rotationInterval: 1)
        XCTAssertEqual(state.items.count, 1)
        XCTAssertEqual(state.selectedIndex, 0)
        XCTAssertEqual(state.rotationInterval, 2)
    }
}

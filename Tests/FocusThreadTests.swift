import AppKit
import FocusCore
@testable import FocusThread
import XCTest

@MainActor
final class FocusThreadTests: XCTestCase {
    func testHexColorAcceptsHashAndPlainForms() {
        XCTAssertEqual(NSColor(hex: "#4A3BFF")?.hexString, "#4A3BFF")
        XCTAssertEqual(NSColor(hex: "4a3bff")?.hexString, "#4A3BFF")
    }

    func testHexColorRejectsMalformedInput() {
        XCTAssertNil(NSColor(hex: "#FFF"))
        XCTAssertNil(NSColor(hex: "not-a-color"))
        XCTAssertNil(NSColor(hex: "#11223344"))
    }

    func testEveryFontWidthProducesAUsableMenuBarFont() {
        for width in FocusFontWidth.allCases {
            XCTAssertGreaterThan(StatusAppearanceSettings.font(for: width).pointSize, 0)
        }
    }

    func testShortcutChoicesMapToExpectedRegistrations() {
        XCTAssertNil(FocusGlobalShortcut.disabled.registration)
        XCTAssertNotNil(FocusGlobalShortcut.controlOptionSpace.registration)
        XCTAssertNotNil(FocusGlobalShortcut.controlCommandSpace.registration)
        XCTAssertNotNil(FocusGlobalShortcut.commandShiftO.registration)
    }
}

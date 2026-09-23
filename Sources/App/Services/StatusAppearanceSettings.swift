import AppKit
import FocusCore

enum StatusAppearanceSettings {
    static func color(for appearance: NSAppearance?, preferences: FocusPreferences) -> NSColor {
        let dark = appearance?.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return NSColor(hex: dark ? preferences.darkTextHex : preferences.lightTextHex) ?? .labelColor
    }

    static func font(for choice: FocusFontWidth) -> NSFont {
        let size: CGFloat = choice == .compressed ? 11.5 : NSFont.systemFontSize
        let base = NSFont.menuBarFont(ofSize: size)
        switch choice {
        case .compressed, .condensed:
            return NSFontManager.shared.convert(base, toHaveTrait: .condensedFontMask)
        case .expanded:
            return NSFontManager.shared.convert(base, toHaveTrait: .expandedFontMask)
        case .standard:
            return base
        }
    }

}

extension NSColor {
    convenience init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }

    var hexString: String {
        let converted = usingColorSpace(.sRGB) ?? self
        return String(
            format: "#%02X%02X%02X",
            Int(round(converted.redComponent * 255)),
            Int(round(converted.greenComponent * 255)),
            Int(round(converted.blueComponent * 255))
        )
    }
}

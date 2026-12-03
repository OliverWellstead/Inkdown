import AppKit
import InkdownCore
import SwiftUI

/// Inkdown keeps the document surface neutral: white paper in light mode and
/// black paper in dark mode. Green is reserved for controls, links, selection,
/// and other accents so the page stays readable in either appearance.
enum Theme {
    /// Page-facing accent (links, quote rules, selection handles) for the
    /// selected colour-vision mode, lightened on black paper.
    @MainActor
    static var accentHex: String {
        let mode = ColorVisionMode.current
        return isDarkAppearance ? mode.pageAccentDarkHex : mode.pageAccentHex
    }
    /// UI accent is slightly lighter than the text accent so white labels on
    /// selected controls stay legible while the accent remains visible on the
    /// dark chrome. Colour-vision modes substitute a distinguishable colour.
    @MainActor
    static var accentUIHex: String {
        let mode = ColorVisionMode.current
        return isDarkAppearance ? mode.uiAccentDarkHex : mode.accentHex
    }

    /// Neutral document ink. The dark counterpart is used on black paper.
    static let inkHex = "#111111"
    static let inkDarkHex = "#F2F2F2"
    /// The ink color used by earlier versions, still found in saved drawings.
    static let legacyInkHex = "#1F2A22"
    static let secondaryInkHex = "#5F6368"
    static let secondaryInkDarkHex = "#A8ADB3"

    static let pageHex = "#FFFFFF"
    static let pageDarkHex = "#000000"
    static let sidebarHex = "#F0F0F1"
    static let sidebarDarkHex = "#1B1B1B"
    static let hairlineHex = "#DADCE0"
    static let hairlineDarkHex = "#3C4043"
    static let dotHex = "#E3E3E3"
    static let dotDarkHex = "#2A2A2A"
    static let codeBackgroundHex = "#F3F4F6"
    static let codeBackgroundDarkHex = "#151515"
    static let tableHeaderHex = "#F5F5F5"
    static let tableHeaderDarkHex = "#151515"

    static let appBackgroundLightHex = "#E9E9EB"
    static let appBackgroundDarkHex = "#1A1A1A"
    static let chromeLightHex = "#F4F4F5"
    static let chromeDarkHex = "#1F1F1F"
    static let pageBorderLightHex = "#00000014"
    static let pageBorderDarkHex = "#FFFFFF24"

    static let defaultInkHex = inkHex

    @MainActor
    static var accent: Color { Color(hex: accentUIHex) }

    static let ink = Color(
        nsColor: .adaptive(
            light: NSColor(hex: inkHex),
            dark: NSColor(hex: inkDarkHex)
        )
    )
    static let secondaryInk = Color(
        nsColor: .adaptive(
            light: NSColor(hex: secondaryInkHex),
            dark: NSColor(hex: secondaryInkDarkHex)
        )
    )

    /// Page-facing accent: green is the one accent color that stays green in
    /// the standard mode; colour-vision modes map it to a safe hue.
    @MainActor
    static var pageAccent: Color { Color(hex: accentHex) }

    /// Accent used by standalone text boxes. It lightens on black paper so the
    /// annotation stays readable in Dark Mode.
    @MainActor
    static var textBoxGreen: Color {
        let mode = ColorVisionMode.current
        return Color(
            nsColor: .adaptive(
                light: NSColor(hex: mode.pageAccentHex),
                dark: NSColor(hex: mode.pageAccentDarkHex)
            )
        )
    }

    /// The reading aid can warm the paper to reduce glare. Standard keeps the
    /// pure white and black page.
    @MainActor
    static var page: Color {
        let aid = ReadingAid.current
        return Color(
            nsColor: .adaptive(
                light: NSColor(hex: aid.pageHex),
                dark: NSColor(hex: aid.pageDarkHex)
            )
        )
    }
    static let hairline = Color(
        nsColor: .adaptive(
            light: NSColor(hex: hairlineHex),
            dark: NSColor(hex: hairlineDarkHex)
        )
    )
    static let tableHeader = Color(
        nsColor: .adaptive(
            light: NSColor(hex: tableHeaderHex),
            dark: NSColor(hex: tableHeaderDarkHex)
        )
    )
    static let codeBackground = Color(
        nsColor: .adaptive(
            light: NSColor(hex: codeBackgroundHex),
            dark: NSColor(hex: codeBackgroundDarkHex)
        )
    )
    static let dot = Color(
        nsColor: .adaptive(
            light: NSColor(hex: dotHex),
            dark: NSColor(hex: dotDarkHex)
        )
    )
    static let surface = Color(
        nsColor: .adaptive(
            light: NSColor(hex: "#F5F5F5"),
            dark: NSColor(hex: "#161616")
        )
    )
    static let chartSurface = Color(
        nsColor: NSColor.adaptive(
            light: NSColor.white.withAlphaComponent(0.55),
            dark: NSColor.white.withAlphaComponent(0.06)
        )
    )

    static let appBackground = Color(
        nsColor: .adaptive(
            light: NSColor(hex: appBackgroundLightHex),
            dark: NSColor(hex: appBackgroundDarkHex)
        )
    )
    static let chromeBackground = Color(
        nsColor: .adaptive(
            light: NSColor(hex: chromeLightHex),
            dark: NSColor(hex: chromeDarkHex)
        )
    )
    static let sidebarBackground = Color(
        nsColor: .adaptive(
            light: NSColor(hex: sidebarHex),
            dark: NSColor(hex: sidebarDarkHex)
        )
    )
    static let pageBorder = Color(
        nsColor: .adaptive(
            light: NSColor(hex: pageBorderLightHex),
            dark: NSColor(hex: pageBorderDarkHex)
        )
    )

    static let brandGradient = [
        Color(hex: "#1B4D39"),
        Color(hex: "#3B7A5A"),
    ]

    /// Chart series colors are data accents, so they may include green.
    /// Colour-vision modes swap in a distinguishable palette and pick the
    /// light or dark variant that matches the paper.
    @MainActor
    static var chartPalette: [String] {
        let mode = ColorVisionMode.current
        guard mode != .standard else { return standardChartPalette }
        return mode.palette(dark: isDarkAppearance)
    }

    /// Ink colors are drawing accents; the first swatch follows the neutral
    /// document ink so the default pen is black on white and light on black.
    /// A colour-vision mode replaces the chromatic swatches with palette
    /// colours so every pen remains distinguishable.
    @MainActor
    static var inkPalette: [String] {
        let mode = ColorVisionMode.current
        guard mode != .standard else { return standardInkPalette }
        var seen = Set<String>()
        let candidates = [defaultInkHex] + mode.palette(dark: isDarkAppearance)
        return candidates.filter { seen.insert($0.uppercased()).inserted }
    }

    private static var standardChartPalette: [String] { ColorVisionMode.standard.palette }

    private static let standardInkPalette = [
        defaultInkHex, "#2F6B4F", "#3D6B8C", "#4E7357",
        "#8A5A86", "#C89B3C", "#A34A3F", "#6F7C86",
    ]

    /// An authored colour rendered through the selected colour-vision mode.
    /// Neutrals and authored ink strokes pass through unchanged.
    @MainActor
    static func mappedColor(for hex: String) -> Color {
        Color(hex: ColorVisionMode.current.mapped(hex, dark: isDarkAppearance))
    }

    /// A chart or graph series colour: the authored value when present, or the
    /// palette entry for this series index.
    @MainActor
    static func seriesColor(_ hex: String, index: Int) -> Color {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            let palette = chartPalette
            return Color(hex: palette[index % palette.count])
        }
        return mappedColor(for: trimmed)
    }

    /// Accent as an AppKit colour for text engines, adapted to the paper.
    @MainActor
    static var accentNSColor: NSColor {
        let mode = ColorVisionMode.current
        return .adaptive(
            light: NSColor(hex: mode.accentHex),
            dark: NSColor(hex: mode.accentDarkHex)
        )
    }

    /// Page-facing accent for links and text marks inside rendered prose.
    @MainActor
    static var pageAccentNSColor: NSColor {
        let mode = ColorVisionMode.current
        return .adaptive(
            light: NSColor(hex: mode.pageAccentHex),
            dark: NSColor(hex: mode.pageAccentDarkHex)
        )
    }

    static let bodyFontName = "SF Pro Text"
    static let monoFontName = "SF Mono"

    // MARK: AppKit colors

    static let inkNSColor = NSColor.adaptive(
        light: NSColor(hex: inkHex),
        dark: NSColor(hex: inkDarkHex)
    )
    static let secondaryInkNSColor = NSColor.adaptive(
        light: NSColor(hex: secondaryInkHex),
        dark: NSColor(hex: secondaryInkDarkHex)
    )
    static let hairlineNSColor = NSColor.adaptive(
        light: NSColor(hex: hairlineHex),
        dark: NSColor(hex: hairlineDarkHex)
    )
    static let codeBackgroundNSColor = NSColor.adaptive(
        light: NSColor(hex: codeBackgroundHex),
        dark: NSColor(hex: codeBackgroundDarkHex)
    )

    @MainActor
    static var isDarkAppearance: Bool {
        // `NSApp` is nil in headless test processes; treat those as light so
        // palette lookups still work without an application instance.
        guard let appearance = NSApp?.effectiveAppearance else { return false }
        return appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    @MainActor
    static var appearanceKey: String {
        isDarkAppearance ? "dark" : "light"
    }

    @MainActor
    static func resolvedInkNSColor() -> NSColor {
        NSColor(hex: isDarkAppearance ? inkDarkHex : inkHex)
    }

    /// The pen follows the document: near-black ink is lifted to light neutrals
    /// on black paper, while colored inks keep their chosen color.
    @MainActor
    static func drawingColor(for hex: String) -> NSColor {
        let color = NSColor(hex: hex)
        guard isDarkAppearance else { return color }
        if hex.caseInsensitiveCompare(legacyInkHex) == .orderedSame {
            return NSColor(hex: inkDarkHex)
        }
        guard let rgb = color.usingColorSpace(.sRGB) else { return color }
        let high = max(rgb.redComponent, rgb.greenComponent, rgb.blueComponent)
        let low = min(rgb.redComponent, rgb.greenComponent, rgb.blueComponent)
        if high < 0.2, high - low < 0.1 {
            return NSColor(hex: inkDarkHex)
        }
        return color
    }

    /// Palette swatches use the adaptive ink color for the neutral pen.
    static func displayColor(forInk hex: String) -> Color {
        if hex.caseInsensitiveCompare(defaultInkHex) == .orderedSame {
            return ink
        }
        return Color(hex: hex)
    }
}

// MARK: - Appearance override

enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    static let storageKey = "appearanceMode"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    @MainActor
    func apply() {
        switch self {
        case .system:
            NSApp.appearance = nil
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    @MainActor
    static func applyStored() {
        let raw = UserDefaults.standard.string(forKey: storageKey) ?? ""
        (AppAppearance(rawValue: raw) ?? .system).apply()
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red, green, blue, alpha: Double
        switch cleaned.count {
        case 8:
            red = Double((value >> 24) & 0xFF) / 255
            green = Double((value >> 16) & 0xFF) / 255
            blue = Double((value >> 8) & 0xFF) / 255
            alpha = Double(value & 0xFF) / 255
        default:
            red = Double((value >> 16) & 0xFF) / 255
            green = Double((value >> 8) & 0xFF) / 255
            blue = Double(value & 0xFF) / 255
            alpha = 1
        }
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

extension Color {
    var hexString: String? {
        guard let converted = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        let red = Int(round(converted.redComponent * 255))
        let green = Int(round(converted.greenComponent * 255))
        let blue = Int(round(converted.blueComponent * 255))
        return String(format: "#%02X%02X%02X", red, green, blue)
    }
}

extension NSColor {
    convenience init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red, green, blue, alpha: CGFloat
        switch cleaned.count {
        case 8:
            red = CGFloat((value >> 24) & 0xFF) / 255
            green = CGFloat((value >> 16) & 0xFF) / 255
            blue = CGFloat((value >> 8) & 0xFF) / 255
            alpha = CGFloat(value & 0xFF) / 255
        default:
            red = CGFloat((value >> 16) & 0xFF) / 255
            green = CGFloat((value >> 8) & 0xFF) / 255
            blue = CGFloat(value & 0xFF) / 255
            alpha = 1
        }
        self.init(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    static func adaptive(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }

}

enum AppInfo {
    static let name = "Inkdown"
    static let tagline = "A native canvas for thinking"
    /// Reads the packaged bundle version so the About/Settings label can never
    /// drift from `Info.plist` again.
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? "0.1.3"
    }
}

import Foundation

// MARK: - Reading aids (dyslexia modes)

/// A reading profile for note prose. The note keeps its own per-paragraph font
/// sizes and Markdown source; a profile only changes how that prose is
/// typeset, so switching modes never edits a document.
///
/// The profiles follow common dyslexia-friendly guidelines: a rounded
/// sans-serif, a little extra letter spacing, generous line height, shorter
/// measure, and warm paper that is less glaring than pure white.
public enum ReadingAid: String, CaseIterable, Identifiable, Sendable {
    case standard
    case comfortable
    case spacious

    public static let storageKey = "inkdown.accessibility.reading-aid"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .standard: "Standard"
        case .comfortable: "Dyslexia comfort"
        case .spacious: "Dyslexia spacious"
        }
    }

    public var summary: String {
        switch self {
        case .standard:
            "The normal page: system sans-serif, standard spacing, and white or black paper."
        case .comfortable:
            "Rounded letterforms, extra letter and line spacing, a shorter measure, and warm paper."
        case .spacious:
            "The comfort settings with larger type, wider spacing, and an even shorter measure for slower reading."
        }
    }

    /// Multiplied into the paragraph font size only while rendering. Stored
    /// note font sizes are untouched, so turning the aid off restores them.
    public var sizeScale: Double {
        switch self {
        case .standard: 1
        case .comfortable: 1.08
        case .spacious: 1.16
        }
    }

    /// Multiplier for the extra space between lines (not the font's own
    /// leading), so the measure grows gently instead of doubling abruptly.
    public var lineHeightScale: Double {
        switch self {
        case .standard: 1
        case .comfortable: 1.85
        case .spacious: 2.35
        }
    }

    public var paragraphSpacingScale: Double {
        switch self {
        case .standard: 1
        case .comfortable: 1.35
        case .spacious: 1.6
        }
    }

    /// Letter spacing as a fraction of the font size.
    public var tracking: Double {
        switch self {
        case .standard: 0
        case .comfortable: 0.014
        case .spacious: 0.022
        }
    }

    /// Maximum prose measure in document points. `nil` keeps the full window
    /// column; the dyslexia profiles narrow the line so the eye returns easily.
    public var maxLineWidth: Double? {
        switch self {
        case .standard: nil
        case .comfortable: 760
        case .spacious: 680
        }
    }

    /// SF Pro Rounded ships with macOS and has the open, distinct letterforms
    /// dyslexia guidance asks for, without bundling a third-party font.
    public var usesRoundedFont: Bool { self != .standard }

    public var pageHex: String {
        switch self {
        case .standard: "#FFFFFF"
        case .comfortable: "#FBF7EC"
        case .spacious: "#F9F3E2"
        }
    }

    public var pageDarkHex: String {
        switch self {
        case .standard: "#000000"
        case .comfortable: "#15130E"
        case .spacious: "#12100B"
        }
    }

    public var isEnabled: Bool { self != .standard }

    public static var current: ReadingAid {
        guard let raw = UserDefaults.standard.string(forKey: storageKey) else { return .standard }
        return ReadingAid(rawValue: raw) ?? .standard
    }
}

// MARK: - Colour vision modes

/// A display palette for colour-vision deficiencies. The modes swap the
/// accent, chart, graph, note-group, and pen colours for palettes whose series
/// stay distinguishable, while leaving authored ink strokes, images, and note
/// content untouched.
public enum ColorVisionMode: String, CaseIterable, Identifiable, Sendable {
    case standard
    case protanopia
    case deuteranopia
    case tritanopia
    case achromatopsia

    public static let storageKey = "inkdown.accessibility.color-vision"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .standard: "Standard"
        case .protanopia: "Protanopia"
        case .deuteranopia: "Deuteranopia"
        case .tritanopia: "Tritanopia"
        case .achromatopsia: "Monochrome"
        }
    }

    public var summary: String {
        switch self {
        case .standard:
            "The normal green accent and chart palette."
        case .protanopia:
            "Red-blind: blue, orange, and magenta series replace the greens and reds."
        case .deuteranopia:
            "Green-blind: the same blue–orange palette so adjacent series stay distinct."
        case .tritanopia:
            "Blue-blind: vermillion, magenta, and blue-green series replace blue–yellow pairs."
        case .achromatopsia:
            "No colour: accent and series become a graded grey palette ordered by lightness."
        }
    }

    /// UI accent used for selection, links, and controls. Mid-tone colours are
    /// chosen so white labels remain legible on selected controls.
    public var accentHex: String {
        switch self {
        case .standard: "#3B7F5B"
        case .protanopia, .deuteranopia: "#0072B2"
        case .tritanopia: "#A83B7A"
        case .achromatopsia: "#4A4A4A"
        }
    }

    public var accentDarkHex: String {
        switch self {
        case .standard: "#7DCE9F"
        case .protanopia, .deuteranopia: "#56B4E9"
        case .tritanopia: "#E08BB5"
        case .achromatopsia: "#C7C7C7"
        }
    }

    /// UI accent on dark chrome. The standard mode keeps its existing green so
    /// the familiar appearance does not change; the accessible palettes use a
    /// lighter tone so controls stay visible on near-black chrome.
    public var uiAccentDarkHex: String {
        switch self {
        case .standard: "#3B7F5B"
        case .protanopia, .deuteranopia: "#56B4E9"
        case .tritanopia: "#E08BB5"
        case .achromatopsia: "#C7C7C7"
        }
    }

    /// Page-facing accent for links and text marks.
    public var pageAccentHex: String {
        switch self {
        case .standard: "#2F6B4F"
        case .protanopia, .deuteranopia: "#0072B2"
        case .tritanopia: "#A83B7A"
        case .achromatopsia: "#6E6E6E"
        }
    }

    public var pageAccentDarkHex: String {
        switch self {
        case .standard: "#7DCE9F"
        case .protanopia, .deuteranopia: "#56B4E9"
        case .tritanopia: "#E08BB5"
        case .achromatopsia: "#C7C7C7"
        }
    }

    /// Series colours for white paper. Protanopia and deuteranopia share the
    /// Okabe–Ito blue/orange ordering; tritanopia leads with vermillion and
    /// magenta, which survive blue–yellow confusion.
    public var palette: [String] {
        switch self {
        case .standard:
            ["#2F6B4F", "#6B9E78", "#2C7A7B", "#9AA85B", "#7D5A6B", "#B0894A", "#3F5F4A", "#86A96E"]
        case .protanopia, .deuteranopia:
            ["#0072B2", "#E69F00", "#009E73", "#D55E00", "#56B4E9", "#CC79A7", "#F0E442", "#4D4D4D"]
        case .tritanopia:
            ["#D55E00", "#0072B2", "#009E73", "#CC79A7", "#E69F00", "#56B4E9", "#F0E442", "#4D4D4D"]
        case .achromatopsia:
            ["#1F1F1F", "#8C8C8C", "#4D4D4D", "#C4C4C4", "#333333", "#A6A6A6", "#666666", "#DEDEDE"]
        }
    }

    /// Dark-paper counterparts. Light and mid greys replace near-black so a
    /// series never disappears into black paper.
    public var darkPalette: [String] {
        switch self {
        case .standard:
            palette
        case .protanopia, .deuteranopia:
            ["#0072B2", "#E69F00", "#009E73", "#D55E00", "#56B4E9", "#CC79A7", "#F0E442", "#EDEDED"]
        case .tritanopia:
            ["#D55E00", "#56B4E9", "#009E73", "#CC79A7", "#E69F00", "#0072B2", "#F0E442", "#EDEDED"]
        case .achromatopsia:
            ["#F2F2F2", "#8A8A8A", "#C9C9C9", "#5A5A5A", "#B0B0B0", "#737373", "#DEDEDE", "#3D3D3D"]
        }
    }

    public func palette(dark: Bool) -> [String] {
        dark ? darkPalette : palette
    }

    /// Authored palettes the app writes into charts, graphs, note groups, and
    /// pen swatches. A colour from one of these keeps its position in the
    /// palette, so the default eight series never collapse onto one safe
    /// colour; colours outside them fall back to a perceptual nearest match.
    /// Charts and graphs store `ChartData.palette`, so it is matched first.
    /// That keeps the default eight series in their own positions even where
    /// another palette happens to reuse one of the same colours.
    static let authoredPalettes: [[String]] = [
        ChartData.palette,
        standard.palette,
        ["#B4553D", "#3F7D62", "#4B6FA8", "#8A5A9E", "#A5732C", "#2F7F85", "#A34A6B", "#68734B"],
        ["#4E7357", "#8A5A86", "#C89B3C", "#A34A3F", "#6F7C86"],
    ]

    /// Maps an authored colour onto this mode's palette. Neutral greys, black,
    /// and white keep their authored value so document ink and hairlines are
    /// not recoloured; known palette colours keep their series position, and
    /// anything else snaps to the nearest entry by perceptual (CIE Lab)
    /// distance.
    public func mapped(_ hex: String, dark: Bool = false) -> String {
        guard self != .standard,
              let color = RGB(hex: hex) else { return hex }
        let candidates = palette(dark: dark)
        for authored in Self.authoredPalettes {
            if let index = authored.firstIndex(where: {
                $0.caseInsensitiveCompare(hex) == .orderedSame
            }) {
                return candidates[index % candidates.count]
            }
        }
        if color.isNeutral { return color.hexString }
        guard let nearest = candidates.min(by: {
            color.perceptualDistance(to: RGB(hex: $0) ?? color)
                < color.perceptualDistance(to: RGB(hex: $1) ?? color)
        }) else { return hex }
        return nearest
    }

    public var isEnabled: Bool { self != .standard }

    public static var current: ColorVisionMode {
        guard let raw = UserDefaults.standard.string(forKey: storageKey) else { return .standard }
        return ColorVisionMode(rawValue: raw) ?? .standard
    }
}

// MARK: - Colour maths

/// Minimal sRGB colour used to map authored values into a safe palette.
struct RGB {
    var r: Double
    var g: Double
    var b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    init?(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        // Ignore an alpha channel; palette matching is about the visible hue.
        if cleaned.count == 8 { cleaned = String(cleaned.prefix(6)) }
        if cleaned.count == 3 {
            cleaned = cleaned.map { "\($0)\($0)" }.joined()
        }
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else { return nil }
        r = Double((value >> 16) & 0xFF) / 255
        g = Double((value >> 8) & 0xFF) / 255
        b = Double(value & 0xFF) / 255
    }

    /// A colour with no meaningful hue (black, white, the grey scale, and the
    /// near-neutral document inks) is left alone by a colour-vision mode.
    var isNeutral: Bool {
        let high = max(r, max(g, b))
        let low = min(r, min(g, b))
        guard high > 0.0001 else { return true }
        return (high - low) / high <= 0.12
    }

    var hexString: String {
        let red = Int((min(1, max(0, r)) * 255).rounded())
        let green = Int((min(1, max(0, g)) * 255).rounded())
        let blue = Int((min(1, max(0, b)) * 255).rounded())
        return String(format: "#%02X%02X%02X", red, green, blue)
    }

    /// CIE Lab coordinates under a D65 white point.
    private var lab: (l: Double, a: Double, b: Double) {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045
                ? channel / 12.92
                : pow((channel + 0.055) / 1.055, 2.4)
        }
        let red = linear(r)
        let green = linear(g)
        let blue = linear(b)
        let x = (0.4124564 * red + 0.3575761 * green + 0.1804375 * blue) / 0.95047
        let y = 0.2126729 * red + 0.7151522 * green + 0.0721750 * blue
        let z = (0.0193339 * red + 0.1191920 * green + 0.9503041 * blue) / 1.08883
        func curve(_ value: Double) -> Double {
            value > 0.008856 ? cbrt(value) : (7.787 * value + 16.0 / 116.0)
        }
        let fx = curve(x)
        let fy = curve(y)
        let fz = curve(z)
        return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    func perceptualDistance(to other: RGB) -> Double {
        let left = lab
        let right = other.lab
        let deltaL = left.l - right.l
        let deltaA = left.a - right.a
        let deltaB = left.b - right.b
        return (deltaL * deltaL + deltaA * deltaA + deltaB * deltaB).squareRoot()
    }
}

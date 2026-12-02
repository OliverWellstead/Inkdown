import AppKit
import SwiftUI

/// Interface text size, independent of the note's page zoom. The app uses
/// many fixed-size fonts for its custom chrome, so Dynamic Type alone does not
/// reach them. Every scaled label reads `\.inkTextScale` at render time, which
/// lets Settings and the Accessibility menu change sizes without a relaunch.
enum InkTextSize: String, CaseIterable, Identifiable {
    case standard
    case large
    case extraLarge
    case largest

    static let storageKey = "inkdown.accessibility.text-size"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .standard: "Standard"
        case .large: "Large"
        case .extraLarge: "Extra Large"
        case .largest: "Largest"
        }
    }

    var scale: CGFloat {
        switch self {
        case .standard: 1
        case .large: 1.15
        case .extraLarge: 1.32
        case .largest: 1.5
        }
    }

    var nextLarger: InkTextSize? {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self), index + 1 < all.count else { return nil }
        return all[index + 1]
    }

    var nextSmaller: InkTextSize? {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self), index > 0 else { return nil }
        return all[index - 1]
    }
}

private struct InkTextScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    /// Multiplier for interface labels. Prefer `.inkFont(…)` over reading this
    /// directly so every call site handles weight and design consistently.
    var inkTextScale: CGFloat {
        get { self[InkTextScaleKey.self] }
        set { self[InkTextScaleKey.self] = newValue }
    }
}

private struct InkFontModifier: ViewModifier {
    @Environment(\.inkTextScale) private var scale

    let size: CGFloat
    let weight: Font.Weight
    let design: Font.Design

    func body(content: Content) -> some View {
        content.font(.system(size: size * scale, weight: weight, design: design))
    }
}

extension View {
    /// A chrome font that grows with the Accessibility text-size setting.
    /// Document prose uses page zoom instead, so it is not affected here.
    func inkFont(
        _ size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default
    ) -> some View {
        modifier(InkFontModifier(size: size, weight: weight, design: design))
    }
}

enum AccessibilitySupport {
    /// Readable names for the pen palette, used by VoiceOver instead of a hex
    /// value such as “#2F6B4F”.
    static func inkColorName(for hex: String) -> String {
        switch hex.uppercased() {
        case "#111111", "#1F2A22": "Black"
        case "#2F6B4F": "Forest green"
        case "#3D6B8C": "Slate blue"
        case "#4E7357": "Sage green"
        case "#8A5A86": "Mauve"
        case "#C89B3C": "Ochre"
        case "#A34A3F": "Brick red"
        case "#6F7C86": "Graphite"
        // Colour-vision palettes (Okabe–Ito and the monochrome ramp).
        case "#0072B2": "Blue"
        case "#E69F00": "Orange"
        case "#009E73": "Bluish green"
        case "#D55E00": "Vermillion"
        case "#56B4E9": "Sky blue"
        case "#CC79A7": "Reddish purple"
        case "#F0E442": "Yellow"
        case "#1F1F1F": "Near black"
        case "#333333": "Charcoal"
        case "#4D4D4D", "#4A4A4A": "Dark grey"
        case "#5A5A5A": "Grey"
        case "#666666": "Slate grey"
        case "#737373": "Mid grey"
        case "#8A8A8A": "Grey"
        case "#8C8C8C": "Grey"
        case "#A6A6A6": "Light grey"
        case "#B0B0B0": "Light grey"
        case "#C4C4C4", "#C9C9C9": "Pale grey"
        case "#DEDEDE", "#E0E0E0": "Pale grey"
        case "#EDEDED", "#F2F2F2": "Near white"
        case "#3D3D3D": "Dark grey"
        default: hex
        }
    }

    @MainActor
    static func announce(_ message: String, priority: NSAccessibilityPriorityLevel = .medium) {
        guard let app = NSApp else { return }
        NSAccessibility.post(
            element: app,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: priority.rawValue,
            ]
        )
    }

    @MainActor
    static func openSystemAccessibilitySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.universalaccess"
        ) else { return }
        NSWorkspace.shared.open(url)
    }
}

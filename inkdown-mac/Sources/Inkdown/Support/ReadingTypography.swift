import AppKit
import InkdownCore

/// Applies the selected dyslexia reading aid at render time. Note documents
/// keep their authored font sizes; every size here is a display-time scale, so
/// turning an aid off never rewrites prose or reopens a note.
enum ReadingTypography {
    static var aid: ReadingAid { ReadingAid.current }

    static var scale: CGFloat { CGFloat(aid.sizeScale) }

    /// The editor and preview both ask this for a family. SF Pro Rounded ships
    /// with macOS; the system falls back to SF Pro if it is unavailable.
    static var fontName: String {
        aid.usesRoundedFont ? "SF Pro Rounded" : "SF Pro"
    }

    static func scaledSize(_ size: CGFloat) -> CGFloat {
        min(64, max(8, size * scale))
    }

    static func font(ofSize size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard aid.usesRoundedFont,
              let rounded = base.fontDescriptor.withDesign(.rounded) else {
            return base
        }
        return NSFont(descriptor: rounded, size: size) ?? base
    }

    static func lineSpacing(_ base: CGFloat) -> CGFloat {
        base * CGFloat(aid.lineHeightScale)
    }

    static func paragraphSpacing(_ base: CGFloat) -> CGFloat {
        base * CGFloat(aid.paragraphSpacingScale)
    }

    /// Extra tracking in points for a given font size.
    static func tracking(forSize size: CGFloat) -> CGFloat {
        CGFloat(aid.tracking) * size
    }
}

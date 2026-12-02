import AppKit
import Foundation
import SwiftMath

/// Native LaTeX typesetting through SwiftMath (CoreText), with an image cache.
@MainActor
final class MathRenderer {
    static let shared = MathRenderer()

    struct Rendered {
        var image: NSImage?
        var size: CGSize
        var error: String?
    }

    private struct Key: Hashable {
        var latex: String
        var fontSize: Int
        var display: Bool
        var appearance: String
    }

    private var cache: [Key: Rendered] = [:]
    private var cacheOrder: [Key] = []
    private let maxCacheCount = 320

    func render(latex: String, fontSize: CGFloat, display: Bool) -> Rendered {
        let trimmed = latex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return Rendered(image: nil, size: CGSize(width: 0, height: fontSize), error: "Empty equation")
        }

        let sizeKey = max(6, Int((fontSize * 100).rounded()))
        let key = Key(
            latex: trimmed,
            fontSize: sizeKey,
            display: display,
            appearance: Theme.appearanceKey
        )
        if let cached = cache[key] {
            // Refresh LRU position without discarding every visible equation.
            cacheOrder.removeAll { $0 == key }
            cacheOrder.append(key)
            return cached
        }

        let color = Theme.resolvedInkNSColor()
        let typesetLatex = Self.compatibleLatex(trimmed)
        let imageBuilder = MTMathImage(
            latex: typesetLatex,
            fontSize: CGFloat(sizeKey) / 100,
            textColor: color,
            labelMode: display ? .display : .text,
            textAlignment: display ? .center : .left
        )
        let (error, image) = imageBuilder.asImage()

        let rendered: Rendered
        if let image {
            rendered = Rendered(image: image, size: image.size, error: nil)
        } else {
            let message = error?.localizedDescription ?? "Couldn’t typeset this equation"
            rendered = Rendered(
                image: nil,
                size: CGSize(width: 0, height: max(fontSize * 1.4, 20)),
                error: message
            )
        }

        if cache.count >= maxCacheCount, let oldest = cacheOrder.first {
            cache.removeValue(forKey: oldest)
            cacheOrder.removeFirst()
        }
        cache[key] = rendered
        cacheOrder.append(key)
        return rendered
    }

    /// SwiftMath implements TeX's mathematical core but not every editorial
    /// command. Keep the source untouched and translate the few decorations
    /// Obsidian notes commonly use into glyphs SwiftMath can lay out.
    static func compatibleLatex(_ source: String) -> String {
        var output = ""
        var index = source.startIndex
        while index < source.endIndex {
            if source[index...].hasPrefix("\\boxed{") {
                let contentStart = source.index(index, offsetBy: 7)
                if let close = matchingBrace(in: source, after: contentStart) {
                    output += Self.compatibleLatex(String(source[contentStart..<close]))
                    index = source.index(after: close)
                    continue
                }
            }
            output.append(source[index])
            index = source.index(after: index)
        }
        return output
            .replacingOccurrences(of: "\\therefore", with: "∴")
            .replacingOccurrences(of: "\\rightleftharpoons", with: "⇌")
    }

    private static func matchingBrace(in source: String, after opening: String.Index) -> String.Index? {
        var depth = 1
        var index = opening
        while index < source.endIndex {
            let character = source[index]
            if character == "{" { depth += 1 }
            if character == "}" {
                depth -= 1
                if depth == 0 { return index }
            }
            index = source.index(after: index)
        }
        return nil
    }

    /// Typesets display math, reducing the point size if needed to fit the given width.
    func renderDisplay(latex: String, maxWidth: CGFloat, fontSize: CGFloat = 19) -> Rendered {
        let base = render(latex: latex, fontSize: fontSize, display: true)
        guard let image = base.image, image.size.width > 0 else { return base }
        guard base.size.width > maxWidth, maxWidth > 8 else { return base }

        var scale = maxWidth / base.size.width
        scale = min(scale, 1)
        var adjustedFont = fontSize * scale
        var adjusted = render(latex: latex, fontSize: adjustedFont, display: true)
        var guardCount = 0
        while let adjustedImage = adjusted.image,
              adjustedImage.size.width > maxWidth + 1,
              adjustedFont > 7,
              guardCount < 6 {
            adjustedFont *= max(0.85, maxWidth / adjustedImage.size.width)
            adjustedFont = max(7, adjustedFont)
            adjusted = render(latex: latex, fontSize: adjustedFont, display: true)
            guardCount += 1
        }
        return adjusted
    }

    func inlineAttachment(latex: String, fontSize: CGFloat) -> NSAttributedString {
        let rendered = render(latex: latex, fontSize: fontSize, display: false)
        guard let image = rendered.image, rendered.size.height > 0 else {
            let fallback = "$\(latex)$"
            return NSAttributedString(
                string: fallback,
                attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: fontSize * 0.92, weight: .regular),
                    .foregroundColor: NSColor.adaptive(
                        light: NSColor(hex: "#A34A3F"),
                        dark: NSColor(hex: "#E08A80")
                    ),
                    .backgroundColor: Theme.codeBackgroundNSColor,
                ]
            )
        }

        let attachment = NSTextAttachment()
        attachment.image = image
        let visualScale = min(1, max(0.55, fontSize / 16))
        let width = rendered.size.width * visualScale
        let height = rendered.size.height * visualScale
        attachment.bounds = CGRect(
            x: 0,
            y: -height * 0.22,
            width: width,
            height: height
        )
        let string = NSMutableAttributedString(attachment: attachment)
        string.addAttribute(.font, value: NSFont.systemFont(ofSize: fontSize), range: NSRange(location: 0, length: string.length))
        return string
    }
}

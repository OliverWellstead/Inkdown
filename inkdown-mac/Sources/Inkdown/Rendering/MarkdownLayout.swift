import AppKit
import InkdownCore
import SwiftUI


// MARK: - Rendered layout

@MainActor
struct MarkdownRenderedBlock: Identifiable {
    let id: Int
    let block: MarkdownBlock
    let textWidth: CGFloat
    let textHeight: CGFloat
    let height: CGFloat
    let spacingAfter: CGFloat
    var attributed: NSAttributedString? = nil
    var mathImage: NSImage? = nil
    var mathSize: CGSize = .zero
    var mathError: String? = nil
    var image: NSImage? = nil
    var imageSize: CGSize = .zero
    var remoteImageURL: URL? = nil
    var embedURL: URL? = nil
    var exclusionPaths: [CGRect] = []
    /// Rich callout bodies (lists, tables, code, and nested callouts) render
    /// through a nested Markdown preview instead of being flattened inline.
    var calloutBody: String? = nil
    var calloutBodyHeight: CGFloat = 0
    /// Quotes are rendered as nested Markdown so lists, code, tables, and
    /// nested quotes inside them keep their own block layout.
    var quoteBody: String? = nil
    var quoteBodyHeight: CGFloat = 0
}

@MainActor
struct MarkdownLayout {
    var blocks: [MarkdownRenderedBlock]
    var totalHeight: CGFloat
    var contentWidth: CGFloat
}

enum ParagraphMetrics {
    static let horizontalPadding: CGFloat = 4
    static let verticalPadding: CGFloat = 4
    static let minimumHeight: CGFloat = 30
    static let paragraphSpacing: CGFloat = 18
    static let wrapGap: CGFloat = 12
    /// Below this width, squeezing text into a sliver beside a float is worse
    /// than letting the float occupy the column and pushing text beneath it.
    /// Around four words is still worth wrapping alongside a chart or image.
    static let minimumWrapWidth: CGFloat = 160

    @MainActor
    static func contentWidth(for boxWidth: CGFloat) -> CGFloat {
        max(40, boxWidth - horizontalPadding * 2)
    }

    @MainActor
    static func boxHeight(
        markdown: String,
        width: CGFloat,
        fontSize: CGFloat,
        noteFolder: URL?,
        obstacles: [CGRect] = []
    ) -> CGFloat {
        let innerWidth = contentWidth(for: width)
        let layout = MarkdownLayoutCache.shared.layout(
            markdown: markdown,
            width: innerWidth,
            fontSize: fontSize,
            noteFolder: noteFolder,
            obstacles: obstacles
        )
        return max(minimumHeight, ceil(layout.totalHeight) + verticalPadding * 2)
    }
}

// MARK: - Cache and builder

@MainActor
final class MarkdownLayoutCache {
    static let shared = MarkdownLayoutCache()

    private struct Key: Hashable {
        var markdown: String
        var width: Int
        var fontSize: Int
        var folder: String
        var obstacles: [CGRect]
        var appearance: String
        var readingAid: String
    }

    private var cache: [Key: MarkdownLayout] = [:]
    private var order: [Key] = []
    private let limit = 240

    func layout(
        markdown: String,
        width: CGFloat,
        fontSize: CGFloat,
        noteFolder: URL?,
        obstacles: [CGRect] = []
    ) -> MarkdownLayout {
        // Snap obstacle edges to a coarse grid so dragging a float does not
        // invalidate every paragraph layout for every fractional point.
        func snap(_ value: CGFloat) -> CGFloat { (value / 4).rounded() * 4 }
        let quantizedObstacles = obstacles.map {
            CGRect(
                x: snap($0.minX),
                y: snap($0.minY),
                width: snap($0.width),
                height: snap($0.height)
            )
        }
        // The reading aid scales prose at display time only. Measuring with
        // the scaled size keeps stored paragraph heights in step with what the
        // preview and editor draw.
        let aid = ReadingAid.current
        let effectiveSize = max(10, min(56, fontSize * CGFloat(aid.sizeScale)))
        let key = Key(
            markdown: markdown,
            width: max(1, Int((width * 2).rounded())),
            fontSize: Int((effectiveSize * 100).rounded()),
            folder: noteFolder?.standardizedFileURL.path ?? "",
            obstacles: quantizedObstacles,
            appearance: Theme.appearanceKey,
            readingAid: aid.rawValue
        )
        if let cached = cache[key] {
            order.removeAll { $0 == key }
            order.append(key)
            return cached
        }

        let layout = MarkdownBuilder.build(
            markdown: markdown,
            width: max(1, width),
            fontSize: effectiveSize,
            noteFolder: noteFolder,
            obstacles: obstacles
        )
        if cache.count >= limit, let oldest = order.first {
            cache.removeValue(forKey: oldest)
            order.removeFirst()
        }
        cache[key] = layout
        order.append(key)
        return layout
    }
}

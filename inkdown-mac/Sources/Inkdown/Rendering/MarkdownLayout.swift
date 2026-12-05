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

    /// The markdown itself is stored in the entry rather than the key: hashing
    /// and comparing a whole paragraph for every lookup cost more than the
    /// cache saved, and keeping the string in the key made each LRU refresh
    /// compare every cached paragraph.
    private struct Key: Hashable {
        var markdownHash: Int
        var width: Int
        var fontSize: Int
        var folder: String
        var obstacles: [CGRect]
        var appearance: String
        var readingAid: String
    }

    private struct Entry {
        var markdown: String
        var layout: MarkdownLayout
        var lastUsed: UInt64
    }

    private var cache: [Key: Entry] = [:]
    private var tick: UInt64 = 0
    /// Standardizing a folder URL checks the filesystem. Every paragraph of a
    /// page uses the same folder, so remember the result.
    private var folderKeys: [String: String] = [:]
    /// A page is measured one paragraph at a time, so the cache has to hold a
    /// whole long note. At the old bound of 240 a 300-paragraph note evicted
    /// the paragraphs it had just built, and every keystroke re-laid out the
    /// entire document.
    private let limit = 3_000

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
            markdownHash: markdown.hashValue,
            width: max(1, Int((width * 2).rounded())),
            fontSize: Int((effectiveSize * 100).rounded()),
            folder: folderKey(for: noteFolder),
            obstacles: quantizedObstacles,
            appearance: Theme.appearanceKey,
            readingAid: aid.rawValue
        )
        tick &+= 1
        if let entry = cache[key], entry.markdown == markdown {
            cache[key]?.lastUsed = tick
            return entry.layout
        }

        let layout = MarkdownBuilder.build(
            markdown: markdown,
            width: max(1, width),
            fontSize: effectiveSize,
            noteFolder: noteFolder,
            obstacles: obstacles
        )
        // A hash match with different text is a collision, not a hit; replacing
        // the stale entry keeps the cache correct without extra buckets.
        if cache.count >= limit,
           let oldest = cache.min(by: { $0.value.lastUsed < $1.value.lastUsed }) {
            cache.removeValue(forKey: oldest.key)
        }
        cache[key] = Entry(markdown: markdown, layout: layout, lastUsed: tick)
        return layout
    }

    private func folderKey(for noteFolder: URL?) -> String {
        let path = noteFolder?.path ?? ""
        if let cached = folderKeys[path] { return cached }
        let standardized = noteFolder?.standardizedFileURL.path ?? ""
        folderKeys[path] = standardized
        return standardized
    }
}

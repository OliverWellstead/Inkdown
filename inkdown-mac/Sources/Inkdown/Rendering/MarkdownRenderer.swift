import AppKit
import InkdownCore
import SwiftUI

@MainActor
enum MarkdownBuilder {
    static let inkColor = Theme.inkNSColor

    static func renderedInline(_ source: String, fontSize: CGFloat) -> NSAttributedString {
        inline(
            source,
            style: InlineStyle(color: inkColor),
            baseSize: fontSize,
            paragraphStyle: makeParagraphStyle(lineSpacing: 2)
        )
    }
    static let secondaryColor = Theme.secondaryInkNSColor
    static var accentColor: NSColor { Theme.pageAccentNSColor }
    static let hairlineColor = Theme.hairlineNSColor

    static func build(
        markdown: String,
        width: CGFloat,
        fontSize: CGFloat,
        noteFolder: URL?,
        obstacles: [CGRect]
    ) -> MarkdownLayout {
        let blocks = MarkdownParser.parse(markdown)
        var rendered: [MarkdownRenderedBlock] = []
        var index = 0
        var top: CGFloat = 0

        for block in blocks {
            let localObstacles = obstacles.compactMap { rect -> CGRect? in
                let minX = max(0, rect.minX)
                let maxX = min(width, rect.maxX)
                guard maxX > minX else { return nil }
                let shifted = CGRect(
                    x: minX,
                    y: rect.minY - top,
                    width: maxX - minX,
                    height: rect.height
                )
                return shifted.maxY > 0 ? shifted : nil
            }
            let result = render(
                block: block,
                index: index,
                width: width,
                fontSize: fontSize,
                noteFolder: noteFolder,
                obstacles: localObstacles
            )
            rendered.append(result)
            top += result.height + result.spacingAfter
            index += 1
        }

        if !rendered.isEmpty {
            rendered[rendered.count - 1] = withSpacing(rendered[rendered.count - 1], 0)
        }
        let total = rendered.reduce(CGFloat.zero) { $0 + $1.height + $1.spacingAfter }
        return MarkdownLayout(blocks: rendered, totalHeight: total, contentWidth: width)
    }

    private static func withSpacing(_ block: MarkdownRenderedBlock, _ spacing: CGFloat) -> MarkdownRenderedBlock {
        var copy = block
        copy = MarkdownRenderedBlock(
            id: block.id,
            block: block.block,
            textWidth: block.textWidth,
            textHeight: block.textHeight,
            height: block.height,
            spacingAfter: spacing,
            attributed: block.attributed,
            mathImage: block.mathImage,
            mathSize: block.mathSize,
            mathError: block.mathError,
            image: block.image,
            imageSize: block.imageSize,
            remoteImageURL: block.remoteImageURL,
            embedURL: block.embedURL,
            exclusionPaths: block.exclusionPaths,
            calloutBody: block.calloutBody,
            calloutBodyHeight: block.calloutBodyHeight,
            quoteBody: block.quoteBody,
            quoteBodyHeight: block.quoteBodyHeight
        )
        return copy
    }

    private static func render(
        block: MarkdownBlock,
        index: Int,
        width: CGFloat,
        fontSize: CGFloat,
        noteFolder: URL?,
        obstacles: [CGRect]
    ) -> MarkdownRenderedBlock {
        switch block {
        case .heading(let level, let text):
            let scale: CGFloat
            switch level {
            case 1: scale = 1.9
            case 2: scale = 1.52
            case 3: scale = 1.28
            case 4: scale = 1.14
            case 5: scale = 1.05
            default: scale = 1.0
            }
            let headingSize = fontSize * scale
            let style = InlineStyle(bold: true, color: inkColor)
            let paragraph = makeParagraphStyle(
                lineSpacing: level == 1 ? 4 : 3,
                paragraphSpacing: 0
            )
            let attributed = inline(
                text,
                style: style,
                baseSize: headingSize,
                paragraphStyle: paragraph
            )
            let height = measure(attributed, width: width, exclusionPaths: obstacles)
            return MarkdownRenderedBlock(
                id: index,
                block: block,
                textWidth: width,
                textHeight: height,
                height: height,
                spacingAfter: level == 1 ? 12 : 8,
                attributed: attributed,
                exclusionPaths: obstacles
            )

        case .paragraph(let text):
            let paragraph = makeParagraphStyle(lineSpacing: 4)
            let attributed = inline(
                text,
                style: InlineStyle(color: inkColor),
                baseSize: fontSize,
                paragraphStyle: paragraph
            )
            let height = measure(attributed, width: width, exclusionPaths: obstacles)
            return MarkdownRenderedBlock(
                id: index,
                block: block,
                textWidth: width,
                textHeight: height,
                height: height,
                spacingAfter: 10,
                attributed: attributed,
                exclusionPaths: obstacles
            )

        case .quote(let text):
            let innerWidth = max(20, width - 16)
            let bodyHeight = MarkdownLayoutCache.shared.layout(
                markdown: text,
                width: innerWidth,
                fontSize: fontSize,
                noteFolder: noteFolder,
                obstacles: []
            ).totalHeight
            return MarkdownRenderedBlock(
                id: index,
                block: block,
                textWidth: innerWidth,
                textHeight: bodyHeight,
                height: bodyHeight,
                spacingAfter: 12,
                quoteBody: text,
                quoteBodyHeight: bodyHeight
            )

        case .bulletList(let items), .orderedList(let items):
            let ordered: Bool
            if case .orderedList = block { ordered = true } else { ordered = false }
            let paragraph = makeListParagraphStyle()
            let output = NSMutableAttributedString()
            var orderedCounters: [Int: Int] = [:]
            for (itemIndex, item) in items.enumerated() {
                let indent = String(repeating: " ", count: min(item.level, 12) * 2)
                let marker: String
                var markerColor = secondaryColor
                if let checked = item.checked {
                    marker = indent + (checked ? "☑" : "☐")
                    markerColor = checked ? accentColor : secondaryColor
                } else if ordered {
                    let next = (orderedCounters[item.level] ?? 0) + 1
                    orderedCounters[item.level] = next
                    marker = indent + "\(next)."
                } else {
                    marker = indent + "•"
                }
                let markerAttributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: fontSize, weight: ordered ? .regular : .semibold),
                    .foregroundColor: markerColor,
                    .paragraphStyle: paragraph,
                ]
                output.append(NSAttributedString(string: marker + "\t", attributes: markerAttributes))
                let itemText = item.text.replacingOccurrences(of: "\n", with: " ")
                let itemAttributes = inline(
                    itemText,
                    style: InlineStyle(color: inkColor),
                    baseSize: fontSize,
                    paragraphStyle: paragraph
                )
                output.append(itemAttributes)
                if itemIndex < items.count - 1 {
                    output.append(NSAttributedString(
                        string: "\n",
                        attributes: [
                            .font: NSFont.systemFont(ofSize: fontSize),
                            .paragraphStyle: paragraph,
                        ]
                    ))
                }
            }
            let height = measure(output, width: width, exclusionPaths: obstacles)
            return MarkdownRenderedBlock(
                id: index,
                block: block,
                textWidth: width,
                textHeight: height,
                height: height,
                spacingAfter: 10,
                attributed: output,
                exclusionPaths: obstacles
            )

        case .code(let language, let content):
            let innerWidth = max(30, width - 24)
            let paragraph = makeParagraphStyle(lineSpacing: 3)
            let attributed = MarkdownCodeHighlighter.highlighted(
                content.isEmpty ? " " : content,
                language: language,
                fontSize: fontSize,
                paragraphStyle: paragraph
            )
            undoneTabs(attributed, paragraph: paragraph)
            let codeObstacles = obstacles.compactMap { rect -> CGRect? in
                let minX = max(0, rect.minX - 11)
                let maxX = min(innerWidth, rect.maxX - 11)
                guard maxX > minX else { return nil }
                return CGRect(x: minX, y: rect.minY, width: maxX - minX, height: rect.height)
            }
            let textHeight = measure(attributed, width: innerWidth, exclusionPaths: codeObstacles)
            let height = textHeight + 45
            return MarkdownRenderedBlock(
                id: index,
                block: .code(language: language, content: content),
                textWidth: innerWidth,
                textHeight: textHeight,
                height: height,
                spacingAfter: 12,
                attributed: attributed,
                exclusionPaths: codeObstacles
            )

        case .rule:
            return MarkdownRenderedBlock(
                id: index,
                block: block,
                textWidth: width,
                textHeight: 1,
                height: 14,
                spacingAfter: 12
            )

        case .math(let latex):
            let rendered = MathRenderer.shared.renderDisplay(latex: latex, maxWidth: width, fontSize: 19)
            let height: CGFloat
            if rendered.image != nil {
                height = rendered.size.height + 6
            } else {
                height = 58
            }
            return MarkdownRenderedBlock(
                id: index,
                block: block,
                textWidth: width,
                textHeight: height,
                height: height,
                spacingAfter: 14,
                mathImage: rendered.image,
                mathSize: rendered.size,
                mathError: rendered.error
            )

        case .table(let headers, _, let rows):
            var height = MarkdownTableMetrics.rowHeight(
                headers,
                width: width,
                columns: headers.count,
                fontSize: 10.5
            )
            for row in rows {
                height += MarkdownTableMetrics.rowHeight(
                    row,
                    width: width,
                    columns: headers.count,
                    fontSize: 11.5
                )
            }
            height += 1
            return MarkdownRenderedBlock(
                id: index,
                block: block,
                textWidth: width,
                textHeight: height,
                height: height,
                spacingAfter: 12
            )

        case .image(let alt, let source):
            let resolved = resolveImage(source, noteFolder: noteFolder)
            var image: NSImage?
            var remote: URL?
            var display = CGSize(width: width, height: 46)
            if let loaded = resolved.image {
                let ratio = loaded.size.height > 0 ? loaded.size.height / loaded.size.width : 0.6
                var imageWidth = width
                var imageHeight = width * ratio
                if imageHeight > 360 {
                    imageHeight = 360
                    imageWidth = ratio > 0 ? 360 / ratio : width
                }
                display = CGSize(width: min(width, imageWidth), height: imageHeight)
                image = loaded
            } else if let url = resolved.url, url.scheme?.hasPrefix("http") == true {
                remote = url
                let requested = requestedImageSize(alt: alt, source: source, width: width)
                display = requested ?? CGSize(width: min(width, 360), height: min(240, max(120, width * 0.4)))
            }
            let height = max(46, display.height)
            return MarkdownRenderedBlock(
                id: index,
                block: block,
                textWidth: width,
                textHeight: height,
                height: height,
                spacingAfter: 12,
                image: image,
                imageSize: display,
                remoteImageURL: remote
            )

        case .html(let html):
            let height = estimatedHTMLHeight(html, width: width)
            return MarkdownRenderedBlock(
                id: index,
                block: block,
                textWidth: width,
                textHeight: height,
                height: height,
                spacingAfter: 12
            )

        case .mermaid(let source):
            let height = min(520, max(260, CGFloat(source.components(separatedBy: "\n").count) * 14))
            return MarkdownRenderedBlock(
                id: index,
                block: block,
                textWidth: width,
                textHeight: height,
                height: height,
                spacingAfter: 12
            )

        case .embed(let embed):
            let resolved = resolveEmbed(embed, noteFolder: noteFolder)
            let availableWidth = width
            var image: NSImage?
            var display = CGSize(width: availableWidth, height: embedHeight(embed))
            if let loaded = resolved.image {
                let ratio = loaded.size.height > 0 ? loaded.size.height / loaded.size.width : 0.6
                var imageWidth = min(availableWidth, embed.width ?? availableWidth)
                var imageHeight = embed.height ?? imageWidth * ratio
                if imageHeight > 420 {
                    imageHeight = 420
                    imageWidth = embed.width ?? imageHeight / max(0.05, ratio)
                }
                display = CGSize(width: max(40, imageWidth), height: max(40, imageHeight))
                image = loaded
            } else if embed.kind == .image, let requestedWidth = embed.width {
                display.width = min(requestedWidth, availableWidth)
                if let requestedHeight = embed.height {
                    display.height = requestedHeight
                }
            }
            let height = max(54, display.height)
            return MarkdownRenderedBlock(
                id: index,
                block: block,
                textWidth: display.width,
                textHeight: height,
                height: height,
                spacingAfter: 12,
                image: image,
                imageSize: display,
                remoteImageURL: resolved.remoteURL,
                embedURL: resolved.url
            )

        case .callout(let kind, let title, let text, let collapsed):
            let paragraph = makeParagraphStyle(lineSpacing: 4)
            let heading = title.isEmpty ? kind.capitalized : title
            let foldMark = collapsed == true ? "▸  " : (collapsed == false ? "▾  " : "")
            let header = inline(
                foldMark + heading.uppercased(),
                style: InlineStyle(bold: true, color: accentColor),
                baseSize: max(9, fontSize * 0.78),
                paragraphStyle: paragraph
            )
            let innerWidth = max(20, width - 24)
            // Leave room for the callout icon and gap beside the header text.
            let headerWidth = max(20, innerWidth - 21)
            let headerHeight = measure(header, width: headerWidth, exclusionPaths: [])
            let trimmedBody = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let bodyHeight: CGFloat
            if trimmedBody.isEmpty {
                bodyHeight = 0
            } else {
                bodyHeight = MarkdownLayoutCache.shared.layout(
                    markdown: text,
                    width: innerWidth,
                    fontSize: max(9, fontSize * 0.94),
                    noteFolder: noteFolder,
                    obstacles: []
                ).totalHeight
            }
            let bodyIsVisible = collapsed != true
            let textHeight = headerHeight
            let height = headerHeight
                + (!bodyIsVisible ? 0 : (bodyHeight > 0 ? bodyHeight + 4 : 0))
                + 22
            return MarkdownRenderedBlock(
                id: index,
                block: block,
                textWidth: innerWidth,
                textHeight: textHeight,
                height: height,
                spacingAfter: 12,
                attributed: header,
                exclusionPaths: obstacles,
                calloutBody: trimmedBody.isEmpty ? nil : text,
                calloutBodyHeight: bodyHeight
            )

        case .footnote(let id, let text):
            let paragraph = makeParagraphStyle(lineSpacing: 3)
            let attributed = inline(
                "\(id). \(text)",
                style: InlineStyle(italic: true, color: secondaryColor),
                baseSize: max(9, fontSize * 0.82),
                paragraphStyle: paragraph
            )
            let height = measure(attributed, width: width, exclusionPaths: obstacles)
            return MarkdownRenderedBlock(
                id: index,
                block: block,
                textWidth: width,
                textHeight: height,
                height: height,
                spacingAfter: 8,
                attributed: attributed,
                exclusionPaths: obstacles
            )

        case .frontmatter(let properties):
            let ordered = properties.sorted { $0.key < $1.key }
            let text = ordered.map { "\($0.key): \($0.value)" }.joined(separator: "\n")
            let paragraph = makeParagraphStyle(lineSpacing: 3)
            let attributed = inline(
                text,
                style: InlineStyle(code: true, color: secondaryColor),
                baseSize: max(9, fontSize * 0.78),
                paragraphStyle: paragraph
            )
            let textHeight = measure(attributed, width: max(20, width - 20), exclusionPaths: obstacles)
            let height = textHeight + 16
            return MarkdownRenderedBlock(
                id: index,
                block: block,
                textWidth: max(20, width - 20),
                textHeight: textHeight,
                height: height,
                spacingAfter: 10,
                attributed: attributed,
                exclusionPaths: obstacles
            )
        }
    }

    private static func undoneTabs(_ string: NSMutableAttributedString, paragraph: NSParagraphStyle) {
        guard string.length > 0 else { return }
        string.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: string.length))
    }

    // MARK: Inline markdown

    private struct InlineStyle {
        var bold = false
        var italic = false
        var strikethrough = false
        var code = false
        var link = false
        var underline = false
        var highlight = false
        var superscript = false
        var subscriptStyle = false
        var keyboard = false
        var footnote = false
        var color: NSColor

        func with(
            bold: Bool? = nil,
            italic: Bool? = nil,
            strikethrough: Bool? = nil,
            code: Bool? = nil,
            link: Bool? = nil,
            underline: Bool? = nil,
            highlight: Bool? = nil,
            superscript: Bool? = nil,
            subscriptStyle: Bool? = nil,
            keyboard: Bool? = nil,
            footnote: Bool? = nil
        ) -> InlineStyle {
            var copy = self
            if let bold { copy.bold = bold }
            if let italic { copy.italic = italic }
            if let strikethrough { copy.strikethrough = strikethrough }
            if let code { copy.code = code }
            if let link { copy.link = link }
            if let underline { copy.underline = underline }
            if let highlight { copy.highlight = highlight }
            if let superscript { copy.superscript = superscript }
            if let subscriptStyle { copy.subscriptStyle = subscriptStyle }
            if let keyboard { copy.keyboard = keyboard }
            if let footnote { copy.footnote = footnote }
            return copy
        }
    }

    private static func inline(
        _ source: String,
        style: InlineStyle,
        baseSize: CGFloat,
        paragraphStyle: NSParagraphStyle
    ) -> NSAttributedString {
        let output = NSMutableAttributedString()
        appendInline(source, style: style, baseSize: baseSize, paragraphStyle: paragraphStyle, to: output)
        if output.length == 0 {
            return NSAttributedString(
                string: "",
                attributes: [
                    .font: NSFont.systemFont(ofSize: baseSize),
                    .foregroundColor: inkColor,
                    .paragraphStyle: paragraphStyle,
                ]
            )
        }
        output.addAttribute(.paragraphStyle, value: paragraphStyle, range: NSRange(location: 0, length: output.length))
        return output
    }

    private static let maxInlineNestingDepth = 24

    private static func appendInline(
        _ source: String,
        style: InlineStyle,
        baseSize: CGFloat,
        paragraphStyle: NSParagraphStyle,
        to output: NSMutableAttributedString,
        depth: Int = 0
    ) {
        // Malformed or adversarial marker runs can otherwise recurse until the
        // main thread's stack guard is hit. Past this depth, show the remaining
        // text literally; the document itself is never modified.
        guard depth < maxInlineNestingDepth else {
            let text = MarkdownSyntax.decodeEntities(in: source)
            if !text.isEmpty {
                output.append(NSAttributedString(
                    string: text,
                    attributes: attributes(for: style, baseSize: baseSize, paragraphStyle: paragraphStyle)
                ))
            }
            return
        }

        var index = source.startIndex
        var plainStart = index

        func flushPlain(until end: String.Index) {
            guard plainStart < end else { return }
            let text = MarkdownSyntax.decodeEntities(in: String(source[plainStart..<end]))
            output.append(NSAttributedString(
                string: text,
                attributes: attributes(for: style, baseSize: baseSize, paragraphStyle: paragraphStyle)
            ))
        }

        func appendStyled(
            _ text: String,
            _ newStyle: InlineStyle,
            link: URL? = nil,
            underline: Bool? = nil
        ) {
            let start = output.length
            appendInline(
                text,
                style: newStyle,
                baseSize: baseSize,
                paragraphStyle: paragraphStyle,
                to: output,
                depth: depth + 1
            )
            guard output.length > start else { return }
            if let underline {
                output.addAttribute(
                    .underlineStyle,
                    value: underline ? NSUnderlineStyle.single.rawValue : 0,
                    range: NSRange(location: start, length: output.length - start)
                )
            }
            if let link {
                output.addAttribute(
                    .link,
                    value: link,
                    range: NSRange(location: start, length: output.length - start)
                )
            }
        }

        while index < source.endIndex {
            let character = source[index]
            let remainder = source[index...]
            if remainder.hasPrefix("http://") || remainder.hasPrefix("https://") {
                let previous = index == source.startIndex
                    ? nil
                    : source[source.index(before: index)]
                if previous == nil || (previous?.isLetter != true && previous?.isNumber != true) {
                    flushPlain(until: index)
                    var end = index
                    while end < source.endIndex {
                        let next = source[end]
                        if next.isWhitespace || "<>\"'".contains(next) { break }
                        end = source.index(after: end)
                    }
                    var destination = String(source[index..<end])
                    while let last = destination.last, ".,;:!?)]}".contains(last) {
                        destination.removeLast()
                    }
                    if let url = URL(string: destination), !destination.isEmpty {
                        appendStyled(
                            destination,
                            style.with(code: false, link: true),
                            link: url,
                            underline: true
                        )
                        index = source.index(index, offsetBy: destination.count)
                    } else {
                        index = end
                    }
                    plainStart = index
                    continue
                }
            }
            let isPotentialMarker = "\\`$*_~^=[]!<%".contains(character)
            if !isPotentialMarker {
                index = source.index(after: index)
                continue
            }

            flushPlain(until: index)

            // Escape. A backslash followed by `(` starts inline LaTeX.
            if character == "\\" {
                let next = source.index(after: index)
                if next < source.endIndex, source[next] == "(",
                   let close = source[next...].firstIndex(of: ")") {
                    let latex = String(source[source.index(after: next)..<close])
                    if !latex.isEmpty {
                        output.append(MathRenderer.shared.inlineAttachment(latex: latex, fontSize: baseSize))
                    }
                    index = source.index(after: close)
                    plainStart = index
                    continue
                }
                if next < source.endIndex {
                    let escapedCharacter = source[next]
                    output.append(NSAttributedString(
                        string: String(escapedCharacter),
                        attributes: attributes(for: style, baseSize: baseSize, paragraphStyle: paragraphStyle)
                    ))
                    index = source.index(after: next)
                    if "*_~`".contains(escapedCharacter),
                       index < source.endIndex, source[index] == escapedCharacter {
                        output.append(NSAttributedString(
                            string: String(escapedCharacter),
                            attributes: attributes(for: style, baseSize: baseSize, paragraphStyle: paragraphStyle)
                        ))
                        index = source.index(after: index)
                    }
                } else {
                    output.append(NSAttributedString(
                        string: "\\",
                        attributes: attributes(for: style, baseSize: baseSize, paragraphStyle: paragraphStyle)
                    ))
                    index = next
                }
                plainStart = index
                continue
            }

            // Obsidian comments are removed by the block parser; handle them
            // here too for inline-only callers.
            if remainder.hasPrefix("%%"),
               let close = source.range(of: "%%", range: source.index(index, offsetBy: 2)..<source.endIndex) {
                index = close.upperBound
                plainStart = index
                continue
            }

            // Code span. Multiple backticks are accepted; the closing run must
            // have the same length.
            if character == "`" {
                let tickCount = remainder.prefix { $0 == "`" }.count
                let marker = String(repeating: "`", count: tickCount)
                let contentStart = source.index(index, offsetBy: tickCount)
                if let range = source.range(of: marker, range: contentStart..<source.endIndex),
                   range.lowerBound > contentStart {
                    var code = String(source[contentStart..<range.lowerBound])
                    if code.hasPrefix(" ") && code.hasSuffix(" ") && code.count > 1 {
                        code.removeFirst()
                        code.removeLast()
                    }
                    output.append(NSAttributedString(
                        string: code,
                        attributes: attributes(
                            for: style.with(code: true),
                            baseSize: baseSize,
                            paragraphStyle: paragraphStyle
                        )
                    ))
                    index = range.upperBound
                    plainStart = index
                    continue
                }
            }

            // Inline LaTeX with $…$.
            if character == "$",
               let close = source[source.index(after: index)...].firstIndex(of: "$") {
                let mathStart = source.index(after: index)
                if mathStart < close {
                    let latex = String(source[mathStart..<close])
                    if !latex.isEmpty {
                        output.append(MathRenderer.shared.inlineAttachment(latex: latex, fontSize: baseSize))
                    }
                    index = source.index(after: close)
                    plainStart = index
                    continue
                }
            }

            // Footnote reference.
            if remainder.hasPrefix("[^"),
               let close = source.range(of: "]", range: source.index(index, offsetBy: 2)..<source.endIndex) {
                let id = String(source[source.index(index, offsetBy: 2)..<close.lowerBound])
                let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
                appendStyled(
                    id,
                    style.with(code: false, link: true, superscript: true, footnote: true),
                    link: URL(string: "inkdown-footnote://\(encoded)"),
                    underline: false
                )
                index = close.upperBound
                plainStart = index
                continue
            }

            // Wiki embed or wiki link.
            if remainder.hasPrefix("![[") || remainder.hasPrefix("[[") {
                let embed = remainder.hasPrefix("![[")
                let openCount = embed ? 3 : 2
                let contentStart = source.index(index, offsetBy: openCount)
                if let close = source.range(of: "]]", range: contentStart..<source.endIndex) {
                    let raw = String(source[contentStart..<close.lowerBound])
                    let parts = raw.split(separator: "|", maxSplits: 1).map(String.init)
                    let label = MarkdownSyntax.wikiLabel(for: raw)
                    let destination = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    let encoded = destination.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? destination
                    appendStyled(
                        label,
                        style.with(code: false, link: true),
                        link: URL(string: "inkdown-note://\(encoded)"),
                        underline: true
                    )
                    index = close.upperBound
                    plainStart = index
                    continue
                }
            }

            // Markdown image or link.
            if character == "!" && remainder.hasPrefix("!["),
               let parsed = parseLinkOrImage(source, from: index, image: true) {
                appendStyled(
                    parsed.label,
                    style.with(code: false, link: true),
                    link: parsed.url,
                    underline: true
                )
                index = parsed.next
                plainStart = index
                continue
            }

            if character == "[",
               let parsed = parseLinkOrImage(source, from: index, image: false) {
                appendStyled(
                    parsed.label,
                    style.with(code: false, link: true),
                    link: parsed.url,
                    underline: true
                )
                index = parsed.next
                plainStart = index
                continue
            }

            // Autolinks and inline HTML.
            if character == "<" {
                if remainder.hasPrefix("<br"),
                   let close = source[index...].firstIndex(of: ">") {
                    output.append(NSAttributedString(
                        string: "\n",
                        attributes: attributes(for: style, baseSize: baseSize, paragraphStyle: paragraphStyle)
                    ))
                    index = source.index(after: close)
                    plainStart = index
                    continue
                }

                if let close = source[index...].firstIndex(of: ">") {
                    let rawTag = String(source[source.index(after: index)..<close])
                    let tagName = rawTag
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .split(whereSeparator: { $0.isWhitespace || $0 == "/" })
                        .first
                        .map(String.init)?.lowercased() ?? ""
                    let isAutolink = rawTag.hasPrefix("http://")
                        || rawTag.hasPrefix("https://")
                        || rawTag.hasPrefix("mailto:")
                        || (rawTag.contains("@") && !rawTag.contains(" "))
                    if isAutolink {
                        let destination = rawTag.hasPrefix("mailto:") || rawTag.contains("@")
                            ? (rawTag.contains("@") && !rawTag.hasPrefix("mailto:") ? "mailto:\(rawTag)" : rawTag)
                            : rawTag
                        appendStyled(
                            rawTag,
                            style.with(code: false, link: true),
                            link: URL(string: destination),
                            underline: true
                        )
                        index = source.index(after: close)
                        plainStart = index
                        continue
                    }

                    let pairedTags: [String: InlineStyle] = [
                        "u": style.with(underline: true),
                        "ins": style.with(underline: true),
                        "mark": style.with(highlight: true),
                        "sup": style.with(superscript: true),
                        "sub": style.with(subscriptStyle: true),
                        "kbd": style.with(code: true, keyboard: true),
                        "s": style.with(strikethrough: true),
                        "del": style.with(strikethrough: true),
                        "small": style,
                        "abbr": style.with(underline: true),
                    ]
                    if let pairedStyle = pairedTags[tagName], !rawTag.hasSuffix("/") {
                        let contentStart = source.index(after: close)
                        if let closing = source.range(
                            of: "</\(tagName)>",
                            options: [.caseInsensitive],
                            range: contentStart..<source.endIndex
                        ) {
                            appendStyled(String(source[contentStart..<closing.lowerBound]), pairedStyle)
                            index = closing.upperBound
                            plainStart = index
                            continue
                        }
                    }

                    // Known void or styling tags are consumed; other inline
                    // HTML is stripped rather than shown as literal markup.
                    let voidTags: Set<String> = [
                        "img", "input", "hr", "source", "track", "wbr", "meta", "link",
                    ]
                    if voidTags.contains(tagName) || rawTag.hasPrefix("/") || tagName == "span"
                        || tagName == "font" || tagName == "div" {
                        index = source.index(after: close)
                        plainStart = index
                        continue
                    }
                }
            }

            // Bold + italic.
            if remainder.hasPrefix("***") || remainder.hasPrefix("___") {
                let marker = String(remainder.prefix(3))
                let contentStart = source.index(index, offsetBy: 3)
                if let range = source.range(of: marker, range: contentStart..<source.endIndex),
                   range.lowerBound > contentStart {
                    appendStyled(
                        String(source[contentStart..<range.lowerBound]),
                        style.with(bold: true, italic: true)
                    )
                    index = range.upperBound
                    plainStart = index
                    continue
                }
            }

            // Bold.
            if remainder.hasPrefix("**") || remainder.hasPrefix("__") {
                let marker = String(remainder.prefix(2))
                let contentStart = source.index(index, offsetBy: 2)
                if let range = source.range(of: marker, range: contentStart..<source.endIndex),
                   range.lowerBound > contentStart {
                    appendStyled(
                        String(source[contentStart..<range.lowerBound]),
                        style.with(bold: true)
                    )
                    index = range.upperBound
                    plainStart = index
                    continue
                }
            }

            // Strikethrough.
            if remainder.hasPrefix("~~") {
                let contentStart = source.index(index, offsetBy: 2)
                if let range = source.range(of: "~~", range: contentStart..<source.endIndex),
                   range.lowerBound > contentStart {
                    appendStyled(
                        String(source[contentStart..<range.lowerBound]),
                        style.with(strikethrough: true)
                    )
                    index = range.upperBound
                    plainStart = index
                    continue
                }
            }

            // Highlight.
            if remainder.hasPrefix("==") {
                let contentStart = source.index(index, offsetBy: 2)
                if let range = source.range(of: "==", range: contentStart..<source.endIndex),
                   range.lowerBound > contentStart {
                    appendStyled(
                        String(source[contentStart..<range.lowerBound]),
                        style.with(highlight: true)
                    )
                    index = range.upperBound
                    plainStart = index
                    continue
                }
            }

            // Superscript.
            if character == "^", let close = source[source.index(after: index)...].firstIndex(of: "^") {
                let contentStart = source.index(after: index)
                let content = String(source[contentStart..<close])
                if !content.isEmpty, !content.contains("\n"), !content.hasPrefix(" ") {
                    appendStyled(content, style.with(superscript: true))
                    index = source.index(after: close)
                    plainStart = index
                    continue
                }
            }

            // Subscript.
            if character == "~", let close = source[source.index(after: index)...].firstIndex(of: "~") {
                let contentStart = source.index(after: index)
                let content = String(source[contentStart..<close])
                if !content.isEmpty, !content.contains("\n"), !content.hasPrefix(" ") {
                    appendStyled(content, style.with(subscriptStyle: true))
                    index = source.index(after: close)
                    plainStart = index
                    continue
                }
            }

            // Italic.
            if character == "*" || character == "_" {
                let marker = String(character)
                let contentStart = source.index(after: index)
                if let range = source.range(of: marker, range: contentStart..<source.endIndex),
                   range.lowerBound > contentStart {
                    appendStyled(
                        String(source[contentStart..<range.lowerBound]),
                        style.with(italic: true)
                    )
                    index = range.upperBound
                    plainStart = index
                    continue
                }
            }

            // Literal marker.
            output.append(NSAttributedString(
                string: String(character),
                attributes: attributes(for: style, baseSize: baseSize, paragraphStyle: paragraphStyle)
            ))
            index = source.index(after: index)
            plainStart = index
        }

        flushPlain(until: source.endIndex)
    }

    private static func attributes(
        for style: InlineStyle,
        baseSize: CGFloat,
        paragraphStyle: NSParagraphStyle
    ) -> [NSAttributedString.Key: Any] {
        let raised = style.superscript || style.subscriptStyle || style.footnote
        let size = raised ? max(8, baseSize * 0.72) : baseSize
        var font: NSFont
        if style.keyboard || style.code {
            font = NSFont.monospacedSystemFont(ofSize: max(8, size * 0.9), weight: style.bold ? .semibold : .regular)
        } else if style.bold {
            font = ReadingTypography.font(ofSize: size, weight: .semibold)
        } else {
            font = ReadingTypography.font(ofSize: size)
        }

        var color = style.color
        if style.link { color = accentColor }
        if style.code { color = inkColor }

        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraphStyle,
        ]
        // Dyslexia reading aids widen each glyph's tracking. Code keeps the
        // monospaced grid so source alignments still line up.
        let tracking = ReadingTypography.tracking(forSize: size)
        if tracking > 0, !(style.keyboard || style.code) {
            attributes[.kern] = tracking
        }
        if style.italic {
            attributes[.obliqueness] = 0.16
        }
        if style.strikethrough {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            attributes[.strikethroughColor] = secondaryColor
        }
        if style.underline || style.link {
            attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            attributes[.underlineColor] = style.link
                ? accentColor.withAlphaComponent(0.45)
                : color
        }
        if style.highlight {
            attributes[.backgroundColor] = NSColor.systemYellow.withAlphaComponent(0.26)
        } else if style.code || style.keyboard {
            attributes[.backgroundColor] = Theme.codeBackgroundNSColor
        }
        if style.superscript {
            attributes[.baselineOffset] = baseSize * 0.34
        } else if style.subscriptStyle {
            attributes[.baselineOffset] = -baseSize * 0.16
        } else if style.footnote {
            attributes[.baselineOffset] = baseSize * 0.38
        }
        return attributes
    }

    private static func parseLinkOrImage(
        _ source: String,
        from index: String.Index,
        image: Bool
    ) -> (label: String, destination: String, url: URL?, next: String.Index)? {
        let openOffset = image ? 2 : 1
        let labelStart = source.index(index, offsetBy: openOffset)
        guard let closeBracket = source[labelStart...].firstIndex(of: "]") else { return nil }
        let afterBracket = source.index(after: closeBracket)
        guard afterBracket < source.endIndex, source[afterBracket] == "(" else { return nil }
        let destinationStart = source.index(after: afterBracket)
        guard let closeParen = source[destinationStart...].firstIndex(of: ")") else { return nil }
        var destination = String(source[destinationStart..<closeParen])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if destination.hasPrefix("<"), let close = destination.firstIndex(of: ">") {
            destination = String(destination[destination.index(after: destination.startIndex)..<close])
        } else if let titleRange = destination.range(of: #"\s+["']"#, options: .regularExpression) {
            destination = String(destination[..<titleRange.lowerBound])
        }
        return (
            String(source[labelStart..<closeBracket]),
            destination,
            // Only ordinary web/mail links are exposed to SwiftUI's default
            // opener; file and custom schemes must not reach LaunchServices.
            URLPolicy.webURL(from: destination),
            source.index(after: closeParen)
        )
    }

    private static func makeParagraphStyle(
        lineSpacing: CGFloat,
        paragraphSpacing: CGFloat = 0,
        headIndent: CGFloat = 0
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        let aid = ReadingAid.current
        style.lineSpacing = lineSpacing * CGFloat(aid.lineHeightScale)
        style.paragraphSpacing = paragraphSpacing * CGFloat(aid.paragraphSpacingScale)
        style.headIndent = headIndent
        style.lineBreakMode = .byWordWrapping
        style.alignment = .left
        return style
    }

    private static func makeListParagraphStyle() -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = ReadingTypography.lineSpacing(3)
        style.paragraphSpacing = ReadingTypography.paragraphSpacing(5)
        style.headIndent = 24
        style.firstLineHeadIndent = 0
        style.tabStops = [NSTextTab(textAlignment: .left, location: 24)]
        style.defaultTabInterval = 24
        style.lineBreakMode = .byWordWrapping
        return style
    }

    private static func measure(
        _ string: NSAttributedString,
        width: CGFloat,
        exclusionPaths: [CGRect] = []
    ) -> CGFloat {
        guard string.length > 0 else { return 0 }
        if exclusionPaths.isEmpty {
            let rect = string.boundingRect(
                with: NSSize(width: max(1, width), height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
            return max(1, ceil(rect.height) + 1)
        }

        let storage = NSTextStorage(attributedString: string)
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(
            size: NSSize(width: max(1, width), height: .greatestFiniteMagnitude)
        )
        container.lineFragmentPadding = 0
        container.exclusionPaths = exclusionPaths.map { NSBezierPath(rect: $0) }
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        layoutManager.ensureLayout(for: container)
        let used = layoutManager.usedRect(for: container)
        return max(1, ceil(used.maxY) + 1)
    }

    private static func resolveImage(_ source: String, noteFolder: URL?) -> (image: NSImage?, url: URL?) {
        var path = stripImageMetadata(source)
        if path.hasPrefix("file://"), let url = URL(string: path) {
            return (ImageCache.shared.image(at: url), url)
        }
        if path.hasPrefix("http://") || path.hasPrefix("https://") {
            return (nil, URL(string: path))
        }
        path = (path as NSString).expandingTildeInPath

        // Bare names such as [[image-20261127-153045]] live in images/.
        if !path.hasPrefix("/"), !path.contains("/"), let noteFolder {
            let imagesFolder = noteFolder.appendingPathComponent("images", isDirectory: true)
            let extensions = NotesRepository.imageExtensions
            var candidates: [URL] = []
            if path.contains(".") {
                candidates.append(imagesFolder.appendingPathComponent(path))
            }
            for ext in extensions {
                candidates.append(imagesFolder.appendingPathComponent(path).appendingPathExtension(ext))
            }
            for candidate in candidates {
                if let image = ImageCache.shared.image(at: candidate) {
                    return (image, candidate)
                }
            }
        }

        let url: URL
        if path.hasPrefix("/") {
            url = URL(fileURLWithPath: path)
        } else if let noteFolder {
            url = noteFolder.appendingPathComponent(path)
        } else {
            url = URL(fileURLWithPath: path)
        }
        return (ImageCache.shared.image(at: url), url)
    }

    private static func stripImageMetadata(_ source: String) -> String {
        var path = source.trimmingCharacters(in: .whitespacesAndNewlines)
        if path.hasPrefix("<"), let close = path.firstIndex(of: ">") {
            path = String(path[path.index(after: path.startIndex)..<close])
        }
        if let titleStart = path.range(of: #"\s+["']"#, options: .regularExpression) {
            path = String(path[..<titleStart.lowerBound])
        }
        return path.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func requestedImageSize(alt: String, source: String, width: CGFloat) -> CGSize? {
        for candidate in [alt, source] {
            guard let pipe = candidate.lastIndex(of: "|") else { continue }
            let suffix = String(candidate[candidate.index(after: pipe)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = suffix.lowercased().split(separator: "x")
            if let first = parts.first, let requestedWidth = Double(first), requestedWidth > 0 {
                let requestedHeight = parts.count > 1 ? Double(parts[1]) : nil
                let scale = min(1, width / requestedWidth)
                return CGSize(
                    width: requestedWidth * scale,
                    height: (requestedHeight ?? requestedWidth * 0.6) * scale
                )
            }
        }
        return nil
    }

    private static func resolveEmbed(
        _ embed: MarkdownEmbed,
        noteFolder: URL?
    ) -> (image: NSImage?, url: URL?, remoteURL: URL?) {
        let candidate = stripImageMetadata(embed.target)
        if candidate.hasPrefix("http://") || candidate.hasPrefix("https://") {
            return (nil, URL(string: candidate), embed.kind == .image ? URL(string: candidate) : nil)
        }
        if candidate.hasPrefix("file://"), let url = URL(string: candidate) {
            return (ImageCache.shared.image(at: url), url, nil)
        }
        let expanded = (candidate as NSString).expandingTildeInPath
        var candidates: [URL] = []
        if expanded.hasPrefix("/") {
            candidates.append(URL(fileURLWithPath: expanded))
        } else if let noteFolder {
            candidates.append(noteFolder.appendingPathComponent(expanded))
            if !expanded.contains("/") {
                candidates.append(
                    noteFolder
                        .appendingPathComponent("images", isDirectory: true)
                        .appendingPathComponent(expanded)
                )
                let ext = (expanded as NSString).pathExtension
                if ext.isEmpty {
                    for candidateExt in ["png", "jpg", "jpeg", "gif", "heic", "tiff", "webp", "pdf", "mp3", "m4a", "mp4", "mov"] {
                        candidates.append(
                            noteFolder
                                .appendingPathComponent("images", isDirectory: true)
                                .appendingPathComponent(expanded)
                                .appendingPathExtension(candidateExt)
                        )
                    }
                }
            }
        } else {
            candidates.append(URL(fileURLWithPath: expanded))
        }
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            let image = ImageCache.shared.image(at: url)
            return (image, url, nil)
        }
        return (nil, candidates.first, nil)
    }

    private static func embedHeight(_ embed: MarkdownEmbed) -> CGFloat {
        if let height = embed.height { return max(40, min(520, height)) }
        switch embed.kind {
        case .image: return 220
        case .pdf: return 400
        case .audio: return 64
        case .video: return 250
        case .note: return 190
        case .file: return 58
        }
    }

    private static func estimatedHTMLHeight(_ html: String, width: CGFloat) -> CGFloat {
        if html.localizedCaseInsensitiveContains("<iframe") { return 360 }
        if html.localizedCaseInsensitiveContains("<details") { return 220 }
        let lineCount = max(1, html.components(separatedBy: "\n").count)
        return min(520, max(80, CGFloat(lineCount) * 20 + 32))
    }
}

// MARK: - Read-only rich text

@MainActor
enum MarkdownInlineRenderer {
    static func attributed(_ source: String, fontSize: CGFloat) -> NSAttributedString {
        MarkdownBuilder.renderedInline(source, fontSize: fontSize)
    }
}

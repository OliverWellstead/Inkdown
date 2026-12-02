import Foundation

// MARK: - Markdown blocks

public struct MarkdownListItem: Equatable, Sendable {
    public var text: String
    public var checked: Bool?
    /// Zero-based nesting level. Top-level items use 0.
    public var level: Int
    /// Mixed nested lists can contain both bullets and numbers. Nil keeps the
    /// surrounding block's kind for older callers.
    public var ordered: Bool?

    public init(text: String, checked: Bool? = nil, level: Int = 0, ordered: Bool? = nil) {
        self.text = text
        self.checked = checked
        self.level = level
        self.ordered = ordered
    }
}

public enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case bulletList([MarkdownListItem])
    case orderedList([MarkdownListItem])
    case quote(String)
    case code(language: String?, content: String)
    case rule
    case math(String)
    case table(headers: [String], alignments: [MarkdownTableAlignment], rows: [[String]])
    case image(alt: String, source: String)
    /// Raw HTML rendered in an isolated web surface in the preview and passed
    /// through unchanged by the HTML exporter.
    case html(String)
    case mermaid(String)
    case embed(MarkdownEmbed)
    case callout(kind: String, title: String, text: String, collapsed: Bool?)
    case footnote(id: String, text: String)
    case frontmatter([String: String])
}

// MARK: - Parser

public enum MarkdownParser {
    public static func parse(_ source: String) -> [MarkdownBlock] {
        let normalized = MarkdownSyntax.removingComments(from: source)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let referenceExtraction = MarkdownSyntax.extractingReferenceDefinitions(from: normalized)
        let referenceDefinitions = referenceExtraction.definitions
        let lines = referenceExtraction.source.components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var index = 0

        // YAML frontmatter. Only a leading delimiter block is treated as
        // metadata; a horizontal rule later in the document stays a rule.
        if let first = lines.first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
           first.trimmingCharacters(in: .whitespaces) == "---" {
            var cursor = 0
            while cursor < lines.count, lines[cursor].trimmingCharacters(in: .whitespaces).isEmpty { cursor += 1 }
            cursor += 1
            var properties: [String: String] = [:]
            var pendingKey: String?
            var pendingValues: [String] = []

            while cursor < lines.count {
                let line = lines[cursor]
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed == "---" {
                    if let pendingKey, !pendingValues.isEmpty {
                        properties[pendingKey] = pendingValues.joined(separator: ", ")
                    }
                    index = cursor + 1
                    blocks.append(.frontmatter(properties))
                    break
                }
                if trimmed.isEmpty {
                    cursor += 1
                    continue
                }
                if trimmed.hasPrefix("- ") || trimmed == "-" {
                    let value = String(trimmed.dropFirst(trimmed == "-" ? 1 : 2))
                        .trimmingCharacters(in: .whitespaces)
                    // A stray list item before the first key must not attach
                    // itself to whichever key comes next.
                    if pendingKey != nil, !value.isEmpty { pendingValues.append(value) }
                    cursor += 1
                    continue
                }
                if let separator = trimmed.firstIndex(of: ":") {
                    let key = String(trimmed[..<separator])
                        .trimmingCharacters(in: .whitespaces)
                    var value = String(trimmed[trimmed.index(after: separator)...])
                        .trimmingCharacters(in: .whitespaces)
                    guard !key.isEmpty else {
                        cursor += 1
                        continue
                    }
                    if let previous = pendingKey {
                        if !pendingValues.isEmpty {
                            properties[previous] = pendingValues.joined(separator: ", ")
                        }
                        pendingValues = []
                    }
                    pendingKey = key
                    if value.hasPrefix("[") && value.hasSuffix("]") {
                        value.removeFirst()
                        value.removeLast()
                        properties[key] = value
                            .split(separator: ",")
                            .map { $0.trimmingCharacters(in: .whitespaces) }
                            .joined(separator: ", ")
                    } else if value.isEmpty {
                        // A following indented list fills this key.
                    } else {
                        value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                        properties[key] = value
                        pendingKey = nil
                        pendingValues = []
                    }
                    cursor += 1
                    continue
                }
                // Nested YAML objects are flattened into a readable property.
                if let pendingKey, !pendingValues.isEmpty {
                    properties[pendingKey] = pendingValues.joined(separator: ", ")
                    pendingValues = []
                }
                cursor += 1
            }
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                index += 1
                continue
            }

            // Fenced code block. The closing fence must be at least as long
            // as the opener, so four-backtick blocks can contain three-backtick
            // examples.
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let fenceCharacter = trimmed.first ?? "`"
                let fenceLength = trimmed.prefix { $0 == fenceCharacter }.count
                let fence = String(repeating: fenceCharacter, count: fenceLength)
                let info = String(trimmed.dropFirst(fenceLength)).trimmingCharacters(in: .whitespaces)
                let language = info.split(separator: " ").first.map(String.init)
                var codeLines: [String] = []
                index += 1
                while index < lines.count {
                    let rawCandidate = lines[index]
                    let candidate = rawCandidate.trimmingCharacters(in: .whitespaces)
                    let closingFenceLength = candidate.prefix(while: { $0 == fenceCharacter }).count
                    if candidate.hasPrefix(fence),
                       closingFenceLength >= fenceLength,
                       candidate.dropFirst(closingFenceLength)
                        .trimmingCharacters(in: .whitespaces).isEmpty {
                        index += 1
                        break
                    }
                    codeLines.append(rawCandidate)
                    index += 1
                }
                let content = codeLines.joined(separator: "\n")
                if language?.lowercased() == "mermaid" {
                    blocks.append(.mermaid(content))
                } else {
                    blocks.append(.code(language: language?.isEmpty == true ? nil : language, content: content))
                }
                continue
            }

            // Fenced HTML comment block.
            if trimmed.hasPrefix("<!--") {
                var htmlLines = [trimmed]
                index += 1
                while index < lines.count {
                    htmlLines.append(lines[index])
                    if lines[index].contains("-->") { index += 1; break }
                    index += 1
                }
                blocks.append(.html(htmlLines.joined(separator: "\n")))
                continue
            }

            // Block-level raw HTML. Inline tags such as <u> stay in the
            // surrounding paragraph and are handled by the inline renderer.
                        if let tag = blockHTMLTag(in: trimmed) {
                let voidTags: Set<String> = ["hr", "br", "img", "input", "meta", "link"]
                let selfContained = trimmed.contains("/>")
                    || trimmed.localizedCaseInsensitiveContains("</\(tag)>")
                var htmlLines = [trimmed]
                index += 1
                if !voidTags.contains(tag), !selfContained {
                    while index < lines.count {
                        let rawCandidate = lines[index]
                        htmlLines.append(rawCandidate)
                        index += 1
                        if rawCandidate.localizedCaseInsensitiveContains("</\(tag)>") {
                            break
                        }
                    }
                }
                blocks.append(.html(htmlLines.joined(separator: "\n")))
                continue
            }

            // Display math
            if trimmed == "$$" || trimmed.hasPrefix("$$") {
                if trimmed.count > 4 && trimmed.hasSuffix("$$") {
                    let inner = String(trimmed.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)
                    blocks.append(.math(inner))
                    index += 1
                    continue
                }
                var mathLines: [String] = []
                index += 1
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    if candidate == "$$" {
                        index += 1
                        break
                    }
                    mathLines.append(lines[index])
                    index += 1
                }
                blocks.append(.math(mathLines.joined(separator: "\n")))
                continue
            }

            if trimmed == "\\[" || trimmed.hasPrefix("\\[") {
                var mathLines: [String] = []
                let first = String(trimmed.dropFirst(2))
                if let range = first.range(of: "\\]") {
                    blocks.append(.math(String(first[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)))
                    index += 1
                    continue
                }
                if !first.isEmpty { mathLines.append(first) }
                index += 1
                while index < lines.count {
                    let candidate = lines[index]
                    if let range = candidate.range(of: "\\]") {
                        mathLines.append(String(candidate[..<range.lowerBound]))
                        index += 1
                        break
                    }
                    mathLines.append(candidate)
                    index += 1
                }
                blocks.append(.math(mathLines.joined(separator: "\n")))
                continue
            }

            // ATX heading
            if let heading = parseHeading(trimmed) {
                blocks.append(heading)
                index += 1
                continue
            }

            // Thematic break
            if isRule(trimmed) {
                blocks.append(.rule)
                index += 1
                continue
            }

            // Table
            if trimmed.contains("|"), index + 1 < lines.count,
               isTableDelimiter(lines[index + 1]) {
                let headers = parseTableRow(trimmed)
                let alignments = parseTableAlignments(lines[index + 1])
                var rows: [[String]] = []
                index += 2
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    if candidate.isEmpty || !candidate.contains("|") { break }
                    var cells = parseTableRow(candidate)
                    if cells.count < headers.count {
                        cells.append(contentsOf: Array(repeating: "", count: headers.count - cells.count))
                    } else if cells.count > headers.count {
                        cells = Array(cells.prefix(headers.count))
                    }
                    rows.append(cells)
                    index += 1
                }
                blocks.append(.table(headers: headers, alignments: alignments, rows: rows))
                continue
            }

            // Footnote definition, including indented continuation lines.
            if trimmed.hasPrefix("[^"), let close = trimmed.firstIndex(of: "]"),
               trimmed[trimmed.index(after: close)...].hasPrefix(":") {
                let id = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: 2)..<close])
                let textStart = trimmed.index(close, offsetBy: 2)
                var footnoteLines = [String(trimmed[textStart...]).trimmingCharacters(in: .whitespaces)]
                index += 1
                while index < lines.count {
                    let candidate = lines[index]
                    if candidate.hasPrefix("  ") || candidate.hasPrefix("\t") {
                        footnoteLines.append(candidate.trimmingCharacters(in: .whitespaces))
                        index += 1
                    } else {
                        break
                    }
                }
                blocks.append(.footnote(
                    id: id,
                    text: footnoteLines.filter { !$0.isEmpty }.joined(separator: "\n")
                ))
                continue
            }

            // Obsidian callout: > [!note] Title
            if trimmed.hasPrefix(">"), let callout = parseCalloutHeader(trimmed) {
                var quoteLines: [String] = []
                index += 1
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix(">") else { break }
                    var content = String(candidate.dropFirst())
                    if content.hasPrefix(" ") { content.removeFirst() }
                    quoteLines.append(content)
                    index += 1
                }
                blocks.append(.callout(
                    kind: callout.kind,
                    title: callout.title,
                    text: quoteLines.joined(separator: "\n"),
                    collapsed: callout.collapsed
                ))
                continue
            }

            // Block quote
            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix(">") else { break }
                    var content = String(candidate.dropFirst())
                    if content.hasPrefix(" ") { content.removeFirst() }
                    quoteLines.append(content)
                    index += 1
                }
                blocks.append(.quote(quoteLines.joined(separator: "\n")))
                continue
            }

            // Lists
            if let firstItem = parseListLine(trimmed) {
                let ordered = firstItem.ordered
                var listItems: [MarkdownListItem] = [firstItem.item]
                index += 1
                while index < lines.count {
                    let candidateRaw = lines[index]
                    let candidate = candidateRaw.trimmingCharacters(in: .whitespaces)
                    if candidate.isEmpty { break }

                    if let next = parseListLine(candidateRaw), next.ordered == ordered || next.indent > 0 {
                        var item = next.item
                        item.ordered = next.ordered
                        listItems.append(item)
                        index += 1
                        continue
                    }

                    // Indented continuation line belongs to the previous item.
                    if candidateRaw.hasPrefix("  "), !candidate.hasPrefix("```") {
                        let continuation = candidate.trimmingCharacters(in: .whitespaces)
                        if !continuation.isEmpty {
                            let last = listItems.removeLast()
                            listItems.append(MarkdownListItem(
                                text: last.text + "\n" + continuation,
                                checked: last.checked,
                                level: last.level,
                                ordered: last.ordered
                            ))
                        }
                        index += 1
                        continue
                    }
                    break
                }
                blocks.append(.bulletList(listItems) as MarkdownBlock)
                if ordered {
                    blocks.removeLast()
                    blocks.append(.orderedList(listItems))
                }
                continue
            }

            // Standalone image
            if trimmed.hasPrefix("!["), let image = parseImage(trimmed) {
                blocks.append(.image(alt: image.alt, source: image.source))
                index += 1
                continue
            }

            // Obsidian embed: ![[note]], ![[note#heading]], ![[image|300]],
            // ![[document.pdf#page=3]], or a media attachment.
            if trimmed.hasPrefix("![["), trimmed.hasSuffix("]]") {
                let start = trimmed.index(trimmed.startIndex, offsetBy: 3)
                let end = trimmed.index(trimmed.endIndex, offsetBy: -2)
                let reference = String(trimmed[start..<end])
                if let embed = MarkdownEmbed.parse(reference) {
                    blocks.append(.embed(embed))
                    index += 1
                    continue
                }
            }

            // Paragraph: gather consecutive lines until a block boundary.
            var paragraphLines: [String] = []
            while index < lines.count {
                let candidateRaw = lines[index]
                let candidate = candidateRaw.trimmingCharacters(in: .whitespaces)
                if candidate.isEmpty { break }
                if !paragraphLines.isEmpty, startsBlock(candidate, lines: lines, at: index) { break }
                paragraphLines.append(candidateRaw.trimmingCharacters(in: .whitespaces))
                index += 1
            }
            let paragraph = paragraphLines.joined(separator: "\n")
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph))
            }
        }

        return blocks.map { block in
            expandReferenceLinks(in: block, definitions: referenceDefinitions)
        }
    }

    // MARK: - Helpers

    private static func parseHeading(_ line: String) -> MarkdownBlock? {
        var level = 0
        for character in line {
            if character == "#" { level += 1 } else { break }
        }
        guard (1...6).contains(level) else { return nil }
        let remainder = line.dropFirst(level)
        guard remainder.first?.isWhitespace == true else { return nil }
        let text = MarkdownSyntax.cleanedHeadingText(String(remainder))
        return .heading(level: level, text: text)
    }

    private static func isRule(_ line: String) -> Bool {
        let compact = line.filter { !$0.isWhitespace }
        guard compact.count >= 3 else { return false }
        guard let first = compact.first, "-*_".contains(first) else { return false }
        return compact.allSatisfy { $0 == first }
    }

    private static func startsBlock(_ line: String, lines: [String], at index: Int) -> Bool {
        if line.hasPrefix("```") || line.hasPrefix("~~~") { return true }
        if line == "$$" || line.hasPrefix("\\[") { return true }
        if parseHeading(line) != nil { return true }
        if isRule(line) { return true }
        if line.hasPrefix(">") { return true }
        if line.hasPrefix("[^"), line.contains("]:") { return true }
        if parseListLine(line) != nil { return true }
        if line.contains("|"), index + 1 < lines.count, isTableDelimiter(lines[index + 1]) { return true }
        if line.hasPrefix("![") || line.hasPrefix("![[") { return true }
        if line.hasPrefix("[["), line.hasSuffix("]]") { return true }
        if line.hasPrefix("<!--") || blockHTMLTag(in: line) != nil { return true }
        return false
    }

    private struct ParsedListLine {
        var item: MarkdownListItem
        var ordered: Bool
        var indent: Int
    }

    private static func expandReferenceLinks(
        in block: MarkdownBlock,
        definitions: [String: MarkdownReferenceDefinition]
    ) -> MarkdownBlock {
        guard !definitions.isEmpty else { return block }
        func expand(_ text: String) -> String {
            MarkdownSyntax.expandingReferenceLinks(in: text, definitions: definitions)
        }
        switch block {
        case .heading(let level, let text):
            return .heading(level: level, text: expand(text))
        case .paragraph(let text):
            return .paragraph(MarkdownSyntax.removingBlockIdentifiers(from: expand(text)))
        case .quote(let text):
            return .quote(expand(text))
        case .bulletList(let items):
            return .bulletList(items.map { item in
                var copy = item
                copy.text = expand(item.text)
                return copy
            })
        case .orderedList(let items):
            return .orderedList(items.map { item in
                var copy = item
                copy.text = expand(item.text)
                return copy
            })
        case .table(let headers, let alignments, let rows):
            return .table(
                headers: headers.map(expand),
                alignments: alignments,
                rows: rows.map { $0.map(expand) }
            )
        case .callout(let kind, let title, let text, let collapsed):
            return .callout(kind: kind, title: expand(title), text: expand(text), collapsed: collapsed)
        case .footnote(let id, let text):
            return .footnote(id: id, text: expand(text))
        default:
            return block
        }
    }

    private static func parseTableAlignments(_ raw: String) -> [MarkdownTableAlignment] {
        parseTableRow(raw).map { cell in
            let trimmed = cell.trimmingCharacters(in: .whitespaces)
            let left = trimmed.hasPrefix(":")
            let right = trimmed.hasSuffix(":")
            if left && right { return .center }
            if right { return .right }
            if left { return .left }
            return .none
        }
    }

    private static func parseListLine(_ line: String) -> ParsedListLine? {
        let leading = line.prefix { $0 == " " || $0 == "\t" }
        var width = 0
        for character in leading {
            width += character == "\t" ? 4 : 1
        }
        let level = max(0, width / 2)
        let line = line.trimmingCharacters(in: .whitespaces)
        // Bullet: -, *, + followed by whitespace
        if let first = line.first, "-*+".contains(first) {
            let remainder = line.dropFirst()
            if remainder.first?.isWhitespace == true {
                var text = remainder.trimmingCharacters(in: .whitespaces)
                var checked: Bool?
                if text.hasPrefix("[ ] ") || text == "[ ]" {
                    checked = false
                    text = String(text.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                } else if text.lowercased().hasPrefix("[x] ") || text.lowercased() == "[x]" {
                    checked = true
                    text = String(text.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                }
                return ParsedListLine(item: MarkdownListItem(text: text, checked: checked, level: level, ordered: false), ordered: false, indent: width)
            }
        }

        // Ordered: digits followed by . or ) and whitespace
        var digitCount = 0
        for character in line {
            if character.isNumber {
                digitCount += 1
            } else {
                break
            }
        }
        guard digitCount > 0 else { return nil }
        let afterDigits = line.dropFirst(digitCount)
        guard let marker = afterDigits.first, marker == "." || marker == ")" else { return nil }
        let remainder = afterDigits.dropFirst()
        guard remainder.first?.isWhitespace == true else { return nil }
        var text = remainder.trimmingCharacters(in: .whitespaces)
        var checked: Bool?
        if text.hasPrefix("[ ] ") || text == "[ ]" {
            checked = false
            text = String(text.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        } else if text.lowercased().hasPrefix("[x] ") || text.lowercased() == "[x]" {
            checked = true
            text = String(text.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        }
        return ParsedListLine(
            item: MarkdownListItem(text: text, checked: checked, level: level, ordered: true),
            ordered: true,
            indent: width
        )
    }

    private static func parseCalloutHeader(_ line: String) -> (kind: String, title: String, collapsed: Bool?)? {
        guard line.hasPrefix(">"), line.contains("[!") else { return nil }
        var content = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
        guard content.hasPrefix("[!")
        else { return nil }
        content.removeFirst(2)
        guard let close = content.firstIndex(of: "]") else { return nil }
        let kind = String(content[..<close]).lowercased()
        guard !kind.isEmpty else { return nil }
        var remainder = String(content[content.index(after: close)...])
        var collapsed: Bool?
        if let first = remainder.first, first == "+" || first == "-" {
            collapsed = first == "-"
            remainder.removeFirst()
        }
        let title = remainder.trimmingCharacters(in: .whitespaces)
        return (kind, title, collapsed)
    }

    private static func blockHTMLTag(in line: String) -> String? {
        guard line.hasPrefix("<") else { return nil }
        let rest = line.dropFirst()
        guard let first = rest.first, first.isLetter else { return nil }
        let name = rest.prefix { $0.isLetter || $0.isNumber }.lowercased()
        let blockTags: Set<String> = [
            "address", "article", "aside", "blockquote", "details", "dialog",
            "div", "dl", "fieldset", "figcaption", "figure", "footer", "form",
            "h1", "h2", "h3", "h4", "h5", "h6", "header", "hr", "iframe",
            "main", "nav", "ol", "p", "pre", "section", "summary", "table",
            "ul", "video", "audio", "canvas", "svg",
        ]
        guard blockTags.contains(String(name)) else { return nil }
        return String(name)
    }

    /// Inline `#tag` values, excluding headings, hex colours, code, and math.
    /// A `#hashtag` inside a code sample is an example, not a note tag.
    public static func extractTags(from source: String) -> Set<String> {
        var tags = Set<String>()
        var searchable = source
        for pattern in [
            "(?s)```[\\s\\S]*?```",
            "(?s)~~~[\\s\\S]*?~~~",
            "(?s)\\$\\$[\\s\\S]*?\\$\\$",
            "`[^`\\n]*`",
            // Anchors and wiki-link headings are destinations, not tags.
            "!?\\[\\[[^\\]]*\\]\\]",
            "!?\\[[^\\]\\n]*\\]\\([^)\\n]*\\)",
        ] {
            searchable = searchable.replacingOccurrences(
                of: pattern,
                with: " ",
                options: .regularExpression
            )
        }
        let pattern = "(?<![\\w#!/#])#([A-Za-z][A-Za-z0-9_/-]*)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return tags }
        let range = NSRange(searchable.startIndex..<searchable.endIndex, in: searchable)
        for match in regex.matches(in: searchable, range: range) {
            guard match.numberOfRanges > 1,
                  let tagRange = Range(match.range(at: 1), in: searchable) else { continue }
            let tag = String(searchable[tagRange])
            if tag.lowercased() != "fff" && tag.lowercased() != "000" {
                tags.insert(tag.lowercased())
            }
        }
        return tags
    }

    /// Internal wiki links, ignoring embeds (`![[image]]`).
    public static func wikiLinks(in source: String) -> [String] {
        var links: [String] = []
        let pattern = "(?<!!)\\[\\[([^\\]|]+)(?:\\|([^\\]]+))?\\]\\]"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return links }
        let range = NSRange(source.startIndex..<source.endIndex, in: source)
        for match in regex.matches(in: source, range: range) {
            guard match.numberOfRanges > 1,
                  let linkRange = Range(match.range(at: 1), in: source) else { continue }
            let name = String(source[linkRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { links.append(name) }
        }
        return links
    }

    /// All Markdown link destinations plus wiki-link targets.
    public static func linkDestinations(in source: String) -> [String] {
        var links = wikiLinks(in: source)
        let pattern = "\\[[^\\]]+\\]\\(([^)]+)\\)"
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let range = NSRange(source.startIndex..<source.endIndex, in: source)
            for match in regex.matches(in: source, range: range) {
                guard match.numberOfRanges > 1,
                      let destination = Range(match.range(at: 1), in: source) else { continue }
                links.append(String(source[destination]))
            }
        }
        return links
    }

    /// Toggles one task-list checkbox by its zero-based task index and returns
    /// the rewritten markdown.
    public static func togglingTask(in source: String, taskIndex: Int) -> String? {
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n")
        var lines = normalized.components(separatedBy: "\n")
        // Bullet and numbered tasks, including an empty checkbox at end of line.
        let pattern = #"\A\s*(?:[-*+]|\d+[.)])\s+\[( |x|X)\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        var seen = 0
        var fence: String?
        var inHTML = false
        for index in lines.indices {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            // Fenced code and HTML blocks are drawn as text, so their
            // task-like lines are not checkboxes and must not consume an index.
            if let marker = fence {
                if trimmed.hasPrefix(marker) { fence = nil }
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fence = String(trimmed.prefix(3))
                continue
            }
            if inHTML {
                if trimmed.isEmpty { inHTML = false }
                continue
            }
            if trimmed.hasPrefix("<"),
               !trimmed.hasPrefix("<http"),
               !trimmed.hasPrefix("<mailto") {
                inHTML = true
                continue
            }
            let range = NSRange(location: 0, length: (lines[index] as NSString).length)
            guard let match = regex.firstMatch(in: lines[index], range: range),
                  match.numberOfRanges > 1,
                  let markerRange = Range(match.range(at: 1), in: lines[index]) else { continue }
            if seen == taskIndex {
                let checked = lines[index][markerRange].lowercased() == "x"
                lines[index].replaceSubrange(markerRange, with: checked ? " " : "x")
                return lines.joined(separator: "\n")
            }
            seen += 1
        }
        return nil
    }

    private static func isTableDelimiter(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("-") else { return false }
        let cells = parseTableRow(trimmed)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            var content = cell.trimmingCharacters(in: .whitespaces)
            if content.hasPrefix(":") { content.removeFirst() }
            if content.hasSuffix(":") { content.removeLast() }
            return !content.isEmpty && content.allSatisfy { $0 == "-" }
        }
    }

    private static func parseTableRow(_ raw: String) -> [String] {
        var trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        var cells: [String] = []
        var current = ""
        var escaped = false
        for character in trimmed {
            if escaped {
                if character == "|" {
                    current.append("|")
                } else {
                    current.append("\\")
                    current.append(character)
                }
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    private static func parseImage(_ line: String) -> (alt: String, source: String)? {
        guard line.hasPrefix("!["),
              let closeBracket = line.firstIndex(of: "]") else { return nil }
        let alt = String(line[line.index(line.startIndex, offsetBy: 2)..<closeBracket])
        let afterBracket = line.index(after: closeBracket)
        guard afterBracket < line.endIndex, line[afterBracket] == "(" else { return nil }
        let sourceStart = line.index(after: afterBracket)
        guard let closeParen = line.lastIndex(of: ")"), closeParen > sourceStart else { return nil }
        let source = String(line[sourceStart..<closeParen])
        return (alt, source)
    }

    /// Compact plain text used for note titles, previews, and word counts.
    public static func plainText(_ source: String) -> String {
        let blocks = parse(source)
        var pieces: [String] = []
        for block in blocks {
            switch block {
            case .heading(_, let text), .paragraph(let text), .quote(let text):
                pieces.append(plainInline(text))
            case .bulletList(let items), .orderedList(let items):
                pieces.append(contentsOf: items.map { plainInline($0.text) })
            case .code(_, let content):
                pieces.append(content)
            case .table(let headers, _, let rows):
                pieces.append(headers.joined(separator: " "))
                pieces.append(contentsOf: rows.map { $0.joined(separator: " ") })
            case .image(let alt, _):
                pieces.append(alt)
            case .html(let html):
                pieces.append(MarkdownSyntax.plainInline(html))
            case .mermaid(let source):
                pieces.append(source)
            case .embed(let embed):
                pieces.append(embed.displayTitle)
            case .callout(_, let title, let text, _):
                pieces.append(title)
                pieces.append(plainInline(text))
            case .footnote(_, let text):
                pieces.append(plainInline(text))
            case .frontmatter(let properties):
                pieces.append(contentsOf: properties.values)
            case .math, .rule:
                break
            }
        }
        return pieces.joined(separator: "\n")
    }

    /// The first meaningful line for a note title.
    public static func titleCandidate(from source: String) -> String? {
        let blocks = parse(source)
        for block in blocks {
            let raw: String?
            switch block {
            case .heading(_, let text), .paragraph(let text), .quote(let text):
                raw = text
            case .bulletList(let items), .orderedList(let items):
                raw = items.first?.text
            case .table(let headers, _, _):
                raw = headers.first
            default:
                raw = nil
            }
            guard let raw else { continue }
            var value = plainInline(raw)
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            value = value.replacingOccurrences(of: "  ", with: " ")
            guard !value.isEmpty else { continue }
            if value.count > 64 {
                value = String(value.prefix(64)).trimmingCharacters(in: .whitespaces)
            }
            return value
        }
        return nil
    }

    /// Strips lightweight inline markup while leaving the words intact.
    /// There is one implementation for titles, previews, anchors, and export;
    /// keeping a second parser here meant the same heading could display two
    /// different ways depending on which call site produced it.
    public static func plainInline(_ source: String) -> String {
        MarkdownSyntax.plainInline(source)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

}

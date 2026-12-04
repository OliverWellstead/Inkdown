import Foundation

/// Every image file a set of notes can still render.
///
/// Image cleanup deletes files permanently, so it has to see each spelling a
/// renderer accepts: image items, wiki embeds (`![[photo.png]]`, sized or
/// aliased), inline images, reference-style images, and raw HTML `<img>`
/// sources with quoted, unquoted, or entity-encoded values. The scanner is
/// pure and `Sendable`, so the cleanup pass can run it off the main actor.
public enum ImageReferences {
    /// Compiled patterns are immutable and `NSRegularExpression` matching is
    /// thread-safe, so one copy of each is shared by every scan.
    nonisolated(unsafe) private static let embedPattern = try? NSRegularExpression(
        pattern: "!\\[\\[([^\\]]+)\\]\\]"
    )
    nonisolated(unsafe) private static let linkPattern = try? NSRegularExpression(
        pattern: #"!\[[^\]]*\]\(([^)]+)\)"#
    )
    nonisolated(unsafe) private static let htmlPattern = try? NSRegularExpression(
        pattern: #"<img\b[^>]*\bsrc\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s>]+))"#,
        options: .caseInsensitive
    )
    nonisolated(unsafe) private static let entityPattern = try? NSRegularExpression(
        pattern: "&#(x?)([0-9A-Fa-f]+);"
    )

    /// Every spelling of an image path that `documents` can render.
    public static func collecting(from documents: [CanvasDocument]) -> Set<String> {
        var referenced = Set<String>()
        for document in documents {
            for item in document.items {
                if let name = item.image?.fileName {
                    record(name, into: &referenced)
                }
                if let markdown = item.paragraph?.markdown {
                    collect(fromMarkdown: markdown, into: &referenced)
                }
                if let text = item.textBox?.text {
                    collect(fromMarkdown: text, into: &referenced)
                }
            }
        }
        return referenced
    }

    /// Every spelling of an image path one document can render.
    public static func collecting(from document: CanvasDocument) -> Set<String> {
        collecting(from: [document])
    }

    /// Every image reference in Markdown that the preview and export render.
    public static func collecting(fromMarkdown markdown: String) -> Set<String> {
        var referenced = Set<String>()
        collect(fromMarkdown: markdown, into: &referenced)
        return referenced
    }

    private static func collect(fromMarkdown markdown: String, into referenced: inout Set<String>) {
        // Reference-style images render through their definition line, so
        // expand them before collecting destinations.
        let definitions = MarkdownSyntax.extractingReferenceDefinitions(from: markdown).definitions
        let expanded = MarkdownSyntax.expandingReferenceLinks(
            in: markdown,
            definitions: definitions
        )
        let range = NSRange(location: 0, length: (expanded as NSString).length)

        for match in embedPattern?.matches(in: expanded, range: range) ?? [] {
            guard match.numberOfRanges > 1,
                  let matchRange = Range(match.range(at: 1), in: expanded) else { continue }
            // A wiki embed may carry a size or alias after `|`.
            let target = String(expanded[matchRange])
                .split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)[0]
                .split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
            record(String(target), into: &referenced)
        }

        // Imported Markdown may use ![alt](images/name.png).
        for match in linkPattern?.matches(in: expanded, range: range) ?? [] {
            guard match.numberOfRanges > 1,
                  let matchRange = Range(match.range(at: 1), in: expanded) else { continue }
            record(String(expanded[matchRange]), into: &referenced)
        }

        // Raw HTML blocks render in the preview and export, so their image
        // sources are live references too. `src` may be quoted or unquoted,
        // and entities must be decoded.
        for match in htmlPattern?.matches(in: expanded, range: range) ?? [] {
            for group in 1...3 where match.range(at: group).location != NSNotFound {
                guard let matchRange = Range(match.range(at: group), in: expanded) else { continue }
                record(String(expanded[matchRange]), into: &referenced)
                break
            }
        }
    }

    /// Records every spelling of `raw` a file-name check might compare
    /// against: the path as written, its HTML- and percent-decoded forms, and
    /// the bare file name with and without its extension.
    private static func record(_ raw: String, into referenced: inout Set<String>) {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("<"), let close = value.firstIndex(of: ">") {
            value = String(value[value.index(after: value.startIndex)..<close])
        }
        if let space = value.firstIndex(where: \.isWhitespace) {
            value = String(value[..<space])
        }
        if value.hasSuffix("/") { value.removeLast() }
        let entityDecoded = decodingHTMLEntities(in: value)
        let percentDecoded = value.removingPercentEncoding ?? value
        let entityAndPercent = entityDecoded.removingPercentEncoding ?? entityDecoded
        for candidate in [value, entityDecoded, percentDecoded, entityAndPercent]
        where !candidate.isEmpty {
            let name = (candidate as NSString).lastPathComponent
            guard !name.isEmpty else { continue }
            referenced.insert(candidate)
            referenced.insert(name)
            referenced.insert((name as NSString).deletingPathExtension)
        }
    }

    /// Decodes the HTML entities that can appear in a raw `<img src>` value.
    /// Only the named entities HTML defines plus numeric forms are needed here.
    private static func decodingHTMLEntities(in raw: String) -> String {
        guard raw.contains("&") else { return raw }
        var text = raw
        for (entity, value) in [
            ("&amp;", "&"), ("&quot;", "\""), ("&apos;", "'"),
            ("&lt;", "<"), ("&gt;", ">"),
        ] {
            text = text.replacingOccurrences(of: entity, with: value)
        }
        guard let regex = entityPattern else { return text }
        let nsText = text as NSString
        var output = ""
        var cursor = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: nsText.length)) {
            output += nsText.substring(
                with: NSRange(location: cursor, length: match.range.location - cursor)
            )
            let isHex = nsText.substring(with: match.range(at: 1)) == "x"
            let digits = nsText.substring(with: match.range(at: 2))
            if let value = UInt32(digits, radix: isHex ? 16 : 10),
               let scalar = UnicodeScalar(value) {
                output.append(Character(scalar))
            } else {
                output += nsText.substring(with: match.range)
            }
            cursor = match.range.location + match.range.length
        }
        if cursor < nsText.length {
            output += nsText.substring(from: cursor)
        }
        return output
    }
}

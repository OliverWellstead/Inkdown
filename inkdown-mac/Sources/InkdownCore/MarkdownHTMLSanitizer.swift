import Foundation

/// Allowlist-based sanitiser for raw HTML blocks in exported documents.
/// Exports are opened outside the app, where no CSP protects the reader:
/// scripts, event handlers, embedded frames, and dangerous URLs must not
/// survive the conversion. Markdown-generated tags are produced by
/// `MarkdownInlineHTML` and never pass through this type.
public enum MarkdownHTMLSanitizer {
    public enum URLKind: Sendable {
        case link
        case image
    }

    private static let allowedTags: Set<String> = [
        "a", "abbr", "article", "aside", "b", "blockquote", "br", "caption",
        "cite", "code", "col", "colgroup", "dd", "del", "details", "dfn", "div",
        "dl", "dt", "em", "figcaption", "figure", "footer", "h1", "h2", "h3",
        "h4", "h5", "h6", "header", "hr", "i", "img", "ins", "kbd", "li", "main",
        "mark", "nav", "ol", "p", "pre", "q", "s", "samp", "section", "small",
        "span", "strong", "sub", "summary", "sup", "table", "tbody", "td",
        "tfoot", "th", "thead", "time", "tr", "u", "ul", "var", "wbr",
    ]

    private static let voidTags: Set<String> = ["br", "hr", "img", "wbr", "col"]

    /// Elements whose contents are discarded along with the tag. A browser
    /// would execute or interpret this content, so keeping the text would
    /// still leave active markup behind.
    private static let discardElementTags: Set<String> = [
        "applet", "audio", "canvas", "embed", "frame", "frameset", "iframe",
        "math", "noembed", "noframes", "noscript", "object", "plaintext",
        "script", "select", "style", "svg", "template", "textarea", "title",
        "video", "xmp",
    ]

    private static let globalAttributes: Set<String> = [
        "class", "dir", "id", "lang", "role", "title",
    ]

    private static let tagAttributes: [String: Set<String>] = [
        "a": ["href", "name", "rel"],
        "blockquote": ["cite"],
        "col": ["span", "width"],
        "colgroup": ["span", "width"],
        "del": ["cite", "datetime"],
        "details": ["open"],
        "img": ["alt", "height", "loading", "src", "width"],
        "ins": ["cite", "datetime"],
        "li": ["value"],
        "ol": ["reversed", "start", "type"],
        "q": ["cite"],
        "table": ["height", "width"],
        "td": ["abbr", "colspan", "headers", "height", "rowspan", "scope", "width"],
        "th": ["abbr", "colspan", "headers", "height", "rowspan", "scope", "width"],
        "time": ["datetime"],
    ]

    private static let booleanAttributes: Set<String> = ["open", "reversed"]

    private static let namedEntities: [String: String] = [
        "amp": "&", "apos": "'", "colon": ":", "gt": ">", "lt": "<",
        "newline": "\n", "nbsp": "\u{00A0}", "quot": "\"", "sol": "/",
        "tab": "\t",
    ]

    // MARK: - Document sanitising

    public static func sanitize(_ source: String) -> String {
        var output = ""
        var index = source.startIndex
        while index < source.endIndex {
            guard let opening = source[index...].firstIndex(of: "<") else {
                output += String(source[index...])
                break
            }
            output += String(source[index..<opening])

            if source[opening...].hasPrefix("<!--") {
                let start = source.index(opening, offsetBy: 4)
                if let end = source.range(of: "-->", range: start..<source.endIndex) {
                    index = end.upperBound
                } else {
                    index = source.endIndex
                }
                continue
            }
            if source[opening...].hasPrefix("<![CDATA[") {
                let start = source.index(opening, offsetBy: 9)
                if let end = source.range(of: "]]>", range: start..<source.endIndex) {
                    index = end.upperBound
                } else {
                    index = source.endIndex
                }
                continue
            }
            if source[opening...].hasPrefix("<!") || source[opening...].hasPrefix("<?") {
                if let end = source[opening...].firstIndex(of: ">") {
                    index = source.index(after: end)
                } else {
                    index = source.endIndex
                }
                continue
            }

            guard let tag = parseTag(in: source, at: opening) else {
                // An unparsable `<` is shown as text so a malformed tag cannot
                // be reinterpreted by the reader's browser.
                output += "&lt;"
                index = source.index(after: opening)
                continue
            }
            index = tag.end

            if tag.isClosing {
                if allowedTags.contains(tag.name) {
                    output += "</\(tag.name)>"
                }
                continue
            }

            if discardElementTags.contains(tag.name) {
                if !tag.selfClosing,
                   let end = endOfElement(named: tag.name, in: source, from: index) {
                    index = end
                } else if !tag.selfClosing {
                    // An unclosed active element would consume the rest of the
                    // document in a browser; fail closed.
                    index = source.endIndex
                }
                continue
            }

            guard allowedTags.contains(tag.name) else { continue }
            output += openingTag(tag)
        }
        return output
    }

    private static func endOfElement(
        named name: String,
        in source: String,
        from start: String.Index
    ) -> String.Index? {
        var searchStart = start
        while searchStart < source.endIndex {
            guard let range = source.range(
                of: "</\(name)",
                options: [.caseInsensitive],
                range: searchStart..<source.endIndex
            ) else {
                return nil
            }
            var cursor = range.upperBound
            if cursor < source.endIndex {
                let next = source[cursor]
                if next == ">" {
                    return source.index(after: cursor)
                }
                if next.isWhitespace {
                    while cursor < source.endIndex, source[cursor] != ">", source[cursor] != "<" {
                        cursor = source.index(after: cursor)
                    }
                    if cursor < source.endIndex, source[cursor] == ">" {
                        return source.index(after: cursor)
                    }
                }
            }
            searchStart = range.upperBound
        }
        return nil
    }

    private static func openingTag(_ tag: Tag) -> String {
        var parts = [tag.name]
        var seen = Set<String>()
        for attribute in tag.attributes {
            guard isAllowed(attribute.name, for: tag.name),
                  seen.insert(attribute.name).inserted else { continue }
            if attribute.name == "href" || attribute.name == "src" {
                guard let value = attribute.value,
                      let safe = safeURL(value, kind: attribute.name == "src" ? .image : .link) else {
                    continue
                }
                parts.append("\(attribute.name)=\"\(escapeAttribute(safe))\"")
            } else if let value = attribute.value {
                parts.append("\(attribute.name)=\"\(escapeAttribute(value))\"")
            } else if booleanAttributes.contains(attribute.name) {
                parts.append(attribute.name)
            }
        }
        let opening = "<\(parts.joined(separator: " "))>"
        if tag.selfClosing && !voidTags.contains(tag.name) {
            return opening + "</\(tag.name)>"
        }
        return opening
    }

    private static func isAllowed(_ name: String, for tag: String) -> Bool {
        if globalAttributes.contains(name) || tagAttributes[tag]?.contains(name) == true {
            return true
        }
        if name.hasPrefix("aria-") || name.hasPrefix("data-") {
            return name.count <= 64 && name.dropFirst(5).allSatisfy {
                $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_")
            }
        }
        return false
    }

    // MARK: - URLs

    /// Returns a normalised destination, or nil when it could execute script,
    /// reach local files, or smuggle a scheme through entities/controls.
    public static func safeURL(_ raw: String, kind: URLKind) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let decoded = decodeHTMLEntities(trimmed)
        guard !decoded.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else {
            return nil
        }
        let compact = String(decoded.unicodeScalars.filter { !$0.properties.isWhitespace })
        guard !compact.isEmpty, !compact.hasPrefix("//") else { return nil }

        var colon: String.Index?
        for index in compact.indices {
            let character = compact[index]
            if character == ":" {
                colon = index
                break
            }
            if character == "/" || character == "?" || character == "#" {
                break
            }
        }

        guard let colon else { return decoded }
        let scheme = compact[..<colon].lowercased()
        guard let first = scheme.first,
              first.isASCII, first.isLetter,
              scheme.allSatisfy({
                  $0.isASCII && ($0.isLetter || $0.isNumber || "+.-".contains($0))
              }) else {
            return nil
        }

        switch kind {
        case .link:
            guard ["http", "https", "mailto"].contains(scheme) else { return nil }
        case .image:
            if scheme == "data" {
                let lower = decoded.lowercased()
                guard lower.hasPrefix("data:image/") else { return nil }
                let type = lower.dropFirst("data:image/".count).prefix {
                    $0 != ";" && $0 != ","
                }
                guard ["png", "jpeg", "jpg", "gif", "webp", "avif"].contains(String(type)) else {
                    return nil
                }
            } else {
                guard ["http", "https"].contains(scheme) else { return nil }
            }
        }
        return decoded
    }

    private static func decodeHTMLEntities(_ text: String) -> String {
        var output = ""
        var index = text.startIndex
        while index < text.endIndex {
            guard text[index] == "&" else {
                output.append(text[index])
                index = text.index(after: index)
                continue
            }
            guard let semicolon = text[index...].firstIndex(of: ";"),
                  text.distance(from: index, to: semicolon) <= 12 else {
                output.append("&")
                index = text.index(after: index)
                continue
            }
            let body = String(text[text.index(after: index)..<semicolon])
            if let scalar = entityScalar(body) {
                output.unicodeScalars.append(scalar)
                index = text.index(after: semicolon)
            } else {
                output.append("&")
                index = text.index(after: index)
            }
        }
        return output
    }

    private static func entityScalar(_ body: String) -> Unicode.Scalar? {
        if body.hasPrefix("#x") || body.hasPrefix("#X") {
            return UInt32(body.dropFirst(2), radix: 16).flatMap { Unicode.Scalar($0) }
        }
        if body.hasPrefix("#") {
            return UInt32(body.dropFirst(), radix: 10).flatMap { Unicode.Scalar($0) }
        }
        guard let value = namedEntities[body.lowercased()] else { return nil }
        return value.unicodeScalars.first
    }

    private static func escapeAttribute(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    // MARK: - Tag parsing

    private struct Tag {
        var name: String
        var isClosing: Bool
        var selfClosing: Bool
        var attributes: [(name: String, value: String?)]
        var end: String.Index
    }

    private static func parseTag(in source: String, at opening: String.Index) -> Tag? {
        var index = source.index(after: opening)
        guard index < source.endIndex else { return nil }

        var isClosing = false
        if source[index] == "/" {
            isClosing = true
            index = source.index(after: index)
        }
        guard index < source.endIndex, source[index].isLetter else { return nil }
        let nameStart = index
        while index < source.endIndex, isNameCharacter(source[index]) {
            index = source.index(after: index)
        }
        let name = String(source[nameStart..<index]).lowercased()

        var attributes: [(name: String, value: String?)] = []
        var selfClosing = false
        while index < source.endIndex {
            while index < source.endIndex, source[index].isWhitespace {
                index = source.index(after: index)
            }
            guard index < source.endIndex else { return nil }

            let character = source[index]
            if character == ">" {
                return Tag(
                    name: name,
                    isClosing: isClosing,
                    selfClosing: selfClosing,
                    attributes: attributes,
                    end: source.index(after: index)
                )
            }
            if character == "/" {
                let next = source.index(after: index)
                if next < source.endIndex, source[next] == ">" {
                    return Tag(
                        name: name,
                        isClosing: isClosing,
                        selfClosing: true,
                        attributes: attributes,
                        end: source.index(after: next)
                    )
                }
                index = next
                continue
            }

            let attributeStart = index
            while index < source.endIndex {
                let value = source[index]
                if value.isWhitespace || value == "=" || value == ">" || value == "/" {
                    break
                }
                index = source.index(after: index)
            }
            if index == attributeStart {
                index = source.index(after: index)
                continue
            }
            let attributeName = String(source[attributeStart..<index]).lowercased()

            var cursor = index
            while cursor < source.endIndex, source[cursor].isWhitespace {
                cursor = source.index(after: cursor)
            }
            var value: String?
            if cursor < source.endIndex, source[cursor] == "=" {
                cursor = source.index(after: cursor)
                while cursor < source.endIndex, source[cursor].isWhitespace {
                    cursor = source.index(after: cursor)
                }
                guard cursor < source.endIndex else { return nil }
                if source[cursor] == "\"" || source[cursor] == "'" {
                    let quote = source[cursor]
                    cursor = source.index(after: cursor)
                    let valueStart = cursor
                    while cursor < source.endIndex, source[cursor] != quote {
                        cursor = source.index(after: cursor)
                    }
                    guard cursor < source.endIndex else { return nil }
                    value = String(source[valueStart..<cursor])
                    cursor = source.index(after: cursor)
                } else {
                    let valueStart = cursor
                    while cursor < source.endIndex {
                        let character = source[cursor]
                        if character.isWhitespace || character == ">" {
                            break
                        }
                        cursor = source.index(after: cursor)
                    }
                    value = String(source[valueStart..<cursor])
                }
                index = cursor
            } else {
                index = cursor
            }
            attributes.append((attributeName, value))
        }
        return nil
    }

    private static func isNameCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
            || character == "-" || character == "_" || character == ":"
    }
}

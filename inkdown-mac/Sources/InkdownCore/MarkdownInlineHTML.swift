import Foundation

/// Inline Markdown to HTML used by exports. It follows the same grammar as the
/// native attributed renderer, so a preview and an exported document agree on
/// what is bold, linked, embedded, or hidden.
public enum MarkdownInlineHTML {
    public static func render(_ source: String) -> String {
        var renderer = Renderer(source: source)
        return renderer.render()
    }

    private struct Renderer {
        let source: String
        var index: String.Index
        var plainStart: String.Index
        var output = ""

        init(source: String) {
            self.source = source
            self.index = source.startIndex
            self.plainStart = source.startIndex
        }

        mutating func render() -> String {
            while index < source.endIndex {
                let character = source[index]
                let remainder = source[index...]
                if remainder.hasPrefix("http://") || remainder.hasPrefix("https://") {
                    let previous = index == source.startIndex
                        ? nil
                        : source[source.index(before: index)]
                    if previous == nil || (previous?.isLetter != true && previous?.isNumber != true) {
                        appendBareURL()
                        continue
                    }
                }
                let isMarker = "\\`$*_~^=[]!<%%#".contains(character)
                if !isMarker {
                    advance()
                    continue
                }

                flushPlain()
                if character == "\\" {
                    appendEscape()
                } else if remainder.hasPrefix("%%") {
                    skipComment()
                } else if character == "`" {
                    appendCode()
                } else if character == "$" {
                    appendMath()
                } else if remainder.hasPrefix("[^") {
                    appendFootnoteReference()
                } else if remainder.hasPrefix("![[") || remainder.hasPrefix("[[") {
                    appendWikiLink()
                } else if remainder.hasPrefix("!["), let parsed = parseLink(image: true) {
                    appendImage(parsed)
                    index = parsed.next
                    plainStart = index
                } else if character == "[", let parsed = parseLink(image: false) {
                    appendLink(parsed)
                    index = parsed.next
                    plainStart = index
                } else if character == "<" {
                    appendHTMLOrAutolink()
                } else if character == "#" {
                    appendTagOrLiteral()
                } else if remainder.hasPrefix("***") || remainder.hasPrefix("___") {
                    appendDelimited("***", open: "<strong><em>", close: "</em></strong>")
                } else if remainder.hasPrefix("**") || remainder.hasPrefix("__") {
                    let marker = String(remainder.prefix(2))
                    appendDelimited(marker, open: "<strong>", close: "</strong>")
                } else if remainder.hasPrefix("~~") {
                    appendDelimited("~~", open: "<del>", close: "</del>")
                } else if remainder.hasPrefix("==") {
                    appendDelimited("==", open: "<mark>", close: "</mark>")
                } else if character == "^" {
                    appendDelimited("^", open: "<sup>", close: "</sup>")
                } else if character == "~" {
                    appendDelimited("~", open: "<sub>", close: "</sub>")
                } else if character == "*" || character == "_" {
                    appendDelimited(String(character), open: "<em>", close: "</em>")
                } else {
                    output += escape(String(character))
                    advance()
                }
                plainStart = index
            }
            flushPlain()
            return output
        }

        private mutating func advance() {
            index = source.index(after: index)
        }

        private mutating func flushPlain() {
            guard plainStart < index else { return }
            output += escape(String(source[plainStart..<index]))
        }

        private mutating func appendEscape() {
            let next = source.index(after: index)
            if next < source.endIndex, source[next] == "(",
               let close = source[next...].firstIndex(of: ")") {
                let latex = String(source[source.index(after: next)..<close])
                output += "<span class=\"math-inline\">\\(" + escape(latex) + "\\)</span>"
                index = source.index(after: close)
            } else if next < source.endIndex {
                let escaped = source[next]
                output += escape(String(escaped))
                index = source.index(after: next)
                if "*_~`".contains(escaped),
                   index < source.endIndex, source[index] == escaped {
                    output += escape(String(source[index]))
                    index = source.index(after: index)
                }
            } else {
                output += "\\"
                index = next
            }
        }

        private mutating func skipComment() {
            let start = source.index(index, offsetBy: 2)
            if let close = source.range(of: "%%", range: start..<source.endIndex) {
                index = close.upperBound
            } else {
                index = source.endIndex
            }
        }

        private mutating func appendCode() {
            let count = source[index...].prefix { $0 == "`" }.count
            let marker = String(repeating: "`", count: count)
            let start = source.index(index, offsetBy: count)
            guard let close = source.range(of: marker, range: start..<source.endIndex) else {
                output += escape(marker)
                index = start
                return
            }
            var code = String(source[start..<close.lowerBound])
            if code.hasPrefix(" ") && code.hasSuffix(" ") && code.count > 1 {
                code.removeFirst()
                code.removeLast()
            }
            output += "<code>\(escapeCode(code))</code>"
            index = close.upperBound
        }

        private mutating func appendMath() {
            let start = source.index(after: index)
            guard let close = source[start...].firstIndex(of: "$"), close > start else {
                output += "$"
                advance()
                return
            }
            let latex = String(source[start..<close])
            output += "<span class=\"math-inline\">\\(" + escape(latex) + "\\)</span>"
            index = source.index(after: close)
        }

        private mutating func appendFootnoteReference() {
            guard let close = source.range(
                of: "]",
                range: source.index(index, offsetBy: 2)..<source.endIndex
            ) else {
                output += "["
                advance()
                return
            }
            let id = String(source[source.index(index, offsetBy: 2)..<close.lowerBound])
            output += "<sup class=\"footnote-ref\"><a href=\"#fn-\(escapeAttribute(id))\">\(escape(id))</a></sup>"
            index = close.upperBound
        }

        private mutating func appendWikiLink() {
            let isEmbed = source[index...].hasPrefix("![[")
            let open = isEmbed ? 3 : 2
            let start = source.index(index, offsetBy: open)
            guard let close = source.range(of: "]]", range: start..<source.endIndex) else {
                output += escape(String(source[index...].prefix(open)))
                index = start
                return
            }
            let raw = String(source[start..<close.lowerBound])
            let parts = raw.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            let target = String(parts[0])
            let label = MarkdownSyntax.wikiLabel(for: raw)
            let notePart = target.split(separator: "#", maxSplits: 1).map(String.init)
            let note = notePart.first ?? target
            var fragment = ""
            if notePart.count > 1 {
                let suffix = notePart[1]
                fragment = suffix.hasPrefix("^") ? "#block-\(slug(suffix))" : "#\(slug(suffix))"
            }
            let destination = "#note-\(slug(note))\(fragment)"
            if isEmbed {
                output += "<span class=\"embed-link\">▧ <a href=\"\(escapeAttribute(destination))\">\(escape(label))</a></span>"
            } else {
                output += "<a href=\"\(escapeAttribute(destination))\">\(escape(label))</a>"
            }
            index = close.upperBound
        }

        private struct ParsedLink {
            var label: String
            var destination: String
            var title: String?
            var next: String.Index
        }

        private func parseLink(image: Bool) -> ParsedLink? {
            let open = image ? 2 : 1
            let labelStart = source.index(index, offsetBy: open)
            guard let bracket = source[labelStart...].firstIndex(of: "]") else { return nil }
            let after = source.index(after: bracket)
            guard after < source.endIndex, source[after] == "(" else { return nil }
            let destinationStart = source.index(after: after)
            guard let close = source[destinationStart...].firstIndex(of: ")") else { return nil }

            var raw = String(source[destinationStart..<close])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            var title: String?
            if raw.hasPrefix("<"), let end = raw.firstIndex(of: ">") {
                raw = String(raw[raw.index(after: raw.startIndex)..<end])
            } else if let titleStart = raw.range(of: #"\s+[\"']"#, options: .regularExpression) {
                let tail = String(raw[titleStart.lowerBound...])
                    .trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                title = tail.isEmpty ? nil : tail
                raw = String(raw[..<titleStart.lowerBound])
            }
            return ParsedLink(
                label: String(source[labelStart..<bracket]),
                destination: raw,
                title: title,
                next: source.index(after: close)
            )
        }

        private mutating func appendLink(_ link: ParsedLink) {
            let label = MarkdownInlineHTML.render(link.label)
            guard let destination = safeLinkDestination(link.destination) else {
                // Keep the text, drop the unsafe link. This is deliberately
                // conservative for exported documents, which have no CSP.
                output += label
                return
            }
            let title = link.title.map { " title=\"\(escapeAttribute($0))\"" } ?? ""
            output += "<a href=\"\(escapeAttribute(destination))\"\(title)>\(label)</a>"
        }

        /// Exported HTML is opened in a browser, not inside the app's locked-down
        /// preview. Only give it links that cannot execute script or reach local
        /// files; keep relative paths and fragments for normal navigation.
        private func safeLinkDestination(_ raw: String) -> String? {
            MarkdownHTMLSanitizer.safeURL(raw, kind: .link)
        }

        private mutating func appendImage(_ image: ParsedLink) {
            var alt = image.label
            if let pipe = alt.lastIndex(of: "|"), Double(alt[alt.index(after: pipe)...]) != nil {
                alt = String(alt[..<pipe])
            }
            var sourceURL = image.destination
            if !sourceURL.hasPrefix("http://"), !sourceURL.hasPrefix("https://"),
               !sourceURL.hasPrefix("/"), !sourceURL.hasPrefix("images/") {
                sourceURL = "images/\(sourceURL)"
            }
            guard let safeSource = MarkdownHTMLSanitizer.safeURL(sourceURL, kind: .image) else {
                output += escape(alt)
                return
            }
            output += "<img src=\"\(escapeAttribute(safeSource))\" alt=\"\(escapeAttribute(alt))\""
            if let title = image.title {
                output += " title=\"\(escapeAttribute(title))\""
            }
            output += ">"
        }

        private mutating func appendHTMLOrAutolink() {
            guard let close = source[index...].firstIndex(of: ">") else {
                output += "&lt;"
                advance()
                return
            }
            let raw = String(source[source.index(after: index)..<close])
            if raw.hasPrefix("http://") || raw.hasPrefix("https://") || raw.hasPrefix("mailto:")
                || (raw.contains("@") && !raw.contains(" ")) {
                let destination = raw.contains("@") && !raw.hasPrefix("mailto:") ? "mailto:\(raw)" : raw
                output += "<a href=\"\(escapeAttribute(destination))\">\(escape(raw))</a>"
                index = source.index(after: close)
                return
            }

            let name = raw
                .trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
                .split(whereSeparator: { $0.isWhitespace })
                .first?
                .split(separator: "/")
                .first
                .map(String.init)?.lowercased() ?? ""
            let allowed: Set<String> = [
                "abbr", "b", "br", "cite", "code", "del", "em", "i", "ins", "kbd",
                "mark", "q", "s", "small", "span", "strong", "sub", "sup", "u", "wbr",
            ]
            if allowed.contains(name) {
                // Rebuild the tag from the allowlisted name only. Emitting the
                // raw tag preserved `on*` handlers and `style`, which execute
                // in an exported file even though scripts are blocked in-app.
                if raw.hasPrefix("/") {
                    output += "</\(name)>"
                } else {
                    output += "<\(name)>"
                }
                index = source.index(after: close)
                return
            }
            // Unsupported tags are shown as text rather than injected into the
            // exported document. This keeps `<script>` and similar tags inert.
            output += escape(String(source[index...close]))
            index = source.index(after: close)
        }

        private mutating func appendBareURL() {
            flushPlain()
            var end = index
            while end < source.endIndex {
                let character = source[end]
                if character.isWhitespace || "<>\"'".contains(character) { break }
                end = source.index(after: end)
            }
            var destination = String(source[index..<end])
            while let last = destination.last, ".,;:!?)]}".contains(last) {
                destination.removeLast()
            }
            guard !destination.isEmpty else {
                output += escape(String(source[index]))
                advance()
                plainStart = index
                return
            }
            output += "<a href=\"\(escapeAttribute(destination))\">\(escape(destination))</a>"
            index = source.index(index, offsetBy: destination.count)
            plainStart = index
        }

        private mutating func appendTagOrLiteral() {
            let next = source.index(after: index)
            let previous = index == source.startIndex
                ? nil
                : source[source.index(before: index)]
            let atBoundary = previous == nil
                || previous?.isWhitespace == true
                || "([{\"'“”".contains(previous!)
            guard next < source.endIndex, source[next].isLetter, atBoundary else {
                output += "#"
                advance()
                return
            }
            var end = next
            while end < source.endIndex,
                  source[end].isLetter || source[end].isNumber
                    || source[end] == "_" || source[end] == "/" || source[end] == "-" {
                end = source.index(after: end)
            }
            let tag = String(source[next..<end])
            output += "<span class=\"tag\">#\(escape(tag))</span>"
            index = end
        }

        private mutating func appendDelimited(_ marker: String, open: String, close: String) {
            let start = source.index(index, offsetBy: marker.count)
            guard let end = source.range(of: marker, range: start..<source.endIndex),
                  end.lowerBound > start else {
                output += escape(marker)
                index = start
                return
            }
            let inner = String(source[start..<end.lowerBound])
            if (marker == "^" || marker == "~"), inner.contains("\n") || inner.hasPrefix(" ") {
                output += escape(marker)
                index = start
                return
            }
            output += open + MarkdownInlineHTML.render(inner) + close
            index = end.upperBound
        }

        private func escapeCode(_ text: String) -> String {
            text
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        }

        private func escape(_ text: String) -> String {
            var result = text.replacingOccurrences(
                of: #"&(?!(?:#\d+|#x[0-9A-Fa-f]+|[A-Za-z][A-Za-z0-9]+);)"#,
                with: "&amp;",
                options: .regularExpression
            )
            result = result.replacingOccurrences(of: "<", with: "&lt;")
            result = result.replacingOccurrences(of: ">", with: "&gt;")
            return result
        }

        private func escapeAttribute(_ text: String) -> String {
            // Escape `&` unconditionally: preserving entity-like sequences in
            // an attribute lets a browser decode them back into a scheme.
            text
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        }

        private func slug(_ text: String) -> String {
            MarkdownSyntax.slug(MarkdownSyntax.plainInline(text))
        }
    }
}

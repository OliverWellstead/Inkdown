import Foundation

/// Maps a caret position in rendered inline markdown back to the source.
///
/// The preview hides inline markers (`**`, backticks, link destinations, …)
/// and draws inline math as an attachment. A caret offset counted in the
/// rendered text therefore drifts earlier through formatted spans unless it is
/// translated back to the markdown the editor edits.
public struct MarkdownInlineMap: Sendable {
    /// Number of UTF-16 units in the rendered inline text.
    public let displayLength: Int
    /// Source offset for every caret position from 0 through `displayLength`.
    private let offsets: [Int]

    public init(source: String) {
        let text = source as NSString
        var builder = Builder(text: text)
        builder.appendInline(NSRange(location: 0, length: text.length), depth: 0)
        var offsets = builder.offsets
        if !offsets.isEmpty {
            offsets[offsets.count - 1] = text.length
        }
        self.offsets = offsets
        displayLength = builder.displayLength
    }

    /// The markdown offset for a caret at `displayOffset` in the rendered text.
    public func sourceOffset(forDisplayOffset displayOffset: Int) -> Int {
        guard !offsets.isEmpty else { return 0 }
        let index = min(max(0, displayOffset), offsets.count - 1)
        return offsets[index]
    }

    /// Walks the same inline grammar the preview renders: marker pairs are
    /// hidden, code and link labels stay visible, math collapses to one unit.
    private struct Builder {
        let text: NSString
        /// `offsets[displayLength]` is the source caret position at the current
        /// point in the rendered text.
        var offsets: [Int] = [0]
        var displayLength = 0

        mutating func appendInline(_ range: NSRange, depth: Int) {
            guard range.length > 0 else { return }
            guard depth < 12 else {
                appendPlain(range)
                return
            }

            var index = range.location
            let end = NSMaxRange(range)
            var plainStart = index

            while index < end {
                let scalar = text.character(at: index)
                guard Self.markers.contains(scalar) else {
                    index += 1
                    continue
                }

                if plainStart < index {
                    appendPlain(NSRange(location: plainStart, length: index - plainStart))
                }

                // Obsidian comments disappear from the preview.
                if scalar == Self.percent,
                   index + 1 < end, text.character(at: index + 1) == Self.percent,
                   let close = find("%%", from: index + 2, to: end) {
                    index = close + 2
                    plainStart = index
                    continue
                }

                // Escape: the marker itself is hidden, the escaped character stays.
                if scalar == Self.backslash {
                    if index + 1 < end, text.character(at: index + 1) == Self.openParen,
                       let close = find(")", from: index + 2, to: end) {
                        appendMath(start: index, close: close)
                        index = close + 1
                    } else if index + 1 < end {
                        let sequence = text.rangeOfComposedCharacterSequence(at: index + 1)
                        let length = min(NSMaxRange(sequence), end) - (index + 1)
                        let escapedScalar = text.character(at: index + 1)
                        appendPlain(NSRange(location: index + 1, length: length))
                        index = index + 1 + length
                        if index < end, text.character(at: index) == escapedScalar,
                           escapedScalar == Self.asterisk || escapedScalar == Self.underscore
                            || escapedScalar == Self.tilde || escapedScalar == Self.backtick {
                            appendPlain(NSRange(location: index, length: 1))
                            index += 1
                        }
                    } else {
                        appendPlain(NSRange(location: index, length: 1))
                        index += 1
                    }
                    plainStart = index
                    continue
                }

                // Code span: backticks are hidden, the code stays visible.
                if scalar == Self.backtick {
                    var tickCount = 0
                    while index + tickCount < end,
                          text.character(at: index + tickCount) == Self.backtick {
                        tickCount += 1
                    }
                    let marker = String(repeating: "`", count: tickCount)
                    if let close = find(marker, from: index + tickCount, to: end),
                       close > index + tickCount {
                        appendPlain(NSRange(location: index + tickCount, length: close - index - tickCount))
                        index = close + tickCount
                        plainStart = index
                        continue
                    }
                }

                // Inline math: one attachment replaces `$…$`.
                if scalar == Self.dollar,
                   let close = find("$", from: index + 1, to: end),
                   close > index + 1 {
                    appendMath(start: index, close: close)
                    index = close + 1
                    plainStart = index
                    continue
                }

                // Footnote reference: `[^id]` displays just the id.
                if scalar == Self.openBracket, index + 1 < end,
                   text.character(at: index + 1) == Self.caret,
                   let close = find("]", from: index + 2, to: end) {
                    appendPlain(NSRange(location: index + 2, length: close - index - 2))
                    index = close + 1
                    plainStart = index
                    continue
                }

                // Wiki link or embed.
                if scalar == Self.bang, index + 2 < end,
                   text.character(at: index + 1) == Self.openBracket,
                   text.character(at: index + 2) == Self.openBracket,
                   let close = find("]]", from: index + 3, to: end) {
                    appendWiki(rawRange: NSRange(location: index + 3, length: close - index - 3))
                    index = close + 2
                    plainStart = index
                    continue
                }
                if scalar == Self.openBracket, index + 1 < end,
                   text.character(at: index + 1) == Self.openBracket,
                   let close = find("]]", from: index + 2, to: end) {
                    appendWiki(rawRange: NSRange(location: index + 2, length: close - index - 2))
                    index = close + 2
                    plainStart = index
                    continue
                }

                // Autolinks and inline HTML tags.
                if scalar == Self.lessThan, let close = find(">", from: index + 1, to: end) {
                    let raw = text.substring(with: NSRange(location: index + 1, length: close - index - 1))
                    if raw.hasPrefix("http://") || raw.hasPrefix("https://")
                        || raw.hasPrefix("mailto:") || (raw.contains("@") && !raw.contains(" ")) {
                        appendPlain(NSRange(location: index + 1, length: close - index - 1))
                        index = close + 1
                        plainStart = index
                        continue
                    }
                    if raw.lowercased().hasPrefix("br") {
                        appendGenerated("\n", sourceAt: close + 1)
                        index = close + 1
                        plainStart = index
                        continue
                    }
                    let tagName = raw
                        .trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
                        .split(whereSeparator: { $0.isWhitespace })
                        .first?
                        .split(separator: "/")
                        .first
                        .map(String.init)?.lowercased() ?? ""
                    let paired: Set<String> = ["u", "ins", "mark", "sup", "sub", "kbd", "s", "del", "small", "abbr"]
                    if paired.contains(tagName), !raw.hasSuffix("/") {
                        let contentStart = close + 1
                        if let closing = find("</\(tagName)>", from: contentStart, to: end) {
                            appendInline(
                                NSRange(location: contentStart, length: closing - contentStart),
                                depth: depth + 1
                            )
                            index = closing + tagName.count + 3
                            plainStart = index
                            continue
                        }
                    }
                    index = close + 1
                    plainStart = index
                    continue
                }

                if scalar == Self.bang, index + 1 < end, text.character(at: index + 1) == Self.openBracket,
                   let parsed = parseLink(from: index, image: true, end: end) {
                    appendInline(parsed.label, depth: depth + 1)
                    index = parsed.next
                    plainStart = index
                    continue
                }

                if scalar == Self.openBracket,
                   let parsed = parseLink(from: index, image: false, end: end) {
                    appendInline(parsed.label, depth: depth + 1)
                    index = parsed.next
                    plainStart = index
                    continue
                }

                // Bold + italic
                if hasPrefix("***", at: index, end: end) || hasPrefix("___", at: index, end: end) {
                    let marker = text.substring(with: NSRange(location: index, length: 3))
                    if let close = find(marker, from: index + 3, to: end), close > index + 3 {
                        appendInline(
                            NSRange(location: index + 3, length: close - index - 3),
                            depth: depth + 1
                        )
                        index = close + 3
                        plainStart = index
                        continue
                    }
                }

                // Bold
                if hasPrefix("**", at: index, end: end) || hasPrefix("__", at: index, end: end) {
                    let marker = text.substring(with: NSRange(location: index, length: 2))
                    if let close = find(marker, from: index + 2, to: end), close > index + 2 {
                        appendInline(
                            NSRange(location: index + 2, length: close - index - 2),
                            depth: depth + 1
                        )
                        index = close + 2
                        plainStart = index
                        continue
                    }
                }

                // Strikethrough
                if hasPrefix("~~", at: index, end: end) {
                    if let close = find("~~", from: index + 2, to: end), close > index + 2 {
                        appendInline(
                            NSRange(location: index + 2, length: close - index - 2),
                            depth: depth + 1
                        )
                        index = close + 2
                        plainStart = index
                        continue
                    }
                }

                // Highlight
                if hasPrefix("==", at: index, end: end) {
                    if let close = find("==", from: index + 2, to: end), close > index + 2 {
                        appendInline(
                            NSRange(location: index + 2, length: close - index - 2),
                            depth: depth + 1
                        )
                        index = close + 2
                        plainStart = index
                        continue
                    }
                }

                // Superscript and subscript
                if scalar == Self.caret || scalar == Self.tilde {
                    let marker = scalar == Self.caret ? "^" : "~"
                    if let close = find(marker, from: index + 1, to: end), close > index + 1 {
                        appendInline(
                            NSRange(location: index + 1, length: close - index - 1),
                            depth: depth + 1
                        )
                        index = close + 1
                        plainStart = index
                        continue
                    }
                }

                // Italic
                if scalar == Self.asterisk || scalar == Self.underscore {
                    let marker = text.substring(with: NSRange(location: index, length: 1))
                    if let close = find(marker, from: index + 1, to: end), close > index + 1 {
                        appendInline(
                            NSRange(location: index + 1, length: close - index - 1),
                            depth: depth + 1
                        )
                        index = close + 1
                        plainStart = index
                        continue
                    }
                }

                // A marker without a partner renders literally.
                appendPlain(NSRange(location: index, length: 1))
                index += 1
                plainStart = index
            }

            if plainStart < end {
                appendPlain(NSRange(location: plainStart, length: end - plainStart))
            }
        }

        /// Visible text maps one-to-one onto its source, so each rendered unit
        /// advances the source by one.
        mutating func appendPlain(_ range: NSRange) {
            guard range.length > 0 else { return }
            offsets[displayLength] = range.location
            for offset in 0..<range.length {
                offsets.append(range.location + offset + 1)
            }
            displayLength += range.length
        }

        /// `$latex$` becomes a single attachment in the rendered string.
        mutating func appendMath(start: Int, close: Int) {
            offsets[displayLength] = start
            offsets.append(close + 1)
            displayLength += 1
        }

        mutating func appendGenerated(_ string: String, sourceAt sourceOffset: Int) {
            offsets[displayLength] = sourceOffset
            for _ in string.utf16 {
                offsets.append(sourceOffset)
                displayLength += 1
            }
        }

        mutating func appendWiki(rawRange: NSRange) {
            let raw = text.substring(with: rawRange)
            let parts = raw.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            if parts.count > 1 {
                let noteLength = (String(parts[0]) as NSString).length
                let alias = String(parts[1])
                appendPlain(NSRange(
                    location: rawRange.location + noteLength + 1,
                    length: (alias as NSString).length
                ))
                return
            }
            let target = String(parts[0])
            guard let hash = target.firstIndex(of: "#") else {
                appendPlain(rawRange)
                return
            }
            let note = String(target[..<hash])
            let fragment = String(target[target.index(after: hash)...])
            let noteLength = (note as NSString).length
            appendPlain(NSRange(location: rawRange.location, length: noteLength))
            if !fragment.hasPrefix("^") {
                let fragmentStart = rawRange.location + noteLength + 1
                appendGenerated(" › ", sourceAt: fragmentStart)
                appendPlain(NSRange(
                    location: fragmentStart,
                    length: (fragment as NSString).length
                ))
            }
        }

        private func parseLink(
            from index: Int,
            image: Bool,
            end: Int
        ) -> (label: NSRange, next: Int)? {
            let labelStart = index + (image ? 2 : 1)
            guard labelStart < end,
                  let closeBracket = find("]", from: labelStart, to: end) else { return nil }
            let afterBracket = closeBracket + 1
            guard afterBracket < end, text.character(at: afterBracket) == Self.openParen,
                  let closeParen = find(")", from: afterBracket + 1, to: end) else { return nil }
            return (NSRange(location: labelStart, length: closeBracket - labelStart), closeParen + 1)
        }

        private func find(_ needle: String, from start: Int, to end: Int) -> Int? {
            guard start <= end, end <= text.length else { return nil }
            let range = text.range(
                of: needle,
                options: [],
                range: NSRange(location: start, length: end - start)
            )
            return range.location == NSNotFound ? nil : range.location
        }

        private func hasPrefix(_ prefix: String, at index: Int, end: Int) -> Bool {
            let length = (prefix as NSString).length
            guard index + length <= end else { return false }
            return text.substring(with: NSRange(location: index, length: length)) == prefix
        }

        private static let markers = Set("\\`$*_~^=[]!<#%".utf16)
        private static let backslash: unichar = 0x5C
        private static let backtick: unichar = 0x60
        private static let dollar: unichar = 0x24
        private static let bang: unichar = 0x21
        private static let openBracket: unichar = 0x5B
        private static let openParen: unichar = 0x28
        private static let asterisk: unichar = 0x2A
        private static let underscore: unichar = 0x5F
        private static let caret: unichar = 0x5E
        private static let tilde: unichar = 0x7E
        private static let lessThan: unichar = 0x3C
        private static let percent: unichar = 0x25
    }
}

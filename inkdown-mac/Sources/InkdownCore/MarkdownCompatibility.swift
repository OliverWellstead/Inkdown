import Foundation

// MARK: - Tables

public enum MarkdownTableAlignment: String, Equatable, Sendable {
    case none
    case left
    case center
    case right
}

// MARK: - Embeds

public enum MarkdownEmbedKind: String, Equatable, Sendable {
    case image
    case pdf
    case audio
    case video
    case note
    case file
}

/// An Obsidian-style `![[…]]` embed. The raw reference is retained so the
/// editor can keep editing the original Markdown while the preview decides
/// whether to show a note, an image, a PDF, or a media player.
public struct MarkdownEmbed: Equatable, Sendable {
    public var raw: String
    public var target: String
    public var fragment: String?
    public var label: String?
    public var kind: MarkdownEmbedKind
    public var width: Double?
    public var height: Double?
    public var page: Int?

    public init(
        raw: String,
        target: String,
        fragment: String? = nil,
        label: String? = nil,
        kind: MarkdownEmbedKind,
        width: Double? = nil,
        height: Double? = nil,
        page: Int? = nil
    ) {
        self.raw = raw
        self.target = target
        self.fragment = fragment
        self.label = label
        self.kind = kind
        self.width = width
        self.height = height
        self.page = page
    }

    public var fileExtension: String {
        (target as NSString).pathExtension.lowercased()
    }

    public var heading: String? {
        guard kind == .note, let fragment, !fragment.hasPrefix("^"),
              !fragment.contains("=") else { return nil }
        return fragment
    }

    public var blockID: String? {
        guard kind == .note, let fragment, fragment.hasPrefix("^") else { return nil }
        return String(fragment.dropFirst())
    }

    public var displayTitle: String {
        if let label, !label.isEmpty { return label }
        if let heading { return "\(target) › \(heading)" }
        return target
    }

    /// Parses the contents of `![[…]]`, including Obsidian's sizing suffix.
    public static func parse(_ reference: String) -> MarkdownEmbed? {
        let raw = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }

        var body = raw
        var label: String?
        var width: Double?
        var height: Double?

        if let pipe = body.lastIndex(of: "|") {
            let suffix = String(body[body.index(after: pipe)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let dimensions = parseDimensions(suffix) {
                width = dimensions.width
                height = dimensions.height
                body = String(body[..<pipe])
            } else {
                label = suffix.isEmpty ? nil : suffix
                body = String(body[..<pipe])
            }
        }

        var target = body
        var fragment: String?
        if let hash = body.firstIndex(of: "#") {
            target = String(body[..<hash]).trimmingCharacters(in: .whitespacesAndNewlines)
            fragment = String(body[body.index(after: hash)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !target.isEmpty else { return nil }

        let ext = (target as NSString).pathExtension.lowercased()
        let kind: MarkdownEmbedKind
        switch ext {
        case "png", "jpg", "jpeg", "gif", "heic", "tiff", "webp", "svg", "bmp", "avif":
            kind = .image
        case "pdf":
            kind = .pdf
        case "mp3", "wav", "m4a", "aac", "flac", "ogg", "aiff":
            kind = .audio
        case "mp4", "mov", "m4v", "webm", "avi", "mkv":
            kind = .video
        default:
            kind = ext.isEmpty ? .note : .file
        }

        var page: Int?
        if let fragment {
            for component in fragment.split(separator: "&") {
                let pair = component.split(separator: "=", maxSplits: 1).map(String.init)
                guard pair.count == 2 else { continue }
                switch pair[0].lowercased() {
                case "page": page = Int(pair[1])
                case "width": width = Double(pair[1]) ?? width
                case "height": height = Double(pair[1]) ?? height
                default: break
                }
            }
        }

        return MarkdownEmbed(
            raw: raw,
            target: target,
            fragment: fragment,
            label: label,
            kind: kind,
            width: width,
            height: height,
            page: page
        )
    }

    private static func parseDimensions(_ value: String) -> (width: Double?, height: Double?)? {
        let parts = value.lowercased().split(separator: "x", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2 else { return nil }
        guard let width = Double(parts[0]), width > 0 else { return nil }
        if parts.count == 1 {
            return (width, nil)
        }
        guard let height = Double(parts[1]), height > 0 else { return nil }
        return (width, height)
    }
}

// MARK: - Headings

public struct MarkdownHeading: Identifiable, Equatable, Sendable {
    public var id: String
    public var level: Int
    public var title: String
    public var sourceOffset: Int

    public init(id: String, level: Int, title: String, sourceOffset: Int = 0) {
        self.id = id
        self.level = level
        self.title = title
        self.sourceOffset = sourceOffset
    }
}

// MARK: - Reference links and comments

public struct MarkdownReferenceDefinition: Equatable, Sendable {
    public var destination: String
    public var title: String?

    public init(destination: String, title: String? = nil) {
        self.destination = destination
        self.title = title
    }
}

public enum MarkdownSyntax {
    /// Obsidian hides trailing `^block-id` markers in reading mode.
    public static func removingBlockIdentifiers(from source: String) -> String {
        source.replacingOccurrences(
            of: #"(?m)[ \t]+\^[A-Za-z0-9-]+[ \t]*$"#,
            with: "",
            options: [.regularExpression]
        )
    }

    private struct CommentMarker: Hashable {
        let line: Int
        let column: Int
    }

    /// Removes Obsidian `%%…%%` comments while preserving code blocks and
    /// inline code. Only markers that belong to a complete pair are treated as
    /// comments; a lone `%%` stays literal instead of hiding the rest of the
    /// note. Newlines are retained so source offsets stay stable.
    public static func removingComments(from source: String) -> String {
        let lines = source.components(separatedBy: "\n")
        let markers = commentMarkers(in: lines)
        guard !markers.isEmpty else { return source }

        var output = ""
        var inFence = false
        var fenceMarker = ""
        var inComment = false

        for (lineIndex, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !inFence,
               trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence = true
                fenceMarker = String(trimmed.prefix(3))
                output += line + "\n"
                continue
            }
            if inFence {
                output += line + "\n"
                if trimmed.hasPrefix(fenceMarker) {
                    inFence = false
                    fenceMarker = ""
                }
                continue
            }

            let characters = Array(line)
            var kept = ""
            var column = 0
            var inCode = false
            while column < characters.count {
                if characters[column] == "`" {
                    inCode.toggle()
                    if !inComment { kept.append(characters[column]) }
                    column += 1
                    continue
                }
                if !inCode, column + 1 < characters.count,
                   characters[column] == "%", characters[column + 1] == "%",
                   markers.contains(CommentMarker(line: lineIndex, column: column)) {
                    inComment.toggle()
                    column += 2
                    continue
                }
                if !inComment {
                    kept.append(characters[column])
                }
                column += 1
            }
            output += kept + "\n"
        }

        if output.hasSuffix("\n") {
            output.removeLast()
        }
        return output
    }

    /// Collects `%%` markers outside fenced and inline code, then keeps only
    /// the markers that form complete pairs. The sequence is deliberately
    /// paired in reading order: an unmatched final opener remains literal.
    private static func commentMarkers(in lines: [String]) -> Set<CommentMarker> {
        var markers: [CommentMarker] = []
        var inFence = false
        var fenceMarker = ""
        for (lineIndex, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !inFence,
               trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence = true
                fenceMarker = String(trimmed.prefix(3))
                continue
            }
            if inFence {
                if trimmed.hasPrefix(fenceMarker) {
                    inFence = false
                    fenceMarker = ""
                }
                continue
            }
            let characters = Array(line)
            var column = 0
            var inCode = false
            while column + 1 < characters.count {
                if characters[column] == "`" {
                    inCode.toggle()
                    column += 1
                    continue
                }
                if !inCode, characters[column] == "%", characters[column + 1] == "%" {
                    markers.append(CommentMarker(line: lineIndex, column: column))
                    column += 2
                    continue
                }
                column += 1
            }
        }
        var complete = Set<CommentMarker>()
        var index = 0
        while index + 1 < markers.count {
            complete.insert(markers[index])
            complete.insert(markers[index + 1])
            index += 2
        }
        return complete
    }

    /// Pulls reference-style link definitions out of the source. The returned
    /// source no longer contains the definition lines, matching Markdown
    /// preview semantics.
        public static func extractingReferenceDefinitions(
        from source: String
    ) -> (source: String, definitions: [String: MarkdownReferenceDefinition]) {
        let pattern = #"^[ \t]{0,3}\[([^\]\^][^\]]*)\]:[ \t]*(\S+)(?:[ \t]+["'(](.*?)["')])?[ \t]*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return (source, [: ])
        }
        var definitions: [String: MarkdownReferenceDefinition] = [:]
        var output: [String] = []
        var inFence = false
        var fenceMarker = ""
        for line in source.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let marker = String(trimmed.prefix(3))
                if inFence, marker == fenceMarker {
                    inFence = false
                    fenceMarker = ""
                } else if !inFence {
                    inFence = true
                    fenceMarker = marker
                }
                output.append(line)
                continue
            }
            if !inFence {
                let nsLine = line as NSString
                let range = NSRange(location: 0, length: nsLine.length)
                if let match = regex.firstMatch(in: line, range: range),
                   match.numberOfRanges >= 3,
                   let labelRange = Range(match.range(at: 1), in: line),
                   let destinationRange = Range(match.range(at: 2), in: line) {
                    let label = String(line[labelRange])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .lowercased()
                    let destination = String(line[destinationRange])
                        .trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
                    var title: String?
                    if match.range(at: 3).location != NSNotFound,
                       let titleRange = Range(match.range(at: 3), in: line) {
                        title = String(line[titleRange])
                    }
                    definitions[label] = MarkdownReferenceDefinition(
                        destination: destination,
                        title: title
                    )
                    continue
                }
            }
            output.append(line)
        }
        return (output.joined(separator: "\n"), definitions)
    }

    /// Expands `[label][id]` and `[id]` references into inline links so every
    /// renderer can handle them through one path.
    public static func expandingReferenceLinks(
        in source: String,
        definitions: [String: MarkdownReferenceDefinition]
    ) -> String {
        guard !definitions.isEmpty else { return source }
        // Code spans and fenced blocks are literal text, not references.
        let protected = protectingCode(in: source)
        var text = protected.source

        let fullPattern = #"(?<!\\)(!?)\[([^\]]+)\]\[([^\]]*)\]"#
        if let regex = try? NSRegularExpression(pattern: fullPattern) {
            let nsText = text as NSString
            var output = ""
            var cursor = 0
            for match in regex.matches(in: text, range: NSRange(location: 0, length: nsText.length)) {
                output += nsText.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                let label = nsText.substring(with: match.range(at: 2))
                let id = nsText.substring(with: match.range(at: 3))
                let key = (id.isEmpty ? label : id).lowercased()
                if let definition = definitions[key] {
                    let title = definition.title.map { " \"\($0)\"" } ?? ""
                    output += "\(nsText.substring(with: match.range(at: 1)))[\(label)](\(definition.destination)\(title))"
                } else {
                    output += nsText.substring(with: match.range)
                }
                cursor = match.range.location + match.range.length
            }
            if cursor < nsText.length {
                output += nsText.substring(from: cursor)
            }
            text = output
        }

        let shortcutPattern = #"(?<![!\\\[])\[([^\]\n]+)\](?![(\[])"#
        if let regex = try? NSRegularExpression(pattern: shortcutPattern) {
            let nsText = text as NSString
            var output = ""
            var cursor = 0
            for match in regex.matches(in: text, range: NSRange(location: 0, length: nsText.length)) {
                output += nsText.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                let label = nsText.substring(with: match.range(at: 1))
                let key = label.lowercased()
                if let definition = definitions[key] {
                    let title = definition.title.map { " \"\($0)\"" } ?? ""
                    output += "[\(label)](\(definition.destination)\(title))"
                } else {
                    output += nsText.substring(with: match.range)
                }
                cursor = match.range.location + match.range.length
            }
            if cursor < nsText.length {
                output += nsText.substring(from: cursor)
            }
            text = output
        }
        return restoreProtectedCode(in: text, values: protected.values)
    }

    private static func protectingCode(in source: String) -> (source: String, values: [String]) {
        var values: [String] = []
        func placeholder(_ index: Int) -> String {
            "\u{E000}code\(index)\u{E001}"
        }
        let lines = source.components(separatedBy: "\n")
        var output: [String] = []
        var index = 0
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let marker = String(trimmed.prefix(3))
                var end = index + 1
                while end < lines.count {
                    if lines[end].trimmingCharacters(in: .whitespaces).hasPrefix(marker) {
                        end += 1
                        break
                    }
                    end += 1
                }
                let slot = values.count
                values.append(lines[index..<end].joined(separator: "\n"))
                output.append(placeholder(slot))
                index = end
            } else {
                output.append(protectingInlineCode(in: line, values: &values))
                index += 1
            }
        }
        return (output.joined(separator: "\n"), values)
    }

    private static func protectingInlineCode(in line: String, values: inout [String]) -> String {
        let characters = Array(line)
        var output = ""
        var index = 0
        while index < characters.count {
            guard characters[index] == "`" else {
                output.append(characters[index])
                index += 1
                continue
            }
            var runEnd = index
            while runEnd < characters.count, characters[runEnd] == "`" { runEnd += 1 }
            let runLength = runEnd - index
            var closing = runEnd
            var found: Int?
            while closing < characters.count {
                guard characters[closing] == "`" else {
                    closing += 1
                    continue
                }
                var closeEnd = closing
                while closeEnd < characters.count, characters[closeEnd] == "`" { closeEnd += 1 }
                if closeEnd - closing == runLength {
                    found = closeEnd
                    break
                }
                closing = closeEnd
            }
            if let found {
                let original = String(characters[index..<found])
                values.append(original)
                output += "\u{E000}code\(values.count - 1)\u{E001}"
                index = found
            } else {
                output += String(characters[index..<runEnd])
                index = runEnd
            }
        }
        return output
    }

    private static func restoreProtectedCode(in source: String, values: [String]) -> String {
        guard !values.isEmpty else { return source }
        var output = source
        for (index, value) in values.enumerated() {
            output = output.replacingOccurrences(
                of: "\u{E000}code\(index)\u{E001}",
                with: value
            )
        }
        return output
    }

    public static func decodeEntities(in source: String) -> String {
        guard source.contains("&") else { return source }
        let pattern = #"&(#x[0-9A-Fa-f]+|#[0-9]+|[A-Za-z][A-Za-z0-9]+);"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return source }
        let nsSource = source as NSString
        var output = ""
        var cursor = 0
        for match in regex.matches(in: source, range: NSRange(location: 0, length: nsSource.length)) {
            output += nsSource.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let token = nsSource.substring(with: match.range(at: 1))
            output += decodeEntity(token)
            cursor = match.range.location + match.range.length
        }
        if cursor < nsSource.length {
            output += nsSource.substring(from: cursor)
        }
        return output
    }

    private static func decodeEntity(_ token: String) -> String {
        if token.hasPrefix("#x") || token.hasPrefix("#X") {
            guard let value = UInt32(token.dropFirst(2), radix: 16),
                  let scalar = Unicode.Scalar(value) else { return "&\(token);" }
            return String(Character(scalar))
        }
        if token.hasPrefix("#") {
            guard let value = UInt32(token.dropFirst()),
                  let scalar = Unicode.Scalar(value) else { return "&\(token);" }
            return String(Character(scalar))
        }
        let named: [String: String] = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'",
            "nbsp": "\u{00A0}", "copy": "©", "reg": "®", "trade": "™",
            "mdash": "—", "ndash": "–", "hellip": "…", "times": "×",
            "divide": "÷", "plusmn": "±", "ne": "≠", "le": "≤", "ge": "≥",
            "larr": "←", "rarr": "→", "uarr": "↑", "darr": "↓",
            "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ",
            "pi": "π", "sigma": "σ", "omega": "ω", "infin": "∞",
        ]
        return named[token.lowercased()] ?? "&\(token);"
    }

    /// A slug suitable for duplicate-safe heading anchors.
    public static func slug(_ title: String) -> String {
        let folded = title
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_ ")
        let scalars = folded.unicodeScalars.map { allowed.contains($0) ? Character(String($0)) : "-" }
        let collapsed = String(scalars)
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "-+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            .lowercased()
        return collapsed.isEmpty ? "section" : collapsed
    }

    /// Extracts headings in reading order and gives duplicate headings stable,
    /// unique anchors.
    public static func headings(in source: String) -> [MarkdownHeading] {
        let cleaned = removingComments(from: source)
        var seen: [String: Int] = [:]
        var result: [MarkdownHeading] = []
        var offset = 0
        var inFence = false
        var fenceMarker = ""
        for line in cleaned.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let marker = String(trimmed.prefix(3))
                if inFence, marker == fenceMarker {
                    inFence = false
                    fenceMarker = ""
                } else if !inFence {
                    inFence = true
                    fenceMarker = marker
                }
                offset += line.utf16.count + 1
                continue
            }
            if !inFence,
               let level = headingLevel(trimmed) {
                let start = trimmed.index(trimmed.startIndex, offsetBy: level)
                let title = cleanedHeadingText(String(trimmed[start...]))
                if !title.isEmpty {
                    let displayTitle = plainInline(title)
                    let base = slug(displayTitle)
                    let count = seen[base, default: 0]
                    seen[base] = count + 1
                    let id = count == 0 ? base : "\(base)-\(count)"
                    result.append(MarkdownHeading(
                        id: id,
                        level: level,
                        title: displayTitle,
                        sourceOffset: offset
                    ))
                }
            }
            offset += line.utf16.count + 1
        }
        return result
    }

    /// Removes an optional closing ATX sequence, but keeps meaningful hashes
    /// such as the language names in “C#” and “F#”. CommonMark only treats a
    /// trailing run as closing when whitespace separates it from the text.
    static func cleanedHeadingText(_ raw: String) -> String {
        var text = raw
        if let range = text.range(of: #"\s+#+\s*$"#, options: .regularExpression) {
            text.removeSubrange(range)
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    private static func headingLevel(_ line: String) -> Int? {
        var level = 0
        for character in line {
            if character == "#" { level += 1 } else { break }
        }
        guard (1...6).contains(level) else { return nil }
        let remainder = line.dropFirst(level)
        guard remainder.first?.isWhitespace == true else { return nil }
        return level
    }

    /// The URL/path part of a Markdown link or image, excluding an optional
    /// angle-bracket wrapper and quoted title.
    public static func destination(from source: String) -> String {
        var path = source.trimmingCharacters(in: .whitespacesAndNewlines)
        if path.hasPrefix("<"), let close = path.firstIndex(of: ">") {
            path = String(path[path.index(after: path.startIndex)..<close])
        } else if let titleStart = path.range(of: #"\s+["']"#, options: .regularExpression) {
            path = String(path[..<titleStart.lowerBound])
        }
        return path
    }

    /// Visible label for a wiki link, including Obsidian's `|alias` and
    /// heading/block suffixes.
    public static func wikiLabel(for raw: String) -> String {
        let parts = raw.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        if parts.count > 1 {
            return String(parts[1])
        }
        let target = String(parts[0])
        if let hash = target.firstIndex(of: "#") {
            let note = String(target[..<hash])
            let fragment = String(target[target.index(after: hash)...])
            return fragment.hasPrefix("^") ? note : "\(note) › \(fragment)"
        }
        return target
    }

    /// Removes inline Markdown markers for titles, previews, and search.
    /// Code spans, math, and backslash escapes are protected before marker
    /// stripping, so `$x^2$` stays `x^2` and `\\*literal\\*` stays literal.
    public static func plainInline(_ source: String) -> String {
        var text = removingComments(from: source)
        if let regex = try? NSRegularExpression(
            pattern: #"!?\[\[([^\]|#]+)(?:#([^\]|]+))?(?:\|([^\]]+))?\]\]"#
        ) {
            let nsText = text as NSString
            var output = ""
            var cursor = 0
            for match in regex.matches(in: text, range: NSRange(location: 0, length: nsText.length)) {
                output += nsText.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                let target = nsText.substring(with: match.range(at: 1))
                let fragment = match.range(at: 2).location == NSNotFound
                    ? nil
                    : nsText.substring(with: match.range(at: 2))
                let alias = match.range(at: 3).location == NSNotFound
                    ? nil
                    : nsText.substring(with: match.range(at: 3))
                if let alias, !alias.isEmpty {
                    output += alias
                } else if let fragment, !fragment.hasPrefix("^") {
                    output += "\(target) › \(fragment)"
                } else {
                    output += target
                }
                cursor = match.range.location + match.range.length
            }
            if cursor < nsText.length {
                output += nsText.substring(from: cursor)
            }
            text = output
        }

        // Replace protected runs with tokens that survive the regex passes.
        var protected: [String] = []
        func token(_ value: String) -> String {
            protected.append(value)
            return "\u{E000}\(protected.count - 1)\u{E001}"
        }
        var masked = ""
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character == "`" {
                let contentStart = text.index(after: index)
                if let close = text[contentStart...].firstIndex(of: "`") {
                    masked += token(String(text[contentStart..<close]))
                    index = text.index(after: close)
                    continue
                }
            }
            if character == "$" {
                let isDisplay = text[index...].hasPrefix("$$")
                let contentStart = text.index(index, offsetBy: isDisplay ? 2 : 1)
                let delimiter = isDisplay ? "$$" : "$"
                if contentStart <= text.endIndex,
                   let close = text[contentStart...].range(of: delimiter) {
                    masked += token(String(text[contentStart..<close.lowerBound]))
                    index = close.upperBound
                    continue
                }
            }
            if character == "\\", text.index(after: index) < text.endIndex {
                let next = text.index(after: index)
                masked += token(String(text[next]))
                index = text.index(after: next)
                continue
            }
            masked.append(character)
            index = text.index(after: index)
        }
        text = masked

        text = text.replacingOccurrences(
            of: #"!\[([^\]]*)\]\([^)]*\)"#,
            with: "$1",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: #"\[([^\]]+)\]\([^)]*\)"#,
            with: "$1",
            options: .regularExpression
        )
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"[`*_~^=]"#, with: "", options: .regularExpression)

        if !protected.isEmpty,
           let restore = try? NSRegularExpression(pattern: "\u{E000}(\\d+)\u{E001}") {
            let nsText = text as NSString
            var output = ""
            var cursor = 0
            for match in restore.matches(in: text, range: NSRange(location: 0, length: nsText.length)) {
                output += nsText.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                let rawIndex = nsText.substring(with: match.range(at: 1))
                if let valueIndex = Int(rawIndex), protected.indices.contains(valueIndex) {
                    output += protected[valueIndex]
                }
                cursor = match.range.location + match.range.length
            }
            if cursor < nsText.length {
                output += nsText.substring(from: cursor)
            }
            text = output
        }

        return decodeEntities(in: text)
    }
}

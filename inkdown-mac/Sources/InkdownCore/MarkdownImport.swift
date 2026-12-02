import Foundation

/// Frontmatter extracted while importing a Markdown file. The body is returned
/// without the YAML block because the canvas document stores properties
/// separately and the exporter writes them back in front of the prose.
public struct ImportedMarkdown: Sendable {
    public var title: String?
    public var frontmatter: [String: String]?
    public var body: String

    public init(title: String?, frontmatter: [String: String]?, body: String) {
        self.title = title
        self.frontmatter = frontmatter
        self.body = body
    }
}

public extension CanvasDocument {
    static func importedMarkdown(_ source: String) -> ImportedMarkdown? {
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n")
        var text = normalized
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let lines = text.components(separatedBy: "\n")
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else {
            return ImportedMarkdown(title: nil, frontmatter: nil, body: source)
        }
        guard let closing = lines.dropFirst().firstIndex(where: {
            let trimmed = $0.trimmingCharacters(in: .whitespaces)
            return trimmed == "---" || trimmed == "..."
        }) else {
            return ImportedMarkdown(title: nil, frontmatter: nil, body: source)
        }

        let properties = parseFrontmatter(Array(lines[1..<closing]))
        let body = lines[(closing + 1)...].joined(separator: "\n")
        let title = properties["title"].flatMap { value -> String? in
            let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? nil : clean
        }
        return ImportedMarkdown(
            title: title,
            frontmatter: properties.isEmpty ? nil : properties,
            body: body
        )
    }

    /// Imports the practical subset of YAML used by note apps: nested mappings
    /// are flattened under dotted keys, `|` and `>` block scalars are folded,
    /// lists become comma-separated values, and explicit empty values survive.
    private static func parseFrontmatter(_ rawLines: [String]) -> [String: String] {
        let lines: [FrontmatterLine] = rawLines.compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
            var indent = 0
            for character in line {
                if character == " " { indent += 1 }
                else if character == "\t" { indent += 2 }
                else { break }
            }
            return FrontmatterLine(indent: indent, text: trimmed)
        }

        var properties: [String: String] = [:]
        var index = 0
        parseFrontmatterBlock(
            lines,
            index: &index,
            indent: lines.first?.indent ?? 0,
            prefix: "",
            into: &properties
        )
        return properties
    }

    private static func parseFrontmatterBlock(
        _ lines: [FrontmatterLine],
        index: inout Int,
        indent: Int,
        prefix: String,
        into properties: inout [String: String]
    ) {
        while index < lines.count {
            let line = lines[index]
            if line.indent < indent { return }
            if line.indent > indent {
                index += 1
                continue
            }
            guard let colon = line.text.firstIndex(of: ":") else {
                index += 1
                continue
            }
            let key = line.text[..<colon]
                .trimmingCharacters(in: .whitespaces)
                .lowercased()
            let value = line.text[line.text.index(after: colon)...]
                .trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else {
                index += 1
                continue
            }
            index += 1
            let fullKey = prefix + key

            if value == "|" || value == ">" || value == "|-" || value == ">-" ||
                value == "|+" || value == ">+" {
                var block: [String] = []
                while index < lines.count, lines[index].indent > indent {
                    block.append(lines[index].text)
                    index += 1
                }
                let folded = value.hasPrefix(">")
                var joined = folded
                    ? block.joined(separator: " ")
                    : block.joined(separator: "\n")
                if value.hasSuffix("-") {
                    joined = joined.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                properties[fullKey] = joined
                continue
            }

            if value.isEmpty {
                if index < lines.count, lines[index].indent > indent {
                    if lines[index].text.hasPrefix("- ") {
                        var items: [String] = []
                        while index < lines.count,
                              lines[index].indent > indent,
                              lines[index].text.hasPrefix("- ") {
                            items.append(unquoted(String(lines[index].text.dropFirst(2))))
                            index += 1
                        }
                        properties[fullKey] = items.joined(separator: ", ")
                    } else {
                        let childIndent = lines[index].indent
                        parseFrontmatterBlock(
                            lines,
                            index: &index,
                            indent: childIndent,
                            prefix: fullKey + ".",
                            into: &properties
                        )
                    }
                } else {
                    properties[fullKey] = ""
                }
                continue
            }

            properties[fullKey] = unquoted(value)
        }
    }

    private static func unquoted(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespaces)
        if value.count >= 2,
           (value.hasPrefix("\"") && value.hasSuffix("\""))
            || (value.hasPrefix("'") && value.hasSuffix("'")) {
            value = String(value.dropFirst().dropLast())
        }
        return value
    }
}

private struct FrontmatterLine {
    let indent: Int
    let text: String
}

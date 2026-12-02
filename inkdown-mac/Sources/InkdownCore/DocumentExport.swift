import Foundation

/// Standalone HTML export for a canvas note. The exporter deliberately uses a
/// small, predictable subset so exported notes stay readable in any browser and
/// can be printed to PDF by the app or the reader.
public enum DocumentExport {
    public static func html(
        _ document: CanvasDocument,
        pageSize: CanvasPageSize = .a4,
        imageBaseURL: URL? = nil,
        mermaidScript: String? = nil,
        visuals: [UUID: Data] = [:]
    ) -> String {
        let markdown = document.paragraphs
            .compactMap { $0.paragraph?.markdown }
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n\n")
        let blocks = MarkdownParser.parse(markdown)
        let headings = MarkdownSyntax.headings(in: markdown)
        var headingCursor = 0
        let prose = blocks.map { block -> String in
            let id = headingID(for: block, headings: headings, cursor: &headingCursor)
            return render(block: block, headingID: id, sanitizeHTML: true)
        }.joined(separator: "\n")
        let toc = tableOfContentsHTML(headings)
        let properties = propertiesHTML(document, alreadyInBody: blocks.first.map {
            if case .frontmatter = $0 { return true }
            return false
        } ?? false)
        let body = toc + properties + prose + figuresHTML(document, visuals: visuals)
        let tags = document.tags.map { "<span class=\"tag\">#\(escape($0))</span>" }.joined(separator: " ")
        let width = pageSize == .infinite ? 900 : Int(pageSize.width)
        let nonce = UUID().uuidString
        let hasMermaid = blocks.contains {
            if case .mermaid = $0 { return true }
            return false
        }
        let inlineMermaid: String? = {
            guard hasMermaid, let mermaidScript, !mermaidScript.isEmpty else { return nil }
            return mermaidScript.replacingOccurrences(
                of: "</script",
                with: "<\\/script",
                options: .caseInsensitive
            )
        }()
        let mermaidTag = inlineMermaid.map { script in
            """
            <script nonce="\(nonce)">
            \(script)
            if (window.mermaid) {
              window.mermaid.initialize({ startOnLoad: true, securityLevel: 'strict', theme: window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'default' });
            }
            </script>
            """
        } ?? ""
        let scriptSource = inlineMermaid == nil ? "'none'" : "'nonce-\(nonce)'"
                let imageBaseTag: String = {
            guard let imageBaseURL else { return "" }
            var base = imageBaseURL.absoluteString
            if !base.hasSuffix("/") { base += "/" }
            return "<base href=\"\(escape(base))\">"
        }()

        return """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src \(scriptSource); style-src 'unsafe-inline'; img-src * data: file: blob:; media-src * data: file:; frame-src 'none'; font-src data:; connect-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'">
        \(imageBaseTag)
        <title>\(escape(document.title))</title>
        <style>
        :root { color-scheme: light dark; }
        body { margin: 0 auto; max-width: \(width)px; padding: 56px 48px 96px; font: 17px/1.65 -apple-system, BlinkMacSystemFont, "New York", Georgia, serif; color: #26241f; background: #fbfaf7; }
        header { margin-bottom: 38px; padding-bottom: 16px; border-bottom: 1px solid #ded9cf; }
        h1 { font-size: 32px; line-height: 1.15; margin: 0 0 8px; letter-spacing: -0.02em; }
        h2 { font-size: 24px; margin: 1.6em 0 0.5em; }
        h3 { font-size: 19px; margin: 1.4em 0 0.4em; }
        a { color: #9b5a2c; text-decoration-thickness: 1px; text-underline-offset: 2px; }
        blockquote { margin: 1em 0; padding: 2px 0 2px 16px; border-left: 3px solid #c9bda9; color: #625c52; }
        pre { overflow-x: auto; padding: 12px 14px; border-radius: 6px; background: #f0ede6; font-size: 14px; }
        code { font: 0.88em "SF Mono", Menlo, monospace; }
        table { border-collapse: collapse; margin: 1em 0; width: 100%; font-size: 15px; }
        th, td { border: 1px solid #ded9cf; padding: 6px 9px; text-align: left; }
        th { background: #f3efe7; }
        .callout { margin: 1em 0; padding: 12px 14px; border-left: 3px solid #9b5a2c; background: #f7f1e7; border-radius: 0 6px 6px 0; }
        .callout-title { font-weight: 600; margin-bottom: 4px; }
        .callout.is-collapsed .callout-body { display: none; }
        .math { overflow-x: auto; padding: 4px 0; }
        .math, .math-inline { font: 0.92em "SF Mono", Menlo, monospace; color: #625c52; }
        mark { background: #ffe6a3; color: inherit; }
        kbd { font: 0.85em "SF Mono", Menlo, monospace; padding: 1px 4px; border: 1px solid #c9bda9; border-radius: 3px; }
        .mermaid { overflow-x: auto; padding: 12px; border-radius: 6px; background: rgba(127,127,127,0.07); }
        .embed { margin: 1em 0; padding: 12px 14px; border: 1px solid #ded9cf; border-radius: 6px; }
        .embed-title { font-weight: 600; }
        .embed-meta { color: #7a746a; font-size: 13px; }
        .footnote-ref { font-size: 0.72em; vertical-align: super; }
        .toc { margin: 1em 0 1.5em; padding: 12px 16px; border: 1px solid #ded9cf; border-radius: 6px; }
        .toc a { display: block; margin: 2px 0; }
        .toc .level-2 { margin-left: 14px; }
        .toc .level-3 { margin-left: 28px; }
        .toc .level-4, .toc .level-5, .toc .level-6 { margin-left: 42px; }
        .tag { display: inline-block; font: 12px "SF Mono", Menlo, monospace; color: #7c4e2d; background: #f1e8db; border-radius: 10px; padding: 2px 7px; }
        .meta { color: #7a746a; font-size: 13px; }
        .textbox { margin: 1.2em 0; padding: 10px 12px; border-left: 3px solid #2f6b4f; color: #2f6b4f; background: #f2f8f4; white-space: pre-wrap; }
        .figure { margin: 1.4em 0; }
        .figure img { display: block; max-width: 100%; height: auto; margin: 0.6em 0; border: 1px solid #ded9cf; border-radius: 6px; background: #fff; }
        @media (prefers-color-scheme: dark) { body { color: #eeeae2; background: #111; } .textbox { color: #7dce9f; background: #16241b; border-left-color: #7dce9f; } .meta { color: #aaa; } th { background: #222; } th, td { border-color: #3a3a3a; } pre { background: #1b1b1b; } .callout { background: #231d16; } }
        .footnote { font-size: 13px; color: #625c52; }
        ul, ol { padding-left: 1.5em; }
        .properties { margin: 1em 0; font-size: 13px; }
        .properties td:first-child { width: 22%; font-weight: 600; color: #625c52; }
        @media print { body { max-width: none; padding: 0; } a { color: inherit; } .toc { break-after: page; } }
        </style>
        \(mermaidTag)
        </head>
        <body>
        <header>
        <h1>\(escape(document.title))</h1>
        <div class="meta">\(document.updatedAt.formatted(date: .long, time: .shortened))</div>
        <div>\(tags)</div>
        </header>
        <main>
        \(body)
        </main>
        </body>
        </html>
        """
    }

    /// Text boxes, charts, graphs, and images are canvas objects rather than
    /// markdown blocks. Their data is included after the prose so exported
    /// files remain useful even without the canvas renderer.
    private static func figuresHTML(_ document: CanvasDocument, visuals: [UUID: Data]) -> String {
        let ordered = document.items.sorted { lhs, rhs in
            if abs(lhs.y - rhs.y) > 24 { return lhs.y < rhs.y }
            return lhs.x < rhs.x
        }
        func visual(for item: CanvasItem, alt: String) -> String {
            guard let data = visuals[item.id], !data.isEmpty else { return "" }
            return "<img src=\"data:image/png;base64,\(data.base64EncodedString())\" alt=\"\(escape(alt))\">"
        }
        var output = ""
        for item in ordered {
            if let drawing = item.drawing {
                let alt = "Ink \(drawing.tool.displayName.lowercased())"
                let image = visual(for: item, alt: alt)
                if !image.isEmpty { output += "<figure class=\"figure\">\(image)</figure>" }
            } else if let textBox = item.textBox {
                let text = escape(textBox.text).replacingOccurrences(of: "\n", with: "<br>")
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    output += "<p class=\"textbox\" style=\"font-size:\(Int(textBox.fontSize))px\">\(text)</p>"
                }
            } else if let chart = item.chart {
                let alt = chart.title.isEmpty ? "Chart" : "Chart: \(chart.title)"
                output += "<section class=\"figure\">\(visual(for: item, alt: alt))<h2>\(escape(chart.title.isEmpty ? "Untitled chart" : chart.title))</h2>"
                output += "<p class=\"meta\">\(escape(chart.kind.displayName))</p>"
                output += "<table><thead><tr><th>Category</th>"
                output += chart.series.map { "<th>\(escape($0.name))</th>" }.joined()
                output += "</tr></thead><tbody>"
                for index in chart.labels.indices {
                    output += "<tr><td>\(escape(chart.labels[index]))</td>"
                    output += chart.series.map { series in
                        let value = index < series.values.count ? series.values[index] : 0
                        return "<td>\(value.formatted(.number.precision(.fractionLength(0...6))))</td>"
                    }.joined()
                    output += "</tr>"
                }
                output += "</tbody></table></section>"
            } else if let graph = item.graph {
                let alt = graph.title.isEmpty ? "Graph" : "Graph: \(graph.title)"
                output += "<section class=\"figure\">\(visual(for: item, alt: alt))<h2>\(escape(graph.title.isEmpty ? "Function graph" : graph.title))</h2><ul>"
                for function in graph.functions where function.isVisible {
                    output += "<li>\(escape(function.displayLabel))(x) = \(escape(function.expression))</li>"
                }
                for relation in graph.implicitRelations ?? [] where relation.isVisible {
                    output += "<li>\(escape(relation.equation))</li>"
                }
                for curve in graph.parametricCurves ?? [] where curve.isVisible {
                    output += "<li>x = \(escape(curve.xExpression)), y = \(escape(curve.yExpression))</li>"
                }
                for curve in graph.polarCurves ?? [] where curve.isVisible {
                    output += "<li>r = \(escape(curve.expression))</li>"
                }
                output += "</ul></section>"
            } else if let image = item.image {
                output += "<figure class=\"figure\"><img src=\"images/\(escape(image.fileName))\" alt=\"\(escape(image.altText))\"></figure>"
            }
        }
        return output
    }

    /// Renders a Markdown fragment without a document shell. This is used for
    /// Markdown nested inside raw HTML containers such as `<div>` and
    /// `<details>`.
    public static func htmlFragment(_ markdown: String) -> String {
        htmlFragment(markdown, sanitizeHTML: false)
    }

    private static func htmlFragment(_ markdown: String, sanitizeHTML: Bool) -> String {
        let blocks = MarkdownParser.parse(markdown)
        let headings = MarkdownSyntax.headings(in: markdown)
        var headingCursor = 0
        return blocks.map { block -> String in
            let id = headingID(for: block, headings: headings, cursor: &headingCursor)
            return render(block: block, headingID: id, sanitizeHTML: sanitizeHTML)
        }.joined(separator: "\n")
    }

    /// Markdown inside `<div>`, `<details>`, and similar block containers is
    /// rendered by Obsidian. Preserve the container and replace its inner
    /// Markdown with the normal HTML fragment renderer.
    public static func expandingHTMLContainers(_ source: String) -> String {
        expandingHTMLContainers(source, sanitizeHTML: false)
    }

    private static func expandingHTMLContainers(_ source: String, sanitizeHTML: Bool) -> String {
        let prepared = sanitizeHTML ? MarkdownHTMLSanitizer.sanitize(source) : source
        let trimmed = prepared.trimmingCharacters(in: .whitespacesAndNewlines)
        let containers = ["div", "details", "section", "article", "aside"]
        for tag in containers {
            guard trimmed.lowercased().hasPrefix("<\(tag)"),
                  let openEnd = trimmed.firstIndex(of: ">"),
                  let closing = trimmed.range(
                    of: "</\(tag)>",
                    options: [.caseInsensitive, .backwards]
                  ),
                  closing.lowerBound > openEnd else { continue }
            let opening = String(trimmed[...openEnd])
            let inner = String(trimmed[trimmed.index(after: openEnd)..<closing.lowerBound])
            let closingTag = String(trimmed[closing.lowerBound...])
            return opening + "\n" + htmlFragment(inner, sanitizeHTML: sanitizeHTML) + "\n" + closingTag
        }
        return prepared
    }

    private static func headingID(
        for block: MarkdownBlock,
        headings: [MarkdownHeading],
        cursor: inout Int
    ) -> String? {
        guard case .heading(let level, let text) = block else { return nil }
        let target = MarkdownSyntax.plainInline(text)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var index = cursor
        while index < headings.count {
            let heading = headings[index]
            let candidate = MarkdownSyntax.plainInline(heading.title)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if heading.level == level,
               candidate.caseInsensitiveCompare(target) == .orderedSame {
                cursor = index + 1
                return heading.id
            }
            index += 1
        }
        return nil
    }

    private static func propertiesHTML(_ document: CanvasDocument, alreadyInBody: Bool) -> String {
        guard !alreadyInBody, let values = document.frontmatter, !values.isEmpty else { return "" }
        let rows = values.keys.sorted().map { key in
            "<tr><td>\(escape(key))</td><td>\(inline(values[key] ?? ""))</td></tr>"
        }.joined()
        return "<table class=\"properties\"><tbody>\(rows)</tbody></table>\n"
    }

    private static func tableOfContentsHTML(_ headings: [MarkdownHeading]) -> String {
        guard headings.count >= 3 else { return "" }
        let links = headings.map { heading in
            "<a class=\"level-\(heading.level)\" href=\"#\(escape(heading.id))\">\(escape(heading.title))</a>"
        }.joined(separator: "\n")
        return "<nav class=\"toc\"><strong>Contents</strong>\n\(links)\n</nav>"
    }

    private static func render(block: MarkdownBlock, headingID: String?, sanitizeHTML: Bool) -> String {
        switch block {
        case .heading(let level, let text):
            let tag = "h\(min(6, max(1, level)))"
            let id = headingID ?? MarkdownSyntax.slug(MarkdownSyntax.plainInline(text))
            return "<\(tag) id=\"\(escape(id))\">\(inline(text))</\(tag)>"
        case .paragraph(let text):
            return "<p>\(inline(text))</p>"
        case .bulletList(let items), .orderedList(let items):
            let ordered = if case .orderedList = block { true } else { false }
            let tag = ordered ? "ol" : "ul"
            let rows = items.map { item in
                let checkbox = item.checked.map { $0 ? "☑ " : "☐ " } ?? ""
                return "<li style=\"margin-left:\(max(0, item.level) * 18)px\">\(checkbox)\(inline(item.text))</li>"
            }.joined(separator: "\n")
            return "<\(tag)>\n\(rows)\n</\(tag)>"
        case .quote(let text):
            return "<blockquote>\(inline(text))</blockquote>"
        case .code(let language, let content):
            let languageClass = language.map { " class=\"language-\(escape($0))\"" } ?? ""
            return "<pre><code\(languageClass)>\(escape(content))</code></pre>"
        case .rule:
            return "<hr>"
        case .math(let latex):
            return "<div class=\"math\">\\[\(escape(latex))\\]</div>"
        case .table(let headers, let alignments, let rows):
            func alignment(_ index: Int) -> String {
                guard alignments.indices.contains(index) else { return "left" }
                switch alignments[index] {
                case .center: return "center"
                case .right: return "right"
                case .left, .none: return "left"
                }
            }
            let head = headers.enumerated().map { index, value in
                "<th style=\"text-align:\(alignment(index))\">\(inline(value))</th>"
            }.joined()
            let body = rows.map { row in
                "<tr>" + row.enumerated().map { index, value in
                    "<td style=\"text-align:\(alignment(index))\">\(inline(value))</td>"
                }.joined() + "</tr>"
            }.joined(separator: "\n")
            return "<table><thead><tr>\(head)</tr></thead><tbody>\n\(body)\n</tbody></table>"
        case .image(let alt, let source):
            let raw = MarkdownSyntax.destination(from: source)
            if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
                return "<img src=\"\(escape(raw))\" alt=\"\(escape(alt))\">"
            }
            let name = raw.replacingOccurrences(of: "![[", with: "")
                .replacingOccurrences(of: "]]", with: "")
            return "<img src=\"images/\(escape(name))\" alt=\"\(escape(alt))\">"
        case .html(let html):
            return expandingHTMLContainers(html, sanitizeHTML: sanitizeHTML)
        case .mermaid(let source):
            return "<pre class=\"mermaid\">\(escape(source))</pre>"
        case .embed(let embed):
            return embedHTML(embed)
        case .callout(let kind, let title, let text, let collapsed):
            let heading = escape(title.isEmpty ? kind.capitalized : title)
            let body = htmlFragment(text, sanitizeHTML: sanitizeHTML)
            if collapsed == true {
                return """
                <details class="callout"><summary class="callout-title">\(heading)</summary><div class="callout-body">\(body)</div></details>
                """
            }
            if collapsed == false {
                return """
                <details class="callout" open><summary class="callout-title">\(heading)</summary><div class="callout-body">\(body)</div></details>
                """
            }
            return """
            <div class="callout"><div class="callout-title">\(heading)</div><div class="callout-body">\(body)</div></div>
            """
        case .footnote(let id, let text):
            return "<div class=\"footnote\" id=\"fn-\(escape(id))\">\(inline(text))</div>"
        case .frontmatter(let values):
            let rows = values.keys.sorted().map { key in
                "<tr><td>\(escape(key))</td><td>\(inline(values[key] ?? ""))</td></tr>"
            }.joined()
            return "<table><tbody>\(rows)</tbody></table>"
        }
    }

    private static func embedHTML(_ embed: MarkdownEmbed) -> String {
        switch embed.kind {
        case .image:
            let source = embed.target.hasPrefix("http") ? embed.target : "images/\(embed.target)"
            return "<figure><img src=\"\(escape(source))\" alt=\"\(escape(embed.displayTitle))\"></figure>"
        case .pdf:
            return "<div class=\"embed\"><div class=\"embed-title\">PDF · \(escape(embed.displayTitle))</div><div class=\"embed-meta\">\(escape(embed.target))</div></div>"
        case .audio:
            return "<div class=\"embed\"><div class=\"embed-title\">Audio · \(escape(embed.displayTitle))</div><div class=\"embed-meta\">\(escape(embed.target))</div></div>"
        case .video:
            return "<div class=\"embed\"><div class=\"embed-title\">Video · \(escape(embed.displayTitle))</div><div class=\"embed-meta\">\(escape(embed.target))</div></div>"
        case .note, .file:
            return "<div class=\"embed\"><div class=\"embed-title\">\(escape(embed.displayTitle))</div><div class=\"embed-meta\">Embedded \(escape(embed.kind.rawValue))</div></div>"
        }
    }

    private static func inline(_ source: String) -> String {
        MarkdownInlineHTML.render(source)
    }

    private static func escape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

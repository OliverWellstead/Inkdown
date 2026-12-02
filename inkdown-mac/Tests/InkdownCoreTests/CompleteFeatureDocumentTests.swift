import AppKit
import Foundation
import MarkdownEngine
import PDFKit
import Testing
@testable import Inkdown
@testable import InkdownCore

/// Covers the feature surface of the “Complete Markdown Feature Test” note,
/// excluding section 14 (Dataview, DataviewJS, Templater, Excalidraw, and
/// plugin-specific blocks).
@Suite("Complete markdown feature document")
struct CompleteFeatureDocumentTests {
    private static let source = ##"""
    ---
    title: Complete Markdown Feature Test
    aliases:
      - Markdown Showcase
      - Obsidian Compatibility Test
    tags:
      - markdown
      - testing
    cssclasses:
      - full-width
    created: 2026-11-28
    status: testing
    ---

    # Complete Markdown Feature Test

    > [!abstract] About this document
    > This document tests the full Obsidian syntax surface.

    ---

    # 1. Basic Markdown

    ## 1.1 Headings

    # Heading 1

    ## Heading 2

    ### Heading 3

    #### Heading 4

    ##### Heading 5

    ###### Heading 6

    ## 1.2 Text formatting

    **Bold text**

    *Italic text*

    ***Bold and italic text***

    ~~Strikethrough text~~

    <u>Underlined text</u>

    ==Highlighted text==

    `Inline code`

    **Bold with *nested italic* formatting**

    ***Bold italic with `inline code`***

    Superscript: 2^10^

    Subscript: H~2~O

    Normal text with a [hyperlink](https://obsidian.md).

    A reference-style link to [Obsidian][obsidian-link].

    [obsidian-link]: https://obsidian.md

    ## 1.3 Paragraphs and line breaks

    This line ends with two spaces.  
    This line should appear underneath it.

    # 2. Lists

    - First item
    - Second item
      - Nested item
        - Third-level item
    - Fourth item

    1. First step
    2. Second step
       1. Nested step
    3. Third step

    1. Item one
    1. Item two
    1. Item three

    - [ ] Uncompleted task
    - [x] Completed task
      - [ ] Nested task
      - [x] Completed nested task

    1. Mathematics
       - Algebra
       - Calculus
    2. Science
       - Physics

    # 3. Blockquotes

    > This is a multi-line blockquote.
    >
    > It contains multiple paragraphs with **bold**, *italic*, and `code`.

    > Nested blockquote:
    >
    > > This is nested inside another blockquote.
    > >
    > > > This is a third-level blockquote.

    # 4. Tables

    | Left aligned | Centre aligned | Right aligned |
    |:---|:---:|---:|
    | Left | Centre | Right |
    | **Bold** | `code` | 123 |

    | Component | Specification | Quantity | Cost |
    |---|---|---:|---:|
    | CPU | ARM processor | 1 | $150 |
    | **Total** | | **4** | **$410** |

    # 5. Code Blocks

    ```
    This is a plain code block.
    ```

    ```javascript
    const value = 20;
    console.log(`Value: ${value}`);
    ```

    ```python
    def fibonacci(n):
        return n
    ```

    ```rust
    fn main() {
        println!("Sum");
    }
    ```

    ```html
    <h1>Hello World</h1>
    ```

    ```bash
    echo "Hello World"
    ```

    ```json
    { "enabled": true }
    ```

    ```diff
    - const oldValue = 10;
    + const newValue = 20;
    ```

    ````markdown
    # Example

    Here is a nested code block:

    ```javascript
    console.log("Nested code");
    ```
    ````

    # 6. Links and References

    [Obsidian](https://obsidian.md)

    [Link with title](https://obsidian.md "Obsidian Website")

    https://obsidian.md

    <https://openai.com>

    <test@example.com>

    [[Mathematics]]

    [[Mathematics|Open Mathematics Notes]]

    [[Mathematics#Algebra]]

    [[Mathematics#Algebra|Algebra Section]]

    [[Mathematics#^equation-1]]

    [[Complete Markdown Feature Test#Tables]]

    #mathematics

    #engineering/mechanical

    #school/year-10

    # 7. Obsidian Callouts

    > [!note]
    > This is a note callout.

    > [!abstract]
    > This is an abstract callout.

    > [!info]
    > This is an information callout.

    > [!todo]
    > This is a todo callout.

    > [!tip]
    > This is a tip callout.

    > [!success]
    > This is a success callout.

    > [!question]
    > This is a question callout.

    > [!warning]
    > This is a warning callout.

    > [!failure]
    > This is a failure callout.

    > [!danger]
    > This is a danger callout.

    > [!bug]
    > This is a bug callout.

    > [!example]
    > This is an example callout.

    > [!quote]
    > This is a quote callout.

    > [!note] Custom Title
    > This callout has a custom heading.

    > [!note]- Collapsed by default
    > This content should initially be hidden.
    >
    > It can contain multiple paragraphs.

    > [!note]+ Expanded by default
    > This content should initially be visible.

    > [!question] Main question
    > Why is mathematics important?
    >
    > > [!info] Answer
    > > Mathematics provides a framework for understanding patterns.
    > >
    > > > [!tip] Further information
    > > > Mathematics is fundamental to engineering and science.

    > [!my-custom-type] Custom Callout
    > This tests unknown callout types and fallback rendering.

    > [!warning] Important engineering note
    > The maximum allowable stress must be considered before loading.
    >
    > **Calculation:**
    >
    > $$\sigma=\frac{F}{A}$$
    >
    > | Variable | Description |
    > |---|---|
    > | \(F\) | Applied force |
    > | \(A\) | Cross-sectional area |
    >
    > ```python
    > stress = force / area
    > print(stress)
    > ```

    # 8. Advanced Obsidian Features

    ![[Physics]]

    ![[Physics#Mechanics]]

    ![[Physics#Mechanics|Mechanics Reference]]

    ![[Mathematics#Algebra]]

    ![[Mathematics#^equation-1]]

    This is a paragraph with a block identifier. ^equation-1

    ![Example image](https://placehold.co/600x300/png)

    ![Image with alt text](https://placehold.co/400x200/png "Example title")

    ![[example-image.png]]

    ![[example-image.png|300]]

    ![[example-image.png|300x200]]

    ![[example.pdf]]

    ![[example.pdf#page=3]]

    ![[example.pdf#height=500]]

    ![[example-audio.mp3]]

    ![[example-video.mp4]]

    <iframe src="https://www.youtube.com/embed/dQw4w9WgXcQ" width="560" height="315" allowfullscreen></iframe>

    This text is visible. %%This text should be hidden in reading mode.%%

    %%
    This is a multiline comment.

    It should not appear in the rendered document.
    %%

    Here is a sentence with a footnote.[^1]

    [^1]: This is the first footnote.

    Here is another sentence with a named footnote.[^reference]

    [^reference]: This is a named footnote containing additional information.

    # 9. Advanced Mathematics

    The Pythagorean theorem is \(a^2+b^2=c^2\).

    $$
    \frac{-b\pm\sqrt{b^2-4ac}}{2a}
    $$

    $$
    \begin{bmatrix}
    1 & 2 & 3\\
    4 & 5 & 6
    \end{bmatrix}
    $$

    $$
    f(x)=
    \begin{cases}
    x^2 & x\geq0\\
    -x & x<0
    \end{cases}
    $$

    $$
    \sum_{i=1}^{n}i=\frac{n(n+1)}{2}
    $$

    $$
    \int_0^\infty e^{-x}\,dx=1
    $$

    # 10. Diagrams and Graphs

    ```mermaid
    flowchart TD
        A[Start] --> B{Is it working?}
        B -->|Yes| C[Continue]
        B -->|No| D[Debug]
        D --> B
        C --> E[Finish]
    ```

    ```mermaid
    sequenceDiagram
        User->>Editor: Enter Markdown
        Editor->>Renderer: Parse document
        Renderer-->>User: Display preview
    ```

    # 11. HTML Inside Markdown

    <div style="border: 1px solid #888; padding: 16px; border-radius: 8px;">

    ## HTML container

    This is Markdown inside an HTML container.

    **Bold text** and *italic text*.

    </div>

    <details>
    <summary>Click to expand this section</summary>

    This is hidden content inside an HTML details element.

    - First item
    - Second item

    </details>

    <kbd>Ctrl</kbd> + <kbd>S</kbd>

    <mark>HTML highlighted text</mark>

    <sub>Subscript</sub>

    <sup>Superscript</sup>

    <abbr title="HyperText Markup Language">HTML</abbr>

    # 12. Special Characters and Escaping

    &copy; &reg; &trade; &mdash; &ndash; &hellip; &nbsp; &lt; &gt; &amp; &quot;

    \*Not italic\*

    \**Not bold\**

    \# Not a heading

    \- Not a list

    \`Not code\`

    \> Not a blockquote

    \\ Backslash

    # 13. Obsidian Properties and Metadata

    ```yaml
    title: Example Note
    aliases:
      - Alternative Name
    tags:
      - maths
    ```

    # 16. Document Structure and Navigation

    ## 16.2 Long document navigation

    - Heading navigation
    - Automatic table of contents
    - Nested heading hierarchy
    - Internal links
    - Block references
    - Backlinks
    - Outgoing links
    - Search and replace
    - Foldable headings
    - Foldable lists
    - Foldable callouts

    # 16.3 Duplicate headings

    # Testing

    Some content.

    ## Testing

    Some more content.

    ### Testing

    More content.
    """##

    @Test func parsesFrontmatterAndEveryHeadingLevel() {
        let blocks = MarkdownParser.parse(Self.source)
        guard case .frontmatter(let properties)? = blocks.first else {
            Issue.record("Expected frontmatter")
            return
        }
        #expect(properties["title"] == "Complete Markdown Feature Test")
        #expect(properties["aliases"] == "Markdown Showcase, Obsidian Compatibility Test")
        #expect(properties["tags"] == "markdown, testing")
        #expect(properties["cssclasses"] == "full-width")
        #expect(properties["created"] == "2026-11-28")

        var levels = Set<Int>()
        for block in blocks {
            if case .heading(let level, _) = block { levels.insert(level) }
        }
        #expect(levels == Set(1...6))
    }

    @Test func parsesListsQuotesTablesAndCode() {
        let blocks = MarkdownParser.parse(Self.source)
        var sawNestedBullet = false
        var sawNestedOrdered = false
        var sawTaskStates = Set<Bool>()
        var sawNestedQuote = false
        var tableAlignments: [MarkdownTableAlignment] = []
        var languages = Set<String>()
        var sawNestedFence = false

        for block in blocks {
            switch block {
            case .bulletList(let items):
                if items.contains(where: { $0.level > 0 }) { sawNestedBullet = true }
                for item in items { if let checked = item.checked { sawTaskStates.insert(checked) } }
            case .orderedList(let items):
                if items.contains(where: { $0.level > 0 }) { sawNestedOrdered = true }
            case .quote(let text):
                if text.contains(">") { sawNestedQuote = true }
            case .table(_, let alignments, let rows):
                if rows.contains(where: { $0.contains("CPU") }) {
                    tableAlignments = alignments
                }
            case .code(let language, let content):
                if let language { languages.insert(language) }
                if content.contains("```javascript") { sawNestedFence = true }
            default:
                break
            }
        }

        #expect(sawNestedBullet)
        #expect(sawNestedOrdered)
        #expect(sawTaskStates == [true, false])
        #expect(sawNestedQuote)
        #expect(tableAlignments == [.none, .none, .right, .right])
        #expect(languages.isSuperset(of: [
            "javascript", "python", "rust", "html", "bash", "json", "diff", "markdown",
        ]))
        #expect(sawNestedFence)
    }

    @Test func parsesEveryCalloutFormAndFoldedState() {
        let blocks = MarkdownParser.parse(Self.source)
        let callouts = blocks.compactMap { block -> (String, String, Bool?)? in
            if case .callout(let kind, let title, _, let collapsed) = block {
                return (kind, title, collapsed)
            }
            return nil
        }
        let kinds = Set(callouts.map { $0.0 })
        #expect(kinds.isSuperset(of: [
            "note", "abstract", "info", "todo", "tip", "success", "question",
            "warning", "failure", "danger", "bug", "example", "quote",
            "my-custom-type",
        ]))
        #expect(callouts.contains { $0.1 == "Custom Title" && $0.2 == nil })
        #expect(callouts.contains { $0.1 == "Collapsed by default" && $0.2 == true })
        #expect(callouts.contains { $0.1 == "Expanded by default" && $0.2 == false })

        let nested = callouts.first { $0.1 == "Main question" }
        #expect(nested != nil)

        let hasTableAndCode = blocks.contains { block in
            guard case .callout(let kind, let title, let text, _) = block else { return false }
            return kind == "warning" && title == "Important engineering note"
                && text.contains("| Variable | Description |")
                && text.contains("```python")
        }
        #expect(hasTableAndCode)
    }

    @Test func parsesEmbedsSizingPagesAndMedia() {
        let blocks = MarkdownParser.parse(Self.source)
        var embeds: [MarkdownEmbed] = []
        for block in blocks {
            if case .embed(let embed) = block { embeds.append(embed) }
        }
        #expect(embeds.contains { $0.target == "Physics" && $0.kind == .note })
        #expect(embeds.contains {
            $0.target == "Physics" && $0.fragment == "Mechanics" && $0.label == "Mechanics Reference"
        })
        #expect(embeds.contains { $0.target == "Mathematics" && $0.blockID == "equation-1" })
        #expect(embeds.contains { $0.target == "example-image.png" && $0.width == 300 })
        #expect(embeds.contains {
            $0.target == "example-image.png" && $0.width == 300 && $0.height == 200
        })
        #expect(embeds.contains { $0.target == "example.pdf" && $0.page == 3 })
        #expect(embeds.contains { $0.target == "example.pdf" && $0.height == 500 })
        #expect(embeds.contains { $0.kind == .audio })
        #expect(embeds.contains { $0.kind == .video })
    }

    @Test func removesCommentsAndBlockIdentifiersButKeepsTheRest() {
        let blocks = MarkdownParser.parse(Self.source)
        let prose = blocks.compactMap { block -> String? in
            if case .paragraph(let text) = block { return text }
            return nil
        }.joined(separator: "\n")

        #expect(prose.contains("This text is visible."))
        #expect(!prose.contains("This text should be hidden"))
        #expect(!prose.contains("This is a multiline comment"))
        #expect(prose.contains("This is a paragraph with a block identifier."))
        #expect(!prose.contains("block identifier. ^equation-1"))
    }

    @Test func parsesFootnotesHTMLMermaidAndMath() throws {
        let blocks = MarkdownParser.parse(Self.source)
        var footnoteIDs = Set<String>()
        var htmlBlocks: [String] = []
        var mermaidCount = 0
        var math: [String] = []
        var images: [String] = []

        for block in blocks {
            switch block {
            case .footnote(let id, _): footnoteIDs.insert(id)
            case .html(let html): htmlBlocks.append(html)
            case .mermaid: mermaidCount += 1
            case .math(let latex): math.append(latex)
            case .image(let alt, _): images.append(alt)
            default: break
            }
        }

        #expect(footnoteIDs == ["1", "reference"])
        #expect(htmlBlocks.contains { $0.contains("<div") && $0.contains("</div>") })
        #expect(htmlBlocks.contains { $0.contains("<details>") && $0.contains("Second item") })
        #expect(htmlBlocks.contains { $0.contains("<iframe") })
        #expect(mermaidCount == 2)
        #expect(math.count >= 5)
        #expect(images.contains("Example image"))
    }

    @Test func extractsLinksTagsAndHeadingsWithUniqueAnchors() {
        #expect(MarkdownParser.extractTags(from: Self.source).isSuperset(of: [
            "mathematics", "engineering/mechanical", "school/year-10",
        ]))
        #expect(MarkdownParser.wikiLinks(in: Self.source).contains("Mathematics"))
        #expect(MarkdownParser.wikiLinks(in: Self.source).contains("Complete Markdown Feature Test#Tables"))

        let headings = MarkdownSyntax.headings(in: Self.source)
        let testing = headings.filter { $0.title == "Testing" }
        #expect(testing.count == 3)
        #expect(Set(testing.map(\.id)).count == 3)
        #expect(testing.map(\.id) == ["testing", "testing-1", "testing-2"])
    }

    @Test func inlineHTMLCoversFormattingEntitiesAndEscapes() {
        let html = MarkdownInlineHTML.render(
            """
            **Bold** *italic* ***both*** ~~gone~~ <u>under</u> ==mark== \
            `code` 2^10^ H~2~O [link](https://example.com) \
            <kbd>Ctrl</kbd> <mark>HTML</mark> <sub>sub</sub> <sup>sup</sup> \
            <abbr title="HyperText Markup Language">HTML</abbr> &copy; &mdash; \
            \\*not italic\\* <script>alert(1)</script> #mathematics
            """
        )
        #expect(html.contains("<strong>Bold</strong>"))
        #expect(html.contains("<em>italic</em>"))
        #expect(html.contains("<strong><em>both</em></strong>"))
        #expect(html.contains("<del>gone</del>"))
        #expect(html.contains("<u>under</u>"))
        #expect(html.contains("<mark>mark</mark>"))
        #expect(html.contains("<code>code</code>"))
        #expect(html.contains("<sup>10</sup>"))
        #expect(html.contains("<sub>2</sub>"))
        #expect(html.contains("href=\"https://example.com\""))
        #expect(html.contains("<kbd>Ctrl</kbd>"))
        #expect(html.contains("&copy;"))
        #expect(html.contains("&mdash;"))
        #expect(html.contains("*not italic*"))
        #expect(html.contains("&lt;script&gt;"))
        #expect(!html.contains("<script>alert"))
        #expect(html.contains("class=\"tag\">#mathematics"))

        let escapedMarkers = MarkdownInlineHTML.render("\\**not bold\\** https://obsidian.md")
        #expect(escapedMarkers.contains("**not bold**"))
        #expect(escapedMarkers.contains("href=\"https://obsidian.md\""))
    }

    @Test func exportsTablesTOCDetailsAndMermaid() {
        var document = CanvasDocument.blank()
        document.title = "Complete Markdown Feature Test"
        document.items[0].kind = .paragraph(ParagraphData(markdown: Self.source))

        let html = DocumentExport.html(document)
        #expect(html.contains("Complete Markdown Feature Test"))
        #expect(html.contains("<nav class=\"toc\">"))
        #expect(html.contains("id=\"testing\""))
        #expect(html.contains("id=\"testing-1\""))
        #expect(html.contains("id=\"testing-2\""))
        #expect(html.contains("text-align:right"))
        #expect(html.contains("<details class=\"callout\">"))
        #expect(html.contains("class=\"mermaid\""))
        #expect(!html.contains("cdn.jsdelivr.net"))
        #expect(!html.contains("mermaid.esm.min.mjs"))
        #expect(html.contains("script-src 'none'"))

        let inline = DocumentExport.html(
            document,
            mermaidScript: "window.mermaid = { initialize: function () {} };"
        )
        #expect(inline.contains("<script nonce="))
        #expect(inline.contains("window.mermaid"))
        #expect(!inline.contains("cdn.jsdelivr.net"))
        #expect(html.contains("src=\"https://placehold.co/400x200/png\""))
        #expect(html.contains("Example title") == false)
    }

    @Test @MainActor func exportsFullDocumentToPDF() throws {
        _ = NSApplication.shared
        var document = CanvasDocument.blank()
        document.title = "Complete Markdown Feature Test"
        document.items[0].kind = .paragraph(ParagraphData(markdown: Self.source))
        let data = try PDFExport.data(for: document)
        #expect(data.count > 1_000)
        #expect(String(data: data.prefix(5), encoding: .ascii) == "%PDF-")
        let pdf = PDFDocument(data: data)
        #expect((pdf?.pageCount ?? 0) > 1)
        let pageWidth = pdf?.page(at: 0)?.bounds(for: .mediaBox).width ?? 0
        #expect(abs(pageWidth - 595) < 1)
    }

    @Test func importedPropertiesSurviveHTMLExport() {
        let imported = CanvasDocument.importedMarkdown(Self.source)
        var document = CanvasDocument.blank()
        document.title = imported?.title ?? "Untitled"
        document.frontmatter = imported?.frontmatter
        document.items[0].kind = .paragraph(ParagraphData(markdown: imported?.body ?? ""))

        let html = DocumentExport.html(document)
        #expect(html.contains("class=\"properties\""))
        #expect(html.contains("Markdown Showcase, Obsidian Compatibility Test"))
        #expect(html.contains("<span class=\"tag\">#markdown</span>"))
    }

    @Test func tableRoundTripPreservesAlignment() throws {
        let markdown = """
        | Left aligned | Centre aligned | Right aligned |
        |:---|:---:|---:|
        | Left | Centre | Right |
        """
        let table = try #require(MarkdownTable.parse(markdown))
        #expect(table.alignments == [.left, .center, .right])
        let reparsed = try #require(MarkdownTable.parse(table.markdown))
        #expect(reparsed.alignments == table.alignments)
        #expect(reparsed.header == table.header)
        #expect(reparsed.rows == table.rows)
    }

    @Test func importsFrontmatterWithoutDuplicatingIt() {
        let imported = CanvasDocument.importedMarkdown(Self.source)
        #expect(imported?.title == "Complete Markdown Feature Test")
        #expect(imported?.frontmatter?["aliases"] == "Markdown Showcase, Obsidian Compatibility Test")
        #expect(imported?.body.hasPrefix("\n# Complete Markdown Feature Test") == true)
        #expect(imported?.body.contains("title: Complete Markdown Feature Test") == false)
    }

    @Test @MainActor func calloutInsertedAtEndOfDocumentKeepsItsBody() throws {
        _ = NSApplication.shared
        let source = "> [!warning] Warning\n> Stress tip"
        let parsed = MarkdownParser.parse(source)
        #expect(parsed.count == 1)
        guard case .callout(let kind, let title, let text, _) = try #require(parsed.first) else {
            Issue.record("Expected a callout")
            return
        }
        #expect(kind == "warning")
        #expect(title == "Warning")
        #expect(text == "Stress tip")

        let layout = MarkdownLayoutCache.shared.layout(
            markdown: source,
            width: 578,
            fontSize: 16,
            noteFolder: nil,
            obstacles: []
        )
        let block = try #require(layout.blocks.first)
        #expect(block.calloutBody == "Stress tip")
        #expect(block.calloutBodyHeight > 0)
    }

    @Test @MainActor func quoteInsertedAtEndOfDocumentKeepsItsBody() throws {
        _ = NSApplication.shared
        let source = "> Quoted\n> - a list item"
        let layout = MarkdownLayoutCache.shared.layout(
            markdown: source,
            width: 578,
            fontSize: 16,
            noteFolder: nil,
            obstacles: []
        )
        let block = try #require(layout.blocks.first)
        #expect(block.quoteBody == "Quoted\n- a list item")
        #expect(block.quoteBodyHeight > 0)
    }

    @Test @MainActor func inlineFormattingUsesPreviewAttributes() throws {
        _ = NSApplication.shared
        let source = "<u>under</u> ~~strike~~ ==marked== sup^raised^ sub~lowered~ <sup>html-raised</sup> <sub>html-lowered</sub>"
        let layout = MarkdownLayoutCache.shared.layout(
            markdown: source,
            width: 578,
            fontSize: 16,
            noteFolder: nil,
            obstacles: []
        )
        let attributed = try #require(layout.blocks.first?.attributed)
        let string = attributed.string as NSString
        func attributes(_ needle: String) throws -> [NSAttributedString.Key: Any] {
            let range = string.range(of: needle)
            #expect(range.location != NSNotFound)
            return try #require(range.location != NSNotFound ? attributed.attributes(at: range.location, effectiveRange: nil) : nil)
        }
        #expect(try attributes("under")[.underlineStyle] != nil)
        #expect(try attributes("strike")[.strikethroughStyle] != nil)
        #expect(try attributes("marked")[.backgroundColor] != nil)
        let raised = try #require((try attributes("raised"))[.baselineOffset] as? NSNumber)
        let lowered = try #require((try attributes("lowered"))[.baselineOffset] as? NSNumber)
        let htmlRaised = try #require((try attributes("html-raised"))[.baselineOffset] as? NSNumber)
        let htmlLowered = try #require((try attributes("html-lowered"))[.baselineOffset] as? NSNumber)
        #expect(raised.doubleValue > 0)
        #expect(lowered.doubleValue < 0)
        #expect(htmlRaised.doubleValue > 0)
        #expect(htmlLowered.doubleValue < 0)
    }

    @Test @MainActor func editorExtensionsDecorateInlineSpans() throws {
        let theme = MarkdownEditorTheme()
        let extensions = Dictionary(
            uniqueKeysWithValues: InkdownMarkdownExtensions.all.map { ($0.id, $0) }
        )
        let underline = try #require(extensions["html-underline"]).contentAttributes(theme: theme)
        let strike = try #require(extensions["html-strikethrough"]).contentAttributes(theme: theme)
        let highlight = try #require(extensions["html-mark"]).contentAttributes(theme: theme)
        let superscript = try #require(extensions["caret-superscript"]).contentAttributes(theme: theme)
        let subscriptText = try #require(extensions["caret-subscript"]).contentAttributes(theme: theme)
        let callout = try #require(extensions["callout-marker"]).contentAttributes(theme: theme)
        #expect(underline[.underlineStyle] != nil)
        #expect(strike[.strikethroughStyle] != nil)
        #expect(highlight[.backgroundColor] is NSColor)
        #expect((superscript[.baselineOffset] as? Int) == 4)
        #expect((subscriptText[.baselineOffset] as? Int) == -2)
        #expect(callout[.foregroundColor] is NSColor)
        #expect(callout[.backgroundColor] is NSColor)
        for attributes in [underline, strike, highlight, superscript, subscriptText, callout] {
            for value in attributes.values {
                #expect(!String(describing: type(of: value)).contains("SwiftUI"))
            }
        }
    }

    @Test @MainActor func syntaxHighlightingUsesAppKitColors() throws {
        _ = NSApplication.shared
        let styled = MarkdownCodeHighlighter.highlighted(
            "const value = 42; // note",
            language: "javascript",
            fontSize: 15,
            paragraphStyle: NSMutableParagraphStyle()
        )
        var colors: Set<NSColor> = []
        styled.enumerateAttributes(in: NSRange(location: 0, length: styled.length)) { attributes, _, _ in
            if let color = attributes[.foregroundColor] {
                #expect(color is NSColor)
                if let color = color as? NSColor { colors.insert(color) }
            }
            if let font = attributes[.font] { #expect(font is NSFont) }
        }
        #expect(colors.count >= 3)
    }

    @Test @MainActor func plainCodeSkipsSyntaxHighlighting() throws {
        _ = NSApplication.shared
        let code = "let answer = 42\nprint(answer)"
        let plainLanguages: [String?] = [nil, "", "text", "txt", "plain", "plaintext", "none"]
        for language in plainLanguages {
            let styled = MarkdownCodeHighlighter.highlighted(
                code,
                language: language,
                fontSize: 15,
                paragraphStyle: NSMutableParagraphStyle()
            )
            var colors: Set<NSColor> = []
            styled.enumerateAttributes(
                in: NSRange(location: 0, length: styled.length)
            ) { attributes, _, _ in
                if let color = attributes[.foregroundColor] as? NSColor {
                    colors.insert(color)
                }
            }
            #expect(colors.count == 1, "\(language ?? "nil") produced token colours")
            #expect(colors.first?.isEqual(Theme.inkNSColor) == true)
            #expect(
                MarkdownCodeHighlighter.editorHighlighter.highlight(
                    code: code,
                    language: language
                ) == nil
            )
        }

        #expect(
            MarkdownCodeHighlighter.editorHighlighter.highlight(
                code: code,
                language: "swift"
            ) != nil
        )
    }

    @Test @MainActor func drawsEveryPreviewTextBlock() {
        _ = NSApplication.shared
        let layout = MarkdownLayoutCache.shared.layout(
            markdown: Self.source,
            width: 680,
            fontSize: 15,
            noteFolder: nil,
            obstacles: []
        )
        for block in layout.blocks {
            guard let attributed = block.attributed, attributed.length > 0 else { continue }
            let image = NSImage(size: NSSize(width: 680, height: max(8, block.textHeight)))
            image.lockFocus()
            attributed.draw(
                in: NSRect(x: 0, y: 0, width: 680, height: max(8, block.textHeight))
            )
            image.unlockFocus()
        }
    }

    @Test @MainActor func rendersTheWholeDocumentWithoutStackOverflow() {
        _ = NSApplication.shared
        let layout = MarkdownLayoutCache.shared.layout(
            markdown: Self.source,
            width: 680,
            fontSize: 15,
            noteFolder: nil,
            obstacles: []
        )
        #expect(layout.totalHeight > 0)
        #expect(layout.blocks.count > 100)
    }

    @Test @MainActor func malformedNestedMarkersDoNotOverflowTheStack() {
        _ = NSApplication.shared
        let pathological = String(repeating: "**a", count: 400)
            + "x"
            + String(repeating: "a**", count: 400)
        let layout = MarkdownLayoutCache.shared.layout(
            markdown: pathological,
            width: 680,
            fontSize: 15,
            noteFolder: nil,
            obstacles: []
        )
        #expect(layout.totalHeight > 0)
    }

    @Test @MainActor func everyFormulaInTheDocumentTypesets() {
        _ = NSApplication.shared
        let formulas = [
            #"a^2+b^2=c^2"#,
            #"E=mc^2"#,
            #"F=ma"#,
            #"\frac{a+b}{c+d}"#,
            #"\frac{\frac{a}{b}}{\frac{c}{d}}"#,
            #"x^2+x^3+x^n"#,
            #"H_2O"#,
            #"x_{i,j}"#,
            #"\sqrt{x}"#,
            #"\sqrt[3]{x}"#,
            #"\sqrt{a^2+b^2}"#,
            #"\sum_{i=1}^{n}i=\frac{n(n+1)}{2}"#,
            #"\prod_{i=1}^{n}i=n!"#,
            #"\lim_{x\to 0}\frac{\sin x}{x}=1"#,
            #"\int_a^b f(x)\,dx"#,
            #"\int_0^\infty e^{-x}\,dx=1"#,
            #"\frac{dy}{dx}"#,
            #"\frac{d^2y}{dx^2}"#,
            #"f'(x)=\lim_{h\to0}\frac{f(x+h)-f(x)}{h}"#,
            #"A=\begin{bmatrix}1 & 2 & 3\\4 & 5 & 6\\7 & 8 & 9\end{bmatrix}"#,
            #"B=\begin{pmatrix}a & b\\c & d\end{pmatrix}"#,
            #"f(x)=\begin{cases}x^2 & x\geq0\\-x & x<0\end{cases}"#,
            #"\vec{v}=\begin{bmatrix}x\\y\\z\end{bmatrix}"#,
            #"\vec{a}\cdot\vec{b}=|\vec{a}||\vec{b}|\cos\theta"#,
            #"\alpha,\beta,\gamma,\delta,\epsilon,\theta,\lambda,\mu,\pi,\sigma,\omega"#,
            #"\forall x\in\mathbb{R},\quad x^2\geq0"#,
            #"\exists x\in\mathbb{N}:x>10"#,
            #"\therefore \quad a=b"#,
            #"\begin{aligned}x+y&=10\\2x-y&=5\\3x&=15\\x&=5\end{aligned}"#,
            #"2H_2+O_2\rightarrow2H_2O"#,
            #"CO_2+H_2O\rightleftharpoons H_2CO_3"#,
            #"v=u+at"#,
            #"s=ut+\frac{1}{2}at^2"#,
            #"P=\frac{W}{t}"#,
            #"\sigma=\frac{F}{A}"#,
            #"\boxed{x=2 \quad \text{or} \quad x=3}"#,
        ]
        for latex in formulas {
            let rendered = MathRenderer.shared.renderDisplay(latex: latex, maxWidth: 602, fontSize: 19)
            #expect(rendered.image != nil, "Math failed: \(latex) — \(rendered.error ?? "")")
        }
    }

    @Test func inlineMathUsesParenthesisDelimiters() {
        let html = MarkdownInlineHTML.render("The theorem is \\(a^2+b^2=c^2\\).")
        #expect(html.contains("a^2+b^2=c^2"))
        #expect(html.contains("math-inline"))
    }

    @Test func inlineMapTracksNewSyntax() {
        #expect(MarkdownInlineMap(source: "==marked==").displayLength == 6)
        #expect(MarkdownInlineMap(source: "2^10^").displayLength == 3)
        #expect(MarkdownInlineMap(source: "H~2~O").displayLength == 3)
        #expect(MarkdownInlineMap(source: "[[Note|Alias]]").displayLength == 5)
        #expect(MarkdownInlineMap(source: "[[Note|Alias]]").sourceOffset(forDisplayOffset: 0) == 7)
        #expect(MarkdownInlineMap(source: "%%hidden%%visible").displayLength == 7)
        #expect(MarkdownInlineMap(source: "#tag").displayLength == 4)
        #expect(MarkdownInlineMap(source: "\\**not bold\\**").displayLength == 12)
    }
}

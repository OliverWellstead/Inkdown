import AppKit
import Foundation
import Testing
@testable import Inkdown
@testable import InkdownCore

@Suite("Remaining edge cases", .serialized)
struct CoverageEdgeCaseTests {
    @Test func symbolicFormatterKeepsAssociativityAndPrecedence() throws {
        let cases: [(String, [String: Double])] = [
            ("x - (y - z)", ["x": 9, "y": 4, "z": 1]),
            ("(x + y) * z", ["x": 2, "y": 3, "z": 4]),
            ("x / (y / z)", ["x": 24, "y": 6, "z": 2]),
            ("-(x + 1)^2", ["x": 2]),
        ]
        for (source, values) in cases {
            let formatted = try SymbolicMath.simplify(source)
            let original = try MathExpression(source)
            let roundTripped = try MathExpression(formatted)
            let expected = original.evaluate(values)
            let actual = roundTripped.evaluate(values)
            #expect(abs(expected - actual) < 1e-9, "\(source) formatted as \(formatted)")
        }
    }

    @Test func wikiLinksResolveTitlesContainingPeriodsAndDuplicates() {
        var source = CanvasDocument.blank()
        source.title = "Index"
        source.items[0].kind = .paragraph(ParagraphData(markdown: "See [[Release 1.2]]."))
        var first = CanvasDocument.blank()
        first.title = "Release 1.2"
        var second = CanvasDocument.blank()
        second.title = "Release 1.2"

        let graph = NoteGraph.build(from: [source, first, second])
        #expect(graph.edges.count == 2)
        #expect(Set(graph.edges.map(\.target)) == Set([first.id, second.id]))
        #expect(graph.nodes.filter { $0.title == "Release 1.2" }.count == 2)
    }

    @Test @MainActor func caretOnBlankLineRestoresEditableMetrics() throws {
        _ = NSApplication.shared
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        textView.string = "First\n\nSecond"
        let compactor = BlankLineCompactor()
        compactor.install(on: textView)

        let storage = try #require(textView.textStorage)
        let blankLocation = ("First\n" as NSString).length
        let compacted = storage.attributes(at: blankLocation, effectiveRange: nil)
        let compactFont = try #require(compacted[.font] as? NSFont)
        #expect(compactFont.pointSize == 1)

        textView.setSelectedRange(NSRange(location: blankLocation, length: 0))
        NotificationCenter.default.post(
            name: NSTextView.didChangeSelectionNotification,
            object: textView
        )
        let expanded = storage.attributes(at: blankLocation, effectiveRange: nil)
        let expandedFont = try #require(expanded[.font] as? NSFont)
        #expect(expandedFont.pointSize > 1)
        let style = expanded[.paragraphStyle] as? NSParagraphStyle
        #expect(style?.minimumLineHeight != 1)
        _ = compactor
    }

    @Test func importsNestedAndBlockScalarFrontmatter() throws {
        let source = """
        ---
        title: "Nested Note"
        author:
          name: Ada
          address:
            city: London
        tags:
          - maths
          - notes
        summary: |
          First line.
          Second line.
        ---

        Body text.
        """
        let imported = try #require(CanvasDocument.importedMarkdown(source))
        #expect(imported.title == "Nested Note")
        #expect(imported.frontmatter?["author.name"] == "Ada")
        #expect(imported.frontmatter?["author.address.city"] == "London")
        #expect(imported.frontmatter?["tags"] == "maths, notes")
        #expect(imported.frontmatter?["summary"] == "First line.\nSecond line.")
        #expect(imported.body.trimmingCharacters(in: .whitespacesAndNewlines) == "Body text.")
    }
}

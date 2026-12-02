import Testing
@testable import InkdownCore

@Suite("Inline caret mapping")
struct MarkdownInlineMapTests {
    private func offset(_ source: String, display: Int) -> Int {
        MarkdownInlineMap(source: source).sourceOffset(forDisplayOffset: display)
    }

    @Test func keepsPlainTextInPlace() {
        let map = MarkdownInlineMap(source: "Plain words")
        #expect(map.displayLength == 11)
        #expect(map.sourceOffset(forDisplayOffset: 0) == 0)
        #expect(map.sourceOffset(forDisplayOffset: 6) == 6)
        #expect(map.sourceOffset(forDisplayOffset: 99) == 11)
    }

    @Test func skipsBoldAndItalicMarkers() {
        let bold = "**bold** text"
        #expect(MarkdownInlineMap(source: bold).displayLength == 9)
        #expect(offset(bold, display: 0) == 2)
        #expect(offset(bold, display: 3) == 5)
        #expect(offset(bold, display: 5) == 9)
        #expect(offset(bold, display: 9) == 13)

        let italic = "a *quiet* night"
        #expect(offset(italic, display: 2) == 3)
        #expect(offset(italic, display: 8) == 10)

        let both = "***both***"
        #expect(offset(both, display: 0) == 3)
        #expect(offset(both, display: 4) == 10)
    }

    @Test func skipsCodeSpanMarkers() {
        let source = "use `swift build` now"
        #expect(offset(source, display: 4) == 5)
        #expect(offset(source, display: 16) == 18)
    }

    @Test func mapsLinkLabelsToTheirSource() {
        let source = "see [the notes](https://example.com) here"
        #expect(offset(source, display: 4) == 5)
        #expect(offset(source, display: 13) == 36)
        #expect(offset(source, display: 14) == 37)
    }

    @Test func mapsNestedFormattingInsideALink() {
        let source = "[**bold link**](x)"
        #expect(MarkdownInlineMap(source: source).displayLength == 9)
        #expect(offset(source, display: 6) == 9)
        #expect(offset(source, display: 9) == 18)
    }

    @Test func collapsesInlineMathToAttachments() {
        let source = "before $x^2$ after"
        let map = MarkdownInlineMap(source: source)
        #expect(map.displayLength == 14)
        #expect(map.sourceOffset(forDisplayOffset: 7) == 7)
        #expect(map.sourceOffset(forDisplayOffset: 8) == 12)
        #expect(map.sourceOffset(forDisplayOffset: 9) == 13)
    }

    @Test func escapedMarkersStayVisible() {
        let source = "\\*literal\\*"
        #expect(MarkdownInlineMap(source: source).displayLength == 9)
        #expect(offset(source, display: 0) == 1)
        #expect(offset(source, display: 8) == 10)
        #expect(offset(source, display: 9) == 11)
    }

    @Test func leavesUnmatchedMarkersLiteral() {
        let source = "2 * 3"
        #expect(MarkdownInlineMap(source: source).displayLength == 5)
        #expect(offset(source, display: 2) == 2)
        #expect(offset(source, display: 4) == 4)
    }

    @Test func handlesParagraphLineBreaks() {
        let source = "One **two**\nThree"
        #expect(MarkdownInlineMap(source: source).displayLength == 13)
        #expect(offset(source, display: 4) == 6)
        #expect(offset(source, display: 8) == 12)
        #expect(offset(source, display: 13) == 17)
    }

    @Test func mapsImageAltText() {
        let source = "![diagram](pic.png)"
        #expect(MarkdownInlineMap(source: source).displayLength == 7)
        #expect(offset(source, display: 0) == 2)
        #expect(offset(source, display: 7) == 19)
    }
}

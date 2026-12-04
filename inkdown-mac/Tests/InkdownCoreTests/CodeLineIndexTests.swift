import Foundation
import Testing
@testable import InkdownCore

@Suite("Code line index")
struct CodeLineIndexTests {
    @Test func mapsOffsetsToLinesAndColumns() {
        let index = CodeLineIndex("one\ntwo\nthree")
        #expect(index.lineCount == 3)
        #expect(index.position(at: 0).line == 1)
        #expect(index.position(at: 0).column == 1)
        #expect(index.position(at: 2).line == 1)
        #expect(index.position(at: 2).column == 3)
        #expect(index.position(at: 4).line == 2)
        #expect(index.position(at: 4).column == 1)
        #expect(index.position(at: 8).line == 3)
        #expect(index.position(at: 8).column == 1)
        #expect(index.position(at: 12).line == 3)
        #expect(index.position(at: 12).column == 5)
    }

    @Test func keepsTheEmptyLineAfterATrailingNewline() {
        let index = CodeLineIndex("one\n")
        #expect(index.lineCount == 2)
        #expect(index.position(at: 4).line == 2)
        #expect(index.position(at: 4).column == 1)
        #expect(index.start(ofLine: 1) == 0)
        #expect(index.start(ofLine: 2) == 4)
    }

    @Test func clampsOffsetsBeyondTheEnd() {
        let index = CodeLineIndex("one")
        #expect(index.position(at: 99).line == 1)
        #expect(index.position(at: 99).column == 4)
        #expect(index.lineNumber(at: -5) == 1)
        #expect(index.start(ofLine: 99) == 0)
    }

    @Test func tracksLineNumbersThroughUTF16Surrogates() {
        let index = CodeLineIndex("let value = \"🎉\"\nnext")
        let secondLine = ("let value = \"🎉\"\n" as NSString).length
        #expect(index.position(at: secondLine).line == 2)
        #expect(index.position(at: secondLine).column == 1)
        #expect(index.lineNumber(at: secondLine + 4) == 2)
    }
}

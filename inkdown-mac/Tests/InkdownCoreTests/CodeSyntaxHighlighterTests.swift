import Foundation
import Testing
@testable import InkdownCore

@Suite("Code syntax highlighting")
struct CodeSyntaxHighlighterTests {
    private func tokenMap(_ source: String, _ language: CodeLanguage) -> [String: CodeTokenKind] {
        var map: [String: CodeTokenKind] = [:]
        let ns = source as NSString
        for token in CodeSyntaxHighlighter.tokens(in: source, language: language) {
            map[ns.substring(with: token.range)] = token.kind
        }
        return map
    }

    private func tokens(_ source: String, _ language: CodeLanguage) -> [CodeToken] {
        CodeSyntaxHighlighter.tokens(in: source, language: language)
    }

    @Test func marksSwiftKeywordsStringsAndComments() {
        let source = "let name = \"hello\" // note"
        let map = tokenMap(source, .swift)
        #expect(map["let"] == .keyword)
        #expect(map["\"hello\""] == .string)
        #expect(map["// note"] == .comment)
        #expect(map["name"] == nil)
    }

    @Test func ignoresKeywordsInsideCommentsAndStrings() {
        let source = "// let x = \"y\"\nlet s = \"// keep\""
        let found = tokens(source, .swift)
        #expect(found.filter { $0.kind == .keyword }.count == 1)
        #expect(found.filter { $0.kind == .comment }.count == 1)
        let strings = found.filter { $0.kind == .string }
        #expect(strings.count == 1)
        #expect((source as NSString).substring(with: strings[0].range) == "\"// keep\"")
    }

    @Test func marksMultiLinePythonDocstrings() {
        let source = "\"\"\"one\ntwo\"\"\"\nname = \"x\""
        let map = tokenMap(source, .python)
        #expect(map["\"\"\"one\ntwo\"\"\""] == .string)
        #expect(map["\"x\""] == .string)
    }

    @Test func marksPreprocessorDirectives() {
        let source = "#include <stdio.h>\nint main(void) {}"
        let map = tokenMap(source, .c)
        #expect(map["#include <stdio.h>"] == .preprocessor)
        #expect(map["int"] == .keyword)
        #expect(map["void"] == .keyword)
        #expect(map["main"] == .function)
    }

    @Test func marksJSONLiterals() {
        let source = "{\"name\": \"Inkdown\", \"count\": 3, \"ok\": true}"
        let map = tokenMap(source, .json)
        #expect(map["\"name\""] == .string)
        #expect(map["\"Inkdown\""] == .string)
        #expect(map["3"] == .number)
        #expect(map["true"] == .constant)
    }

    @Test func marksMarkupTagsAndAttributes() {
        let source = "<div class=\"note\">hello</div>"
        let map = tokenMap(source, .html)
        #expect(map["div"] == .keyword)
        #expect(map["class"] == .attribute)
        #expect(map["\"note\""] == .string)
    }

    @Test func marksCSSDeclarations() {
        let source = "@media screen { .card { color: #2f6b4f; } }"
        let map = tokenMap(source, .css)
        #expect(map["@media"] == .keyword)
        #expect(map[".card"] == .type)
        #expect(map["color"] == .property)
        #expect(map["#2f6b4f"] == .number)
    }

    @Test func marksSQLKeywordsCaseInsensitively() {
        let source = "SELECT name FROM notes WHERE id = 3"
        let map = tokenMap(source, .sql)
        #expect(map["SELECT"] == .keyword)
        #expect(map["FROM"] == .keyword)
        #expect(map["WHERE"] == .keyword)
        #expect(map["3"] == .number)
    }

    @Test func marksRustAttributesAndLifetimes() {
        let source = "#[derive(Debug)]\nfn main(value: &'a str) {}"
        let map = tokenMap(source, .rust)
        #expect(map["#[derive(Debug)]"] == .attribute)
        #expect(map["fn"] == .keyword)
        #expect(map["main"] == .function)
        #expect(map["'a"] == .type)
    }

    @Test func keepsRangesAlignedAfterEmoji() {
        let source = "let value = \"🎉\"\n// let hidden\nlet next = 1"
        let found = tokens(source, .swift)
        let ns = source as NSString
        #expect(found.allSatisfy { NSMaxRange($0.range) <= ns.length })
        for (left, right) in zip(found, found.dropFirst()) {
            #expect(NSMaxRange(left.range) <= right.range.location)
        }
        #expect(found.filter { $0.kind == .keyword }.count == 2)
        #expect(found.filter { $0.kind == .comment }.count == 1)
        #expect(found.contains { ns.substring(with: $0.range) == "\"🎉\"" })
    }

    @Test func doesNotColourMarkdownOrPlainText() {
        #expect(tokens("# Heading", .markdown).isEmpty)
        #expect(tokens("let value = 1", .plainText).isEmpty)
        #expect(tokens("anything", .other).isEmpty)
    }
}

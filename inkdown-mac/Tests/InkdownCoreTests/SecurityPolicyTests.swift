import Foundation
import Testing
@testable import Inkdown
@testable import InkdownCore

@Suite("Security policy")
struct SecurityPolicyTests {
    @Test("Exported HTML drops script and data link schemes")
    func exportDropsDangerousLinkSchemes() {
        let javascript = MarkdownInlineHTML.render("[click](javascript:alert(1))")
        #expect(!javascript.contains("javascript:"))
        #expect(!javascript.contains("<a "))
        #expect(javascript.contains("click"))

        let data = MarkdownInlineHTML.render("[click](data:text/html;base64,PHNjcmlwdD4=)")
        #expect(!data.contains("data:"))
        #expect(!data.contains("<a "))

        let safe = MarkdownInlineHTML.render("[site](https://example.com)")
        #expect(safe.contains("href=\"https://example.com\""))
    }

    @Test("Exported HTML rebuilds allowlisted inline tags without attributes")
    func exportDropsInlineEventHandlers() {
        let html = MarkdownInlineHTML.render(
            "<span onclick=\"alert(1)\" style=\"color:red\">hi</span>"
        )
        #expect(!html.contains("onclick"))
        #expect(!html.contains("style="))
        #expect(html.contains("<span>hi</span>"))
    }

    @Test("Exported links reject entity and control-character obfuscation")
    func exportRejectsObfuscatedLinkSchemes() {
        let payloads = [
            "javascript&#58;alert(1)",
            "javascript&colon;alert(1)",
            "&#x6a;avascript:alert(1)",
            "java\tscript:alert(1)",
        ]
        for payload in payloads {
            let html = MarkdownInlineHTML.render("[click](\(payload))")
            #expect(!html.contains("<a "))
            #expect(!html.contains("javascript"))
            #expect(html.contains("click"))
        }
    }

    @Test("Raw HTML blocks are sanitised in HTML exports")
    func exportSanitisesRawHTMLBlocks() {
        var document = CanvasDocument.blank()
        document.items[0].kind = .paragraph(ParagraphData(markdown: """
        <div onclick="steal()">
        <script>alert(1)</script>
        <iframe src="https://example.com"></iframe>
        <a href="javascript:alert(2)" onmouseover="x()">bad</a>
        <img src="x" onerror="steal()">
        <details open><summary>Safe</summary>kept</details>
        </div>
        """))

        let html = DocumentExport.html(document)
        #expect(!html.contains("<script"))
        #expect(!html.contains("onclick"))
        #expect(!html.contains("onmouseover"))
        #expect(!html.contains("onerror"))
        #expect(!html.contains("<iframe"))
        #expect(!html.contains("javascript:"))
        #expect(html.contains("<details open>"))
        #expect(html.contains("kept"))
    }

    @Test("Reserved editing keys cannot become tool shortcuts")
    @MainActor
    func reservedKeysAreRejected() {
        let previous = CanvasTool.pen.shortcutKey
        defer {
            if previous.isEmpty {
                CanvasTool.pen.setShortcutKey("")
            } else {
                CanvasTool.pen.setShortcutKey(previous)
            }
        }
        #expect(!CanvasTool.pen.setShortcutKey("\u{1B}"))
        #expect(CanvasTool.pen.shortcutKey == previous)
    }

    @Test("Asset policy rejects symlinks that escape the notes folder")
    func assetPolicyResolvesSymlinks() throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory
            .appendingPathComponent("InkdownSecurity-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: root) }

        let safe = root.appendingPathComponent("safe.pdf")
        try Data("pdf".utf8).write(to: safe)
        #expect(URLPolicy.canOpenAsset(safe, notesFolder: root))

        let escape = root.appendingPathComponent("escape.pdf")
        try fileManager.createSymbolicLink(
            at: escape,
            withDestinationURL: URL(fileURLWithPath: "/etc/hosts")
        )
        #expect(!URLPolicy.canOpenAsset(escape, notesFolder: root))

        let outside = URL(fileURLWithPath: "/etc/hosts")
        #expect(!URLPolicy.canOpenAsset(outside, notesFolder: root))

        let svg = root.appendingPathComponent("active.svg")
        try Data("<svg/>".utf8).write(to: svg)
        #expect(!URLPolicy.canOpenAsset(svg, notesFolder: root))
    }
}

import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Inkdown
@testable import InkdownCore

/// Headless performance coverage for the largest recurring operations. These
/// run as part of `swift test`; they never launch the app or open a window.
@Suite("Performance", .serialized)
struct InkdownPerformanceTests {
    private func makeLargeDocument(
        paragraphCount: Int,
        title: String = "Large document"
    ) -> CanvasDocument {
        var document = CanvasDocument(title: title)
        document.items = (0..<paragraphCount).map { index in
            CanvasItem(
                x: PageMetrics.margin,
                y: Double(index) * 90 + PageMetrics.contentTop,
                width: PageMetrics.columnWidth,
                height: 72,
                kind: .paragraph(ParagraphData(markdown: """
                ## Section \(index)

                A paragraph with **bold**, `code`, $x^2 + y^2 = r^2$, and a [link](https://example.com).
                A second line with enough words to wrap across the measured column.
                """))
            )
        }
        return document
    }

    @Test func largeDocumentRoundTripStaysFast() throws {
        let document = makeLargeDocument(paragraphCount: 600)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try encoder.encode(document)
        let clock = ContinuousClock()
        let elapsed = try clock.measure {
            let decoded = try decoder.decode(CanvasDocument.self, from: data)
            #expect(decoded.items.count == 600)
        }
        #expect(elapsed < .milliseconds(600), "Large document round trip took \(elapsed)")
    }

    @Test func largeDocumentWordCountAndExportStayFast() {
        let document = makeLargeDocument(paragraphCount: 600)
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            #expect(document.wordCount > 10_000)
            #expect(document.markdownExport().count > 100_000)
        }
        #expect(elapsed < .milliseconds(900), "Large document analysis took \(elapsed)")
    }

    @Test func graphSamplingStaysFast() {
        let graph = GraphData.starter()
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for _ in 0..<12 {
                let curves = GraphPlotter.curves(for: graph, sampleCount: 900)
                #expect(!curves.isEmpty)
            }
        }
        #expect(elapsed < .milliseconds(600), "Graph sampling took \(elapsed)")
    }

    @Test func graphKeyPointsStayFast() {
        let graph = GraphData.starter()
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for _ in 0..<12 {
                let points = GraphPlotter.keyPoints(for: graph)
                #expect(!points.isEmpty)
            }
        }
        #expect(elapsed < .milliseconds(900), "Graph key points took \(elapsed)")
    }

    @Test func noteGraphLayoutOverALargeVaultStaysFast() {
        let nodes = (0..<260).map { index in
            NoteGraphNode(
                id: UUID(),
                title: "Note \(index)",
                folder: index.isMultiple(of: 3) ? "Archive" : "",
                tags: ["group\(index % 7)"],
                isFavorite: index.isMultiple(of: 11)
            )
        }
        let edges = (1..<nodes.count).map { index in
            NoteGraphEdge(
                id: "\(nodes[index - 1].id)-\(nodes[index].id)",
                source: nodes[index - 1].id,
                target: nodes[index].id,
                kind: "wiki"
            )
        }
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            let positions = NoteGraphLayout.compute(
                nodes: nodes,
                edges: edges,
                in: CGSize(width: 1_200, height: 800)
            )
            #expect(positions.count == nodes.count)
        }
        #expect(elapsed < .milliseconds(1_200), "Note-graph layout took \(elapsed)")
    }

    @Test @MainActor func summaryBuildingOverASyntheticVaultStaysFast() throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-summary-perf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let repository = NotesRepository(folderURL: folder)
        let workspace = Workspace(repository: repository)
        let documents = (0..<320).map { index in
            makeLargeDocument(paragraphCount: 5, title: "Note \(index)")
        }
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for document in documents {
                #expect(workspace.makeSummary(document).wordCount > 0)
            }
        }
        #expect(elapsed < .milliseconds(1_500), "Summary building took \(elapsed)")
    }

    @Test @MainActor func inkRedrawStaysFast() throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-ink-perf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let workspace = Workspace(repository: NotesRepository(folderURL: folder))
        workspace.createNote()

        // A realistic long ink session: 80 strokes of 160 sampled points.
        for stroke in 0..<80 {
            let baseY = 120.0 + Double(stroke % 40) * 24
            let points = (0..<160).map { index in
                Vec2(80 + Double(index) * 4, baseY + sin(Double(index) / 10) * 8)
            }
            _ = workspace.addDrawing(
                DrawingData(tool: .pen, points: points, lineWidth: 2),
                select: false
            )
        }

        let view = DrawingCanvasView(workspace: workspace)
        view.frame = CGRect(x: 0, y: 0, width: 900, height: 1_200)
        view.scale = 1
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            Issue.record("Could not allocate the ink bitmap")
            return
        }
        // Warm the AppKit drawing path before measuring.
        view.cacheDisplay(in: view.bounds, to: rep)

        let clock = ContinuousClock()
        let elapsed = clock.measure {
            view.cacheDisplay(in: view.bounds, to: rep)
        }
        #expect(elapsed < .milliseconds(1_200), "Ink redraw took \(elapsed)")
    }

    @Test func summaryInputsOverASyntheticVaultStayFast() {
        let documents = (0..<320).map { index in
            makeLargeDocument(paragraphCount: 5, title: "Note \(index)")
        }
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            var words = 0
            for document in documents {
                for item in document.items {
                    guard let paragraph = item.paragraph else { continue }
                    words += MarkdownParser.plainText(paragraph.markdown)
                        .split(whereSeparator: \.isWhitespace).count
                }
                #expect(document.tags.count >= 0)
            }
            #expect(words > 10_000)
        }
        #expect(elapsed < .milliseconds(1_500), "Summary inputs took \(elapsed)")
    }

    @Test @MainActor func sidebarSearchOverALargeVaultStaysFast() throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-perf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let repository = NotesRepository(folderURL: folder)
        for index in 0..<220 {
            var document = CanvasDocument.blank()
            document.title = "Vault Note \(index)"
            document.items[0].kind = .paragraph(ParagraphData(
                markdown: "Alpha beta gamma. Note \(index) with searchable prose and #tag\(index % 5)."
            ))
            try repository.save(document, at: nil)
        }
        let workspace = Workspace(repository: repository)
        let filter = Workspace.NoteFilter(query: "alpha")
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            #expect(workspace.notes(matching: filter).count == 220)
        }
        #expect(elapsed < .milliseconds(1_200), "Sidebar search took \(elapsed)")
    }

    @Test func manySmallMarkdownBlocksParseQuickly() {
        let markdown = (0..<1_500).map { index in
            "- Item \(index) with **formatting** and a #tag"
        }.joined(separator: "\n")
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            let blocks = MarkdownParser.parse(markdown)
            #expect(!blocks.isEmpty)
        }
        #expect(elapsed < .milliseconds(600), "Large markdown parse took \(elapsed)")
    }

    /// Every keystroke re-measures the page and re-wraps prose around floats.
    /// A layout cache smaller than the note, hashing whole paragraphs per
    /// lookup, or scanning every item per paragraph made that path hundreds of
    /// milliseconds long in a long note.
    @Test @MainActor func typingInALongNoteStaysFast() throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-typing-perf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let workspace = Workspace(repository: NotesRepository(folderURL: folder))

        var document = CanvasDocument(title: "Typing")
        document.items = (0..<300).map { index in
            CanvasItem(
                x: PageMetrics.margin,
                y: Double(index) * 90 + PageMetrics.contentTop,
                width: PageMetrics.columnWidth,
                height: 72,
                kind: .paragraph(ParagraphData(markdown: """
                ## Section \(index)

                A paragraph with **bold**, `code`, $x^2 + y^2 = r^2$, and a [link](https://example.com).
                A second line with enough words to wrap across the measured column.
                """))
            )
        }
        // A float makes the wrap-obstacle path do its real work.
        document.items.append(CanvasItem(
            x: 120,
            y: 400,
            width: 260,
            height: 180,
            kind: .chart(ChartData(title: "Floating chart"))
        ))
        workspace.activeDocument = document
        workspace.setCanvasLayout(width: 700, margin: 90)

        let paragraphIDs = try #require(workspace.activeDocument?.paragraphs.map(\.id))
        let target = paragraphIDs[paragraphIDs.count / 2]
        var markdown = try #require(
            workspace.activeDocument?.item(id: target)?.paragraph?.markdown
        )

        let clock = ContinuousClock()
        let typing = clock.measure {
            for _ in 0..<40 {
                markdown += "a"
                workspace.updateParagraphMarkdown(id: target, markdown: markdown)
            }
        }
        #expect(typing < .milliseconds(2_000), "Typing took \(typing)")

        // The same width and obstacles `ParagraphBox` measures with, so this
        // pass measures the settled page rather than a cold layout.
        let page = workspace.activeDocument
        let pageLayout = clock.measure {
            for item in page?.paragraphs ?? [] {
                guard let paragraph = item.paragraph else { continue }
                _ = MarkdownLayoutCache.shared.layout(
                    markdown: paragraph.markdown,
                    width: ParagraphMetrics.contentWidth(for: item.width),
                    fontSize: paragraph.fontSize,
                    noteFolder: folder,
                    obstacles: workspace.wrapObstacles(for: item)
                )
            }
        }
        #expect(pageLayout < .milliseconds(60), "Page layout took \(pageLayout)")

        let wrapping = clock.measure {
            for item in page?.paragraphs ?? [] {
                _ = workspace.wrapObstacles(for: item)
            }
        }
        #expect(wrapping < .milliseconds(8), "Wrapping took \(wrapping)")
    }

    /// A long note used to build a text view for every Markdown block on the
    /// page before anything was on screen: 600 text views, 2 s of first layout,
    /// and a 221 ms view pass on every publish. The canvas now windows item
    /// views to the visible page area plus one screen of overscan.
    @Test @MainActor func longNoteOnlyBuildsVisibleParagraphs() throws {
        _ = NSApplication.shared
        // The canvas deliberately builds the whole page when a screen reader
        // needs every item in the accessibility tree.
        guard !NSWorkspace.shared.isVoiceOverEnabled else { return }
        UserDefaults.standard.set(1.0, forKey: "inkdown.page-zoom")
        defer { UserDefaults.standard.removeObject(forKey: "inkdown.page-zoom") }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-window-perf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let workspace = Workspace(repository: NotesRepository(folderURL: folder))
        workspace.activeDocument = makeLargeDocument(paragraphCount: 300)
        workspace.setCanvasLayout(width: 700, margin: 90)

        let root = AnyView(
            CanvasView(
                workspace: workspace,
                onEditChart: { _ in },
                onEditGraph: { _ in },
                onEditImage: { _ in }
            )
            .frame(width: 900, height: 700)
        )
        let clock = ContinuousClock()
        var hosting: NSHostingView<AnyView>!
        let firstLayout = clock.measure {
            hosting = NSHostingView(rootView: root)
            hosting.frame = CGRect(x: 0, y: 0, width: 900, height: 700)
            hosting.layoutSubtreeIfNeeded()
        }
        let textViews = countTextViews(hosting)
        #expect(textViews < 80, "One screenful built \(textViews) text views")
        #expect(firstLayout < .milliseconds(1_200), "First page layout took \(firstLayout)")

        guard let target = workspace.activeDocument?.paragraphs[2].id,
              var markdown = workspace.activeDocument?.item(id: target)?.paragraph?.markdown
        else {
            Issue.record("The paragraph under the viewport is missing")
            return
        }
        let typing = clock.measure {
            for _ in 0..<20 {
                markdown += "a"
                workspace.updateParagraphMarkdown(id: target, markdown: markdown)
                hosting.layoutSubtreeIfNeeded()
            }
        }
        #expect(typing / 20 < .milliseconds(60), "A keystroke's view pass took \(typing / 20)")
    }

    @MainActor
    private func countTextViews(_ view: NSView) -> Int {
        var count = view is NSTextView ? 1 : 0
        for subview in view.subviews {
            count += countTextViews(subview)
        }
        return count
    }
}

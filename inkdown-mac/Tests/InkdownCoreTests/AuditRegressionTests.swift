import AppKit
import Foundation
import Testing
@testable import Inkdown
@testable import InkdownCore

@Suite("Audit regressions", .serialized)
struct AuditRegressionTests {
    // MARK: Workspace helpers

    @MainActor
    private static func makeWorkspace() throws -> (Workspace, URL) {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-audit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (Workspace(repository: NotesRepository(folderURL: folder)), folder)
    }

    // MARK: B-38 — wrapped table hit testing

    @Test @MainActor func mapsClicksOnWrappedTableRows() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        let wrapped = String(repeating: "wrapped cell words ", count: 18)
        let source = """
        | Header | B |
        | --- | --- |
        | \(wrapped) | 2 |
        | 3 | 4 |
        """
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: source)
        let item = try #require(workspace.activeDocument?.item(id: paragraphID))
        let layout = MarkdownLayoutCache.shared.layout(
            markdown: source,
            width: ParagraphMetrics.contentWidth(for: item.width),
            fontSize: item.paragraph?.fontSize ?? 15,
            noteFolder: workspace.folderURL
        )

        var top: CGFloat = 0
        guard let table = layout.blocks.first(where: {
            if case .table = $0.block { return true }
            return false
        }) else {
            Issue.record("The table did not render")
            return
        }
        for block in layout.blocks where block.id != table.id {
            top += block.height + block.spacingAfter
        }
        guard case .table(let headers, _, let rows) = table.block else { return }

        let headerHeight = MarkdownTableMetrics.rowHeight(
            headers,
            width: table.textWidth,
            columns: headers.count,
            fontSize: 10.5
        )
        let firstRowHeight = MarkdownTableMetrics.rowHeight(
            rows[0],
            width: table.textWidth,
            columns: headers.count,
            fontSize: 11.5
        )
        #expect(firstRowHeight > 30, "The first row should actually wrap")

        let point = CGPoint(
            x: ParagraphMetrics.horizontalPadding + 24,
            y: ParagraphMetrics.verticalPadding + top
                + headerHeight + firstRowHeight + 4
        )
        let target = try #require(workspace.tableEditTarget(for: item, at: point))
        #expect(target.row == 1)
    }

    // MARK: U-16 — accessibility actions act on the focused item

    @Test @MainActor func accessibilityActionsMoveAndLockTheFocusedItem() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let first = try #require(workspace.addChart(
            at: CGPoint(x: PageMetrics.margin + 20, y: PageMetrics.contentTop + 20)
        ))
        let second = try #require(workspace.addChart(
            at: CGPoint(x: PageMetrics.margin + 280, y: PageMetrics.contentTop + 20)
        ))
        let firstBefore = try #require(workspace.activeDocument?.item(id: first))
        let secondBefore = try #require(workspace.activeDocument?.item(id: second))
        workspace.selectOnly(first)

        workspace.nudgeItem(id: second, dx: 7, dy: 0)
        let firstAfter = try #require(workspace.activeDocument?.item(id: first))
        let secondAfter = try #require(workspace.activeDocument?.item(id: second))
        #expect(abs(firstAfter.x - firstBefore.x) < 0.001)
        #expect(abs(secondAfter.x - secondBefore.x - 7) < 0.001)
        #expect(workspace.selectedItemID == second)

        workspace.toggleLock(id: second)
        #expect(workspace.activeDocument?.item(id: second)?.isLocked == true)
        #expect(workspace.activeDocument?.item(id: first)?.isLocked == false)
    }

    // MARK: U-15 — trash restores into the original folder

    @Test func trashRestorePreservesTheNestedFolder() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-trash-folder-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let repository = NotesRepository(folderURL: folder)
        let projects = try repository.createFolder(named: "Projects")
        let client = try repository.createFolder(named: "Client X", in: projects)
        var document = CanvasDocument.blank()
        document.title = "Nested note"
        let url = try repository.save(document, at: nil, folder: client)
        try repository.delete(at: url)

        let trashed = try repository.trashedDocumentsThrowing()
        #expect(trashed.count == 1)
        #expect(trashed.first?.folder == client)

        let restored = try repository.restoreTrash(at: try #require(trashed.first?.url))
        #expect(repository.folderPath(for: restored) == client)
        #expect(repository.loadAll().documents.contains {
            $0.document.title == "Nested note"
        })
    }
}

@Suite("Chart data mutations")
struct ChartDataMutationTests {
    @Test func removingAMiddleRowKeepsExpressionsErrorsAndAnnotationsAligned() {
        let firstID = UUID()
        var chart = ChartData(
            labels: ["A", "B", "C"],
            series: [ChartSeries(
                id: firstID,
                name: "Series",
                values: [1, 2, 3],
                colorHex: "#112233",
                expressions: ["x", "x*2", "x*3"]
            )],
            errorBars: [ChartErrorBar(
                seriesID: firstID,
                lower: [0.1, 0.2, 0.3],
                upper: [0.4, 0.5, 0.6]
            )],
            annotations: [
                ChartAnnotation(text: "middle", seriesIndex: 0, pointIndex: 1),
                ChartAnnotation(text: "last", seriesIndex: 0, pointIndex: 2),
            ]
        )

        chart.removeRow(at: 1)

        #expect(chart.labels == ["A", "C"])
        #expect(chart.series[0].values == [1, 3])
        #expect(chart.series[0].expressions == ["x", "x*3"])
        #expect(chart.errorBars?.first?.lower == [0.1, 0.3])
        #expect(chart.errorBars?.first?.upper == [0.4, 0.6])
        #expect(chart.annotations?.count == 1)
        #expect(chart.annotations?.first?.text == "last")
        #expect(chart.annotations?.first?.pointIndex == 1)
    }

    @Test func removingASeriesDropsItsErrorBarsAndRemapsLaterAnnotations() {
        let first = ChartSeries(name: "First", values: [1, 2], colorHex: "#111111")
        let second = ChartSeries(name: "Second", values: [3, 4], colorHex: "#222222")
        let third = ChartSeries(name: "Third", values: [5, 6], colorHex: "#333333")
        var chart = ChartData(
            labels: ["A", "B"],
            series: [first, second, third],
            errorBars: [
                ChartErrorBar(seriesID: second.id, lower: [0, 0]),
                ChartErrorBar(seriesID: third.id, lower: [0, 0]),
            ],
            annotations: [
                ChartAnnotation(text: "second", seriesIndex: 1, pointIndex: 0),
                ChartAnnotation(text: "third", seriesIndex: 2, pointIndex: 1),
            ],
            trendLine: ChartTrendLine(kind: .linear, seriesIndex: 2)
        )

        chart.removeSeries(at: 1)

        #expect(chart.series.map(\.name) == ["First", "Third"])
        #expect(chart.errorBars?.map(\.seriesID) == [third.id])
        #expect(chart.annotations?.map(\.text) == ["third"])
        #expect(chart.annotations?.first?.seriesIndex == 1)
        #expect(chart.trendLine?.seriesIndex == 1)
    }

    @Test func csvReplacementKeepsChartStylingAndOnlyMatchingExpressions() {
        let seriesID = UUID()
        var chart = ChartData(
            title: "Styled chart",
            kind: .bar,
            labels: ["A", "B"],
            series: [ChartSeries(
                id: seriesID,
                name: "Authored",
                values: [1, 2],
                colorHex: "#ABCDEF",
                expressions: ["x", "x*2"]
            )],
            showLegend: false,
            errorBars: [ChartErrorBar(seriesID: seriesID, lower: [0, 0], upper: [1, 1])],
            annotations: [ChartAnnotation(text: "peak", seriesIndex: 0, pointIndex: 1)],
            xAxisLabel: "Month",
            yAxisLabel: "Total"
        )
        let imported = ChartData(
            title: "Imported",
            kind: .line,
            labels: ["A", "B"],
            series: [ChartSeries(name: "Imported", values: [7, 8], colorHex: "#000000")]
        )

        chart.replaceData(with: imported)

        #expect(chart.title == "Styled chart")
        #expect(chart.kind == .bar)
        #expect(chart.showLegend == false)
        #expect(chart.xAxisLabel == "Month")
        #expect(chart.yAxisLabel == "Total")
        #expect(chart.series[0].id == seriesID)
        #expect(chart.series[0].name == "Authored")
        #expect(chart.series[0].colorHex == "#ABCDEF")
        #expect(chart.series[0].values == [7, 8])
        #expect(chart.series[0].expressions == ["x", "x*2"])
        #expect(chart.errorBars != nil)

        let reshaped = ChartData(
            labels: ["A", "B", "C"],
            series: [ChartSeries(name: "Imported", values: [1, 2, 3], colorHex: "#000000")]
        )
        chart.replaceData(with: reshaped)
        #expect(chart.series[0].expressions == nil)
        #expect(chart.errorBars == nil)
        #expect(chart.annotations == nil)
    }
}

import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Inkdown
@testable import InkdownCore

/// Page zoom scales the whole page. The prose measure must not change with the
/// zoom, otherwise text re-flows under stored ink and the drawings appear not
/// to scale with it (B-019).
@Suite("Canvas zoom", .serialized)
struct CanvasZoomTests {
    @Test func measureIsAPagePropertyNotAZoomProperty() {
        let available = CGSize(width: 1_200, height: 800)
        let plain = CanvasPageGeometry.pageWidth(for: available.width)
        let capped = CanvasPageGeometry.pageWidth(
            for: available.width,
            readingLineWidthCap: 660
        )

        // The API has no zoom parameter on purpose: changing the zoom cannot
        // change the measure, so the text cannot re-flow while zooming.
        #expect(plain == 1_200 - CanvasPageGeometry.gutter * 2)
        #expect(capped == 660)
        #expect(
            CanvasPageGeometry.margin(for: available.width, pageWidth: capped)
                > CanvasPageGeometry.margin(for: available.width, pageWidth: plain)
        )

        let page = CanvasPageGeometry.documentSize(
            available: available,
            scale: 2,
            contentWidth: 0,
            contentHeight: 0,
            pageWidth: capped,
            margin: CanvasPageGeometry.margin(for: available.width, pageWidth: capped)
        )
        #expect(page.width == capped + 2 * CanvasPageGeometry.margin(
            for: available.width,
            pageWidth: capped
        ))
    }

    @Test func documentHeightStillCoversTheViewportAtEveryZoom() {
        for scale in [0.5, 1.0, 2.0, 4.0] {
            let page = CanvasPageGeometry.documentSize(
                available: CGSize(width: 900, height: 700),
                scale: scale,
                contentWidth: 300,
                contentHeight: 4_000,
                pageWidth: 836,
                margin: 32
            )
            #expect(page.height * scale >= 700)
            #expect(page.height >= 4_000)
        }
    }

    @Test @MainActor func inkCanvasScalesItsDrawing() throws {
        _ = NSApplication.shared
        let (workspace, folder) = try makeWorkspace(prefix: "scale")
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        _ = workspace.addDrawing(
            DrawingData(
                tool: .line,
                start: Vec2(100, 100),
                end: Vec2(300, 100),
                colorHex: "#FF0000",
                lineWidth: 4
            ),
            select: false
        )

        let view = DrawingCanvasView(workspace: workspace)
        view.frame = CGRect(x: 0, y: 0, width: 600, height: 600)
        view.scale = 2

        guard let rows = redPixelRows(in: view) else {
            Issue.record("The scaled ink layer did not render the test stroke")
            return
        }
        // A 2× scale maps page y 100 to display y 200, i.e. one third of the
        // 600-point view. A 1× render would leave the stroke near y 100.
        let fraction = Double(rows.mid) / Double(rows.height)
        #expect(abs(fraction - (200.0 / 600.0)) < 0.02)
    }

    @Test @MainActor func canvasZoomScalesInkWithTheText() throws {
        _ = NSApplication.shared
        let (workspace, folder) = try makeWorkspace(prefix: "canvas")
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let pageY = 260.0
        _ = workspace.addDrawing(
            DrawingData(
                tool: .line,
                start: Vec2(100, pageY),
                end: Vec2(300, pageY),
                colorHex: "#FF0000",
                lineWidth: 4
            ),
            select: false
        )

        UserDefaults.standard.set(2.0, forKey: "inkdown.page-zoom")
        defer { UserDefaults.standard.removeObject(forKey: "inkdown.page-zoom") }

        let root = CanvasView(workspace: workspace, onEditChart: { _ in }, onEditGraph: { _ in }, onEditImage: { _ in })
            .frame(width: 900, height: 700)
        let hosting = NSHostingView(rootView: root)
        hosting.frame = CGRect(x: 0, y: 0, width: 900, height: 700)
        hosting.layoutSubtreeIfNeeded()

        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds),
              let rows = redPixelRows(in: hosting) else {
            Issue.record("The canvas did not render the test stroke")
            return
        }
        // The stroke is at page y 260 and the page is at 2× zoom, so it must
        // appear at display y 520 of the 700-point viewport. Without the ink
        // scale it would sit at y 260, well outside this tolerance.
        let expected = pageY * 2 / hosting.bounds.height
        let fraction = Double(rows.mid) / Double(rep.pixelsHigh)
        #expect(abs(fraction - expected) < 0.02)
    }

    @MainActor
    private func makeWorkspace(prefix: String) throws -> (Workspace, URL) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "inkdown-\(prefix)-probe-\(UUID().uuidString)",
                isDirectory: true
            )
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (Workspace(repository: NotesRepository(folderURL: folder)), folder)
    }

    /// Rows containing the probe's red stroke, in bitmap coordinates.
    @MainActor
    private func redPixelRows(in view: NSView) -> (mid: Int, height: Int)? {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            return nil
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        var rows: [Int] = []
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                guard let color = rep.colorAt(x: x, y: y) else { continue }
                if color.redComponent > 0.8,
                   color.greenComponent < 0.3,
                   color.blueComponent < 0.3,
                   color.alphaComponent > 0.5 {
                    rows.append(y)
                    break
                }
            }
        }
        guard let first = rows.first, let last = rows.last else { return nil }
        return ((first + last) / 2, rep.pixelsHigh)
    }
}

/// The canvas builds views for the visible page area plus one screen of
/// overscan. Item positions and the page size come from the document, so
/// leaving out an off-screen view changes neither.
@Suite("Canvas render window", .serialized)
struct CanvasRenderWindowTests {
    @Test func windowIsTheVisiblePageAreaPlusOneScreen() {
        let window = CanvasRenderWindow.pageRect(
            displayRect: CGRect(x: 0, y: 2_000, width: 900, height: 700),
            scale: 2,
            overscan: 700
        )
        #expect(window.minY == 300)
        #expect(window.height == 1_750)
        #expect(window.width == 450)
    }

    @Test func offscreenItemsAreLeftOutAndPinnedItemsStay() {
        let visible = CanvasItem(
            x: 0, y: 100, width: 600, height: 80,
            kind: .paragraph(ParagraphData(markdown: "Visible"))
        )
        let below = CanvasItem(
            x: 0, y: 5_000, width: 600, height: 80,
            kind: .paragraph(ParagraphData(markdown: "Far below"))
        )
        let unmeasured = CanvasItem(
            x: 0, y: 9_000, width: 600, height: 0,
            kind: .paragraph(ParagraphData(markdown: ""))
        )
        let pinned = CanvasItem(
            x: 0, y: 7_000, width: 600, height: 240,
            kind: .chart(ChartData(title: "Selected chart"))
        )
        let kept = CanvasRenderWindow.visible(
            [visible, below, unmeasured, pinned],
            in: CGRect(x: 0, y: 0, width: 900, height: 700),
            keeping: [pinned.id]
        )
        #expect(kept.map(\.id) == [visible.id, unmeasured.id, pinned.id])
    }

    @Test @MainActor func scrollingMovesTheWindow() {
        let scroll = NSScrollView(frame: CGRect(x: 0, y: 0, width: 900, height: 700))
        scroll.documentView = NSView(frame: CGRect(x: 0, y: 0, width: 900, height: 8_000))
        let keeper = PageScrollKeeper()
        keeper.attach(scroll)

        scroll.contentView.scroll(to: CGPoint(x: 0, y: 3_200))
        scroll.reflectScrolledClipView(scroll.contentView)

        // The clip view's bounds notification is what keeps the window
        // following the reader; there is no scroll-position poll.
        #expect(abs(keeper.visibleRect.minY - 3_200) < 2)
        #expect(abs(keeper.visibleRect.height - 700) < 2)
    }
}

import AppKit
import Foundation
import Testing
@testable import Inkdown
@testable import InkdownCore

@Suite("Paragraph anchors", .serialized)
struct AnchorTests {
    private static let tableMarkdown = """
    | Name | Value |
    | --- | --- |
    | alpha | 1 |
    """

    private static func paragraph(_ markdown: String, y: Double) -> CanvasItem {
        CanvasItem(
            x: PageMetrics.margin,
            y: y,
            width: PageMetrics.columnWidth,
            height: 52,
            kind: .paragraph(ParagraphData(markdown: markdown))
        )
    }

    @MainActor
    private static func makeWorkspace(_ items: [CanvasItem]) throws -> Workspace {
        _ = NSApplication.shared
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-anchor-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        let repository = NotesRepository(folderURL: temp)
        try repository.prepare()
        try repository.save(
            CanvasDocument(title: "Anchor Test", items: items),
            at: nil
        )
        return Workspace(repository: repository)
    }

    @MainActor
    private static func paragraph(
        in workspace: Workspace,
        containing marker: String
    ) throws -> CanvasItem {
        try #require(workspace.activeDocument?.paragraphs.first {
            $0.paragraph?.markdown.contains(marker) == true
        })
    }

    @Test func anchorRoundTripsAndLegacyItemsStillDecode() throws {
        let paragraphID = UUID()
        let item = CanvasItem(
            x: 96,
            y: 140,
            width: 320,
            height: 200,
            kind: .image(ImageData(fileName: "plate")),
            anchor: CanvasAnchor(paragraphID: paragraphID, offsetY: 24)
        )

        let encoded = try JSONEncoder().encode(item)
        #expect(String(decoding: encoded, as: UTF8.self).contains("anchor"))
        let decoded = try JSONDecoder().decode(CanvasItem.self, from: encoded)
        #expect(decoded.anchor == CanvasAnchor(paragraphID: paragraphID, offsetY: 24))

        var legacy = item
        legacy.anchor = nil
        let legacyData = try JSONEncoder().encode(legacy)
        #expect(!String(decoding: legacyData, as: UTF8.self).contains("\"anchor\""))
        let legacyDecoded = try JSONDecoder().decode(CanvasItem.self, from: legacyData)
        #expect(legacyDecoded.anchor == nil)
    }

    @Test @MainActor func newFloatingObjectsAnchorToTheNearestParagraph() throws {
        let workspace = try Self.makeWorkspace([Self.paragraph("A short introduction.", y: 74)])
        let paragraph = try #require(workspace.activeDocument?.paragraphs.first)

        let imageID = try #require(workspace.addImage(
            fileName: "missing-plate",
            at: CGPoint(x: 96, y: paragraph.y + 12)
        ))
        let chartID = try #require(workspace.addChart(
            at: CGPoint(x: 360, y: paragraph.y + 24)
        ))
        let graphID = try #require(workspace.addGraph(
            at: CGPoint(x: 96, y: paragraph.y + 36)
        ))

        for id in [imageID, chartID, graphID] {
            let item = try #require(workspace.activeDocument?.item(id: id))
            #expect(item.anchor?.paragraphID == paragraph.id)
            #expect(item.anchor != nil)
        }
    }

    @Test @MainActor func anchoredObjectMovesWhenTextAboveItGrows() throws {
        let workspace = try Self.makeWorkspace([
            Self.paragraph("Short text above.", y: 74),
            Self.paragraph(Self.tableMarkdown, y: 160),
            Self.paragraph("The anchored paragraph.", y: 280),
        ])
        let first = try Self.paragraph(in: workspace, containing: "Short text above")
        let anchorParagraph = try Self.paragraph(in: workspace, containing: "anchored paragraph")
        let imageID = try #require(workspace.addImage(
            fileName: "missing-plate",
            at: CGPoint(x: 96, y: anchorParagraph.y + 18)
        ))
        let before = try #require(workspace.activeDocument?.item(id: imageID))
        let beforeOffset = try #require(before.anchor?.offsetY)

        workspace.updateParagraphMarkdown(
            id: first.id,
            markdown: Array(repeating: "A much longer line of prose that wraps several times across the column.", count: 14)
                .joined(separator: "\n\n")
        )

        let after = try #require(workspace.activeDocument?.item(id: imageID))
        let paragraphAfter = try #require(workspace.activeDocument?.item(id: anchorParagraph.id))
        #expect(after.anchor?.paragraphID == anchorParagraph.id)
        #expect(abs((after.anchor?.offsetY ?? 0) - beforeOffset) < 0.001)
        #expect(after.y > before.y)
        #expect(paragraphAfter.y > anchorParagraph.y)
        #expect(abs(after.y - (paragraphAfter.y + beforeOffset)) < 0.001)
    }

    @Test @MainActor func releasingAnAnchorLeavesTheObjectAtItsPagePosition() throws {
        let workspace = try Self.makeWorkspace([
            Self.paragraph("Short text above.", y: 74),
            Self.paragraph(Self.tableMarkdown, y: 160),
            Self.paragraph("The anchored paragraph.", y: 280),
        ])
        let first = try Self.paragraph(in: workspace, containing: "Short text above")
        let anchorParagraph = try Self.paragraph(in: workspace, containing: "anchored paragraph")
        let imageID = try #require(workspace.addImage(
            fileName: "missing-plate",
            at: CGPoint(x: 96, y: anchorParagraph.y + 18)
        ))
        let anchored = try #require(workspace.activeDocument?.item(id: imageID))
        #expect(anchored.anchor != nil)

        workspace.toggleAnchor(id: imageID)
        let released = try #require(workspace.activeDocument?.item(id: imageID))
        #expect(released.anchor == nil)
        #expect(!workspace.isAnchored(id: imageID))

        workspace.updateParagraphMarkdown(
            id: first.id,
            markdown: Array(repeating: "A much longer line of prose that wraps several times across the column.", count: 14)
                .joined(separator: "\n\n")
        )
        let after = try #require(workspace.activeDocument?.item(id: imageID))
        #expect(abs(after.y - released.y) < 0.001)
    }

    @Test @MainActor func deletingTheAnchorParagraphReleasesTheObject() throws {
        let workspace = try Self.makeWorkspace([Self.paragraph("Short text.", y: 74)])
        let paragraph = try #require(workspace.activeDocument?.paragraphs.first)
        let imageID = try #require(workspace.addImage(
            fileName: "missing-plate",
            at: CGPoint(x: 96, y: paragraph.y + 18)
        ))
        let before = try #require(workspace.activeDocument?.item(id: imageID))

        workspace.deleteItem(id: paragraph.id)

        let after = try #require(workspace.activeDocument?.item(id: imageID))
        #expect(after.anchor == nil)
        #expect(abs(after.y - before.y) < 0.001)
        #expect(workspace.activeDocument?.paragraphs.isEmpty == true)
    }

    @Test @MainActor func mergingProseRunsRemapsAnchorsToTheSurvivingParagraph() throws {
        let workspace = try Self.makeWorkspace([
            Self.paragraph("Before the table.", y: 74),
            Self.paragraph(Self.tableMarkdown, y: 180),
            Self.paragraph("After the table.", y: 300),
        ])
        let before = try Self.paragraph(in: workspace, containing: "Before")
        let after = try Self.paragraph(in: workspace, containing: "After")
        let table = try #require(workspace.activeDocument?.paragraphs.first {
            $0.paragraph?.markdown.hasPrefix("|") == true
        })

        let imageID = try #require(workspace.addImage(
            fileName: "missing-plate",
            at: CGPoint(x: 96, y: after.y + 10)
        ))
        let image = try #require(workspace.activeDocument?.item(id: imageID))
        #expect(image.anchor?.paragraphID == after.id)
        let offset = try #require(image.anchor?.offsetY)

        workspace.deleteItem(id: table.id)

        let merged = try Self.paragraph(in: workspace, containing: "Before")
        let movedImage = try #require(workspace.activeDocument?.item(id: imageID))
        #expect(merged.id == before.id)
        #expect(workspace.activeDocument?.paragraphs.count == 1)
        #expect(movedImage.anchor?.paragraphID == merged.id)
        #expect(abs(movedImage.y - (merged.y + offset)) < 0.001)
    }

    @Test @MainActor func duplicatingANoteRewritesAnchorsToTheCopiedParagraph() throws {
        let workspace = try Self.makeWorkspace([Self.paragraph("Original text.", y: 74)])
        let originalParagraph = try #require(workspace.activeDocument?.paragraphs.first)
        let originalID = try #require(workspace.activeDocument?.id)
        _ = try #require(workspace.addImage(
            fileName: "missing-plate",
            at: CGPoint(x: 96, y: originalParagraph.y + 12)
        ))

        workspace.duplicateNote(id: originalID)

        let copy = try #require(workspace.activeDocument)
        let copiedParagraph = try #require(copy.paragraphs.first)
        let copiedImage = try #require(copy.items.first { $0.image != nil })
        let copiedAnchor = try #require(copiedImage.anchor)
        #expect(copy.id != originalID)
        #expect(copiedParagraph.id != originalParagraph.id)
        #expect(copiedAnchor.paragraphID == copiedParagraph.id)
    }
}

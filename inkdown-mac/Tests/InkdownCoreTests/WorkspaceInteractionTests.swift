import AppKit
import Foundation
import Testing
@testable import Inkdown
@testable import InkdownCore

/// Automated interaction coverage for the canvas state machine. These exercise
/// the same commands the UI calls without mounting a window or launching the
/// application.
@Suite("Workspace interactions", .serialized)
struct WorkspaceInteractionTests {
    @MainActor
    private static func makeWorkspace() throws -> (Workspace, URL) {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-interactions-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (Workspace(repository: NotesRepository(folderURL: folder)), folder)
    }

    @Test @MainActor func opensClosesAndReopensTabs() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }

        let first = try #require(workspace.activeDocument?.id)
        #expect(workspace.openTabs.map(\.id) == [first])

        workspace.newTab()
        let second = try #require(workspace.activeDocument?.id)
        #expect(second != first)
        #expect(workspace.openTabs.map(\.id) == [first, second])

        workspace.closeActiveTab()
        #expect(workspace.activeDocument?.id == first)
        #expect(workspace.openTabs.map(\.id) == [first])

        workspace.reopenLastClosedTab()
        #expect(workspace.activeDocument?.id == second)
        #expect(workspace.openTabs.map(\.id) == [first, second])

        workspace.activateTab(first)
        #expect(workspace.activeDocument?.id == first)
        #expect(workspace.openTabs.map(\.id) == [first, second])

        workspace.closeTab(id: second)
        #expect(workspace.activeDocument?.id == first)
        #expect(workspace.openTabs.map(\.id) == [first])

        workspace.reopenLastClosedTab()
        #expect(workspace.activeDocument?.id == second)
        #expect(workspace.openTabs.map(\.id) == [first, second])

        workspace.closeActiveTab()
        #expect(workspace.activeDocument?.id == first)
        workspace.closeActiveTab()
        #expect(workspace.activeDocument == nil)
        #expect(workspace.openTabs.isEmpty)

        workspace.reopenLastClosedTab()
        #expect(workspace.activeDocument?.id == first)
        #expect(workspace.openTabs.map(\.id) == [first])
    }

    @Test @MainActor func newNoteTitleFollowsFirstLineUntilRenamed() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()

        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "V")
        #expect(workspace.activeDocument?.title == "V")

        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Validation Note Alpha")
        #expect(workspace.activeDocument?.title == "Validation Note Alpha")

        workspace.renameActiveNote("Chosen Title")
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Changed prose")
        #expect(workspace.activeDocument?.title == "Chosen Title")
    }

    @Test @MainActor func groupsMovesSnapsAndLocksObjects() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()

        let first = try #require(workspace.addChart(
            at: CGPoint(x: PageMetrics.margin + 20, y: PageMetrics.contentTop + 20)
        ))
        let second = try #require(workspace.addChart(
            at: CGPoint(x: PageMetrics.margin + 280, y: PageMetrics.contentTop + 20)
        ))

        workspace.selectedItemIDs = [first, second]
        workspace.selectedItemID = first
        workspace.groupSelection()
        let firstItem = try #require(workspace.activeDocument?.item(id: first))
        let secondItem = try #require(workspace.activeDocument?.item(id: second))
        #expect(firstItem.groupID != nil)
        #expect(firstItem.groupID == secondItem.groupID)

        workspace.moveItem(id: first, to: CGPoint(x: PageMetrics.margin + 3, y: firstItem.y + 40))
        let snapped = try #require(workspace.activeDocument?.item(id: first))
        #expect(abs(snapped.x - PageMetrics.margin) < 0.001)
        let movedMember = try #require(workspace.activeDocument?.item(id: second))
        #expect(abs(movedMember.x - secondItem.x - (snapped.x - firstItem.x)) < 0.001)

        workspace.setLocked(id: first, true)
        let locked = try #require(workspace.activeDocument?.item(id: first))
        #expect(locked.isLocked)
        workspace.moveItem(id: first, to: CGPoint(x: 400, y: 400))
        #expect(abs((workspace.activeDocument?.item(id: first)?.x ?? 0) - locked.x) < 0.001)

        workspace.selectedItemIDs = [first, second]
        workspace.ungroupSelection()
        #expect(workspace.activeDocument?.item(id: second)?.groupID == nil)
    }

    @Test @MainActor func alignsAndDistributesSelectedObjects() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()

        let ids = [
            try #require(workspace.addChart(at: CGPoint(x: 110, y: 200))),
            try #require(workspace.addChart(at: CGPoint(x: 300, y: 360))),
            try #require(workspace.addChart(at: CGPoint(x: 480, y: 520))),
        ]
        workspace.selectedItemIDs = Set(ids)
        workspace.selectedItemID = ids[0]
        workspace.alignSelection(.left)
        let lefts = ids.compactMap { workspace.activeDocument?.item(id: $0)?.x }
        #expect(Set(lefts.map { ($0 * 100).rounded() / 100 }).count == 1)

        workspace.distributeSelection(horizontal: true)
        let frames = ids.compactMap { workspace.activeDocument?.item(id: $0) }.sorted { $0.x < $1.x }
        #expect(frames.count == 3)
        let firstGap = frames[1].x - frames[0].maxX
        let secondGap = frames[2].x - frames[1].maxX
        #expect(abs(firstGap - secondGap) < 0.5)
    }

    @Test @MainActor func movesANoteIntoASidebarFolder() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let noteID = try #require(workspace.activeDocument?.id)
        let archive = try #require(workspace.createFolder(named: "Archive", in: ""))

        workspace.moveNote(id: noteID, to: archive)

        let summary = try #require(workspace.notes.first { $0.id == noteID })
        #expect(summary.folder == archive)
        #expect(workspace.folders.contains(archive))
    }

    @Test @MainActor func createsAStandaloneTextBoxOutsideTheProseFlow() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let paragraphCount = try #require(workspace.activeDocument?.paragraphs.count)

        let id = try #require(workspace.addTextBox(at: CGPoint(x: 210, y: 300)))
        var item = try #require(workspace.activeDocument?.item(id: id))
        let emptySize = CGSize(width: item.width, height: item.height)

        workspace.updateTextBoxText(id: id, text: "A separate green note")
        item = try #require(workspace.activeDocument?.item(id: id))
        let shortSize = CGSize(width: item.width, height: item.height)

        workspace.updateTextBoxText(
            id: id,
            text: "A much longer standalone note that wraps inside the page and makes the box grow to fit every line."
        )
        item = try #require(workspace.activeDocument?.item(id: id))
        let longSize = CGSize(width: item.width, height: item.height)
        workspace.setTextBoxFontSize(id: id, size: 20)

        let document = try #require(workspace.activeDocument)
        item = try #require(document.item(id: id))
        #expect(item.textBox?.text.hasPrefix("A much longer") == true)
        #expect(item.textBox?.fontSize == 20)
        #expect(item.paragraph == nil)
        #expect(emptySize.width == 120)
        #expect(emptySize.height > 0)
        #expect(shortSize.width > emptySize.width)
        #expect(longSize.height > shortSize.height)
        #expect(item.height > longSize.height)
        #expect(item.width <= Double(workspace.layoutWidth) - item.x - 16)
        #expect(document.textBoxItems.count == 1)
        #expect(document.paragraphs.count == paragraphCount)
    }

    @Test @MainActor func reconcilingDiskKeepsUnsavedInk() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()

        let drawing = DrawingData(
            tool: .line,
            start: Vec2(40, 40),
            end: Vec2(180, 110),
            colorHex: "#25221C",
            lineWidth: 2,
            filled: false
        )
        let id = try #require(workspace.addDrawing(drawing, select: false))
        #expect(workspace.activeDocument?.item(id: id) != nil)

        workspace.reconcileWithDisk()

        #expect(workspace.activeDocument?.item(id: id) != nil)
    }

    @Test @MainActor func migratesOnlyImageLikeWikiReferences() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let id = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: id, markdown: """
        [[Mathematics]]
        [[Mathematics|Open notes]]
        [[Physics#Mechanics]]
        [[diagram.png]]
        ![[already-an-image.png]]
        """)

        workspace.migrateImageReferences(id: id)
        let markdown = try #require(workspace.activeDocument?.item(id: id)?.paragraph?.markdown)
        #expect(markdown.contains("[[Mathematics]]"))
        #expect(markdown.contains("[[Mathematics|Open notes]]"))
        #expect(markdown.contains("[[Physics#Mechanics]]"))
        #expect(markdown.contains("![[diagram.png]]"))
        #expect(markdown.contains("![[already-an-image.png]]"))
        #expect(!markdown.contains("![[Mathematics]]"))
    }

    @Test @MainActor func movesFoldersAndTheirNotes() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }

        let archive = try #require(workspace.createFolder(named: "Archive", in: ""))
        let projects = try #require(workspace.createFolder(named: "Projects", in: ""))
        let nested = try #require(workspace.createFolder(named: "2026", in: projects))
        workspace.createNote(in: nested)
        let noteID = try #require(workspace.activeDocument?.id)

        workspace.moveFolder(path: projects, to: archive)

        #expect(workspace.folders.contains("Archive/Projects"))
        #expect(workspace.folders.contains("Archive/Projects/2026"))
        #expect(workspace.selectedFolder == "Archive/Projects/2026")
        #expect(workspace.notes.first { $0.id == noteID }?.folder == "Archive/Projects/2026")
        #expect(workspace.activeDocument?.id == noteID)

        workspace.moveFolder(path: "Archive/Projects", to: "Archive/Projects/2026")
        #expect(workspace.folderWarning == "A folder can’t be moved inside itself.")
        #expect(workspace.folders.contains("Archive/Projects/2026"))
    }

    @Test @MainActor func taskTogglesTargetTheClickedRow() throws {
        #expect(WYSIWYGEditor.taskToggleOffset(old: "- [ ] task", new: "- [x] task") == 6)
        #expect(WYSIWYGEditor.taskToggleOffset(old: "- [x] task", new: "- [ ] task") == 6)
        #expect(WYSIWYGEditor.taskToggleOffset(old: "plain", new: "plane") == nil)
    }

    @Test @MainActor func backgroundAutosaveWritesTheNoteOffTheMainThread() async throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-background-save-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let repository = NotesRepository(folderURL: folder)
        let workspace = Workspace(repository: repository)
        workspace.createNote()
        let id = try #require(workspace.activeDocument?.id)
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)

        workspace.updateParagraphMarkdown(
            id: paragraphID,
            markdown: "# Written in the background"
        )
        workspace.saveInBackground()
        await workspace.waitForPendingBackgroundSave()

        let report = repository.loadAll()
        let stored = try #require(report.documents.first { $0.document.id == id })
        #expect(stored.document.paragraphs.first?.paragraph?.markdown
            == "# Written in the background")
        guard case .saved = workspace.saveState else {
            Issue.record("Background save ended in \(workspace.saveState)")
            return
        }
    }

    @Test @MainActor func editsMadeDuringABackgroundSaveStayQueued() async throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-background-edit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let repository = NotesRepository(folderURL: folder)
        let workspace = Workspace(repository: repository)
        workspace.createNote()
        let id = try #require(workspace.activeDocument?.id)
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)

        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "First version")
        workspace.saveInBackground()
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Second version")
        await workspace.waitForPendingBackgroundSave()

        // The write may have captured either version, but the newer text must
        // still be marked dirty and reach disk on the next flush.
        workspace.saveInBackground()
        await workspace.waitForPendingBackgroundSave()
        let report = repository.loadAll()
        let stored = try #require(report.documents.first { $0.document.id == id })
        #expect(stored.document.paragraphs.first?.paragraph?.markdown == "Second version")
    }

    @Test @MainActor func drawingOverlayOnlyClaimsSelectClicksOnInk() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()

        let container = NSView(frame: CGRect(x: 0, y: 0, width: 500, height: 500))
        let layer = DrawingCanvasView(workspace: workspace)
        layer.frame = container.bounds
        container.addSubview(layer)

        layer.tool = .select
        #expect(layer.hitTest(NSPoint(x: 40, y: 40)) == nil)

        layer.tool = .pen
        #expect(layer.hitTest(NSPoint(x: 40, y: 40)) === layer)
    }

    @Test @MainActor func insertsStyledCalloutBlocksWithABodyCaret() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()

        let id = try #require(workspace.addCallout(style: .warning))
        let markdown = try #require(
            workspace.activeDocument?.item(id: id)?.paragraph?.markdown
        )
        #expect(markdown == "> [!warning] Warning\n> ")
        #expect(workspace.pendingEditParagraphID == id)
        #expect(workspace.takePendingCaretOffset(for: id) == markdown.utf16.count)

        let firstBlock = try #require(MarkdownParser.parse(markdown).first)
        guard case .callout(let kind, let title, let text, _) = firstBlock else {
            Issue.record("Inserted markdown did not parse as a callout")
            return
        }
        #expect(kind == "warning")
        #expect(title == "Warning")
        #expect(text.isEmpty)
    }

    @Test @MainActor func editsTablesInsideMixedProseBlocks() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let id = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: id, markdown: """
        Intro

        | A | B |
        | --- | --- |
        | 1 | 2 |

        After
        """)
        let item = try #require(workspace.activeDocument?.item(id: id))
        let width = ParagraphMetrics.contentWidth(for: item.width)
        let layout = MarkdownLayoutCache.shared.layout(
            markdown: item.paragraph?.markdown ?? "",
            width: width,
            fontSize: item.paragraph?.fontSize ?? 15,
            noteFolder: workspace.folderURL
        )
        var top: CGFloat = 0
        var tableY: CGFloat?
        for block in layout.blocks {
            if case .table = block.block {
                tableY = ParagraphMetrics.verticalPadding + top + block.height / 2
                break
            }
            top += block.height + block.spacingAfter
        }
        let point = CGPoint(
            x: ParagraphMetrics.horizontalPadding + 40,
            y: try #require(tableY)
        )
        let target = try #require(workspace.tableEditTarget(for: item, at: point))
        #expect(target.markdown.contains("| 1 | 2 |"))

        workspace.replaceTable(
            in: id,
            range: target.range,
            with: "| A | B |\n| --- | --- |\n| 9 | 2 |"
        )
        let updated = try #require(workspace.activeDocument?.item(id: id)?.paragraph?.markdown)
        #expect(updated.contains("| 9 | 2 |"))
        #expect(updated.contains("Intro"))
        #expect(updated.contains("After"))
    }

    @Test @MainActor func editsReferenceLinkTables() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let id = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: id, markdown: """
        Intro

        | [A][ref] | B |
        | --- | --- |
        | 1 | 2 |

        [ref]: https://example.com
        """)
        let item = try #require(workspace.activeDocument?.item(id: id))
        let point = try #require(Self.firstTableClick(in: workspace, item: item))
        let target = try #require(workspace.tableEditTarget(for: item, at: point))
        #expect(target.markdown.contains("[A][ref]"))
    }

    @Test @MainActor func editsTablesWithLenientSeparators() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }

        let variants = [
            "| A | B |\n| -- | -- |\n| 1 | 2 |",
            "| A | B |\n| --- |\n| 1 | 2 |",
        ]
        for source in variants {
            workspace.createNote()
            let id = try #require(workspace.activeDocument?.paragraphs.first?.id)
            workspace.updateParagraphMarkdown(id: id, markdown: source)
            let item = try #require(workspace.activeDocument?.item(id: id))
            let point = try #require(Self.firstTableClick(in: workspace, item: item))
            #expect(workspace.tableEditTarget(for: item, at: point) != nil)
        }
    }

    @Test @MainActor func refitsProseToTheCanvasColumn() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let id = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(
            id: id,
            markdown: String(repeating: "Text should fill the window. ", count: 24)
        )

        workspace.setCanvasLayout(width: 1100, margin: 32)
        let wide = try #require(workspace.activeDocument?.item(id: id))
        #expect(abs(wide.x - 32) < 0.001)
        #expect(abs(wide.width - 1100) < 0.001)

        workspace.setCanvasLayout(width: 360, margin: 16)
        let narrow = try #require(workspace.activeDocument?.item(id: id))
        #expect(abs(narrow.x - 16) < 0.001)
        #expect(abs(narrow.width - 360) < 0.001)
        #expect(narrow.height > wide.height)

        let expected = ParagraphMetrics.boxHeight(
            markdown: try #require(narrow.paragraph?.markdown),
            width: 360,
            fontSize: try #require(narrow.paragraph?.fontSize),
            noteFolder: workspace.folderURL
        )
        #expect(abs(narrow.height - expected) < 0.5)

        // A note created while the canvas is already fitted must adopt the
        // current column instead of keeping the default page width.
        workspace.setCanvasLayout(width: 1000, margin: 24)
        workspace.createNote()
        let freshID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.setCanvasLayout(width: 1000, margin: 24)
        let fresh = try #require(workspace.activeDocument?.item(id: freshID))
        #expect(abs(fresh.x - 24) < 0.001)
        #expect(abs(fresh.width - 1000) < 0.001)
    }

    @MainActor
    private static func firstTableClick(in workspace: Workspace, item: CanvasItem) -> CGPoint? {
        guard let paragraph = item.paragraph else { return nil }
        let layout = MarkdownLayoutCache.shared.layout(
            markdown: paragraph.markdown,
            width: ParagraphMetrics.contentWidth(for: item.width),
            fontSize: paragraph.fontSize,
            noteFolder: workspace.folderURL,
            obstacles: workspace.wrapObstacles(for: item)
        )
        var top: CGFloat = 0
        for block in layout.blocks {
            if case .table = block.block {
                return CGPoint(
                    x: ParagraphMetrics.horizontalPadding + 40,
                    y: ParagraphMetrics.verticalPadding + top + block.height / 2
                )
            }
            top += block.height + block.spacingAfter
        }
        return nil
    }

    @Test @MainActor func importsTextAndCleansUnreferencedImages() async throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }

        let markdownURL = folder.appendingPathComponent("Imported.md")
        try "# Imported\n\nSome words.".write(to: markdownURL, atomically: true, encoding: .utf8)
        #expect(workspace.importFile(at: markdownURL))
        #expect(workspace.activeDocument?.title == "Imported")
        #expect(workspace.activeDocument?.paragraphs.first?.paragraph?.markdown.contains("Some words") == true)

        _ = try workspace.repository.storeImage(Data([0x01]))
        workspace.cleanupUnreferencedImages()
        await workspace.waitForPendingImageCleanup()
        #expect(workspace.repository.imageFiles().isEmpty)
    }

    @Test @MainActor func imageCleanupProtectsTrashTemplatesAndBackups() async throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let repository = workspace.repository

        let trashedImage = try repository.storeImage(Data([0x01]), fileExtension: "png")
        let templateImage = try repository.storeImage(Data([0x02]), fileExtension: "png")
        let backupImage = try repository.storeImage(Data([0x03]), fileExtension: "png")
        let unusedImage = try repository.storeImage(Data([0x04]), fileExtension: "png")

        func document(title: String, image: String?) -> CanvasDocument {
            var document = CanvasDocument(title: title)
            document.items = [CanvasItem(
                x: 0, y: 0, width: 500, height: 120,
                kind: .paragraph(ParagraphData(
                    markdown: image.map { "![[\($0)]]" } ?? "No picture"
                ))
            )]
            return document
        }

        let trashURL = try repository.save(document(title: "Trash", image: trashedImage), at: nil)
        try repository.delete(at: trashURL)
        try repository.saveTemplate(
            document(title: "Template", image: templateImage),
            name: "Image template"
        )
        let backupURL = try repository.save(
            document(title: "Backup", image: backupImage),
            at: nil
        )
        _ = try repository.save(document(title: "Backup", image: nil), at: backupURL)

        workspace.cleanupUnreferencedImages()
        await workspace.waitForPendingImageCleanup()
        let remaining = Set(repository.imageFiles().map {
            $0.deletingPathExtension().lastPathComponent
        })
        #expect(remaining == [trashedImage, templateImage, backupImage])
        #expect(!remaining.contains(unusedImage))
    }

    @Test @MainActor func imageCleanupStopsWhenANoteCannotBeRead() async throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let image = try workspace.repository.storeImage(Data([0x01]), fileExtension: "png")
        try Data("not a note".utf8).write(
            to: folder.appendingPathComponent("Broken.inkdown")
        )

        workspace.cleanupUnreferencedImages()
        await workspace.waitForPendingImageCleanup()
        if case .failed(let message) = workspace.saveState {
            #expect(message.contains("clean up images"))
        } else {
            Issue.record("Expected cleanup to stop on an unreadable note")
        }
        #expect(workspace.repository.imageURL(named: image) != nil)
    }

    @Test @MainActor func imageCleanupKeepsSizedAndLinkedReferences() async throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }

        let sized = try workspace.repository.storeImage(Data([0x01]), fileExtension: "png")
        let linked = try workspace.repository.storeImage(Data([0x02]), fileExtension: "png")
        let omitted = try workspace.repository.storeImage(Data([0x03]), fileExtension: "png")
        workspace.createNote()
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(
            id: paragraphID,
            markdown: "![[\(sized)|300x200]]\n\n![linked](images/\(linked).png)"
        )
        workspace.saveNow()

        workspace.cleanupUnreferencedImages()
        await workspace.waitForPendingImageCleanup()
        let remaining = Set(workspace.repository.imageFiles().map {
            $0.deletingPathExtension().lastPathComponent
        })
        #expect(remaining == [sized, linked])
        #expect(!remaining.contains(omitted))
    }

    @Test @MainActor func renamingANoteToUntitledStopsAutomaticTitles() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)

        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "First automatic title")
        #expect(workspace.activeDocument?.title == "First automatic title")

        workspace.renameActiveNote("Untitled")
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Different later words")
        #expect(workspace.activeDocument?.title == "Untitled")
    }

    @Test @MainActor func automaticTitleReturnsToUntitledWhenTheTextIsCleared() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Temporary title")
        #expect(workspace.activeDocument?.title == "Temporary title")

        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "")
        #expect(workspace.activeDocument?.title == "Untitled")
    }

    @Test @MainActor func pristineLegacyUntitledNotesStillFollowTheirFirstLine() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-legacy-title-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let repository = NotesRepository(folderURL: folder)
        try repository.prepare()
        _ = try repository.save(CanvasDocument.blank(), at: nil)

        let workspace = Workspace(repository: repository)
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Recovered title")
        #expect(workspace.activeDocument?.title == "Recovered title")
    }

    @Test @MainActor func preservesUndoHistoryWhenSwitchingNotes() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let firstID = try #require(workspace.activeDocument?.id)
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        let originalSize = try #require(workspace.activeDocument?.item(id: paragraphID)?.paragraph?.fontSize)
        workspace.setParagraphFontSize(id: paragraphID, size: 22)
        #expect(workspace.canUndo)

        workspace.newTab()
        #expect(!workspace.canUndo)
        workspace.selectNote(firstID)
        #expect(workspace.canUndo)
        workspace.undo()
        #expect(workspace.activeDocument?.item(id: paragraphID)?.paragraph?.fontSize == originalSize)
    }

    @Test @MainActor func importingANoteStartsAFreshUndoHistory() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.setParagraphFontSize(id: paragraphID, size: 18)
        #expect(workspace.canUndo)

        let markdownURL = folder.appendingPathComponent("Fresh Import.md")
        try "# Fresh Import\n\nBody text".write(to: markdownURL, atomically: true, encoding: .utf8)
        #expect(workspace.importFile(at: markdownURL))
        #expect(!workspace.canUndo)
        #expect(!workspace.canRedo)
    }

    @Test @MainActor func closesOtherTabsAndKeepsTheChosenOne() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.newTab()
        let selected = try #require(workspace.activeDocument?.id)
        workspace.newTab()
        #expect(workspace.openTabs.count == 3)

        workspace.closeOtherTabs(keeping: selected)
        #expect(workspace.openTabs.map(\.id) == [selected])
        #expect(workspace.activeDocument?.id == selected)
        #expect(workspace.canReopenClosedTab)
    }

    @Test @MainActor func renamesAndDeletesFoldersWithoutLosingNotes() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = try #require(workspace.createFolder(named: "Archive", in: ""))
        let projects = try #require(workspace.createFolder(named: "Projects", in: archive))
        workspace.createNote(in: projects)
        let noteID = try #require(workspace.activeDocument?.id)

        workspace.renameFolder(path: projects, to: "Work")
        #expect(workspace.folders.contains("Archive/Work"))
        #expect(!workspace.folders.contains("Archive/Projects"))
        #expect(workspace.selectedFolder == "Archive/Work")
        #expect(workspace.notes.first { $0.id == noteID }?.folder == "Archive/Work")
        #expect(workspace.activeDocument?.id == noteID)

        let empty = try #require(workspace.createFolder(named: "Empty", in: ""))
        workspace.deleteEmptyFolder(path: empty)
        #expect(!workspace.folders.contains("Empty"))

        workspace.deleteEmptyFolder(path: "Archive/Work")
        #expect(workspace.folders.contains("Archive/Work"))
        #expect(workspace.folderWarning != nil)
        #expect(workspace.notes.first { $0.id == noteID } != nil)
    }

    @Test @MainActor func searchFindsFrontmatterAndChartTitles() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let noteID = try #require(workspace.activeDocument?.id)
        workspace.setFrontmatterValue(key: "project", value: "Aurora")
        _ = workspace.addChart(
            at: CGPoint(x: 120, y: 220),
            data: ChartData(title: "Revenue Forecast", kind: .bar)
        )

        let metadataMatches = workspace.notes(matching: .init(query: "aurora"))
        #expect(metadataMatches.contains { $0.id == noteID })
        let chartMatches = workspace.notes(matching: .init(query: "revenue"))
        #expect(chartMatches.contains { $0.id == noteID })
    }

    @Test @MainActor func savesAndCreatesNotesFromTemplates() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let sourceID = try #require(workspace.activeDocument?.id)
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Reusable template body")

        workspace.beginSavingTemplate()
        #expect(workspace.isSavingTemplate)
        workspace.templateDraftName = "Meeting Notes"
        workspace.confirmSavingTemplate()
        #expect(workspace.templateNames.contains("Meeting Notes"))
        #expect(workspace.notice != nil)

        workspace.createNote(fromTemplateNamed: "Meeting Notes")
        let copy = try #require(workspace.activeDocument)
        #expect(copy.id != sourceID)
        #expect(copy.title == "Reusable template body")
        #expect(copy.items.contains { $0.paragraph?.markdown.contains("Reusable template body") == true })
        #expect(!workspace.canUndo)
        #expect(!workspace.canRedo)
    }

    @Test @MainActor func restoresOpenTabsAndTheActiveNoteOnRelaunch() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = try #require(workspace.activeDocument?.id)
        workspace.newTab()
        let second = try #require(workspace.activeDocument?.id)
        workspace.activateTab(first)

        let reopened = Workspace(repository: NotesRepository(folderURL: folder))
        #expect(reopened.activeDocument?.id == first)
        #expect(Set(reopened.openTabs.map(\.id)) == Set([first, second]))
    }

    @Test @MainActor func addingAnObjectCollapsesThePreviousMultiSelection() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let first = try #require(workspace.addChart(at: CGPoint(x: 120, y: 200)))
        let second = try #require(workspace.addChart(at: CGPoint(x: 360, y: 200)))
        workspace.selectedItemIDs = [first, second]
        workspace.selectedItemID = first

        let textBox = try #require(workspace.addTextBox(at: CGPoint(x: 200, y: 420)))
        #expect(workspace.selectedItemID == textBox)
        #expect(workspace.selectedItemIDs == [textBox])
    }

    @Test @MainActor func deletingASelectedObjectPrunesTheRemainingSelection() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let first = try #require(workspace.addChart(at: CGPoint(x: 120, y: 200)))
        let second = try #require(workspace.addChart(at: CGPoint(x: 360, y: 200)))
        workspace.selectedItemIDs = [first, second]
        workspace.selectedItemID = first

        workspace.deleteItem(id: first)
        #expect(workspace.selectedItemIDs == [second])
        #expect(workspace.selectedItemID == second)
    }

    @Test @MainActor func duplicateNoteKeepsLiveChartTableBindings() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let tableID = try #require(workspace.addTable())
        workspace.updateParagraphMarkdown(
            id: tableID,
            markdown: "| A | B |\n| --- | --- |\n| 1 | 2 |"
        )
        _ = try #require(workspace.addChart(fromTableID: tableID))
        workspace.duplicateNote(id: try #require(workspace.activeDocument?.id))

        let copy = try #require(workspace.activeDocument)
        let copiedChart = try #require(copy.items.compactMap(\.chart).first)
        let copiedTableID = try #require(copiedChart.sourceTableID)
        #expect(copiedTableID != tableID)
        #expect(copy.item(id: copiedTableID)?.paragraph?.markdown.contains("| 1 | 2 |") == true)
    }

    @Test @MainActor func namesDuplicateFilesAsDistinctNotesOnLoad() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-duplicate-ids-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let repository = NotesRepository(folderURL: folder)
        try repository.prepare()
        let original = try repository.save(CanvasDocument.blank(), at: nil)
        try FileManager.default.copyItem(
            at: original,
            to: repository.folderURL.appendingPathComponent("Finder Copy.inkdown")
        )

        let workspace = Workspace(repository: repository)
        #expect(workspace.notes.count == 2)
        #expect(Set(workspace.notes.map(\.id)).count == 2)
    }

    @Test @MainActor func renamingABackgroundNoteAlsoPinsItsTitle() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let backgroundID = try #require(workspace.activeDocument?.id)
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Automatic words")

        workspace.newTab()
        workspace.renameNote(id: backgroundID, title: "Chosen Background Title")
        workspace.selectNote(backgroundID)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Completely different words")
        #expect(workspace.activeDocument?.title == "Chosen Background Title")
    }

    @Test @MainActor func replacementBlankNoteAfterDeletingEverythingStillNamesItself() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let initialID = try #require(workspace.activeDocument?.id)
        workspace.deleteNote(id: initialID)

        let blank = try #require(workspace.activeDocument)
        let paragraphID = try #require(blank.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Fresh start")
        #expect(workspace.activeDocument?.title == "Fresh start")
    }

    @Test @MainActor func followsANoteRenamedOutsideTheApp() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let activeID = try #require(workspace.activeDocument?.id)
        let originalURL = try #require(
            workspace.repository.loadAll().documents.first { $0.document.id == activeID }?.url
        )
        let renamedURL = workspace.repository.folderURL
            .appendingPathComponent("Renamed Outside.inkdown")
        try FileManager.default.moveItem(at: originalURL, to: renamedURL)

        workspace.reconcileWithDisk()
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "After the external rename")
        workspace.saveNow()

        #expect(workspace.repository.loadAll().documents.count == 1)
        #expect(!FileManager.default.fileExists(atPath: renamedURL.path))
    }

    @Test @MainActor func loadsAFinderCopyAsASecondNoteWhileRunning() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let activeID = try #require(workspace.activeDocument?.id)
        let originalURL = try #require(
            workspace.repository.loadAll().documents.first { $0.document.id == activeID }?.url
        )
        let copyURL = workspace.repository.folderURL
            .appendingPathComponent("Finder Copy.inkdown")
        try FileManager.default.copyItem(at: originalURL, to: copyURL)

        workspace.reconcileWithDisk()
        #expect(workspace.notes.count == 2)
        #expect(Set(workspace.notes.map(\.id)).count == 2)
    }

    @Test @MainActor func reconcilesMovesOfBackgroundNotes() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let firstID = try #require(workspace.activeDocument?.id)
        workspace.createNote()
        let secondID = try #require(workspace.activeDocument?.id)
        let secondURL = try #require(
            workspace.repository.loadAll().documents.first { $0.document.id == secondID }?.url
        )
        workspace.selectNote(firstID)

        let archive = try workspace.repository.createFolder(named: "Archive")
        let archiveURL = workspace.repository.folderURL(for: archive)
            .appendingPathComponent(secondURL.lastPathComponent)
        try FileManager.default.moveItem(at: secondURL, to: archiveURL)

        workspace.reconcileWithDisk()
        #expect(workspace.notes.first { $0.id == secondID }?.folder == "Archive")

        workspace.selectNote(secondID)
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Edited after the move")
        workspace.saveNow()

        let disk = workspace.repository.loadAll().documents
        #expect(disk.count == 2)
        #expect(disk.first { $0.document.id == secondID }?.folder == "Archive")
        #expect(!FileManager.default.fileExists(atPath: secondURL.path))
    }

    @Test @MainActor func followsAnExternalMoveWhileEditing() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try #require(workspace.activeDocument?.id)
        let originalURL = try #require(
            workspace.repository.loadAll().documents.first { $0.document.id == id }?.url
        )
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.beginTextEditing(id: paragraphID)

        let archive = try workspace.repository.createFolder(named: "Archive")
        let movedURL = workspace.repository.folderURL(for: archive)
            .appendingPathComponent(originalURL.lastPathComponent)
        try FileManager.default.moveItem(at: originalURL, to: movedURL)
        workspace.reconcileWithDisk()
        workspace.finishTextEditing()

        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Saved after the move")
        workspace.saveNow()
        let disk = workspace.repository.loadAll().documents
        #expect(disk.count == 1)
        #expect(disk.first?.folder == "Archive")
        #expect(!FileManager.default.fileExists(atPath: originalURL.path))
    }

    @Test @MainActor func importingAFinderCopyInsideTheLibraryKeepsBothNotes() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let activeID = try #require(workspace.activeDocument?.id)
        let originalURL = try #require(
            workspace.repository.loadAll().documents.first { $0.document.id == activeID }?.url
        )
        let copyURL = workspace.repository.folderURL
            .appendingPathComponent("Imported Copy.inkdown")
        try FileManager.default.copyItem(at: originalURL, to: copyURL)

        #expect(workspace.importFile(at: copyURL))
        #expect(workspace.notes.count == 2)
        #expect(Set(workspace.notes.map(\.id)).count == 2)
        let disk = workspace.repository.loadAll().documents
        #expect(disk.count == 2)
        #expect(Set(disk.map(\.document.id)).count == 2)
    }

    @Test @MainActor func flushesUnsavedBackgroundNotesAfterASaveFailure() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: folder.path
            )
            try? FileManager.default.removeItem(at: folder)
        }
        let firstID = try #require(workspace.activeDocument?.id)
        workspace.createNote()
        let secondID = try #require(workspace.activeDocument?.id)
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Background retry")

        try FileManager.default.setAttributes(
            [.posixPermissions: 0o555],
            ofItemAtPath: folder.path
        )
        workspace.saveNow()
        workspace.selectNote(firstID)
        #expect(workspace.activeDocument?.id == firstID)

        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: folder.path
        )
        workspace.saveNow()
        let disk = workspace.repository.loadAll().documents
        #expect(disk.count == 2)
        #expect(disk.first { $0.document.id == secondID }?.document.paragraphs
            .contains { $0.paragraph?.markdown.contains("Background retry") == true } == true)
    }

    @Test @MainActor func persistsCanvasPreferencesAcrossLaunches() throws {
        let defaults = UserDefaults.standard
        let keys = [
            "inkdown.canvas.snapping-enabled",
            "inkdown.canvas.grid-spacing",
            "inkdown.canvas.stroke-color",
            "inkdown.canvas.stroke-width",
            "inkdown.canvas.highlighter-width",
        ]
        let original = keys.map { defaults.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, original) {
                if let value { defaults.set(value, forKey: key) }
                else { defaults.removeObject(forKey: key) }
            }
        }
        defaults.set(false, forKey: keys[0])
        defaults.set(34.0, forKey: keys[1])
        defaults.set("#123456", forKey: keys[2])
        defaults.set(5.0, forKey: keys[3])
        defaults.set(22.0, forKey: keys[4])

        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(workspace.snappingEnabled == false)
        #expect(workspace.gridSpacing == 34)
        #expect(workspace.strokeColorHex == "#123456")
        #expect(workspace.strokeWidth == 5)
        #expect(workspace.highlighterWidth == 22)

        workspace.snappingEnabled = true
        workspace.gridSpacing = 40
        let relaunched = Workspace(repository: NotesRepository(folderURL: folder))
        #expect(relaunched.snappingEnabled)
        #expect(relaunched.gridSpacing == 40)
    }

    @Test @MainActor func backupRestoreAsksOnlyWhenABackupExists() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }

        workspace.requestLatestBackupRestore()
        #expect(!workspace.isConfirmingBackupRestore)
        if case .failed(let message) = workspace.saveState {
            #expect(message.contains("No backup"))
        } else {
            Issue.record("Expected a missing-backup message")
        }

        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "A changed note")
        workspace.saveNow()
        workspace.requestLatestBackupRestore()
        #expect(workspace.isConfirmingBackupRestore)

        workspace.confirmLatestBackupRestore()
        #expect(!workspace.isConfirmingBackupRestore)
    }

    @Test @MainActor func sameTitleNotesRestoreOnlyTheirOwnBackup() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }

        let firstID = try #require(workspace.activeDocument?.id)
        workspace.renameActiveNote("Shared Title")
        var paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "First note body")
        workspace.saveNow()

        workspace.createNote()
        let secondID = try #require(workspace.activeDocument?.id)
        workspace.renameActiveNote("Shared Title")
        paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Second note body")
        workspace.saveNow()

        let stored = workspace.repository.loadAll().documents
        let firstURL = try #require(stored.first { $0.document.id == firstID }?.url)
        let secondURL = try #require(stored.first { $0.document.id == secondID }?.url)
        let backups = workspace.repository.backupsURL
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        let firstBackup = backups
            .appendingPathComponent("Shared Title-20260101-120000-000")
            .appendingPathExtension(NotesRepository.fileExtension)
        let secondBackup = backups
            .appendingPathComponent("Shared Title-20260102-120000-000")
            .appendingPathExtension(NotesRepository.fileExtension)
        try FileManager.default.copyItem(at: firstURL, to: firstBackup)
        try FileManager.default.copyItem(at: secondURL, to: secondBackup)

        // The newer backup belongs to the second note. Restoring the first
        // note must skip it rather than adopting the other note's identity.
        workspace.selectNote(firstID)
        workspace.requestLatestBackupRestore()
        #expect(workspace.isConfirmingBackupRestore)
        workspace.confirmLatestBackupRestore()

        #expect(workspace.activeDocument?.id == firstID)
        #expect(workspace.activeDocument?.paragraphs.contains {
            $0.paragraph?.markdown.contains("First note body") == true
        } == true)
        let secondReloaded = workspace.repository.loadAll().documents
            .first { $0.document.id == secondID }
        #expect(secondReloaded?.document.paragraphs.contains {
            $0.paragraph?.markdown.contains("Second note body") == true
        } == true)
    }

    @Test @MainActor func undoHistoryStaysBounded() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }

        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        for index in 0..<215 {
            workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Line \(index)")
        }
        var undoCount = 0
        while workspace.canUndo, undoCount < 300 {
            workspace.undo()
            undoCount += 1
        }
        #expect(undoCount <= 200)
        #expect(!workspace.canUndo)
    }

    @Test @MainActor func retriesATransientSaveFailure() async throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o555],
            ofItemAtPath: folder.path
        )
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Retry this save")
        workspace.saveNow()
        if case .failed = workspace.saveState {
            // Expected while the notes folder rejects writes.
        } else {
            Issue.record("Expected the save to fail with a read-only folder")
        }

        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: folder.path
        )
        try await Task.sleep(nanoseconds: 6_500_000_000)
        if case .saved = workspace.saveState {
            // The retry caught up after permissions were restored.
        } else {
            Issue.record("Expected the save retry to recover")
        }
        #expect(workspace.repository.loadAll().documents.first?.document.paragraphs
            .contains { $0.paragraph?.markdown.contains("Retry this save") == true } == true)
    }

    @Test @MainActor func lockedObjectsIgnoreResizeAndDrawingEdits() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let chartID = try #require(workspace.addChart(at: CGPoint(x: 120, y: 220)))
        let chartFrame = try #require(workspace.activeDocument?.item(id: chartID)?.frame)
        workspace.setLocked(id: chartID, true)
        workspace.resizeChart(
            id: chartID,
            frame: CGRect(x: 300, y: 360, width: 520, height: 340)
        )
        #expect(workspace.activeDocument?.item(id: chartID)?.frame == chartFrame)
        if var chart = workspace.activeDocument?.item(id: chartID)?.chart {
            chart.title = "Edited while locked"
            workspace.updateChart(id: chartID, chart: chart)
            #expect(workspace.activeDocument?.item(id: chartID)?.chart?.title != "Edited while locked")
        }

        let graphID = try #require(workspace.addGraph(at: CGPoint(x: 140, y: 380)))
        let graph = try #require(workspace.activeDocument?.item(id: graphID)?.graph)
        workspace.setLocked(id: graphID, true)
        var editedGraph = graph
        editedGraph.title = "Edited while locked"
        workspace.updateGraph(id: graphID, graph: editedGraph)
        workspace.setGraphGrid(id: graphID, visible: !graph.showsGrid)
        workspace.setGraphKeyPoints(id: graphID, visible: !graph.showsKeyPoints)
        #expect(workspace.activeDocument?.item(id: graphID)?.graph?.title == graph.title)
        #expect(workspace.activeDocument?.item(id: graphID)?.graph?.showsGrid == graph.showsGrid)
        #expect(workspace.activeDocument?.item(id: graphID)?.graph?.showsKeyPoints == graph.showsKeyPoints)

        let drawing = DrawingData(
            tool: .line,
            start: Vec2(40, 40),
            end: Vec2(180, 110)
        )
        let drawingID = try #require(workspace.addDrawing(drawing, select: false))
        let drawingFrame = try #require(workspace.activeDocument?.item(id: drawingID)?.frame)
        workspace.setLocked(id: drawingID, true)
        workspace.setDrawing(id: drawingID, drawing: drawing.translated(by: Vec2(60, 60)))
        workspace.resizeDrawing(
            id: drawingID,
            frame: CGRect(x: 10, y: 10, width: 400, height: 300)
        )
        #expect(!workspace.eraseDrawing(id: drawingID))
        #expect(workspace.activeDocument?.item(id: drawingID)?.frame == drawingFrame)
    }

    @Test @MainActor func backlinksIncludeTextBoxesAndEverySameTitleNote() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let firstID = try #require(workspace.activeDocument?.id)
        workspace.renameNote(id: firstID, title: "Shared")

        workspace.createNote()
        let secondID = try #require(workspace.activeDocument?.id)
        workspace.renameNote(id: secondID, title: "Shared")

        workspace.createNote()
        let sourceID = try #require(workspace.activeDocument?.id)
        #expect(workspace.addTextBox(at: CGPoint(x: 120, y: 260), text: "[[Shared]]") != nil)

        #expect(workspace.backlinks(for: firstID).contains { $0.id == sourceID })
        #expect(workspace.backlinks(for: secondID).contains { $0.id == sourceID })
    }

    @Test @MainActor func outlineCanTargetTheSecondDuplicateHeading() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        let markdown = "# Same\n\nBody\n\n# Same"
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: markdown)
        let headings = MarkdownSyntax.headings(in: markdown)
        #expect(headings.count == 2)
        let second = try #require(headings.last)
        workspace.focusHeading(itemID: paragraphID, sourceOffset: second.sourceOffset)
        #expect(workspace.pendingEditParagraphID == paragraphID)
        #expect(workspace.pendingEditCaretOffset == second.sourceOffset)
    }

    @Test @MainActor func switchesVaultsWithoutRelaunching() throws {
        let (workspace, firstFolder) = try Self.makeWorkspace()
        let secondFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-vault-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: secondFolder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: firstFolder)
            try? FileManager.default.removeItem(at: secondFolder)
        }

        workspace.renameActiveNote("First Vault Note")
        workspace.saveNow()
        #expect(workspace.notes.contains { $0.title == "First Vault Note" })

        workspace.switchVault(to: secondFolder)
        #expect(workspace.repository.folderURL.standardizedFileURL == secondFolder.standardizedFileURL)
        #expect(workspace.activeDocument != nil)

        workspace.switchVault(to: firstFolder)
        #expect(workspace.repository.folderURL.standardizedFileURL == firstFolder.standardizedFileURL)
        #expect(workspace.notes.contains { $0.title == "First Vault Note" })
    }

    @Test @MainActor func tabTraversalAndKeyboardResizeReachCanvasObjects() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let chartID = try #require(workspace.addChart(at: CGPoint(x: 80, y: 180)))
        workspace.clearSelection()
        workspace.cycleCanvasSelection()
        let cycledID = try #require(workspace.selectedItemID)
        #expect(workspace.activeDocument?.item(id: cycledID)?.isFloating == true)

        workspace.selectOnly(chartID)
        let original = try #require(workspace.activeDocument?.item(id: chartID))
        workspace.resizeSelection(dx: 24, dy: 12)
        let resized = try #require(workspace.activeDocument?.item(id: chartID))
        #expect(abs(resized.width - (original.width + 24)) < 0.001)
        #expect(abs(resized.height - (original.height + 12)) < 0.001)
    }

    @Test @MainActor func globalSearchFindsSnippetsAndReplacesEveryOccurrence() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(
            id: paragraphID,
            markdown: "Alpha beta alpha"
        )
        #expect(workspace.addTextBox(at: CGPoint(x: 80, y: 220), text: "alpha in a box") != nil)

        let hits = workspace.searchAllNotes(query: "alpha")
        #expect(hits.count >= 3)
        #expect(hits.contains { $0.sourceOffset == 0 && !$0.isTextBox })
        #expect(hits.contains { $0.isTextBox })

        let paragraphHit = try #require(hits.first { $0.sourceOffset == 0 })
        workspace.revealSearchHit(paragraphHit)
        #expect(workspace.pendingEditParagraphID == paragraphID)
        #expect(workspace.pendingEditCaretOffset == 0)

        let replaced = workspace.replaceAllNotes(query: "alpha", with: "omega")
        #expect(replaced == 3)
        #expect(workspace.activeDocument?.item(id: paragraphID)?.paragraph?.markdown == "omega beta omega")
    }

    @Test @MainActor func imageCleanupKeepsReferenceStyleUnquotedAndEntityImages() async throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let repository = workspace.repository

        let referenceImage = try repository.storeImage(Data([0x01]), fileExtension: "png")
        let quotedImage = try repository.storeImage(Data([0x02]), fileExtension: "png")
        let unquotedImage = try repository.storeImage(Data([0x03]), fileExtension: "png")
        let entityBase = "entity&photo"
        try Data([0x04]).write(
            to: repository.imagesURL.appendingPathComponent("\(entityBase).png")
        )
        let unused = try repository.storeImage(Data([0x05]), fileExtension: "png")

        workspace.createNote()
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(
            id: paragraphID,
            markdown: """
            ![alt][photo]

            [photo]: images/\(referenceImage).png

            <img src="images/\(quotedImage).png">

            <img src=images/\(unquotedImage).png>

            <img src="images/\(entityBase.replacingOccurrences(of: "&", with: "&amp;")).png">
            """
        )
        workspace.saveNow()

        workspace.cleanupUnreferencedImages()
        await workspace.waitForPendingImageCleanup()
        let remaining = Set(repository.imageFiles().map {
            $0.deletingPathExtension().lastPathComponent
        })
        #expect(remaining == [referenceImage, quotedImage, unquotedImage, entityBase])
        #expect(!remaining.contains(unused))
    }

    @Test @MainActor func replaceAllCheckpointsReflowsAndSkipsLockedObjects() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.createNote()
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Alpha")
        workspace.saveNow()
        let beforeHeight = try #require(workspace.activeDocument?.item(id: paragraphID)?.height)

        let longReplacement = String(repeating: "Alpha beta gamma delta. ", count: 40)
        #expect(workspace.replaceAllNotes(query: "Alpha", with: longReplacement) == 1)
        let after = try #require(workspace.activeDocument?.item(id: paragraphID))
        #expect(after.paragraph?.markdown.hasPrefix(longReplacement) == true)
        #expect(after.height > beforeHeight + 10)
        #expect(workspace.canUndo)

        workspace.undo()
        #expect(workspace.activeDocument?.item(id: paragraphID)?.paragraph?.markdown == "Alpha")

        workspace.setLocked(id: paragraphID, true)
        #expect(workspace.replaceAllNotes(query: "Alpha", with: "Omega") == 0)
        #expect(workspace.activeDocument?.item(id: paragraphID)?.paragraph?.markdown == "Alpha")
    }

    @Test @MainActor func failedVaultSwitchRestoresWatcherAndPreference() throws {
        let (workspace, folder) = try Self.makeWorkspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let badTarget = folder.appendingPathComponent("not-a-folder")
        try Data("not a directory".utf8).write(to: badTarget)
        let defaults = UserDefaults.standard
        let oldPath = defaults.string(forKey: NotesRepository.preferredFolderDefaultsKey)
        let oldBookmark = defaults.data(forKey: NotesRepository.preferredFolderBookmarkKey)
        let oldRecent = defaults.stringArray(forKey: NotesRepository.recentFoldersDefaultsKey)
        defer {
            if let oldPath {
                defaults.set(oldPath, forKey: NotesRepository.preferredFolderDefaultsKey)
            } else {
                defaults.removeObject(forKey: NotesRepository.preferredFolderDefaultsKey)
            }
            if let oldBookmark {
                defaults.set(oldBookmark, forKey: NotesRepository.preferredFolderBookmarkKey)
            } else {
                defaults.removeObject(forKey: NotesRepository.preferredFolderBookmarkKey)
            }
            if let oldRecent {
                defaults.set(oldRecent, forKey: NotesRepository.recentFoldersDefaultsKey)
            } else {
                defaults.removeObject(forKey: NotesRepository.recentFoldersDefaultsKey)
            }
        }
        NotesRepository.rememberPreferredFolder(folder)

        workspace.switchVault(to: badTarget)

        #expect(workspace.repository.folderURL.standardizedFileURL == folder.standardizedFileURL)
        #expect(workspace.isWatchingFolder)
        #expect(
            NotesRepository.preferredFolderURL()?.standardizedFileURL
                == folder.standardizedFileURL
        )
        let recents = UserDefaults.standard.stringArray(
            forKey: NotesRepository.recentFoldersDefaultsKey
        ) ?? []
        #expect(!recents.contains(badTarget.standardizedFileURL.path))
    }

    @Test func copiesAnEntireLibraryIntoAnEmptyFolder() throws {
        let source = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-copy-source-\(UUID().uuidString)", isDirectory: true)
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-copy-destination-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination)
        }
        let repository = NotesRepository(folderURL: source)
        var document = CanvasDocument.blank()
        document.title = "Migrated"
        try repository.save(document, at: nil)

        #expect(NotesRepository.isFolderEmpty(destination))
        let copied = try NotesRepository.copyLibrary(from: source, to: destination)
        #expect(copied > 0)
        #expect(NotesRepository(folderURL: destination).loadAll().documents.contains {
            $0.document.title == "Migrated"
        })
    }
}

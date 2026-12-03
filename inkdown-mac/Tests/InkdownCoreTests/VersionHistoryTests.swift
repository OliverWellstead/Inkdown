import AppKit
import Foundation
import Testing
@testable import Inkdown
@testable import InkdownCore

@Suite("Version history", .serialized)
struct VersionHistoryTests {
    private func temporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("InkdownVersions-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func snapshotsSkipIdenticalContentAndKeepLabels() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = VersionStore(folderURL: folder)
        var document = WelcomeNote.make()
        let day: TimeInterval = 86_400
        let start = Date(timeIntervalSince1970: 1_700_000_000)

        #expect(try store.snapshot(document, minimumInterval: 0, now: start) != nil)
        #expect(try store.snapshot(document, minimumInterval: 0, now: start.addingTimeInterval(10)) == nil)

        document.title = "First real edit"
        let second = try store.snapshot(
            document,
            label: "Milestone",
            minimumInterval: 0,
            now: start.addingTimeInterval(day)
        )
        #expect(second?.label == "Milestone")

        let all = try store.snapshots(for: document.id)
        #expect(all.count == 2)
        #expect(all.first?.label == "Milestone")
    }

    @Test func retentionThinsUnlabelledSnapshotsButKeepsNamedOnes() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = VersionStore(folderURL: folder)
        var document = WelcomeNote.make()
        let start = Date(timeIntervalSince1970: 1_700_000_000)

        for index in 0..<4 {
            document.title = "Edit \(index)"
            #expect(try store.snapshot(
                document,
                minimumInterval: 0,
                now: start.addingTimeInterval(Double(index) * 60)
            ) != nil)
        }
        document.title = "Named"
        #expect(try store.snapshot(
            document,
            label: "Keep me",
            minimumInterval: 0,
            now: start.addingTimeInterval(300)
        ) != nil)

        try store.prune(for: document.id, now: start.addingTimeInterval(40 * 86_400))
        let remaining = try store.snapshots(for: document.id)
        #expect(remaining.filter { $0.label != nil }.count == 1)
        #expect(remaining.contains { $0.label == "Keep me" })
    }

    @Test func lineDiffReportsAdditionsAndRemovals() {
        let diff = TextDiff.lines(old: "one\ntwo\nthree", new: "one\nTWO\nthree\nfour")
        #expect(TextDiff.summary(diff).added == 2)
        #expect(TextDiff.summary(diff).removed == 1)
        #expect(diff.contains { $0.kind == .added && $0.text == "four" })
        #expect(diff.contains { $0.kind == .removed && $0.text == "two" })
    }

    @Test @MainActor func restoringAVersionSavesTheCurrentStateFirst() throws {
        _ = NSApplication.shared
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let repository = NotesRepository(folderURL: folder)
        let workspace = Workspace(repository: repository)
        let originalTitle = workspace.activeDocument?.title ?? ""
        #expect(try workspace.createVersion(label: "Baseline") != nil)

        workspace.renameActiveNote("Changed after baseline")
        workspace.saveNow()
        let documentID = try #require(workspace.activeDocument?.id)
        let versions = try workspace.versions(for: documentID)
        let baseline = try #require(versions.first { $0.label == "Baseline" })
        #expect(baseline.documentID == documentID)

        try workspace.restoreVersion(baseline)
        #expect(workspace.activeDocument?.title == originalTitle)
        let after = try workspace.versions(for: documentID)
        #expect(after.contains { $0.label?.hasPrefix("Before restore") == true })
    }

    @Test @MainActor func restoringAVersionWhileEditingKeepsRestoredTextAndUndo() throws {
        _ = NSApplication.shared
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let workspace = Workspace(repository: NotesRepository(folderURL: folder))
        workspace.createNote()
        let paragraphID = try #require(workspace.activeDocument?.paragraphs.first?.id)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Before restore")
        workspace.saveNow()
        let baseline = try #require(try workspace.createVersion(label: "Baseline"))

        workspace.beginTextEditing(id: paragraphID)
        workspace.updateParagraphMarkdown(id: paragraphID, markdown: "Unsaved edit")
        try workspace.restoreVersion(baseline)

        #expect(
            workspace.activeDocument?.item(id: paragraphID)?.paragraph?.markdown
                == "Before restore"
        )
        #expect(workspace.canUndo)
        workspace.undo()
        #expect(
            workspace.activeDocument?.item(id: paragraphID)?.paragraph?.markdown
                == "Unsaved edit"
        )
    }
}

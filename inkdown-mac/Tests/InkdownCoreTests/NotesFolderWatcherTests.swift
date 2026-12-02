import Foundation
import Testing
@testable import InkdownCore

@Suite("Notes folder watcher")
struct NotesFolderWatcherTests {
    private final class Trigger: @unchecked Sendable {
        private let lock = NSLock()
        private var fired = false

        func fire() {
            lock.lock()
            fired = true
            lock.unlock()
        }

        var hasFired: Bool {
            lock.lock()
            defer { lock.unlock() }
            return fired
        }
    }

    @Test func reportsChangesInsideSubfolders() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-watch-\(UUID().uuidString)", isDirectory: true)
        let nested = root.appendingPathComponent("Projects/2026", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let trigger = Trigger()
        let watcher = NotesFolderWatcher(folderURL: root) {
            trigger.fire()
        }
        watcher.start()
        defer { watcher.cancel() }

        try await Task.sleep(nanoseconds: 500_000_000)
        // Write from another process: the watcher deliberately ignores events
        // caused by Inkdown's own saves, and the test binary is that process.
        let noteURL = nested.appendingPathComponent("Note.inkdown")
        let writer = Process()
        writer.executableURL = URL(fileURLWithPath: "/usr/bin/touch")
        writer.arguments = [noteURL.path]
        try writer.run()
        writer.waitUntilExit()
        #expect(writer.terminationStatus == 0)
        #expect(FileManager.default.fileExists(atPath: noteURL.path))

        for _ in 0..<50 where !trigger.hasFired {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        #expect(trigger.hasFired)
    }
}

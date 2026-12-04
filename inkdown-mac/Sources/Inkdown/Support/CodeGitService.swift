import Combine
import Foundation
import InkdownCore

/// Reads the project's Git status and one file's diff for the source-control
/// sheet.
///
/// Git runs off the main actor through `Process`, so refreshing a large
/// repository does not freeze the editor. Status paths are repository-relative,
/// which is why the service resolves the repository root before reading.
@MainActor
final class CodeGitService: ObservableObject {
    @Published private(set) var changes: [CodeGitChange] = []
    @Published private(set) var diffText = ""
    @Published private(set) var diffTitle = ""
    @Published private(set) var isRefreshing = false
    @Published private(set) var error: String?
    @Published private(set) var repositoryURL: URL?

    private var refreshID = 0
    private var diffID = 0

    var isRepository: Bool { repositoryURL != nil }

    func refresh(projectURL: URL?) {
        refreshID += 1
        let current = refreshID
        diffID += 1
        error = nil

        guard let projectURL else {
            repositoryURL = nil
            changes = []
            isRefreshing = false
            return
        }

        isRefreshing = true

        Task { [weak self] in
            let rootResult = await Self.git(
                ["rev-parse", "--show-toplevel"],
                in: projectURL
            )
            guard let self, current == self.refreshID else { return }

            guard rootResult.status == 0 else {
                self.repositoryURL = nil
                self.changes = []
                self.error = "This folder is not inside a Git repository."
                self.isRefreshing = false
                return
            }

            let rootPath = rootResult.output
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rootPath.isEmpty else {
                self.repositoryURL = nil
                self.changes = []
                self.error = "Git did not return a repository root."
                self.isRefreshing = false
                return
            }

            let root = URL(fileURLWithPath: rootPath, isDirectory: true)
            self.repositoryURL = root

            let status = await Self.git(
                ["status", "--porcelain=v1", "--untracked-files=all"],
                in: root
            )
            guard current == self.refreshID else { return }

            if status.status == 0 {
                self.changes = Array(
                    CodeGitStatus.parse(status.output).prefix(500)
                )
                self.error = nil
            } else {
                self.changes = []
                self.error = status.output.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
            }
            self.isRefreshing = false
        }
    }

    func loadDiff(for change: CodeGitChange) {
        diffID += 1
        let current = diffID

        guard let repositoryURL else {
            diffText = "Open a folder that is inside a Git repository."
            diffTitle = change.path
            return
        }

        diffTitle = change.path
        diffText = "Loading…"

        let arguments: [String]
        if change.isUntracked {
            arguments = [
                "diff", "--no-color", "--no-index", "--",
                "/dev/null", change.path,
            ]
        } else if change.isStaged {
            arguments = [
                "diff", "--no-color", "--cached", "--", change.path,
            ]
        } else {
            arguments = ["diff", "--no-color", "--", change.path]
        }

        Task { [weak self] in
            let result = await Self.git(arguments, in: repositoryURL)
            guard let self, current == self.diffID else { return }

            let text = result.output.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            if text.isEmpty {
                self.diffText = "No textual diff to show."
            } else {
                self.diffText = String(text.prefix(240_000))
            }
        }
    }

    func clear() {
        refreshID += 1
        diffID += 1
        changes = []
        diffText = ""
        diffTitle = ""
        error = nil
        repositoryURL = nil
        isRefreshing = false
    }

    private struct GitResult: Sendable {
        let output: String
        let status: Int32
    }

    private nonisolated static func git(
        _ arguments: [String],
        in directory: URL
    ) async -> GitResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git"] + arguments
        process.currentDirectoryURL = directory

        var environment = ProcessInfo.processInfo.environment
        environment["GIT_PAGER"] = "cat"
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment["GIT_OPTIONAL_LOCKS"] = "0"
        environment["NO_COLOR"] = "1"
        process.environment = environment

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
        } catch {
            return GitResult(
                output: "Could not start Git: \(error.localizedDescription)",
                status: -1
            )
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return GitResult(
            output: String(decoding: data, as: UTF8.self),
            status: process.terminationStatus
        )
    }
}

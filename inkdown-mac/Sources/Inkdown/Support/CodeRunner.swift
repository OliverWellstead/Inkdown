import Darwin
import Foundation
import InkdownCore

/// Runs one source file with the language's single-file interpreter and
/// streams its standard output and error into the code workspace.
///
/// The runner is deliberately small: an IDE needs a build system, a terminal,
/// and a debugger for compiled projects. This runs the interpreted languages
/// that macOS can execute from one file, and reports the exit status.
@MainActor
final class CodeRunner: ObservableObject {
    @Published private(set) var output = ""
    @Published private(set) var isRunning = false
    @Published private(set) var exitStatus: Int32?
    @Published private(set) var activity = "Output"

    private var process: Process?
    private var pipes: [Pipe] = []
    private var runID = 0
    private static let outputLimit = 240_000
    private static let retainedOutput = 200_000

    func run(fileURL: URL, language: CodeLanguage) {
        guard let spec = language.runSpec else {
            activity = "Run"
            output = "Run does not support \(language.displayName) yet.\n"
            isRunning = false
            exitStatus = nil
            return
        }

        start(
            executable: spec.executable,
            arguments: spec.leadingArguments + [fileURL.path],
            directory: fileURL.deletingLastPathComponent(),
            title: "Run \(fileURL.lastPathComponent)"
        )
    }

    /// Runs a project build, test, or run command in the project folder.
    func run(_ command: CodeShellCommand, in directory: URL) {
        start(
            executable: command.executable,
            arguments: command.arguments,
            directory: directory,
            title: command.displayName
        )
    }

    private func start(
        executable: String,
        arguments: [String],
        directory: URL,
        title: String
    ) {
        // Stop the previous run first, then start a fresh generation so any
        // late callbacks from the old process are ignored.
        stop()
        runID += 1
        let currentRun = runID

        activity = title
        let commandLine = ([executable] + arguments).joined(separator: " ")
        output = "▸ \(title)\n$ \(commandLine)\n\n"
        exitStatus = nil

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [executable] + arguments
        process.currentDirectoryURL = directory
        var environment = ProcessInfo.processInfo.environment
        environment["PYTHONUNBUFFERED"] = "1"
        environment["NO_COLOR"] = "1"
        environment["TERM"] = "dumb"
        process.environment = environment

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        self.process = process
        pipes = [stdout, stderr]
        isRunning = true

        attach(stdout, runID: currentRun)
        attach(stderr, runID: currentRun)

        process.terminationHandler = { finished in
            let status = finished.terminationStatus
            Task { @MainActor [weak self] in
                self?.finish(status: status, runID: currentRun)
            }
        }

        do {
            try process.run()
        } catch {
            append("Could not start \(executable): \(error.localizedDescription)\n")
            finish(status: -1, runID: currentRun)
            self.process = nil
            pipes = []
        }
    }

    func stop() {
        guard let process, process.isRunning else { return }
        append("\nStopping…\n")
        process.terminate()

        // Give the process a moment to exit, then force it.
        let target = process
        let pid = process.processIdentifier
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if target.isRunning {
                kill(pid, SIGKILL)
            }
        }
    }

    func clear() {
        output = ""
        exitStatus = nil
        activity = "Output"
    }

    private func attach(_ pipe: Pipe, runID: Int) {
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            Task { @MainActor [weak self] in
                guard let self, runID == self.runID else { return }
                self.append(String(decoding: data, as: UTF8.self))
            }
        }
    }

    private func finish(status: Int32, runID: Int) {
        guard runID == self.runID else { return }

        process?.terminationHandler = nil
        process = nil
        for pipe in pipes {
            pipe.fileHandleForReading.readabilityHandler = nil
        }
        pipes = []
        isRunning = false
        exitStatus = status

        if status == 0 {
            append("\nProcess exited with status 0.\n")
        } else if status > 0 {
            append("\nProcess exited with status \(status).\n")
        } else {
            append("\nThe process could not be run.\n")
        }
    }

    private func append(_ text: String) {
        guard !text.isEmpty else { return }
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        output += normalized
        if output.count > Self.outputLimit {
            output = String(output.suffix(Self.retainedOutput))
            output = "… earlier output trimmed …\n" + output
        }
    }
}

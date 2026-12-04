import Foundation

/// A build tool detected from the files at the project root.
///
/// The code workspace can drive common build tools without knowing their
/// full project model. Detection is deliberately filename-based: the root
/// package manifest or makefile picks the commands.
public enum CodeProjectKind: String, CaseIterable, Sendable {
    case swiftPackage
    case node
    case rust
    case make
    case python
    case unknown

    public var displayName: String {
        switch self {
        case .swiftPackage: return "Swift Package"
        case .node: return "Node"
        case .rust: return "Rust"
        case .make: return "Make"
        case .python: return "Python"
        case .unknown: return "Unknown"
        }
    }

    public var buildCommand: CodeShellCommand? {
        switch self {
        case .swiftPackage:
            return CodeShellCommand(
                executable: "swift",
                arguments: ["build"],
                displayName: "Build Project"
            )
        case .node:
            return CodeShellCommand(
                executable: "npm",
                arguments: ["run", "build"],
                displayName: "Build Project"
            )
        case .rust:
            return CodeShellCommand(
                executable: "cargo",
                arguments: ["build"],
                displayName: "Build Project"
            )
        case .make:
            return CodeShellCommand(
                executable: "make",
                arguments: [],
                displayName: "Build Project"
            )
        case .python:
            return CodeShellCommand(
                executable: "python3",
                arguments: ["-m", "compileall", "-q", "."],
                displayName: "Build Project"
            )
        case .unknown:
            return nil
        }
    }

    public var testCommand: CodeShellCommand? {
        switch self {
        case .swiftPackage:
            return CodeShellCommand(
                executable: "swift",
                arguments: ["test"],
                displayName: "Test Project"
            )
        case .node:
            return CodeShellCommand(
                executable: "npm",
                arguments: ["test"],
                displayName: "Test Project"
            )
        case .rust:
            return CodeShellCommand(
                executable: "cargo",
                arguments: ["test"],
                displayName: "Test Project"
            )
        case .make:
            return CodeShellCommand(
                executable: "make",
                arguments: ["test"],
                displayName: "Test Project"
            )
        case .python:
            return CodeShellCommand(
                executable: "python3",
                arguments: ["-m", "pytest", "-q"],
                displayName: "Test Project"
            )
        case .unknown:
            return nil
        }
    }

    public var runCommand: CodeShellCommand? {
        switch self {
        case .swiftPackage:
            return CodeShellCommand(
                executable: "swift",
                arguments: ["run"],
                displayName: "Run Project"
            )
        case .node:
            return CodeShellCommand(
                executable: "npm",
                arguments: ["start"],
                displayName: "Run Project"
            )
        case .rust:
            return CodeShellCommand(
                executable: "cargo",
                arguments: ["run"],
                displayName: "Run Project"
            )
        case .make:
            return CodeShellCommand(
                executable: "make",
                arguments: ["run"],
                displayName: "Run Project"
            )
        case .python, .unknown:
            return nil
        }
    }

    /// Detects the root build tool from the names of the project's top-level
    /// files. A project with several manifests picks the first match in this
    /// order, which follows the most specific package manifest.
    public static func detect(fileNames: [String]) -> CodeProjectKind {
        let names = Set(fileNames.map { $0.lowercased() })
        if names.contains("package.swift") { return .swiftPackage }
        if names.contains("cargo.toml") { return .rust }
        if names.contains("package.json") { return .node }
        if names.contains("makefile") || names.contains("gnumakefile") {
            return .make
        }
        if names.contains("pyproject.toml") || names.contains("setup.py") {
            return .python
        }
        return .unknown
    }
}

/// One command the workspace can run in the project folder.
public struct CodeShellCommand: Equatable, Sendable {
    public let executable: String
    public let arguments: [String]
    public let displayName: String

    public init(executable: String, arguments: [String], displayName: String) {
        self.executable = executable
        self.arguments = arguments
        self.displayName = displayName
    }
}

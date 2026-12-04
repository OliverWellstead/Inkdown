import Testing
@testable import InkdownCore

@Suite("Code project")
struct CodeProjectTests {
    @Test func detectsCommonProjectKinds() {
        #expect(CodeProjectKind.detect(fileNames: ["Package.swift"]) == .swiftPackage)
        #expect(CodeProjectKind.detect(fileNames: ["package.json", "src"]) == .node)
        #expect(CodeProjectKind.detect(fileNames: ["Cargo.toml"]) == .rust)
        #expect(CodeProjectKind.detect(fileNames: ["Makefile"]) == .make)
        #expect(CodeProjectKind.detect(fileNames: ["GNUmakefile"]) == .make)
        #expect(CodeProjectKind.detect(fileNames: ["pyproject.toml"]) == .python)
        #expect(CodeProjectKind.detect(fileNames: ["README.md"]) == .unknown)
    }

    @Test func buildTestAndRunCommandsMatchTooling() {
        #expect(
            CodeProjectKind.swiftPackage.buildCommand
                == CodeShellCommand(
                    executable: "swift",
                    arguments: ["build"],
                    displayName: "Build Project"
                )
        )
        #expect(
            CodeProjectKind.swiftPackage.testCommand?.arguments == ["test"]
        )
        #expect(
            CodeProjectKind.swiftPackage.runCommand?.arguments == ["run"]
        )
        #expect(
            CodeProjectKind.node.buildCommand?.arguments == ["run", "build"]
        )
        #expect(CodeProjectKind.node.testCommand?.executable == "npm")
        #expect(CodeProjectKind.rust.buildCommand?.executable == "cargo")
        #expect(CodeProjectKind.rust.runCommand?.arguments == ["run"])
        #expect(CodeProjectKind.make.buildCommand?.arguments == [])
        #expect(CodeProjectKind.make.testCommand?.arguments == ["test"])
        #expect(
            CodeProjectKind.python.buildCommand?.arguments
                == ["-m", "compileall", "-q", "."]
        )
        #expect(
            CodeProjectKind.python.testCommand?.arguments
                == ["-m", "pytest", "-q"]
        )
        #expect(CodeProjectKind.python.runCommand == nil)
        #expect(CodeProjectKind.unknown.buildCommand == nil)
        #expect(CodeProjectKind.unknown.testCommand == nil)
        #expect(CodeProjectKind.unknown.runCommand == nil)
    }
}

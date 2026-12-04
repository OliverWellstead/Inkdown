import Testing
@testable import InkdownCore

@Suite("Git status")
struct CodeGitStatusTests {
    @Test func parsesWorkingTreeStagedAndUntrackedChanges() {
        let changes = CodeGitStatus.parse(
            " M Sources/Inkdown/CodeWorkspace.swift\n" +
            "M  Tests/InkdownCoreTests/CodeProjectTests.swift\n" +
            "?? Notes/new-note.md\n"
        )

        #expect(changes.count == 3)
        #expect(changes[0].path == "Sources/Inkdown/CodeWorkspace.swift")
        #expect(changes[0].isStaged == false)
        #expect(changes[0].isUntracked == false)
        #expect(changes[0].statusText == "Modified")
        #expect(changes[1].isStaged == true)
        #expect(changes[1].statusText == "Staged Modified")
        #expect(changes[2].isUntracked == true)
        #expect(changes[2].statusText == "Untracked")
    }

    @Test func keepsTheNewPathOfRenamesAndCopies() {
        let changes = CodeGitStatus.parse(
            "R  Sources/Old.swift -> Sources/New.swift\n" +
            "C  Sources/A.swift -> Sources/B.swift\n"
        )

        #expect(changes.map(\.path) == ["Sources/New.swift", "Sources/B.swift"])
        #expect(changes[0].statusText == "Staged Renamed")
        #expect(changes[1].statusText == "Staged Copied")
    }

    @Test func ignoresEmptyOutput() {
        #expect(CodeGitStatus.parse("").isEmpty)
        #expect(CodeGitStatus.parse("\n\n").isEmpty)
    }
}

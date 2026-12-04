import Testing
@testable import InkdownCore

@Suite("Code language")
struct CodeLanguageTests {
    @Test func detectsCommonFileNames() {
        #expect(CodeLanguage.detect(fileName: "main.swift") == .swift)
        #expect(CodeLanguage.detect(fileName: "script.py") == .python)
        #expect(CodeLanguage.detect(fileName: "App.tsx") == .typescript)
        #expect(CodeLanguage.detect(fileName: "index.js") == .javascript)
        #expect(CodeLanguage.detect(fileName: "page.html") == .html)
        #expect(CodeLanguage.detect(fileName: "theme.scss") == .css)
        #expect(CodeLanguage.detect(fileName: "run.sh") == .shell)
        #expect(CodeLanguage.detect(fileName: "package.json") == .json)
        #expect(CodeLanguage.detect(fileName: "README.md") == .markdown)
        #expect(CodeLanguage.detect(fileName: "notes.txt") == .plainText)
        #expect(CodeLanguage.detect(fileName: "Main.java") == .java)
        #expect(CodeLanguage.detect(fileName: "view.rs") == .rust)
        #expect(CodeLanguage.detect(fileName: "module.kt") == .kotlin)
        #expect(CodeLanguage.detect(fileName: "build.zig") == .other)
    }

    @Test func detectIgnoresCaseAndFolders() {
        #expect(CodeLanguage.detect(fileName: "/tmp/Project/README.MD") == .markdown)
        #expect(CodeLanguage.detect(fileName: "Sources/App/MAIN.SWIFT") == .swift)
        #expect(CodeLanguage.detect(fileName: "Notes.Markdown") == .markdown)
    }

    @Test func detectsSpecialFileNames() {
        #expect(CodeLanguage.detect(fileName: "Gemfile") == .ruby)
        #expect(CodeLanguage.detect(fileName: "Rakefile") == .ruby)
        #expect(CodeLanguage.detect(fileName: "Podfile") == .ruby)
        #expect(CodeLanguage.detect(fileName: "Makefile") == .plainText)
        #expect(CodeLanguage.detect(fileName: "Dockerfile") == .plainText)
        #expect(CodeLanguage.detect(fileName: ".gitignore") == .plainText)
        #expect(CodeLanguage.detect(fileName: "Package.swift") == .swift)
    }

    @Test func runSpecsMatchSingleFileInterpreters() {
        #expect(CodeLanguage.swift.runSpec == CodeRunSpec(executable: "swift"))
        #expect(CodeLanguage.python.runSpec == CodeRunSpec(executable: "python3"))
        #expect(CodeLanguage.javascript.runSpec == CodeRunSpec(executable: "node"))
        #expect(CodeLanguage.shell.runSpec == CodeRunSpec(executable: "bash"))
        #expect(CodeLanguage.go.runSpec == CodeRunSpec(executable: "go", leadingArguments: ["run"]))
        #expect(CodeLanguage.typescript.runSpec == nil)
        #expect(CodeLanguage.rust.runSpec == nil)
        #expect(CodeLanguage.c.runSpec == nil)
        #expect(CodeLanguage.json.isRunnable == false)
    }

    @Test func preferredExtensionsRoundTrip() {
        for language in CodeLanguage.allCases where language != .other {
            let name = "Untitled.\(language.preferredExtension)"
            #expect(CodeLanguage.detect(fileName: name) == language)
        }
    }
}

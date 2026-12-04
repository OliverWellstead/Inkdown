import Foundation

/// The command used to run one source file.
///
/// A `nil` specification means the language is highlighted and editable but
/// has no single-file run command yet. Compiled languages with multi-file
/// builds (C, C++, Rust, Kotlin, TypeScript) are deliberately left out: an
/// IDE run action for them needs a project build system, not an interpreter.
public struct CodeRunSpec: Equatable, Sendable {
    public let executable: String
    public let leadingArguments: [String]

    public init(executable: String, leadingArguments: [String] = []) {
        self.executable = executable
        self.leadingArguments = leadingArguments
    }
}

/// A language the built-in code workspace can colour, with the run command
/// for the ones macOS can execute as a single file.
public enum CodeLanguage: String, CaseIterable, Identifiable, Sendable {
    case swift
    case python
    case javascript
    case typescript
    case json
    case markdown
    case html
    case css
    case shell
    case ruby
    case c
    case cpp
    case go
    case rust
    case java
    case kotlin
    case yaml
    case toml
    case sql
    case xml
    case plainText
    case other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .swift: "Swift"
        case .python: "Python"
        case .javascript: "JavaScript"
        case .typescript: "TypeScript"
        case .json: "JSON"
        case .markdown: "Markdown"
        case .html: "HTML"
        case .css: "CSS"
        case .shell: "Shell"
        case .ruby: "Ruby"
        case .c: "C"
        case .cpp: "C++"
        case .go: "Go"
        case .rust: "Rust"
        case .java: "Java"
        case .kotlin: "Kotlin"
        case .yaml: "YAML"
        case .toml: "TOML"
        case .sql: "SQL"
        case .xml: "XML"
        case .plainText: "Plain Text"
        case .other: "Other"
        }
    }

    /// Extension used when a new untitled file is created next to a file of
    /// this language. `other` has no preferred extension.
    public var preferredExtension: String {
        switch self {
        case .swift: "swift"
        case .python: "py"
        case .javascript: "js"
        case .typescript: "ts"
        case .json: "json"
        case .markdown: "md"
        case .html: "html"
        case .css: "css"
        case .shell: "sh"
        case .ruby: "rb"
        case .c: "c"
        case .cpp: "cpp"
        case .go: "go"
        case .rust: "rs"
        case .java: "java"
        case .kotlin: "kt"
        case .yaml: "yml"
        case .toml: "toml"
        case .sql: "sql"
        case .xml: "xml"
        case .plainText: "txt"
        case .other: ""
        }
    }

    /// The interpreter invocation for this language, or `nil` when the
    /// language needs a compiler, a package manager, or a project build.
    public var runSpec: CodeRunSpec? {
        switch self {
        case .swift: CodeRunSpec(executable: "swift")
        case .python: CodeRunSpec(executable: "python3")
        case .javascript: CodeRunSpec(executable: "node")
        case .shell: CodeRunSpec(executable: "bash")
        case .ruby: CodeRunSpec(executable: "ruby")
        case .go: CodeRunSpec(executable: "go", leadingArguments: ["run"])
        case .java: CodeRunSpec(executable: "java")
        case .typescript, .json, .markdown, .html, .css, .c, .cpp, .rust, .kotlin,
             .yaml, .toml, .sql, .xml, .plainText, .other:
            nil
        }
    }

    public var isRunnable: Bool { runSpec != nil }

    /// Detect a language from a file name. The check intentionally ignores
    /// case so `README.MD` and `Makefile` behave like their usual spellings.
    public static func detect(fileName: String) -> CodeLanguage {
        let name = (fileName as NSString).lastPathComponent
        let lowercased = name.lowercased()

        switch lowercased {
        case "gemfile", "rakefile", "podfile", "brewfile": return .ruby
        case "makefile", "dockerfile", "containerfile", "cmakelists.txt": return .plainText
        case "package.swift": return .swift
        case ".gitignore", ".gitattributes", ".gitmodules", ".editorconfig":
            return .plainText
        default: break
        }

        let fileExtension = (lowercased as NSString).pathExtension
        switch fileExtension {
        case "swift": return .swift
        case "py", "pyw", "pyi": return .python
        case "js", "mjs", "cjs", "jsx": return .javascript
        case "ts", "tsx", "mts", "cts": return .typescript
        case "json", "jsonc", "json5", "geojson": return .json
        case "md", "markdown", "mdx": return .markdown
        case "html", "htm", "xhtml", "vue", "svelte": return .html
        case "css", "scss", "sass", "less": return .css
        case "sh", "bash", "zsh", "ksh", "fish", "command": return .shell
        case "rb", "rake", "gemspec": return .ruby
        case "c", "h": return .c
        case "cc", "cpp", "cxx", "hpp", "hh", "hxx", "m", "mm": return .cpp
        case "go": return .go
        case "rs": return .rust
        case "java": return .java
        case "kt", "kts": return .kotlin
        case "yml", "yaml": return .yaml
        case "toml": return .toml
        case "sql": return .sql
        case "xml", "plist", "svg", "xib", "storyboard": return .xml
        case "txt", "text", "log", "csv", "tsv": return .plainText
        default: return .other
        }
    }
}

import Foundation

/// The kind of a highlighted code token. The editor maps these onto the
/// theme's syntax colours; the tokenizer only classifies text.
public enum CodeTokenKind: String, CaseIterable, Sendable, Equatable {
    case keyword
    case type
    case string
    case number
    case comment
    case function
    case property
    case preprocessor
    case attribute
    case constant
}

public struct CodeToken: Equatable, Sendable {
    public let kind: CodeTokenKind
    public let range: NSRange

    public init(kind: CodeTokenKind, range: NSRange) {
        self.kind = kind
        self.range = range
    }
}

/// A small, dependency-free tokenizer for the built-in code editor.
///
/// It colours comments, strings, numbers, keywords, types, function calls,
/// properties, attributes, preprocessor lines, and constants. It is not a
/// parser: the editor needs stable colours while typing, not a syntax tree.
/// Markup, CSS, JSON, SQL, and key/value formats (YAML/TOML) use a more
/// specialised scan; Markdown and plain text are not coloured here because
/// Markdown has its own in-place prose editor.
public enum CodeSyntaxHighlighter {
    public static func tokens(in source: String, language: CodeLanguage) -> [CodeToken] {
        guard !source.isEmpty else { return [] }
        switch language {
        case .markdown, .plainText, .other:
            return []
        default:
            return Scanner(source: source, language: language).scan()
        }
    }
}

// MARK: - Scanner

private final class Scanner {
    private struct Configuration {
        var lineComments: [String] = []
        var blockComment: (open: String, close: String)?
        var quotes: [String] = []
        var multiLineQuotes: Set<String> = []
        var keywords: Set<String> = []
        var constants: Set<String> = []
        var attributes = false
        var preprocessor = false
        var markup = false
        var css = false
        var keyValue = false
        var sql = false
        var shell = false
        var rust = false
        var caseInsensitive = false
        var uppercaseTypes = false
    }

    private let ns: NSString
    private let units: [UInt16]
    private let language: CodeLanguage
    private let configuration: Configuration
    private var braceDepth = 0
    private var tokens: [CodeToken] = []
    private var index = 0

    init(source: String, language: CodeLanguage) {
        ns = source as NSString
        units = Array(source.utf16)
        self.language = language
        configuration = Self.configuration(for: language)
    }

    func scan() -> [CodeToken] {
        while index < units.count {
            if let next = scanSpecial(at: index) {
                index = next
            } else {
                index += 1
            }
        }
        return tokens
    }

    private func scanSpecial(at start: Int) -> Int? {
        let character = units[start]

        // Newlines and indentation are plain, but they matter to the checks
        // below that look at the beginning of a line.
        if character == 10 || character == 13 || character == 32 || character == 9 {
            return start + 1
        }

        if configuration.markup, let next = scanMarkup(at: start) { return next }
        if configuration.css, let next = scanCSS(at: start) { return next }
        if configuration.keyValue, let next = scanKey(at: start) { return next }
        if configuration.sql, let next = scanSQLParameter(at: start) { return next }

        if let next = scanComment(at: start) { return next }
        if let next = scanString(at: start) { return next }
        if configuration.rust, let next = scanRustLifetime(at: start) { return next }
        if configuration.rust, let next = scanRustAttribute(at: start) { return next }
        if let next = scanPreprocessor(at: start) { return next }
        if let next = scanAttribute(at: start) { return next }
        if let next = scanShellVariable(at: start) { return next }
        if let next = scanNumber(at: start) { return next }
        if let next = scanIdentifier(at: start) { return next }

        if character == 123 {
            braceDepth += 1
        } else if character == 125 {
            braceDepth = max(0, braceDepth - 1)
        }
        return nil
    }

    // MARK: Comments

    private func scanComment(at start: Int) -> Int? {
        for prefix in configuration.lineComments where matches(prefix, at: start) {
            var end = start + prefix.utf16.count
            while end < units.count, units[end] != 10, units[end] != 13 { end += 1 }
            emit(.comment, start, end)
            return end
        }

        if let block = configuration.blockComment, matches(block.open, at: start) {
            var end = start + block.open.utf16.count
            while end < units.count {
                if matches(block.close, at: end) {
                    end += block.close.utf16.count
                    break
                }
                end += 1
            }
            let clamped = min(end, units.count)
            emit(.comment, start, clamped)
            return clamped
        }
        return nil
    }

    // MARK: Strings

    private func scanString(at start: Int) -> Int? {
        for quote in configuration.quotes where matches(quote, at: start) {
            let multiline = configuration.multiLineQuotes.contains(quote)
            var end = start + quote.utf16.count
            while end < units.count {
                if units[end] == 92 { // backslash
                    end = min(units.count, end + 2)
                    continue
                }
                if matches(quote, at: end) {
                    end += quote.utf16.count
                    break
                }
                if units[end] == 10, !multiline {
                    end += 1
                    break
                }
                end += 1
            }
            let clamped = min(end, units.count)
            emit(.string, start, clamped)
            return clamped
        }
        return nil
    }

    // MARK: Numbers and identifiers

    private func scanNumber(at start: Int) -> Int? {
        let character = units[start]
        let signed = character == 45 || character == 43
        if signed {
            guard start + 1 < units.count, isDigit(units[start + 1]) else { return nil }
            if start > 0, isIdentifierPart(units[start - 1]) { return nil }
        } else if !isDigit(character),
                  !(character == 46 && start + 1 < units.count && isDigit(units[start + 1])) {
            return nil
        }

        var end = start
        if units[end] == 45 || units[end] == 43 { end += 1 }
        if end < units.count, units[end] == 46 { end += 1 }
        while end < units.count {
            let current = units[end]
            if isDigit(current) || isAsciiLetter(current) || current == 95 {
                end += 1
                continue
            }
            if current == 46, end + 1 < units.count, isDigit(units[end + 1]) {
                end += 1
                continue
            }
            if current == 43 || current == 45 {
                if end > start, units[end - 1] == 101 || units[end - 1] == 69 {
                    end += 1
                    continue
                }
            }
            break
        }
        emit(.number, start, end)
        return end
    }

    private func scanIdentifier(at start: Int) -> Int? {
        guard isIdentifierStart(units[start]) else { return nil }
        var end = start + 1
        while end < units.count, isIdentifierPart(units[end]) { end += 1 }
        let word = ns.substring(with: NSRange(location: start, length: end - start))
        let key = configuration.caseInsensitive ? word.lowercased() : word
        let previous = previousNonSpace(before: start)
        let next = nextNonSpace(after: end)

        let kind: CodeTokenKind?
        if configuration.constants.contains(key) {
            kind = .constant
        } else if configuration.keywords.contains(key) {
            kind = .keyword
        } else if previous == 46 {
            kind = .property
        } else if configuration.css, braceDepth > 0, next == 58 {
            kind = .property
        } else if configuration.uppercaseTypes, let first = word.unicodeScalars.first,
                  CharacterSet.uppercaseLetters.contains(first) {
            kind = .type
        } else if next == 40 || (configuration.rust && next == 33) {
            kind = .function
        } else {
            kind = nil
        }
        if let kind { emit(kind, start, end) }
        return end
    }

    // MARK: Markup

    private func scanMarkup(at start: Int) -> Int? {
        guard units[start] == 60 else { return nil } // <

        if matches("<!--", at: start) {
            var end = start + 4
            while end < units.count, !matches("-->", at: end) { end += 1 }
            end = min(units.count, end + (end < units.count ? 3 : 0))
            emit(.comment, start, end)
            return end
        }
        if matches("<![CDATA[", at: start) {
            var end = start + 9
            while end < units.count, !matches("]]>", at: end) { end += 1 }
            end = min(units.count, end + (end < units.count ? 3 : 0))
            emit(.comment, start, end)
            return end
        }
        if matches("<!", at: start) {
            var end = start + 2
            while end < units.count, units[end] != 62 { end += 1 }
            if end < units.count { end += 1 }
            emit(.preprocessor, start, end)
            return end
        }

        var cursor = start + 1
        if cursor < units.count, units[cursor] == 47 { cursor += 1 } // closing slash
        let nameStart = cursor
        while cursor < units.count, isMarkupNamePart(units[cursor]) { cursor += 1 }
        if cursor > nameStart { emit(.keyword, nameStart, cursor) }

        while cursor < units.count, units[cursor] != 62 {
            if let stringEnd = scanString(at: cursor) {
                cursor = stringEnd
                continue
            }
            if units[cursor] == 47, cursor + 1 < units.count, units[cursor + 1] == 62 {
                break
            }
            if units[cursor] == 38 { // entity: &name;
                var end = cursor + 1
                while end < units.count,
                      units[end] != 59, units[end] != 60, units[end] != 32 {
                    end += 1
                }
                if end < units.count, units[end] == 59 { end += 1 }
                emit(.property, cursor, end)
                cursor = end
                continue
            }
            if isIdentifierStart(units[cursor]) {
                var end = cursor + 1
                while end < units.count,
                      isIdentifierPart(units[end]) || units[end] == 45 || units[end] == 58 {
                    end += 1
                }
                emit(.attribute, cursor, end)
                cursor = end
                continue
            }
            cursor += 1
        }
        if cursor < units.count, units[cursor] == 62 { cursor += 1 }
        return cursor
    }

    // MARK: CSS

    private func scanCSS(at start: Int) -> Int? {
        let character = units[start]

        if character == 64 { // @media, @supports, @font-face
            var end = start + 1
            while end < units.count,
                  isIdentifierPart(units[end]) || units[end] == 45 {
                end += 1
            }
            emit(.keyword, start, end)
            return end
        }

        if character == 35 { // #abc colour or #id selector
            var end = start + 1
            while end < units.count, isHexDigit(units[end]) { end += 1 }
            let digits = end - start - 1
            if digits == 3 || digits == 4 || digits == 6 || digits == 8,
               end == units.count || !isIdentifierPart(units[end]) {
                emit(.number, start, end)
                return end
            }
            while end < units.count,
                  isIdentifierPart(units[end]) || units[end] == 45 {
                end += 1
            }
            emit(.type, start, end)
            return end
        }

        if character == 33, matches("!important", at: start) {
            emit(.keyword, start, start + 10)
            return start + 10
        }

        if character == 46, start + 1 < units.count, isIdentifierStart(units[start + 1]) {
            var end = start + 2
            while end < units.count,
                  isIdentifierPart(units[end]) || units[end] == 45 {
                end += 1
            }
            emit(.type, start, end)
            return end
        }

        return nil
    }

    // MARK: Key/value files

    private func scanKey(at start: Int) -> Int? {
        guard isLineStart(at: start) else { return nil }

        if language == .toml, units[start] == 91 { // [table]
            var end = start + 1
            while end < units.count, units[end] != 93, units[end] != 10 { end += 1 }
            if end < units.count, units[end] == 93 { end += 1 }
            emit(.keyword, start, end)
            return end
        }

        guard isIdentifierStart(units[start]) else { return nil }
        var end = start + 1
        while end < units.count, isIdentifierPart(units[end]) { end += 1 }
        let separator: UInt16 = language == .toml ? 61 : 58 // = or :
        guard nextNonSpace(after: end) == Int(separator) else { return nil }
        emit(.property, start, end)
        return end
    }

    // MARK: SQL

    private func scanSQLParameter(at start: Int) -> Int? {
        let character = units[start]
        guard character == 64 || character == 58 else { return nil } // @ or :
        guard start + 1 < units.count, isIdentifierStart(units[start + 1]) else { return nil }
        var end = start + 2
        while end < units.count, isIdentifierPart(units[end]) { end += 1 }
        emit(.property, start, end)
        return end
    }

    // MARK: Shell and Rust extras

    private func scanShellVariable(at start: Int) -> Int? {
        guard configuration.shell, units[start] == 36 else { return nil } // $

        if start + 1 < units.count, units[start + 1] == 123 { // ${NAME}
            var end = start + 2
            while end < units.count, units[end] != 125 { end += 1 }
            if end < units.count { end += 1 }
            emit(.property, start, end)
            return end
        }

        guard start + 1 < units.count else { return nil }
        let nextCharacter = units[start + 1]
        if isIdentifierStart(nextCharacter) {
            var end = start + 2
            while end < units.count, isIdentifierPart(units[end]) { end += 1 }
            emit(.property, start, end)
            return end
        }
        if isDigit(nextCharacter)
            || nextCharacter == 63 // ?
            || nextCharacter == 35 // #
            || nextCharacter == 64 // @
            || nextCharacter == 42 // *
            || nextCharacter == 33 // !
            || nextCharacter == 45 { // -
            emit(.property, start, start + 2)
            return start + 2
        }
        return nil
    }

    private func scanRustLifetime(at start: Int) -> Int? {
        guard units[start] == 39, start + 1 < units.count,
              isIdentifierStart(units[start + 1]) else { return nil } // '
        var end = start + 2
        while end < units.count, isIdentifierPart(units[end]) { end += 1 }
        if end < units.count, units[end] == 39 {
            emit(.string, start, end + 1) // 'a' is a character literal
            return end + 1
        }
        emit(.type, start, end)
        return end
    }

    private func scanRustAttribute(at start: Int) -> Int? {
        guard units[start] == 35 else { return nil }
        var marker = start + 1
        if marker < units.count, units[marker] == 33 { marker += 1 } // #![
        guard marker < units.count, units[marker] == 91 else { return nil }

        var end = marker
        var depth = 0
        while end < units.count {
            if units[end] == 91 {
                depth += 1
            } else if units[end] == 93 {
                depth -= 1
                if depth == 0 {
                    end += 1
                    break
                }
            }
            end += 1
        }
        emit(.attribute, start, min(end, units.count))
        return min(end, units.count)
    }

    // MARK: Preprocessor and attributes

    private func scanPreprocessor(at start: Int) -> Int? {
        guard configuration.preprocessor, units[start] == 35, isLineStart(at: start) else {
            return nil
        }
        var end = start
        while end < units.count, units[end] != 10, units[end] != 13 { end += 1 }
        emit(.preprocessor, start, end)
        return end
    }

    private func scanAttribute(at start: Int) -> Int? {
        guard configuration.attributes, units[start] == 64,
              start + 1 < units.count, isIdentifierStart(units[start + 1]) else {
            return nil
        }
        var end = start + 2
        while end < units.count, isIdentifierPart(units[end]) { end += 1 }
        emit(.attribute, start, end)
        return end
    }

    // MARK: Tokens and character helpers

    private func emit(_ kind: CodeTokenKind, _ start: Int, _ end: Int) {
        guard end > start, end <= units.count else { return }
        tokens.append(
            CodeToken(kind: kind, range: NSRange(location: start, length: end - start))
        )
    }

    private func matches(_ literal: String, at position: Int) -> Bool {
        let literalUnits = Array(literal.utf16)
        guard position >= 0, position + literalUnits.count <= units.count else {
            return false
        }
        for offset in 0..<literalUnits.count where units[position + offset] != literalUnits[offset] {
            return false
        }
        return true
    }

    private func isLineStart(at position: Int) -> Bool {
        var index = position - 1
        while index >= 0 {
            let character = units[index]
            if character == 10 { return true }
            if character == 32 || character == 9 || character == 13 {
                index -= 1
                continue
            }
            return false
        }
        return true
    }

    private func previousNonSpace(before position: Int) -> Int {
        var index = position - 1
        while index >= 0 {
            let character = units[index]
            if character == 32 || character == 9 || character == 10 || character == 13 {
                index -= 1
                continue
            }
            return Int(character)
        }
        return -1
    }

    private func nextNonSpace(after position: Int) -> Int {
        var index = position
        while index < units.count {
            let character = units[index]
            if character == 32 || character == 9 || character == 10 || character == 13 {
                index += 1
                continue
            }
            return Int(character)
        }
        return -1
    }

    private func isIdentifierStart(_ character: UInt16) -> Bool {
        (character >= 65 && character <= 90)
            || (character >= 97 && character <= 122)
            || character == 95
            || character == 36
            || character >= 128
    }

    private func isIdentifierPart(_ character: UInt16) -> Bool {
        isIdentifierStart(character) || isDigit(character)
    }

    private func isDigit(_ character: UInt16) -> Bool {
        character >= 48 && character <= 57
    }

    private func isHexDigit(_ character: UInt16) -> Bool {
        isDigit(character)
            || (character >= 65 && character <= 70)
            || (character >= 97 && character <= 102)
    }

    private func isAsciiLetter(_ character: UInt16) -> Bool {
        (character >= 65 && character <= 90) || (character >= 97 && character <= 122)
    }

    private func isMarkupNamePart(_ character: UInt16) -> Bool {
        isAsciiLetter(character) || isDigit(character)
            || character == 45 || character == 58 || character == 95
    }
}

// MARK: - Language configuration

private extension Scanner {
    private static func configuration(for language: CodeLanguage) -> Configuration {
        var configuration = Configuration()
        switch language {
        case .swift:
            configuration.lineComments = ["//"]
            configuration.blockComment = ("/*", "*/")
            configuration.quotes = ["\"\"\"", "\""]
            configuration.multiLineQuotes = ["\"\"\""]
            configuration.keywords = Keywords.swift
            configuration.constants = ["true", "false", "nil"]
            configuration.attributes = true
            configuration.preprocessor = true
            configuration.uppercaseTypes = true

        case .python:
            configuration.lineComments = ["#"]
            configuration.quotes = ["\"\"\"", "'''", "\"", "'"]
            configuration.multiLineQuotes = ["\"\"\"", "'''"]
            configuration.keywords = Keywords.python
            configuration.constants = ["True", "False", "None"]
            configuration.attributes = true
            configuration.uppercaseTypes = true

        case .javascript:
            configuration.lineComments = ["//"]
            configuration.blockComment = ("/*", "*/")
            configuration.quotes = ["\"", "'", "`"]
            configuration.multiLineQuotes = ["`"]
            configuration.keywords = Keywords.javascript
            configuration.constants = ["true", "false", "null", "undefined", "NaN", "Infinity"]
            configuration.uppercaseTypes = true

        case .typescript:
            configuration.lineComments = ["//"]
            configuration.blockComment = ("/*", "*/")
            configuration.quotes = ["\"", "'", "`"]
            configuration.multiLineQuotes = ["`"]
            configuration.keywords = Keywords.javascript.union(Keywords.typescript)
            configuration.constants = ["true", "false", "null", "undefined", "NaN", "Infinity"]
            configuration.uppercaseTypes = true

        case .json:
            configuration.quotes = ["\""]
            configuration.constants = ["true", "false", "null"]

        case .html, .xml:
            configuration.blockComment = ("<!--", "-->")
            configuration.quotes = ["\"", "'"]
            configuration.markup = true

        case .css:
            configuration.blockComment = ("/*", "*/")
            configuration.quotes = ["\"", "'"]
            configuration.css = true

        case .shell:
            configuration.lineComments = ["#"]
            configuration.quotes = ["\"", "'", "`"]
            configuration.multiLineQuotes = ["`"]
            configuration.keywords = Keywords.shell
            configuration.constants = ["true", "false"]
            configuration.shell = true
            configuration.uppercaseTypes = false

        case .ruby:
            configuration.lineComments = ["#"]
            configuration.quotes = ["\"", "'", "`"]
            configuration.constants = ["true", "false", "nil"]
            configuration.keywords = Keywords.ruby
            configuration.uppercaseTypes = true

        case .c:
            configuration.lineComments = ["//"]
            configuration.blockComment = ("/*", "*/")
            configuration.quotes = ["\"", "'"]
            configuration.keywords = Keywords.c
            configuration.constants = ["true", "false", "NULL"]
            configuration.preprocessor = true
            configuration.uppercaseTypes = true

        case .cpp:
            configuration.lineComments = ["//"]
            configuration.blockComment = ("/*", "*/")
            configuration.quotes = ["\"", "'"]
            configuration.keywords = Keywords.c.union(Keywords.cpp)
            configuration.constants = ["true", "false", "NULL", "nullptr"]
            configuration.preprocessor = true
            configuration.uppercaseTypes = true

        case .go:
            configuration.lineComments = ["//"]
            configuration.blockComment = ("/*", "*/")
            configuration.quotes = ["\"", "'", "`"]
            configuration.multiLineQuotes = ["`"]
            configuration.keywords = Keywords.go
            configuration.constants = ["true", "false", "nil", "iota"]
            configuration.uppercaseTypes = true

        case .rust:
            configuration.lineComments = ["//"]
            configuration.blockComment = ("/*", "*/")
            configuration.quotes = ["\""]
            configuration.keywords = Keywords.rust
            configuration.constants = ["true", "false"]
            configuration.rust = true
            configuration.uppercaseTypes = true

        case .java:
            configuration.lineComments = ["//"]
            configuration.blockComment = ("/*", "*/")
            configuration.quotes = ["\"\"\"", "\"", "'"]
            configuration.multiLineQuotes = ["\"\"\""]
            configuration.keywords = Keywords.java
            configuration.constants = ["true", "false", "null"]
            configuration.attributes = true
            configuration.uppercaseTypes = true

        case .kotlin:
            configuration.lineComments = ["//"]
            configuration.blockComment = ("/*", "*/")
            configuration.quotes = ["\"\"\"", "\"", "'"]
            configuration.multiLineQuotes = ["\"\"\""]
            configuration.keywords = Keywords.kotlin
            configuration.constants = ["true", "false", "null"]
            configuration.attributes = true
            configuration.uppercaseTypes = true

        case .yaml:
            configuration.lineComments = ["#"]
            configuration.quotes = ["\"", "'"]
            configuration.constants = [
                "true", "false", "null", "yes", "no", "on", "off", "nil",
            ]
            configuration.keyValue = true

        case .toml:
            configuration.lineComments = ["#"]
            configuration.quotes = ["\"\"\"", "\"", "'"]
            configuration.multiLineQuotes = ["\"\"\""]
            configuration.constants = ["true", "false"]
            configuration.keyValue = true

        case .sql:
            configuration.lineComments = ["--"]
            configuration.blockComment = ("/*", "*/")
            configuration.quotes = ["'", "\"", "`"]
            configuration.keywords = Keywords.sql
            configuration.constants = ["null", "true", "false"]
            configuration.sql = true
            configuration.caseInsensitive = true

        case .markdown, .plainText, .other:
            break
        }
        return configuration
    }
}

// MARK: - Keywords

private enum Keywords {
    static let swift: Set<String> = [
        "associatedtype", "class", "deinit", "enum", "extension", "fileprivate",
        "func", "import", "init", "inout", "internal", "let", "open", "operator",
        "private", "protocol", "public", "rethrows", "static", "struct",
        "subscript", "typealias", "var", "break", "case", "catch", "continue",
        "default", "defer", "do", "else", "fallthrough", "for", "guard", "if",
        "in", "repeat", "return", "throw", "switch", "where", "while", "as",
        "is", "self", "Self", "super", "throws", "try", "async", "await",
        "actor", "some", "any", "nonisolated", "isolated", "consuming",
        "borrowing", "macro", "package", "convenience", "dynamic", "final",
        "indirect", "lazy", "mutating", "nonmutating", "optional",
        "override", "required", "unowned", "weak", "willSet", "didSet",
    ]

    static let python: Set<String> = [
        "and", "as", "assert", "async", "await", "break", "class", "continue",
        "def", "del", "elif", "else", "except", "finally", "for", "from",
        "global", "if", "import", "in", "is", "lambda", "nonlocal", "not",
        "or", "pass", "raise", "return", "try", "while", "with", "yield",
        "match", "case",
    ]

    static let javascript: Set<String> = [
        "break", "case", "catch", "class", "const", "continue", "debugger",
        "default", "delete", "do", "else", "export", "extends", "finally",
        "for", "function", "if", "import", "in", "instanceof", "let", "new",
        "return", "super", "switch", "this", "throw", "try", "typeof", "var",
        "void", "while", "with", "yield", "async", "await", "of", "static",
        "get", "set", "from", "as",
    ]

    static let typescript: Set<String> = [
        "type", "interface", "enum", "implements", "namespace", "declare",
        "abstract", "readonly", "public", "private", "protected", "keyof",
        "infer", "is", "asserts", "satisfies", "override", "module", "require",
    ]

    static let c: Set<String> = [
        "auto", "break", "case", "char", "const", "continue", "default", "do",
        "double", "else", "enum", "extern", "float", "for", "goto", "if",
        "inline", "int", "long", "register", "restrict", "return", "short",
        "signed", "sizeof", "static", "struct", "switch", "typedef", "union",
        "unsigned", "void", "volatile", "while", "_Bool", "_Complex", "_Atomic",
        "_Generic", "_Static_assert", "_Thread_local", "alignas", "alignof",
        "bool", "false", "true", "NULL",
    ]

    static let cpp: Set<String> = [
        "alignas", "alignof", "and", "and_eq", "asm", "bitand", "bitor", "bool",
        "catch", "char8_t", "char16_t", "char32_t", "class", "compl", "concept",
        "consteval", "constexpr", "constinit", "const_cast", "co_await",
        "co_return", "co_yield", "decltype", "delete", "dynamic_cast",
        "explicit", "export", "false", "friend", "inline", "mutable",
        "namespace", "new", "noexcept", "not", "not_eq", "nullptr", "operator",
        "or", "or_eq", "private", "protected", "public", "reinterpret_cast",
        "requires", "static_assert", "static_cast", "template", "this",
        "thread_local", "throw", "true", "try", "typeid", "typename", "using",
        "virtual", "wchar_t", "xor", "xor_eq", "final", "override",
    ]

    static let go: Set<String> = [
        "break", "case", "chan", "const", "continue", "default", "defer",
        "else", "fallthrough", "for", "func", "go", "goto", "if", "import",
        "interface", "map", "package", "range", "return", "select", "struct",
        "switch", "type", "var",
    ]

    static let rust: Set<String> = [
        "as", "async", "await", "break", "const", "continue", "crate", "dyn",
        "else", "enum", "extern", "false", "fn", "for", "if", "impl", "in",
        "let", "loop", "match", "mod", "move", "mut", "pub", "ref", "return",
        "self", "Self", "static", "struct", "super", "trait", "true", "type",
        "unsafe", "use", "where", "while", "yield", "try", "union",
        "macro_rules", "macro",
    ]

    static let java: Set<String> = [
        "abstract", "assert", "boolean", "break", "byte", "case", "catch",
        "char", "class", "const", "continue", "default", "do", "double",
        "else", "enum", "extends", "final", "finally", "float", "for", "if",
        "implements", "import", "instanceof", "int", "interface", "long",
        "native", "new", "package", "private", "protected", "public", "return",
        "short", "static", "strictfp", "super", "switch", "synchronized",
        "this", "throw", "throws", "transient", "try", "void", "volatile",
        "while", "var", "record", "sealed", "permits", "yield", "non-sealed",
    ]

    static let kotlin: Set<String> = [
        "as", "break", "class", "continue", "do", "else", "for", "fun", "if",
        "in", "interface", "is", "object", "package", "return", "super",
        "this", "throw", "try", "typealias", "typeof", "val", "var", "when",
        "while", "by", "catch", "constructor", "delegate", "dynamic", "field",
        "file", "finally", "get", "import", "init", "param", "property",
        "receiver", "set", "setparam", "where", "actual", "abstract",
        "annotation", "companion", "const", "crossinline", "data", "enum",
        "expect", "external", "final", "infix", "inline", "inner", "internal",
        "lateinit", "noinline", "open", "operator", "out", "override",
        "private", "protected", "public", "reified", "sealed", "suspend",
        "tailrec", "vararg", "value",
    ]

    static let ruby: Set<String> = [
        "alias", "and", "begin", "break", "case", "class", "def", "defined?",
        "do", "else", "elsif", "end", "ensure", "for", "if", "in", "module",
        "next", "not", "or", "redo", "rescue", "retry", "return", "self",
        "super", "then", "undef", "unless", "until", "when", "while", "yield",
        "require", "require_relative", "attr_accessor", "attr_reader",
        "attr_writer", "include", "extend", "prepend", "private", "protected",
        "public", "raise", "lambda", "proc",
    ]

    static let shell: Set<String> = [
        "if", "then", "elif", "else", "fi", "for", "while", "until", "do",
        "done", "case", "esac", "in", "function", "select", "time", "coproc",
        "break", "continue", "return", "exit", "export", "local", "readonly",
        "declare", "typeset", "unset", "shift", "source", "alias", "unalias",
        "set", "echo", "printf", "read", "cd", "pwd", "test", "true", "false",
        "and", "or", "not",
    ]

    static let sql: Set<String> = [
        "add", "all", "alter", "and", "any", "as", "asc", "begin", "between",
        "by", "case", "cast", "check", "column", "commit", "constraint",
        "create", "cross", "database", "default", "delete", "desc", "distinct",
        "drop", "else", "end", "escape", "except", "exists", "foreign", "from",
        "full", "group", "having", "in", "index", "inner", "insert",
        "intersect", "into", "is", "join", "key", "left", "like", "limit",
        "not", "null", "offset", "on", "or", "order", "outer", "primary",
        "references", "right", "rollback", "select", "set", "table", "then",
        "to", "transaction", "union", "unique", "update", "values", "view",
        "when", "where", "with", "fetch", "returning", "using", "replace",
        "trigger", "procedure", "function", "grant", "revoke", "true", "false",
    ]
}

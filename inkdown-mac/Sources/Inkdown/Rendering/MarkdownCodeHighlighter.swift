import AppKit
import InkdownCore
import MarkdownEngine
import MarkdownEngineCodeBlocks

/// Reader-side fenced-code colouring. It runs the same highlight.js tokenizer
/// and GitHub token theme as the in-place editor, so a code block keeps its
/// colours when the reader clicks into it.
@MainActor
enum MarkdownCodeHighlighter {
    /// One JS context and one highlight cache for both the editor and the
    /// read-only preview.
    static let bridge = HighlightJSBridge(
        lightBackground: Theme.codeBackgroundNSColor,
        darkBackground: Theme.codeBackgroundNSColor
    )

    /// The editor uses the same bridge, but never asks it to guess a language
    /// for a fence with no language or an explicit plain-text label.
    static let editorHighlighter = InkdownSyntaxHighlighter(bridge: bridge)

    /// Fences with no info string, or an explicit plain-text language, are
    /// source text: highlight.js must not auto-detect a language for them.
    nonisolated static func isPlainLanguage(_ language: String?) -> Bool {
        let name = language?
            .split(whereSeparator: \.isWhitespace)
            .first?
            .lowercased() ?? ""
        return name.isEmpty || ["text", "txt", "plain", "plaintext", "none"].contains(name)
    }

    static func highlighted(
        _ source: String,
        language: String?,
        fontSize: CGFloat,
        paragraphStyle: NSParagraphStyle
    ) -> NSMutableAttributedString {
        // Matches `CodeBlockStyle.fontSizeScale` in the editor.
        let size = max(10, (fontSize * 0.85).rounded())
        let font = bridge.codeFont(size: size)
        let range = NSRange(location: 0, length: (source as NSString).length)

        guard !isPlainLanguage(language),
              let highlighted = bridge.highlight(code: source, language: language) else {
            return NSMutableAttributedString(
                string: source,
                attributes: [
                    .font: font,
                    .foregroundColor: Theme.inkNSColor,
                    .paragraphStyle: paragraphStyle,
                ]
            )
        }

        // The bridge supplies per-token foreground colours; the paragraph and
        // font are the preview's own.
        let output = NSMutableAttributedString(attributedString: highlighted)
        output.addAttributes(
            [.font: font, .paragraphStyle: paragraphStyle],
            range: range
        )
        return output
    }
}

/// Keeps no-language and plain-text fences uncoloured in the live editor too.
struct InkdownSyntaxHighlighter: SyntaxHighlighter {
    let bridge: HighlightJSBridge

    func codeFont(size: CGFloat) -> NSFont {
        bridge.codeFont(size: size)
    }

    func backgroundColor() -> NSColor {
        bridge.backgroundColor()
    }

    func highlight(code: String, language: String?) -> NSAttributedString? {
        guard !MarkdownCodeHighlighter.isPlainLanguage(language) else { return nil }
        return bridge.highlight(code: code, language: language)
    }

    var appearanceDidChangeNotification: Notification.Name? {
        bridge.appearanceDidChangeNotification
    }
}

import AppKit
import MarkdownEngine

/// Inline constructs the page preview understands but the editor engine does
/// not enable out of the box. Keeping these in one list makes the editor match
/// the preview for Obsidian-flavoured spans.
enum InkdownMarkdownExtensions {
    static let all: [any MarkdownExtension] = [
        StrikethroughExtension(),
        HighlightExtension(),
        InkdownInlineSpanExtension(
            id: "html-underline",
            open: "<u>",
            close: "</u>",
            decoration: .underline
        ),
        InkdownInlineSpanExtension(
            id: "html-inserted-underline",
            open: "<ins>",
            close: "</ins>",
            decoration: .underline
        ),
        InkdownInlineSpanExtension(
            id: "html-mark",
            open: "<mark>",
            close: "</mark>",
            decoration: .highlight
        ),
        InkdownInlineSpanExtension(
            id: "html-strikethrough",
            open: "<s>",
            close: "</s>",
            decoration: .strikethrough
        ),
        InkdownInlineSpanExtension(
            id: "html-deleted",
            open: "<del>",
            close: "</del>",
            decoration: .strikethrough
        ),
        InkdownInlineSpanExtension(
            id: "html-superscript",
            open: "<sup>",
            close: "</sup>",
            decoration: .superscript
        ),
        InkdownInlineSpanExtension(
            id: "html-subscript",
            open: "<sub>",
            close: "</sub>",
            decoration: .subscriptText
        ),
        InkdownInlineSpanExtension(
            id: "caret-superscript",
            open: "^",
            close: "^",
            decoration: .superscript,
            rejectsCloserRun: true
        ),
        InkdownInlineSpanExtension(
            id: "caret-subscript",
            open: "~",
            close: "~",
            decoration: .subscriptText,
            rejectsCloserRun: true
        ),
        InkdownInlineSpanExtension(
            id: "callout-marker",
            open: "[!",
            close: "]",
            decoration: .callout
        ),
    ]
}

private struct InkdownInlineSpanExtension: MarkdownExtension {
    enum Decoration: Sendable {
        case underline
        case superscript
        case subscriptText
        case strikethrough
        case highlight
        case callout
    }

    let id: String
    let open: String
    let close: String
    let decoration: Decoration
    var rejectsCloserRun = false

    var inline: InlineSyntax? {
        InlineSyntax(
            open: open,
            close: close,
            parsesContent: true,
            rejectsCloserRun: rejectsCloserRun
        )
    }

    func contentAttributes(theme: MarkdownEditorTheme) -> [NSAttributedString.Key: Any] {
        switch decoration {
        case .underline:
            return [
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .underlineColor: theme.bodyText,
            ]
        case .superscript:
            return [.baselineOffset: 4]
        case .subscriptText:
            return [.baselineOffset: -2]
        case .strikethrough:
            return [
                .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                .strikethroughColor: theme.strikethroughColor,
            ]
        case .highlight:
            return [.backgroundColor: theme.highlightColor]
        case .callout:
            // The editor theme carries the page accent, which already follows
            // the selected colour-vision mode.
            let accent = theme.link
            return [
                .foregroundColor: accent,
                .backgroundColor: accent.withAlphaComponent(0.12),
            ]
        }
    }

    func html(childrenHTML: String) -> String {
        switch decoration {
        case .underline: return "<u>\(childrenHTML)</u>"
        case .superscript: return "<sup>\(childrenHTML)</sup>"
        case .subscriptText: return "<sub>\(childrenHTML)</sub>"
        case .strikethrough: return "<del>\(childrenHTML)</del>"
        case .highlight: return "<mark>\(childrenHTML)</mark>"
        case .callout: return "[!\(childrenHTML)]"
        }
    }
}

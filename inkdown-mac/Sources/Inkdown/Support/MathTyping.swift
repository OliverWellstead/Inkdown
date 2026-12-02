import AppKit
import InkdownCore

/// Inserts math commands into the live Markdown editor. The editor is owned by
/// MarkdownEngine, so this finds the focused editable text view in the window
/// and edits it through AppKit, leaving undo, restyling, and autosave to the
/// editor's own delegate.
@MainActor
enum MathTyping {
    /// Typing `$` over a prose selection wraps it instead of replacing it.
    /// Returns `false` for an empty selection so ordinary dollar typing is
    /// untouched.
    static func wrapSelectionInInlineMath() -> Bool {
        guard let window = NSApp.keyWindow,
              window.attachedSheet == nil,
              window.sheetParent == nil,
              let editor = ProseEditorLocator.focused(in: window),
              editor.selectedRange().length > 0,
              !editor.hasMarkedText() else { return false }
        let selection = editor.selectedRange()
        let selected = text(in: selection, of: editor) ?? ""
        guard !selected.contains(where: \.isNewline) else { return false }
        let context = MathContextDetector.context(
            in: editor.string,
            atUTF16Offset: selection.location
        )
        guard context == .prose,
              let plan = MathInsertionPlanner.inlineMath(selection: selected, context: context) else {
            return false
        }
        apply(plan, to: editor, replacing: selection)
        return true
    }

    static func insertInlineMath(requiringEditorFocus: Bool = true) {
        guard let editor = activeEditor(requiringFocus: requiringEditorFocus) else {
            NSSound.beep()
            return
        }
        let selection = editor.selectedRange()
        let selected = text(in: selection, of: editor)
        let context = MathContextDetector.context(
            in: editor.string,
            atUTF16Offset: selection.location
        )
        guard let plan = MathInsertionPlanner.inlineMath(selection: selected, context: context) else {
            NSSound.beep()
            return
        }
        apply(plan, to: editor, replacing: selection)
    }

    static func insertDisplayMath(requiringEditorFocus: Bool = true) {
        guard let editor = activeEditor(requiringFocus: requiringEditorFocus) else {
            NSSound.beep()
            return
        }
        let selection = editor.selectedRange()
        let selected = text(in: selection, of: editor)
        let context = MathContextDetector.context(
            in: editor.string,
            atUTF16Offset: selection.location
        )
        guard context == .prose else {
            NSSound.beep()
            return
        }

        let source = editor.string as NSString
        let leading = selection.location > 0
            && source.character(at: selection.location - 1) != newline
        let end = NSMaxRange(selection)
        let trailing = end < source.length && source.character(at: end) != newline
        let plan = MathInsertionPlanner.displayMath(
            selection: selected,
            leadingNewline: leading,
            trailingNewline: trailing
        )
        apply(plan, to: editor, replacing: selection)
    }

    static func insert(_ snippet: MathSnippet) {
        guard let editor = activeEditor(requiringFocus: false) else { return }
        let selection = editor.selectedRange()
        let selected = text(in: selection, of: editor)
        let context = MathContextDetector.context(
            in: editor.string,
            atUTF16Offset: selection.location
        )
        let plan = MathInsertionPlanner.snippet(
            snippet,
            selection: selected,
            context: context
        )
        apply(plan, to: editor, replacing: selection)
    }

    // MARK: Editor lookup

    /// The live editor is the editable NSTextView that belongs to a scroll
    /// view. Previews are read-only and table cells use field editors, so they
    /// are never mistaken for the prose surface.
    private static func activeEditor(requiringFocus: Bool) -> NSTextView? {
        // Only the key window can own the prose editor. Falling back to another
        // window would let a Settings sheet receive a stray formula insertion.
        guard let window = NSApp.keyWindow,
              window.attachedSheet == nil,
              window.sheetParent == nil else { return nil }
        if let responder = ProseEditorLocator.focused(in: window) {
            return responder
        }
        guard !requiringFocus else { return nil }
        return ProseEditorLocator.first(in: window.contentView)
    }

    // MARK: Editing

    private static let newline = UInt16(UnicodeScalar("\n").value)

    private static func text(in range: NSRange, of textView: NSTextView) -> String? {
        let source = textView.string as NSString
        guard range.location <= source.length,
              range.location + range.length <= source.length else { return nil }
        return source.substring(with: range)
    }

    private static func apply(
        _ plan: MathInsertionPlan,
        to textView: NSTextView,
        replacing selection: NSRange
    ) {
        guard textView.isEditable else { return }
        let window = textView.window
        let hadFocus = window?.firstResponder === textView

        // Menu clicks can move focus away while leaving the caret where the
        // writer left it.
        if !hadFocus {
            window?.makeFirstResponder(textView)
            textView.setSelectedRange(selection)
        }

        textView.breakUndoCoalescing()
        textView.insertText(plan.text, replacementRange: selection)

        let sourceLength = (textView.string as NSString).length
        let requested = NSRange(
            location: selection.location + plan.selection.location,
            length: plan.selection.length
        )
        let location = min(max(0, requested.location), sourceLength)
        let length = min(max(0, requested.length), sourceLength - location)
        let target = NSRange(location: location, length: length)
        textView.setSelectedRange(target)
        textView.scrollRangeToVisible(target)
        textView.breakUndoCoalescing()

        if !hadFocus {
            // A menu or toolbar can reclaim the first responder as it closes;
            // hand it back to the prose once that settles. Reassert the caret
            // after focus too, so the editor's one-shot click caret cannot
            // overtake the position the formula was inserted at.
            DispatchQueue.main.async { [weak textView] in
                guard let textView, let window = textView.window else { return }
                window.makeFirstResponder(textView)
                textView.setSelectedRange(target)
            }
        }
    }
}

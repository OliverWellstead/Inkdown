import AppKit

/// One definition of "the live prose editor". Both caret restoration and math
/// insertion need to distinguish the editable Markdown text view from previews,
/// table field editors, and search fields; keeping the predicate in one place
/// prevents the two call sites from drifting apart.
@MainActor
enum ProseEditorLocator {
    static func isEditor(_ textView: NSTextView) -> Bool {
        textView.isEditable
            && textView.isSelectable
            && !textView.isFieldEditor
            && textView.enclosingScrollView != nil
    }

    /// The focused editor in a window, if the first responder is one.
    static func focused(in window: NSWindow?) -> NSTextView? {
        guard let textView = window?.firstResponder as? NSTextView,
              isEditor(textView) else { return nil }
        return textView
    }

    /// The first editor in a view tree. Used when a command may run before the
    /// editor has become first responder.
    static func first(in root: NSView?) -> NSTextView? {
        guard let root else { return nil }
        if let textView = root as? NSTextView, isEditor(textView) {
            return textView
        }
        for child in root.subviews {
            if let editor = first(in: child) {
                return editor
            }
        }
        return nil
    }

    /// The editor whose window-space frame overlaps `probe` the most. The live
    /// editor covers the layout view; previews and field editors are excluded
    /// by `isEditor`.
    static func best(in root: NSView, overlapping probe: NSRect) -> NSTextView? {
        var best: (view: NSTextView, area: CGFloat)?
        func visit(_ view: NSView) {
            if let candidate = view as? NSTextView, isEditor(candidate) {
                let frame = candidate.convert(candidate.bounds, to: nil)
                let overlap = frame.intersection(probe)
                let area = overlap.isNull ? 0 : overlap.width * overlap.height
                if area > (best?.area ?? 0) {
                    best = (candidate, area)
                }
            }
            for child in view.subviews {
                visit(child)
            }
        }
        visit(root)
        return best?.view
    }
}

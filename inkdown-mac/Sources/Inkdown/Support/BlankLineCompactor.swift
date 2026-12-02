import AppKit

/// MarkdownEngine gives every source line a full line height and paragraph
/// spacing, so the blank lines between paragraphs make the live editor much
/// taller than the preview, which collapses them. This delegate keeps those
/// separator lines in the source while shrinking them to a hairline, so the
/// editor's blocks sit where the preview's blocks sat.
@MainActor
final class BlankLineCompactor: NSObject, @preconcurrency NSTextStorageDelegate {
    private weak var textView: NSTextView?
    private var isCompacting = false
    private var heightRefreshScheduled = false

    func install(on textView: NSTextView) {
        self.textView = textView
        textView.textStorage?.delegate = self
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(selectionDidChange(_:)),
            name: NSTextView.didChangeSelectionNotification,
            object: textView
        )
        compact(textView.textStorage)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// Moving the caret onto a separator (without typing) must expand it too.
    @objc private func selectionDidChange(_ notification: Notification) {
        compact(textView?.textStorage)
    }

    func textStorage(
        _ textStorage: NSTextStorage,
        didProcessEditing editedMask: NSTextStorageEditActions,
        range editedRange: NSRange,
        changeInLength delta: Int
    ) {
        guard !isCompacting, editedMask.contains(.editedCharacters) else { return }
        // Ordinary single-character typing inside a non-blank line cannot
        // change which other lines are blank. Skip the whole-document scan; a
        // newline or fence edit still takes the full path.
        if abs(delta) <= 1 {
            let text = textStorage.string as NSString
            let location = min(max(0, editedRange.location), text.length)
            let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
            let line = text.substring(with: lineRange)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let structural = line.hasPrefix("```") || line.hasPrefix("~~~")
                || line.contains("$$") || line.contains("\\[")
            if !line.isEmpty, !structural {
                return
            }
        }
        compact(textStorage)
    }

    private func compact(_ storage: NSTextStorage?) {
        guard let storage, let textView else { return }
        let text = storage.string as NSString
        guard text.length > 0 else { return }

        var blankRanges: [NSRange] = []
        var hasContent = false
        var inFence = false
        var inDisplayMath = false
        var location = 0

        while location < text.length {
            let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
            let line = text.substring(with: lineRange)
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence.toggle()
            } else if trimmed == "$$" || trimmed == "\\[" || trimmed == "\\]" {
                inDisplayMath.toggle()
            } else if trimmed.isEmpty, !inFence, !inDisplayMath {
                blankRanges.append(lineRange)
            } else if !trimmed.isEmpty {
                hasContent = true
            }
            location = NSMaxRange(lineRange)
        }

        guard hasContent, !blankRanges.isEmpty else { return }
        let selection = textView.selectedRange()
        let bodyFont = textView.font ?? NSFont.systemFont(ofSize: 15)
        let normalStyle = NSMutableParagraphStyle()
        normalStyle.lineHeightMultiple = 1.12
        normalStyle.paragraphSpacing = 4
        normalStyle.lineBreakMode = .byWordWrapping

        isCompacting = true
        defer { isCompacting = false }
        storage.beginEditing()
        var changed = false
        for range in blankRanges {
            let intersectsSelection = selection.length > 0
                ? NSIntersectionRange(selection, range).length > 0
                : selection.location >= range.location && selection.location < NSMaxRange(range)
            let current = storage.attributes(at: range.location, effectiveRange: nil)
            let style = current[.paragraphStyle] as? NSParagraphStyle
            let font = current[.font] as? NSFont
            let isCompacted = style?.minimumLineHeight == 1
                && style?.maximumLineHeight == 1
                && style?.paragraphSpacing == 0
                && style?.paragraphSpacingBefore == 0
                && font?.pointSize == 1

            if intersectsSelection {
                // The caret/selection needs a normal editing line. Restore the
                // body metrics; the next selection change compacts it again.
                if isCompacted {
                    storage.addAttributes(
                        [
                            .font: bodyFont,
                            .paragraphStyle: normalStyle,
                        ],
                        range: range
                    )
                    changed = true
                }
                if selection.length == 0 {
                    textView.typingAttributes = [
                        .font: bodyFont,
                        .paragraphStyle: normalStyle,
                        .foregroundColor: textView.textColor ?? Theme.inkNSColor,
                    ]
                }
                continue
            }
            if isCompacted { continue }
            let compact = NSMutableParagraphStyle()
            compact.minimumLineHeight = 1
            compact.maximumLineHeight = 1
            compact.paragraphSpacing = 0
            compact.paragraphSpacingBefore = 0
            compact.lineBreakMode = .byWordWrapping
            storage.addAttributes(
                [
                    .font: NSFont.systemFont(ofSize: 1),
                    .paragraphStyle: compact,
                ],
                range: range
            )
            changed = true
        }
        storage.endEditing()

        if changed {
            scheduleHeightRefresh()
        }
    }

    private func scheduleHeightRefresh() {
        guard !heightRefreshScheduled else { return }
        heightRefreshScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.heightRefreshScheduled = false
            guard let textView = self.textView,
                  let layoutManager = textView.textLayoutManager else { return }
            layoutManager.invalidateLayout(for: layoutManager.documentRange)
            textView.setFrameSize(textView.frame.size)
        }
    }
}

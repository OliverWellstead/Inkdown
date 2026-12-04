import AppKit
import InkdownCore
import SwiftUI

/// The syntax colours for the code editor. They follow the familiar dark and
/// light editor palettes and stay legible on the page and black paper.
enum CodeSyntaxTheme {
    @MainActor
    static func color(for kind: CodeTokenKind) -> NSColor {
        switch kind {
        case .keyword:
            return .adaptive(light: NSColor(hex: "#A626A4"), dark: NSColor(hex: "#C586C0"))
        case .type:
            return .adaptive(light: NSColor(hex: "#267F99"), dark: NSColor(hex: "#4EC9B0"))
        case .string:
            return .adaptive(light: NSColor(hex: "#A31515"), dark: NSColor(hex: "#CE9178"))
        case .number:
            return .adaptive(light: NSColor(hex: "#1C6FD0"), dark: NSColor(hex: "#B5CEA8"))
        case .comment:
            return .adaptive(light: NSColor(hex: "#6A737D"), dark: NSColor(hex: "#6A9955"))
        case .function:
            return .adaptive(light: NSColor(hex: "#795E26"), dark: NSColor(hex: "#DCDCAA"))
        case .property:
            return .adaptive(light: NSColor(hex: "#0B6E99"), dark: NSColor(hex: "#9CDCFE"))
        case .preprocessor:
            return .adaptive(light: NSColor(hex: "#AF5C00"), dark: NSColor(hex: "#D7BA7D"))
        case .attribute:
            return .adaptive(light: NSColor(hex: "#9A6700"), dark: NSColor(hex: "#D7BA7D"))
        case .constant:
            return .adaptive(light: NSColor(hex: "#005CC5"), dark: NSColor(hex: "#569CD6"))
        }
    }
}

/// A plain-text code editor with syntax highlighting, line numbers, and the
/// platform find bar. It is intentionally not the note canvas: indentation,
/// tabs, and line endings follow code conventions.
struct CodeEditorView: NSViewRepresentable {
    @ObservedObject var file: CodeFile
    let onCaretChange: (Int, Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let textView = CodeTextView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(
            width: 0,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.textContainer?.lineFragmentPadding = 4
        textView.textContainerInset = NSSize(width: 10, height: 12)

        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.usesFontPanel = false
        textView.drawsBackground = true
        textView.backgroundColor = NSColor.textBackgroundColor
        textView.insertionPointColor = Theme.accentNSColor
        textView.selectedTextAttributes = [
            .backgroundColor: Theme.accentNSColor.withAlphaComponent(0.22),
        ]

        let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        paragraph.defaultTabInterval = ("    " as NSString).size(
            withAttributes: [.font: font]
        ).width
        textView.font = font
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [
            .font: font,
            .foregroundColor: Theme.inkNSColor,
            .paragraphStyle: paragraph,
        ]

        textView.string = file.text
        textView.lineIndex.rebuild(file.text)

        scrollView.documentView = textView
        scrollView.contentView.postsBoundsChangedNotifications = true

        let ruler = LineNumberRulerView(textView: textView)
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true
        textView.lineRuler = ruler

        textView.delegate = context.coordinator
        context.coordinator.attach(textView: textView, ruler: ruler)

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? CodeTextView else { return }
        context.coordinator.parent = self

        if textView.string != file.text {
            context.coordinator.replaceText(file.text, in: textView)
        }
        if context.coordinator.language != file.language {
            context.coordinator.language = file.language
            context.coordinator.scheduleHighlight(immediately: true)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CodeEditorView
        var language: CodeLanguage

        private weak var textView: CodeTextView?
        private weak var ruler: LineNumberRulerView?
        private var highlightTask: Task<Void, Never>?

        init(parent: CodeEditorView) {
            self.parent = parent
            language = parent.file.language
        }

        func attach(textView: CodeTextView, ruler: LineNumberRulerView) {
            self.textView = textView
            self.ruler = ruler
            ruler.refresh()
            scheduleHighlight(immediately: true)
            Task { @MainActor [weak self] in
                self?.updateCaret()
            }
        }

        func replaceText(_ text: String, in textView: CodeTextView) {
            let selection = textView.selectedRange()
            textView.string = text
            textView.lineIndex.rebuild(text)
            let length = (text as NSString).length
            textView.setSelectedRange(
                NSRange(location: min(selection.location, length), length: 0)
            )
            ruler?.refresh()
            scheduleHighlight(immediately: true)
            updateCaret()
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.file.text = textView.string

            if let codeTextView = textView as? CodeTextView {
                codeTextView.lineIndex.rebuild(codeTextView.string)
            }
            ruler?.refresh()
            scheduleHighlight(immediately: false)
            updateCaret()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            updateCaret()
            ruler?.needsDisplay = true
            textView?.needsDisplay = true
        }

        func updateCaret() {
            guard let textView else { return }
            let position = textView.lineIndex.position(at: textView.selectedRange().location)
            parent.onCaretChange(position.line, position.column)
        }

        func scheduleHighlight(immediately: Bool) {
            highlightTask?.cancel()
            guard let textView else { return }
            if immediately {
                applyHighlight(to: textView)
                return
            }
            highlightTask = Task { @MainActor [weak self, weak textView] in
                try? await Task.sleep(nanoseconds: 50_000_000)
                guard !Task.isCancelled, let self, let textView else { return }
                self.applyHighlight(to: textView)
            }
        }

        private func applyHighlight(to textView: CodeTextView) {
            guard !textView.hasMarkedText() else { return }
            let text = textView.string
            let length = (text as NSString).length
            // A full-text restyle on every keystroke is fine for normal
            // source files; very large files stay plain instead of stalling.
            guard length <= 1_500_000, let storage = textView.textStorage else {
                return
            }

            let font = textView.font ?? NSFont.monospacedSystemFont(
                ofSize: 13,
                weight: .regular
            )
            let paragraph = textView.defaultParagraphStyle ?? NSParagraphStyle.default
            let fullRange = NSRange(location: 0, length: length)

            storage.beginEditing()
            storage.setAttributes(
                [
                    .font: font,
                    .foregroundColor: Theme.inkNSColor,
                    .paragraphStyle: paragraph,
                ],
                range: fullRange
            )
            for token in CodeSyntaxHighlighter.tokens(in: text, language: language) {
                guard NSMaxRange(token.range) <= length else { continue }
                storage.addAttribute(
                    .foregroundColor,
                    value: CodeSyntaxTheme.color(for: token.kind),
                    range: token.range
                )
            }
            storage.endEditing()

            textView.typingAttributes = [
                .font: font,
                .foregroundColor: Theme.inkNSColor,
                .paragraphStyle: paragraph,
            ]
        }
    }
}

// MARK: - Text view

/// An `NSTextView` with code indentation and a subtle current-line band.
final class CodeTextView: NSTextView {
    var lineIndex = CodeLineIndex("")
    weak var lineRuler: LineNumberRulerView?

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let layoutManager, let textStorage, textStorage.length > 0 else {
            return
        }

        let caret = min(selectedRange().location, textStorage.length - 1)
        let glyph = layoutManager.glyphIndexForCharacter(at: caret)
        var lineRect = layoutManager.lineFragmentRect(
            forGlyphAt: glyph,
            effectiveRange: nil
        )
        lineRect.origin.x = 0
        lineRect.origin.y += textContainerInset.height - 1
        lineRect.size.width = max(bounds.width, lineRect.width)
        lineRect.size.height += 2
        NSColor.labelColor.withAlphaComponent(0.035).setFill()
        lineRect.fill()
    }

    override func insertTab(_ sender: Any?) {
        insertText("    ", replacementRange: selectedRange())
    }

    override func insertBacktab(_ sender: Any?) {
        outdentCurrentLine()
    }

    override func insertNewline(_ sender: Any?) {
        let ns = string as NSString
        let caret = selectedRange().location
        let lineRange = ns.lineRange(
            for: NSRange(location: min(caret, ns.length), length: 0)
        )
        let line = ns.substring(with: lineRange)
        let indentation = String(line.prefix { $0 == " " || $0 == "\t" })
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let opensBlock = trimmed.hasSuffix("{")
            || trimmed.hasSuffix("[")
            || trimmed.hasSuffix("(")
            || trimmed.hasSuffix(":")
        insertText(
            "\n" + indentation + (opensBlock ? "    " : ""),
            replacementRange: selectedRange()
        )
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command,
           event.charactersIgnoringModifiers?.lowercased() == "f" {
            let item = NSMenuItem()
            item.tag = NSTextFinder.Action.showFindInterface.rawValue
            performTextFinderAction(item)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        backgroundColor = NSColor.textBackgroundColor
        insertionPointColor = Theme.accentNSColor
        selectedTextAttributes = [
            .backgroundColor: Theme.accentNSColor.withAlphaComponent(0.22),
        ]
        needsDisplay = true
        lineRuler?.needsDisplay = true
    }

    private func outdentCurrentLine() {
        let ns = string as NSString
        let caret = selectedRange().location
        let lineRange = ns.lineRange(
            for: NSRange(location: min(caret, ns.length), length: 0)
        )
        let line = ns.substring(with: lineRange)

        var remove = 0
        for character in line.prefix(4) {
            if character == " " {
                remove += 1
            } else if character == "\t" {
                remove = 1
                break
            } else {
                break
            }
        }
        guard remove > 0 else { return }

        let range = NSRange(location: lineRange.location, length: remove)
        guard shouldChangeText(in: range, replacementString: "") else { return }
        textStorage?.replaceCharacters(in: range, with: "")
        didChangeText()
        setSelectedRange(
            NSRange(location: max(lineRange.location, caret - remove), length: 0)
        )
    }
}

// MARK: - Line numbers

/// A thin gutter that draws the logical line number at the first visual
/// fragment of each line. Wrapped lines intentionally leave their later
/// fragments unnumbered, as code editors do.
final class LineNumberRulerView: NSRulerView {
    private weak var textView: CodeTextView?
    private var index = CodeLineIndex("")

    init(textView: CodeTextView) {
        self.textView = textView
        super.init(
            scrollView: textView.enclosingScrollView,
            orientation: .verticalRuler
        )
        clientView = textView
        ruleThickness = 44

        if let contentView = textView.enclosingScrollView?.contentView {
            contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(clipViewDidScroll),
                name: NSView.boundsDidChangeNotification,
                object: contentView
            )
        }
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func clipViewDidScroll(_ notification: Notification) {
        needsDisplay = true
    }

    func refresh() {
        guard let textView else { return }
        index.rebuild(textView.string)
        let digits = max(2, String(index.lineCount).count)
        let thickness = max(40, CGFloat(digits) * 7.2 + 18)
        if abs(ruleThickness - thickness) > 0.5 {
            ruleThickness = thickness
        }
        needsDisplay = true
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer,
              let scrollView else {
            return
        }

        NSColor.textBackgroundColor.setFill()
        bounds.fill()
        Theme.hairlineNSColor.setFill()
        NSRect(
            x: bounds.maxX - 1,
            y: bounds.minY,
            width: 1,
            height: bounds.height
        ).fill()

        guard index.length > 0 else { return }

        let visibleRect = scrollView.contentView.bounds
        let glyphRange = layoutManager.glyphRange(
            forBoundingRect: visibleRect,
            in: textContainer
        )
        let characterRange = layoutManager.characterRange(
            forGlyphRange: glyphRange,
            actualGlyphRange: nil
        )

        let firstLine = index.lineNumber(at: characterRange.location)
        let lastOffset = min(
            index.length,
            characterRange.location + characterRange.length
        )
        let lastLine = index.lineNumber(at: lastOffset)
        let selectedLine = index.lineNumber(at: textView.selectedRange().location)

        let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        let selectedFont = NSFont.monospacedDigitSystemFont(
            ofSize: 10,
            weight: .semibold
        )

        for line in max(1, firstLine)...max(firstLine, lastLine) {
            let lineStart = index.start(ofLine: line)
            guard lineStart < index.length else { continue }

            let glyph = layoutManager.glyphIndexForCharacter(at: lineStart)
            var lineRect = layoutManager.lineFragmentRect(
                forGlyphAt: glyph,
                effectiveRange: nil
            )
            lineRect.origin.x += textView.textContainerInset.width
            lineRect.origin.y += textView.textContainerInset.height
            let rulerRect = convert(lineRect, from: textView)
            guard rulerRect.maxY >= rect.minY, rulerRect.minY <= rect.maxY else {
                continue
            }

            let label = "\(line)" as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: line == selectedLine ? selectedFont : font,
                .foregroundColor: line == selectedLine
                    ? Theme.accentNSColor
                    : NSColor.secondaryLabelColor,
            ]
            let size = label.size(withAttributes: attributes)
            label.draw(
                at: NSPoint(
                    x: bounds.maxX - 8 - size.width,
                    y: rulerRect.minY + (rulerRect.height - size.height) / 2
                ),
                withAttributes: attributes
            )
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

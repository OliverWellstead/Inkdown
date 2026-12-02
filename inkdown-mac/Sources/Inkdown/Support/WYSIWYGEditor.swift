import AppKit
import InkdownCore
import MarkdownEngine
import MarkdownEngineCodeBlocks
import MarkdownEngineLatex
import SwiftUI

/// A note that can be inserted as a `[[wiki link]]`.
struct WikiLinkNote: Identifiable, Equatable {
    let id: UUID
    let title: String
    let folder: String
}

/// In-place markdown editing: MarkdownEngine renders headings, emphasis,
/// math, images, and lists as you type instead of showing source markers.
struct WYSIWYGEditor: View {
    @Binding var text: String
    let fontSize: CGFloat
    let width: CGFloat
    /// Floating objects in the paragraph's text-container coordinates. The
    /// live editor wraps around them, exactly like the read-only preview.
    var obstacles: [CGRect] = []
    /// The markdown offset under the reader's click. The caret moves there
    /// once the editor takes focus.
    var initialCaretOffset: Int? = nil
    let documentID: String
    let noteFolder: URL?
    let wikiNotes: [WikiLinkNote]
    let onOpenWikiLink: (UUID) -> Void
    let onPasteImage: (NSPasteboard) -> String?
    var onInsertTable: (() -> Void)? = nil
    var onInsertCallout: ((Workspace.CalloutStyle) -> Void)? = nil
    var onInsertChart: (() -> Void)? = nil
    var onInsertGraph: (() -> Void)? = nil
    var onHeightChange: ((CGFloat) -> Void)? = nil

    @State private var isFocused = false
    @State private var caretRequest = 0
    /// The click-to-caret offset is a one-shot request. Without this, every
    /// later refocus (for example after using a menu command) would move the
    /// caret back to where the reader first clicked.
    @State private var caretConsumed = false
    @State private var selectionOffset: Int?
    @State private var selectionRequest = 0
    @State private var menuActions = EditorContextMenuActions()
    @State private var isWikiLinkActive = false
    @State private var pendingInlineReplacement: InlineReplacementRequest?
    @State private var inlineSelection: InlineSelectionState?
    @State private var wikiAnchor = CGRect.zero
    @State private var wikiSelectionIndex = 0
    @State private var dismissedWikiRange: NSRange?
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("inkdown.writing.spell-checking") private var spellChecking = true
    @AppStorage("inkdown.writing.grammar-checking") private var grammarChecking = false
    @AppStorage("inkdown.writing.automatic-correction") private var automaticCorrection = false
    @AppStorage("inkdown.writing.smart-quotes") private var smartQuotes = false

    private static let latexBridge = SwiftMathBridge()
    private static let codeHighlighter = MarkdownCodeHighlighter.editorHighlighter

    var body: some View {
        NativeTextViewWrapper(
            text: $text,
            isWikiLinkActive: $isWikiLinkActive,
            pendingInlineReplacement: $pendingInlineReplacement,
            configuration: configuration,
            fontName: ReadingTypography.fontName,
            fontSize: fontSize,
            documentId: documentID,
            isFocused: $isFocused,
            onPasteImage: onPasteImage,
            onLinkClick: openWikiLink,
            onCaretRectChange: { wikiAnchor = $0 },
            onBuildContextMenu: { menu, _ in
                buildContextMenu(menu)
            },
            onInlineSelectionChange: updateInlineSelection,
            onInlinePreviewKey: handleWikiPreviewKey,
            placeholder: placeholder
        )
        .frame(width: width, alignment: .topLeading)
        .frame(minHeight: ParagraphMetrics.minimumHeight, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .topLeading) { wikiAutocomplete }
        .id(colorScheme)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: EditorHeightPreferenceKey.self,
                    value: proxy.size.height
                )
            }
        )
        .background(
            EditorLayoutApplier(
                obstacles: obstacles,
                caretOffset: caretConsumed ? nil : initialCaretOffset,
                caretRequest: caretRequest,
                selectionOffset: selectionOffset,
                selectionRequest: selectionRequest,
                onCaretApplied: { caretConsumed = true },
                onSelectionApplied: { selectionOffset = nil }
            )
            .allowsHitTesting(false)
        )
        .onPreferenceChange(EditorHeightPreferenceKey.self) { height in
            onHeightChange?(height)
        }
        .onAppear {
            caretConsumed = false
            refreshMenuActions()
            DispatchQueue.main.async {
                isFocused = true
            }
        }
        .onChange(of: documentID) { _, _ in
            refreshMenuActions()
        }
        .onChange(of: isFocused) { _, focused in
            guard focused, !caretConsumed, initialCaretOffset != nil else { return }
            caretRequest += 1
        }
        .onChange(of: text) { oldValue, newValue in
            // The engine toggles task checkboxes without accepting the mouse
            // event. Its restyle can otherwise reveal the old caret and pull
            // the page away from the row the reader just clicked. Put the
            // caret at the toggled task's content instead.
            guard let offset = Self.taskToggleOffset(old: oldValue, new: newValue) else { return }
            selectionOffset = offset
            selectionRequest += 1
        }
    }

    /// Offset just after a toggled `[ ]`/`[x]`, or nil when the edit was not a
    /// single task checkbox change.
    static func taskToggleOffset(old: String, new: String) -> Int? {
        let oldText = old as NSString
        let newText = new as NSString
        guard oldText.length == newText.length else { return nil }
        var start = 0
        while start < oldText.length,
              oldText.character(at: start) == newText.character(at: start) {
            start += 1
        }
        var oldEnd = oldText.length
        var newEnd = newText.length
        while oldEnd > start, newEnd > start,
              oldText.character(at: oldEnd - 1) == newText.character(at: newEnd - 1) {
            oldEnd -= 1
            newEnd -= 1
        }
        var checkboxStart = start
        if checkboxStart > 0,
           oldText.character(at: checkboxStart - 1) == 0x5B { // [
            checkboxStart -= 1
        }
        var checkboxEnd = oldEnd
        if checkboxEnd < oldText.length,
           oldText.character(at: checkboxEnd) == 0x5D { // ]
            checkboxEnd += 1
        }
        guard checkboxEnd - checkboxStart == 3,
              checkboxStart + 3 <= newText.length else { return nil }
        let before = oldText.substring(
            with: NSRange(location: checkboxStart, length: 3)
        )
        let after = newText.substring(
            with: NSRange(location: checkboxStart, length: 3)
        )
        let unchecked = ["[ ]"]
        let checked = ["[x]", "[X]"]
        guard (unchecked.contains(before) && checked.contains(after))
                || (checked.contains(before) && unchecked.contains(after)) else { return nil }
        var offset = checkboxStart + 3
        if offset < newText.length,
           newText.character(at: offset) == 0x20 {
            offset += 1
        }
        return offset
    }

    private func refreshMenuActions() {
        menuActions.insertTable = onInsertTable
        menuActions.insertCallout = onInsertCallout
        menuActions.insertChart = onInsertChart
        menuActions.insertGraph = onInsertGraph
    }

    // MARK: - Wiki-link autocomplete

    private var wikiCandidates: [WikiLinkNote] {
        guard let inlineSelection, case .wikiLink = inlineSelection.kind else { return [] }
        if let dismissedWikiRange, dismissedWikiRange == inlineSelection.selection.displayRange {
            return []
        }
        let seed = wikiSeed(from: inlineSelection.selection.placeholder)
        let matches = wikiNotes.filter { note in
            seed.isEmpty
                || note.title.localizedCaseInsensitiveContains(seed)
                || note.folder.localizedCaseInsensitiveContains(seed)
        }
        let sorted = matches.sorted { lhs, rhs in
            let leftExact = lhs.title.caseInsensitiveCompare(seed) == .orderedSame
            let rightExact = rhs.title.caseInsensitiveCompare(seed) == .orderedSame
            if leftExact != rightExact { return leftExact }
            let leftPrefix = lhs.title.lowercased().hasPrefix(seed.lowercased())
            let rightPrefix = rhs.title.lowercased().hasPrefix(seed.lowercased())
            if leftPrefix != rightPrefix { return leftPrefix }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
        return Array(sorted.prefix(7))
    }

    /// The engine reports the active token's whole display range; accept
    /// either that or a bare name so this works across engine versions.
    private func wikiSeed(from placeholder: String) -> String {
        var text = placeholder
        if text.hasPrefix("![[") {
            text.removeFirst(3)
        } else if text.hasPrefix("[[") {
            text.removeFirst(2)
        }
        if text.hasSuffix("]]") { text.removeLast(2) }
        if let separator = text.firstIndex(of: "|") {
            text = String(text[..<separator])
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @ViewBuilder
    private var wikiAutocomplete: some View {
        let candidates = wikiCandidates
        if let inlineSelection, case .wikiLink = inlineSelection.kind, !candidates.isEmpty {
            let selection = inlineSelection.selection
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    Image(systemName: "link")
                    Text("Link a note")
                    Spacer()
                    Text("↑↓  ↵ insert")
                        .foregroundStyle(.tertiary)
                }
                .font(.system(size: 9.5, weight: .medium))
                .padding(.horizontal, 7)
                .padding(.bottom, 4)

                ForEach(Array(candidates.enumerated()), id: \.element.id) { index, note in
                    let active = index == wikiSelectionIndex
                    Button {
                        commitWikiLink(note, selection: selection)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 9))
                                .foregroundStyle(Theme.accent.opacity(0.8))
                                .frame(width: 12)
                            Text(note.title)
                                .font(.system(size: 11, weight: active ? .semibold : .regular))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                            if !note.folder.isEmpty {
                                Text(note.folder)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(
                            active ? Theme.accent.opacity(0.14) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 5)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        if hovering { wikiSelectionIndex = index }
                    }
                }
            }
            .padding(4)
            .frame(width: 272)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
            .offset(
                x: min(max(4, wikiAnchor.minX), max(4, width - 276)),
                y: wikiAnchor.maxY + 6
            )
            .allowsHitTesting(true)
        }
    }

    private func updateInlineSelection(_ state: InlineSelectionState?) {
        guard let state, case .wikiLink = state.kind else {
            inlineSelection = nil
            dismissedWikiRange = nil
            return
        }
        if inlineSelection?.selection.displayRange != state.selection.displayRange {
            wikiSelectionIndex = 0
            if dismissedWikiRange != state.selection.displayRange {
                dismissedWikiRange = nil
            }
        }
        inlineSelection = state
    }

    /// ↑/↓/↵/Esc are routed here while the caret is inside `[[…]]`, so the
    /// picker can drive the link without inserting those keys into the text.
    private func handleWikiPreviewKey(_ key: InlinePreviewKey) -> Bool {
        let candidates = wikiCandidates
        guard !candidates.isEmpty else { return false }
        let count = candidates.count
        switch key {
        case .moveUp:
            wikiSelectionIndex = (wikiSelectionIndex - 1 + count) % count
            return true
        case .moveDown:
            wikiSelectionIndex = (wikiSelectionIndex + 1) % count
            return true
        case .confirm, .confirmAndOpen:
            guard let selection = inlineSelection?.selection else { return false }
            commitWikiLink(candidates[min(wikiSelectionIndex, count - 1)], selection: selection)
            return true
        case .cancel:
            dismissedWikiRange = inlineSelection?.selection.displayRange
            wikiSelectionIndex = 0
            return true
        }
    }

    private func commitWikiLink(_ note: WikiLinkNote, selection: WikiLinkSelection) {
        var title = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        title = title
            .replacingOccurrences(of: "|", with: "-")
            .replacingOccurrences(of: "[", with: "(")
            .replacingOccurrences(of: "]", with: ")")
            .replacingOccurrences(of: "\n", with: " ")
        guard !title.isEmpty else { return }
        pendingInlineReplacement = InlineReplacementRequest(
            documentId: documentID,
            selection: selection,
            storageFragment: "[[\(title)]]",
            isImageEmbedMode: false
        )
        self.inlineSelection = nil
        dismissedWikiRange = nil
        wikiSelectionIndex = 0
    }

    private func openWikiLink(_ identifier: String) {
        guard let note = wikiNotes.first(where: {
            $0.id.uuidString.caseInsensitiveCompare(identifier) == .orderedSame
                || $0.title.caseInsensitiveCompare(identifier) == .orderedSame
        }) else { return }
        onOpenWikiLink(note.id)
    }

    private func buildContextMenu(_ menu: NSMenu) -> NSMenu {
        let callout = NSMenuItem(
            title: "Insert Callout",
            action: nil,
            keyEquivalent: ""
        )
        let calloutMenu = NSMenu(title: "Insert Callout")
        for style in Workspace.CalloutStyle.allCases {
            let item = NSMenuItem(
                title: style.title,
                action: #selector(EditorContextMenuActions.performInsertCallout(_:)),
                keyEquivalent: ""
            )
            item.target = menuActions
            item.representedObject = style.rawValue
            calloutMenu.addItem(item)
        }
        callout.submenu = calloutMenu

        let table = NSMenuItem(
            title: "Insert Table",
            action: #selector(EditorContextMenuActions.performInsertTable(_:)),
            keyEquivalent: ""
        )
        table.target = menuActions

        let chart = NSMenuItem(
            title: "Insert Chart",
            action: #selector(EditorContextMenuActions.performInsertChart(_:)),
            keyEquivalent: ""
        )
        chart.target = menuActions

        let graph = NSMenuItem(
            title: "Insert Graph",
            action: #selector(EditorContextMenuActions.performInsertGraph(_:)),
            keyEquivalent: ""
        )
        graph.target = menuActions

        menu.insertItem(NSMenuItem.separator(), at: 0)
        menu.insertItem(graph, at: 0)
        menu.insertItem(chart, at: 0)
        menu.insertItem(table, at: 0)
        menu.insertItem(callout, at: 0)
        return menu
    }

    private var configuration: MarkdownEditorConfiguration {
        var theme = MarkdownEditorTheme.default
        theme.bodyText = Theme.inkNSColor
        theme.mutedText = Theme.secondaryInkNSColor
        theme.headingMarker = Theme.secondaryInkNSColor.withAlphaComponent(0.65)
        theme.link = Theme.pageAccentNSColor
        theme.incompleteLink = Theme.pageAccentNSColor.withAlphaComponent(0.65)
        theme.latexLightModeText = Theme.inkNSColor
        theme.latexDarkModeText = Theme.inkNSColor
        theme.strikethroughColor = Theme.secondaryInkNSColor
        theme.highlightColor = Theme.accentNSColor.withAlphaComponent(0.14)

        var config = MarkdownEditorConfiguration.default
        config.theme = theme
        config.services = MarkdownEditorServices(
            images: WorkspaceImageProvider(folderURL: noteFolder),
            syntaxHighlighter: Self.codeHighlighter,
            latex: Self.latexBridge
        )
        config.extensions = InkdownMarkdownExtensions.all
        config.heightBehavior = .fitsContent
        config.textInsets = TextInsets(
            horizontal: ParagraphMetrics.horizontalPadding,
            vertical: ParagraphMetrics.verticalPadding
        )
        config.scrollers.hasVerticalScroller = false
        config.scrollers.hasHorizontalScroller = false
        config.overscroll.percent = 0
        config.overscroll.minPoints = 0
        config.overscroll.maxPoints = 0
        config.spellChecking.continuousSpellChecking = spellChecking
        config.spellChecking.grammarChecking = grammarChecking
        config.spellChecking.automaticSpellingCorrection = automaticCorrection
        // Markdown and LaTeX source generally want straight quotes. Users who
        // write prose can opt into smart quotes in Settings.
        config.spellChecking.automaticQuoteSubstitution = smartQuotes
        config.headings.fontMultipliers = [1.9, 1.52, 1.28, 1.14, 1.05, 1.0]
        config.paragraph.lineHeightExtraSpacing = ReadingTypography.lineSpacing(4)
        return config
    }

    private var placeholder: NSAttributedString {
        NSAttributedString(
            string: "Start typing…",
            attributes: [
                .font: NSFont.systemFont(ofSize: fontSize),
                .foregroundColor: Theme.secondaryInkNSColor.withAlphaComponent(0.42),
            ]
        )
    }
}

private final class EditorContextMenuActions: NSObject {
    var insertTable: (() -> Void)?
    var insertCallout: ((Workspace.CalloutStyle) -> Void)?
    var insertChart: (() -> Void)?
    var insertGraph: (() -> Void)?

    @objc func performInsertTable(_ sender: Any?) {
        insertTable?()
    }

    @objc func performInsertCallout(_ sender: Any?) {
        let rawValue = (sender as? NSMenuItem)?.representedObject as? String ?? ""
        insertCallout?(Workspace.CalloutStyle(rawValue: rawValue) ?? .note)
    }

    @objc func performInsertChart(_ sender: Any?) {
        insertChart?()
    }

    @objc func performInsertGraph(_ sender: Any?) {
        insertGraph?()
    }
}

/// TextKit 2's text container understands exclusion paths, but MarkdownEngine
/// does not expose the text view it owns. This invisible background finds the
/// editable text view in the window and applies the preview's float exclusions
/// and the click caret, so the editor opens where the reader was looking.
private struct EditorLayoutApplier: NSViewRepresentable {
    let obstacles: [CGRect]
    let caretOffset: Int?
    let caretRequest: Int
    let selectionOffset: Int?
    let selectionRequest: Int
    let onCaretApplied: () -> Void
    let onSelectionApplied: () -> Void

    func makeNSView(context: Context) -> EditorLayoutView {
        let view = EditorLayoutView()
        view.obstacles = obstacles
        view.caretOffset = caretOffset
        view.caretRequest = caretRequest
        view.selectionOffset = selectionOffset
        view.selectionRequest = selectionRequest
        view.onCaretApplied = onCaretApplied
        view.onSelectionApplied = onSelectionApplied
        return view
    }

    func updateNSView(_ view: EditorLayoutView, context: Context) {
        view.obstacles = obstacles
        view.caretOffset = caretOffset
        view.caretRequest = caretRequest
        view.selectionOffset = selectionOffset
        view.selectionRequest = selectionRequest
        view.onCaretApplied = onCaretApplied
        view.onSelectionApplied = onSelectionApplied
        view.scheduleApply()
    }
}

private final class EditorLayoutView: NSView {
    var obstacles: [CGRect] = []
    var caretOffset: Int?
    var selectionOffset: Int?
    var onCaretApplied: (() -> Void)?
    var onSelectionApplied: (() -> Void)?
    var caretRequest = 0 {
        didSet {
            guard caretRequest != oldValue else { return }
            caretAttempts = 0
        }
    }
    var selectionRequest = 0

    private weak var appliedTextView: NSTextView?
    private let blankLineCompactor = BlankLineCompactor()
    private var appliedObstacles: [CGRect] = []
    private var appliedCaretRequest = 0
    private var appliedSelectionRequest = 0
    private var caretAttempts = 0
    private var isScheduled = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        scheduleApply()
    }

    override func layout() {
        super.layout()
        scheduleApply()
    }

    func scheduleApply() {
        scheduleApply(after: 0)
    }

    private func scheduleApply(after delay: TimeInterval) {
        guard !isScheduled else { return }
        isScheduled = true
        Task { @MainActor [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            guard let self else { return }
            self.isScheduled = false
            self.apply()
        }
    }

    private func apply() {
        guard let window else { return }
        let textView: NSTextView
        let newTextView: Bool
        if let cached = appliedTextView,
           cached.window === window,
           cached.superview != nil,
           cached.enclosingScrollView != nil {
            textView = cached
            newTextView = false
        } else if let root = window.contentView,
                  let found = editorTextView(in: root) {
            textView = found
            newTextView = true
        } else {
            return
        }

        if newTextView {
            appliedTextView = textView
            blankLineCompactor.install(on: textView)
            appliedCaretRequest = 0
        }
        if newTextView || appliedObstacles != obstacles {
            appliedObstacles = obstacles
            textView.textContainer?.exclusionPaths = obstacles.map { NSBezierPath(rect: $0) }
            if let layoutManager = textView.textLayoutManager {
                layoutManager.invalidateLayout(for: layoutManager.documentRange)
                layoutManager.ensureLayout(for: layoutManager.documentRange)
            }
            // The editor measures its own height from TextKit's fragments. Re-running
            // that pass is what makes the frame account for the exclusions.
            textView.setFrameSize(textView.frame.size)
        }

        applyCaret(to: textView)
        applySelection(to: textView)
    }

    private func applySelection(to textView: NSTextView) {
        guard selectionRequest > 0,
              selectionRequest != appliedSelectionRequest,
              let selectionOffset else { return }
        let length = (textView.string as NSString).length
        textView.setSelectedRange(
            NSRange(location: max(0, min(selectionOffset, length)), length: 0)
        )
        appliedSelectionRequest = selectionRequest
        onSelectionApplied?()
    }

    private func applyCaret(to textView: NSTextView) {
        guard caretRequest > 0,
              caretRequest != appliedCaretRequest,
              let caretOffset else { return }
        guard textView.window?.firstResponder === textView else {
            caretAttempts += 1
            guard caretAttempts < 10 else {
                appliedCaretRequest = caretRequest
                return
            }
            scheduleApply(after: 0.02)
            return
        }

        let length = (textView.string as NSString).length
        textView.setSelectedRange(
            NSRange(location: max(0, min(caretOffset, length)), length: 0)
        )
        appliedCaretRequest = caretRequest
        caretAttempts = 0
        onCaretApplied?()
    }

    /// The probe covers the live editor, so the editable text view with the
    /// largest intersection is ours. Preview text views are not editable and
    /// table field editors are not inside a scroll view.
    private func editorTextView(in root: NSView) -> NSTextView? {
        ProseEditorLocator.best(in: root, overlapping: convert(bounds, to: nil))
    }
}

private struct EditorHeightPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Resolves `![[image-name]]` embeds from the note folder's images directory.
private struct WorkspaceImageProvider: EmbeddedImageProvider {
    let folderURL: URL?

    func image(for reference: EmbeddedImageRequest) -> NSImage? {
        guard let folderURL else { return nil }
        let images = folderURL.appendingPathComponent(
            NotesRepository.imagesFolderName,
            isDirectory: true
        )
        let name = (reference.name as NSString).lastPathComponent
        var candidates: [URL] = []
        if name.contains(".") {
            candidates.append(images.appendingPathComponent(name))
        }
        for ext in NotesRepository.imageExtensions {
            candidates.append(images.appendingPathComponent(name).appendingPathExtension(ext))
        }
        for candidate in candidates {
            if let image = ImageCache.shared.image(at: candidate) {
                return image
            }
        }
        return nil
    }

    func fingerprint() -> AnyHashable {
        guard let folderURL else { return "" }
        let images = folderURL.appendingPathComponent(
            NotesRepository.imagesFolderName,
            isDirectory: true
        )
        let names = (try? FileManager.default.contentsOfDirectory(atPath: images.path)) ?? []
        return images.path + ":" + names.sorted().joined(separator: ",")
    }
}

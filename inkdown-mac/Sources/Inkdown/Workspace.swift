import AppKit
import Combine
import Foundation
import InkdownCore

private enum WorkspacePreferenceKey {
    static let snappingEnabled = "inkdown.canvas.snapping-enabled"
    static let gridSpacing = "inkdown.canvas.grid-spacing"
    static let strokeColor = "inkdown.canvas.stroke-color"
    static let strokeWidth = "inkdown.canvas.stroke-width"
    static let highlighterWidth = "inkdown.canvas.highlighter-width"
}

@MainActor
final class Workspace: ObservableObject {
    enum SaveState: Equatable {
        case saved(Date)
        case saving
        case failed(String)

        var shortLabel: String {
            switch self {
            case .saved: "Saved"
            case .saving: "Saving…"
            case .failed: "Save failed"
            }
        }

        var symbol: String {
            switch self {
            case .saved: "checkmark.circle"
            case .saving: "arrow.triangle.2.circlepath"
            case .failed: "exclamationmark.triangle"
            }
        }

        var isFailure: Bool {
            if case .failed = self { return true }
            return false
        }
    }

    struct TrashSummary: Identifiable, Equatable {
        let id: UUID
        let title: String
        let deletedAt: Date
        let url: URL
        /// Folder the note will return to, relative to the vault root.
        var folder: String = ""
    }

    struct NoteSummary: Identifiable, Equatable {
        let id: UUID
        var title: String
        var preview: String
        var updatedAt: Date
        var wordCount: Int
        /// Folder path relative to the notes root, empty for the top level.
        var folder: String
        var tags: [String] = []
        var isFavorite: Bool = false
        var isPinned: Bool = false
        var lastOpenedAt: Date?
        /// Lowercased searchable text assembled when the summary is built, so
        /// sidebar searches do not rescan every paragraph on each keypress.
        var searchText: String = ""
    }

    /// One vault-wide search result. A paragraph hit carries a caret offset;
    /// a text-box hit only selects the object.
    struct SearchHit: Identifiable, Equatable {
        let id: String
        let documentID: UUID
        let itemID: UUID
        let noteTitle: String
        let snippet: String
        let sourceOffset: Int?
        let isTextBox: Bool
    }

    /// A tab that was closed and can be restored with Reopen Closed Tab.
    struct ClosedTab: Identifiable, Equatable {
        let id: UUID
        let index: Int
    }

    struct DocumentTab: Identifiable, Equatable {
        let id: UUID
        let title: String
    }

    struct TableEditTarget: Identifiable {
        let id = UUID()
        let range: NSRange
        let markdown: String
        let row: Int
        let column: Int
    }

    enum CalloutStyle: String, CaseIterable, Identifiable, Sendable {
        case note
        case tip
        case warning
        case danger
        case quote
        case todo

        var id: String { rawValue }

        var title: String {
            switch self {
            case .note: "Note"
            case .tip: "Tip"
            case .warning: "Warning"
            case .danger: "Danger"
            case .quote: "Quote"
            case .todo: "Todo"
            }
        }

        var markdown: String {
            "> [!\(rawValue)] \(title)\n> "
        }
    }

    struct NoteFilter: Equatable {
        var query: String = ""
        var tags: Set<String> = []
        var favoritesOnly = false
        var pinnedOnly = false
        var folder: String?
    }

    struct TableReferenceOption: Identifiable {
        let id: UUID
        let title: String
        let table: MarkdownTable
    }

    enum AlignmentEdge {
        case left, horizontalCenter, right, top, verticalMiddle, bottom
    }

    // MARK: Published state

    @Published var activeDocument: CanvasDocument? {
        didSet {
            // Float frames feed prose wrapping and are cached across the many
            // paragraph views a single publish re-evaluates.
            invalidateFloatFrameCache()
            let previousID = oldValue?.id
            let nextID = activeDocument?.id
            if previousID != nextID {
                switchHistory(from: previousID, to: nextID)
            }
            documentChanged()
            persistSession()
        }
    }
    /// Notes with an open tab, in the order their tabs are shown.
    @Published private(set) var openTabIDs: [UUID] = [] {
        didSet { persistSession() }
    }
    @Published private(set) var recentlyClosedTabs: [ClosedTab] = []
    @Published private(set) var notes: [NoteSummary] = []
    @Published private(set) var folders: [String] = []
    /// The folder new notes and folders are created in.
    @Published var selectedFolder: String = ""
    @Published private(set) var saveState: SaveState = .saved(Date()) {
        didSet {
            // VoiceOver users cannot see the sidebar status line. Announce a
            // failure once so a silent save problem is not discovered later.
            guard case .failed(let message) = saveState,
                  saveState != oldValue else { return }
            AccessibilitySupport.announce(
                "Saving failed. \(message)",
                priority: .high
            )
        }
    }
    @Published var folderWarning: String? {
        didSet {
            guard let folderWarning, folderWarning != oldValue else { return }
            AccessibilitySupport.announce(folderWarning, priority: .high)
        }
    }
    /// Short-lived, non-destructive feedback (for example “Removed 3 unused
    /// images”). Unlike `folderWarning`, this is not an error.
    @Published private(set) var notice: String? {
        didSet {
            guard let notice, notice != oldValue else { return }
            AccessibilitySupport.announce(notice)
        }
    }
    @Published var isSavingTemplate = false
    @Published var templateDraftName = ""
    @Published var isConfirmingImageCleanup = false
    @Published var isConfirmingBackupRestore = false
    @Published var isShowingTrash = false
    @Published private(set) var trashedNotes: [TrashSummary] = []
    @Published var selectedItemID: UUID?
    @Published var selectedItemIDs: Set<UUID> = []
    @Published var searchFilter = NoteFilter()
    @Published private(set) var templateNames: [String] = []
    @Published var gridSpacing: Double = {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: WorkspacePreferenceKey.gridSpacing) != nil else {
            return 26
        }
        return min(48, max(12, defaults.double(forKey: WorkspacePreferenceKey.gridSpacing)))
    }() {
        didSet {
            UserDefaults.standard.set(gridSpacing, forKey: WorkspacePreferenceKey.gridSpacing)
        }
    }
    @Published var snappingEnabled =
        UserDefaults.standard.object(forKey: WorkspacePreferenceKey.snappingEnabled) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(
                snappingEnabled,
                forKey: WorkspacePreferenceKey.snappingEnabled
            )
        }
    }
    @Published private(set) var verticalGuides: [Double] = []
    @Published private(set) var horizontalGuides: [Double] = []
    @Published var isWatchingFolder = false
    @Published var tool: CanvasTool = .select
    @Published var strokeColorHex: String =
        UserDefaults.standard.string(forKey: WorkspacePreferenceKey.strokeColor)
            ?? Theme.inkPalette[0] {
        didSet {
            UserDefaults.standard.set(strokeColorHex, forKey: WorkspacePreferenceKey.strokeColor)
        }
    }
    @Published var strokeWidth: Double = {
        let defaults = UserDefaults.standard
        let stored = defaults.double(forKey: WorkspacePreferenceKey.strokeWidth)
        return defaults.object(forKey: WorkspacePreferenceKey.strokeWidth) != nil && stored > 0
            ? stored : 2
    }() {
        didSet {
            UserDefaults.standard.set(strokeWidth, forKey: WorkspacePreferenceKey.strokeWidth)
        }
    }
    @Published var highlighterWidth: Double = {
        let defaults = UserDefaults.standard
        let stored = defaults.double(forKey: WorkspacePreferenceKey.highlighterWidth)
        return defaults.object(forKey: WorkspacePreferenceKey.highlighterWidth) != nil && stored > 0
            ? stored : 16
    }() {
        didSet {
            UserDefaults.standard.set(
                highlighterWidth,
                forKey: WorkspacePreferenceKey.highlighterWidth
            )
        }
    }
    @Published var pendingEditParagraphID: UUID?
    @Published var pendingEditCaretOffset: Int?
    @Published var pendingEditCaretParagraphID: UUID?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published private(set) var historyRevision = 0

    /// Display preferences, not note content. They live in UserDefaults and
    /// changing either republishes the workspace, which re-evaluates the
    /// observing views in place; `displayRevision` is the explicit redraw
    /// counter for views that need to invalidate cached drawing.
    @Published private(set) var readingAid = ReadingAid.current
    @Published private(set) var colorVision = ColorVisionMode.current
    @Published private(set) var displayRevision = 0

    // MARK: Storage

    private(set) var repository: NotesRepository
    private var versionStore: VersionStore
    private var sessionStore: SessionStore
    var folderURL: URL { repository.folderURL }
    var isEditingText: Bool { textEditingSnapshot != nil }

    /// True while the prose editor, rather than the table cell grid, is open.
    /// Math shortcuts only make sense where a caret and undo stack exist.
    var isEditingProse: Bool {
        guard isEditingText,
              let id = editingParagraphID,
              let paragraph = activeDocument?.item(id: id)?.paragraph else { return false }
        let trimmed = paragraph.markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        return !(trimmed.hasPrefix("|") && MarkdownTable.parse(paragraph.markdown) != nil)
    }

    func isEditingParagraph(_ id: UUID) -> Bool {
        textEditingSnapshot != nil && editingParagraphID == id
    }

    /// Resolves `![[Note]]`, `![[Note#Heading]]`, and `![[Note#^block]]` into a
    /// compact card for the page preview. The source remains untouched.
    func embeddedNotePreview(for embed: MarkdownEmbed) -> EmbeddedNotePreview? {
        let target = embed.target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return nil }
        let matches = cache.values.filter { document in
            if document.title.caseInsensitiveCompare(target) == .orderedSame { return true }
            if let aliases = document.frontmatterValue("aliases")
                ?? document.frontmatterValue("alias") {
                return aliases.split(separator: ",").contains {
                    $0.trimmingCharacters(in: .whitespacesAndNewlines)
                        .caseInsensitiveCompare(target) == .orderedSame
                }
            }
            return false
        }
        guard let document = matches.first else { return nil }
        let source = document.paragraphs
            .compactMap { $0.paragraph?.markdown }
            .joined(separator: "\n\n")
        var excerptSource = source
        if let heading = embed.heading {
            excerptSource = sectionSource(in: source, heading: heading) ?? source
        } else if let blockID = embed.blockID {
            excerptSource = blockSource(in: source, id: blockID) ?? source
        }
        var excerpt = MarkdownParser.plainText(excerptSource)
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if excerpt.count > 420 {
            excerpt = String(excerpt.prefix(420)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
        }
        let folder = notes.first(where: { $0.id == document.id })?.folder ?? ""
        return EmbeddedNotePreview(
            id: document.id,
            title: document.title,
            folder: folder,
            excerpt: excerpt
        )
    }

    private func sectionSource(in source: String, heading: String) -> String? {
        let headings = MarkdownSyntax.headings(in: source)
        guard let index = headings.firstIndex(where: {
            $0.title.caseInsensitiveCompare(heading) == .orderedSame
        }) else { return nil }
        let start = headings[index].sourceOffset
        let end = headings.dropFirst(index + 1).first(where: {
            $0.level <= headings[index].level
        })?.sourceOffset ?? (source as NSString).length
        guard end >= start else { return nil }
        return (source as NSString).substring(with: NSRange(location: start, length: end - start))
    }

    private func blockSource(in source: String, id: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: id)
        let pattern = #"(?m)^.*\^"# + escaped + #".*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(location: 0, length: (source as NSString).length)
        guard let match = regex.firstMatch(in: source, range: range) else { return nil }
        return (source as NSString).substring(with: match.range)
    }

    /// Whether an image, chart, or graph follows a paragraph as text moves.
    func isAnchored(id: UUID) -> Bool {
        activeDocument?.item(id: id)?.anchor != nil
    }

    /// False when the note has no paragraph to attach the object to.
    func canAnchor(id: UUID) -> Bool {
        guard let document = activeDocument,
              let item = document.item(id: id),
              item.canAnchor else { return false }
        return nearestParagraph(toY: item.y, height: item.height, in: document.items) != nil
    }

    /// Attaches a floating object to the nearest paragraph, or releases it and
    /// leaves it at its current page position.
    func toggleAnchor(id: UUID) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }) else { return }
        let item = document.items[index]
        guard item.canAnchor, !item.isLocked else { return }
        if item.anchor == nil {
            guard let anchor = makeAnchor(
                forY: item.y,
                height: item.height,
                in: document.items
            ) else { return }
            checkpoint()
            document.items[index].anchor = anchor
        } else {
            checkpoint()
            document.items[index].anchor = nil
        }
        document.updatedAt = Date()
        activeDocument = document
    }

    private var cache: [UUID: CanvasDocument] = [:]
    private var urls: [UUID: URL] = [:]
    private var pendingSaveTask: Task<Void, Never>?
    private var retrySaveTask: Task<Void, Never>?
    /// Automatic-title notes keep their old file name while the reader types,
    /// then rename once typing pauses. This avoids a file move per autosave.
    private var autoTitleRenameTask: Task<Void, Never>?
    private var forceFileRenameDocumentIDs: Set<UUID> = []
    private typealias HistoryState = UndoHistory.State
    private var history = UndoHistory()
    /// Undo history is per note. Switching tabs parks the current stacks here
    /// so returning to a note can still undo the edit made before leaving it.
    private var archivedHistories: [UUID: HistoryState] = [:]
    private var historyOrder: [UUID] = []
    private static let archivedHistoryBudget = 48_000_000
    private var watcher: NotesFolderWatcher?
    private var isReconcilingDisk = false
    /// Every note with edits not yet written, including notes that are no
    /// longer the active tab. Saves retry these instead of forgetting them
    /// when the writer switches away.
    private var dirtyDocumentIDs: Set<UUID> = []
    private var hasUnsavedChanges: Bool { !dirtyDocumentIDs.isEmpty }
    private var textEditingSnapshot: CanvasDocument?
    private var editingParagraphID: UUID?
    private var isBootstrapping = true
    private var lastSavedAt = Date()
    private var noticeTask: Task<Void, Never>?
    private var lastPersistedSessionSignature: String?
    private var didOfferInitialVaultPicker = false
    /// Notes whose title is still coming from their first line. Once the title
    /// is renamed by hand it leaves this set and stops following the prose.
    private var autoTitleDocumentIDs: Set<UUID> = []

    /// Prose is measured in document points. The canvas derives this column
    /// from the window and the current zoom, so text always fills the space it
    /// is given instead of being confined to a fixed sheet of paper.
    private(set) var layoutWidth: CGFloat = CGFloat(PageMetrics.columnWidth)
    private(set) var layoutMargin: CGFloat = CGFloat(PageMetrics.margin)
    private var isApplyingCanvasLayout = false

    init(repository: NotesRepository = NotesRepository.makeDefault()) {
        self.repository = repository
        self.versionStore = VersionStore(folderURL: repository.folderURL)
        self.sessionStore = SessionStore(
            folderURL: repository.folderURL,
            vaultIdentifier: repository.vaultIdentifier
        )
        let report = repository.loadAll()
        var loaded: [UUID: CanvasDocument] = [:]
        var loadedURLs: [UUID: URL] = [:]
        var newestPrepared: CanvasDocument?
        for stored in report.documents {
            var prepared = prepareLoadedDocument(stored.document)
            // Finder copies can leave two files with the same embedded ID.
            // Give the duplicate a fresh identity so both stay editable.
            if loaded[prepared.id] != nil {
                prepared.id = UUID()
            }
            loaded[prepared.id] = prepared
            loadedURLs[prepared.id] = stored.url
            if newestPrepared == nil { newestPrepared = prepared }
            seedAutoTitleIfNeeded(prepared)
        }
        cache = loaded
        urls = loadedURLs

        // Restore the tabs and note the writer had open last time, falling
        // back to the most recently opened note and then to the newest edit.
        let session = sessionStore.load()
        var initial: CanvasDocument
        var saveProblem: String?
        if let activeID = session.active, let saved = loaded[activeID] {
            initial = saved
        } else if let recentlyOpened = loaded.values
            .filter({ $0.lastOpenedAt != nil })
            .max(by: { ($0.lastOpenedAt ?? .distantPast) < ($1.lastOpenedAt ?? .distantPast) }) {
            initial = recentlyOpened
        } else if let prepared = newestPrepared {
            initial = prepared
        } else {
            initial = prepareLoadedDocument(WelcomeNote.make())
            do {
                let url = try repository.save(initial, at: nil)
                urls[initial.id] = url
                cache[initial.id] = initial
            } catch {
                saveProblem = "Couldn’t create the first note: \(error.localizedDescription)"
            }
        }

        activeDocument = initial
        if let chosen = UserDefaults.standard.string(forKey: NotesRepository.preferredFolderDefaultsKey),
           !chosen.isEmpty,
           URL(fileURLWithPath: chosen, isDirectory: true).standardizedFileURL
            != repository.folderURL.standardizedFileURL {
            folderWarning = "Couldn’t open \(chosen). Using \(repository.folderURL.path) instead."
        }
        if let firstError = report.errors.first {
            folderWarning = [folderWarning, firstError].compactMap { $0 }.joined(separator: " ")
        }
        isBootstrapping = false
        var seenTabIDs = Set<UUID>()
        var restoredTabs = session.tabs.filter { loaded[$0] != nil && seenTabIDs.insert($0).inserted }
        if !restoredTabs.contains(initial.id) {
            restoredTabs.insert(initial.id, at: 0)
        }
        openTabIDs = restoredTabs
        if !loaded.keys.contains(initial.id) {
            cache[initial.id] = initial
        }
        folders = repository.listFolders()
        selectedFolder = urls[initial.id].map(repository.folderPath(for:)) ?? ""
        rebuildNotes()
        if let saveProblem {
            saveState = .failed(saveProblem)
        } else if let warning = report.errors.first {
            saveState = .failed(warning)
        } else {
            saveState = .saved(Date())
        }
        refreshTemplates()
        startWatchingFolder()
        lastSavedAt = Date()
        persistSession()
        _ = try? versionStore.snapshot(initial, minimumInterval: 0)
    }

    /// In a sandboxed build the default `~/Documents/Inkdown` is outside the
    /// container, so the first launch must ask for a folder and keep the
    /// security-scoped bookmark. Unsandboxed builds keep the usual default.
    func presentInitialVaultPickerIfNeeded() {
        guard !didOfferInitialVaultPicker else { return }
        didOfferInitialVaultPicker = true
        let sandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
        guard sandboxed,
              UserDefaults.standard.data(forKey: NotesRepository.preferredFolderBookmarkKey) == nil else {
            return
        }
        let panel = NSOpenPanel()
        panel.title = "Choose Where Inkdown Keeps Your Notes"
        panel.message = "Inkdown is sandboxed and needs your permission to read and write the notes folder. You can change this later in Settings."
        panel.prompt = "Use Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else {
            folderWarning = "No notes folder was chosen; Inkdown is using its private container until you pick one in Settings."
            return
        }
        switchVault(to: url)
    }

    /// Switches vaults without relaunching. The old library is flushed and
    /// its session persisted first; the new folder is loaded through the same
    /// repair path as launch. The caller is responsible for copying notes
    /// when migrating (see `NotesRepository.copyLibrary`).
    func switchVault(to url: URL) {
        let target = url.standardizedFileURL
        guard target != repository.folderURL.standardizedFileURL else { return }
        finishTextEditing()
        saveNow()
        watcher?.cancel()
        watcher = nil
        isWatchingFolder = false
        persistSession()
        retrySaveTask?.cancel()
        retrySaveTask = nil
        autoTitleRenameTask?.cancel()
        autoTitleRenameTask = nil

        let previousPath = repository.folderURL.path
        repository = NotesRepository(folderURL: target)
        versionStore = VersionStore(folderURL: target)
        sessionStore = SessionStore(
            folderURL: target,
            vaultIdentifier: repository.vaultIdentifier
        )
        do {
            try repository.prepare()
        } catch {
            let previous = NotesRepository(
                folderURL: URL(fileURLWithPath: previousPath, isDirectory: true)
            )
            repository = previous
            versionStore = VersionStore(folderURL: previous.folderURL)
            sessionStore = SessionStore(
                folderURL: previous.folderURL,
                vaultIdentifier: previous.vaultIdentifier
            )
            startWatchingFolder()
            folderWarning = "Couldn’t open \(target.path): \(error.localizedDescription)"
            return
        }

        isBootstrapping = true
        cache = [:]
        urls = [:]
        activeDocument = nil
        openTabIDs = []
        recentlyClosedTabs = []
        selectedItemID = nil
        selectedItemIDs = []
        archivedHistories = [:]
        historyOrder = []
        history.undo = []
        history.redo = []
        history.undoBytes = 0
        history.redoBytes = 0
        dirtyDocumentIDs = []
        autoTitleDocumentIDs = []
        forceFileRenameDocumentIDs = []
        trashedNotes = []
        selectedFolder = ""
        refreshHistoryAvailability()

        let report = repository.loadAll()
        var loaded: [UUID: CanvasDocument] = [:]
        var loadedURLs: [UUID: URL] = [:]
        var newestPrepared: CanvasDocument?
        for stored in report.documents {
            var prepared = prepareLoadedDocument(stored.document)
            if loaded[prepared.id] != nil { prepared.id = UUID() }
            loaded[prepared.id] = prepared
            loadedURLs[prepared.id] = stored.url
            if newestPrepared == nil { newestPrepared = prepared }
            seedAutoTitleIfNeeded(prepared)
        }
        cache = loaded
        urls = loadedURLs

        let session = sessionStore.load()
        var initial: CanvasDocument
        if let activeID = session.active, let saved = loaded[activeID] {
            initial = saved
        } else if let prepared = newestPrepared {
            initial = prepared
        } else {
            initial = prepareLoadedDocument(WelcomeNote.make())
            do {
                let savedURL = try repository.save(initial, at: nil)
                cache[initial.id] = initial
                urls[initial.id] = savedURL
            } catch {
                folderWarning = "Couldn’t create the first note: \(error.localizedDescription)"
            }
        }

        activeDocument = initial
        _ = try? versionStore.snapshot(initial, minimumInterval: 0)
        var seen = Set<UUID>()
        var restored = session.tabs.filter { loaded[$0] != nil && seen.insert($0).inserted }
        if !restored.contains(initial.id) { restored.insert(initial.id, at: 0) }
        openTabIDs = restored
        isBootstrapping = false
        selectedFolder = urls[initial.id].map(repository.folderPath(for:)) ?? ""
        rebuildNotes()
        refreshFolders()
        refreshTemplates()
        refreshHistoryAvailability()
        lastSavedAt = Date()
        if let first = report.errors.first {
            saveState = .failed(first)
        } else {
            saveState = .saved(Date())
        }
        startWatchingFolder()
        persistSession()
        // Persist the choice only after the new vault is fully open; a failed
        // switch must keep the previous folder as the launch default.
        NotesRepository.rememberPreferredFolder(target)
        folderWarning = nil
        showNotice("Switched to \(target.lastPathComponent).")
    }

    // MARK: Library metadata and selection

    var selectedItems: [CanvasItem] {
        let ids = selectedItemIDs.isEmpty
            ? selectedItemID.map { [$0] } ?? []
            : Array(selectedItemIDs)
        return ids.compactMap { activeDocument?.item(id: $0) }
    }

    func selectItem(id: UUID, extending: Bool = false) {
        guard let document = activeDocument, let item = document.item(id: id) else { return }
        let ids = selectionMembers(for: item, in: document)
        if extending {
            selectedItemIDs.formUnion(ids)
            selectedItemID = id
        } else {
            selectedItemIDs = ids
            selectedItemID = id
        }
    }

    func clearSelection() {
        selectedItemID = nil
        selectedItemIDs.removeAll()
    }

    private func selectionMembers(for item: CanvasItem, in document: CanvasDocument) -> Set<UUID> {
        guard let group = item.groupID else { return [item.id] }
        return Set(document.items.filter { $0.groupID == group }.map(\.id))
    }

    /// Collapses a multi-selection to one object, keeping both selection
    /// representations in sync.
    func selectOnly(_ id: UUID?) {
        selectedItemID = id
        selectedItemIDs = id.map { Set([$0]) } ?? []
    }

    private func pruneSelection(in document: CanvasDocument) {
        let valid = Set(document.items.map(\.id))
        selectedItemIDs.formIntersection(valid)
        if let selectedItemID, valid.contains(selectedItemID) { return }
        selectedItemID = selectedItemIDs.first
    }

    func setFavorite(id: UUID, _ value: Bool) {
        updateMetadata(id: id, failure: "Couldn’t update the favorite") { document in
            document.isFavorite = value
        }
    }

    func setPinned(id: UUID, _ value: Bool) {
        updateMetadata(id: id, failure: "Couldn’t update the pin") { document in
            document.isPinned = value
        }
    }

    /// Favorite and pin are library metadata, not edits. They are saved
    /// immediately but deliberately leave `updatedAt` alone, so marking a note
    /// does not make it look freshly written or reorder search results.
    private func updateMetadata(
        id: UUID,
        failure: String,
        mutate: (inout CanvasDocument) -> Void
    ) {
        guard var document = cache[id] else { return }
        mutate(&document)
        cache[id] = document
        if activeDocument?.id == id { activeDocument = document }
        if let url = urls[id] {
            do {
                urls[id] = try repository.save(document, at: url)
                dirtyDocumentIDs.remove(id)
                saveState = .saved(Date())
                lastSavedAt = Date()
            } catch {
                dirtyDocumentIDs.insert(id)
                saveState = .failed("\(failure): \(error.localizedDescription)")
                scheduleSaveRetry()
            }
        }
        rebuildNotes()
    }

    /// Re-fits the prose column to the canvas. `CanvasView` calls this whenever
    /// the window or zoom changes. Layout geometry carries no content, so it
    /// reflows silently rather than adding undo entries or forcing a save.
    func setCanvasLayout(width: CGFloat, margin: CGFloat) {
        layoutWidth = max(160, width)
        layoutMargin = max(0, margin)
        guard var document = activeDocument else { return }
        // Always refit, even when the window size did not change: a newly
        // created, imported, or restored note may still carry default columns.
        normalizeTextBoxFrames(in: &document)
        reflowParagraphs(in: &document)
        guard document.items != activeDocument?.items else { return }
        isApplyingCanvasLayout = true
        activeDocument = document
        isApplyingCanvasLayout = false
    }

    /// Switches the dyslexia reading aid. Prose is measured again immediately
    /// so anchoring and float wrapping follow the new type, but the note is not
    /// edited: nothing in the document changed, only how it is typeset.
    func setReadingAid(_ aid: ReadingAid) {
        guard aid != readingAid else { return }
        finishTextEditing()
        readingAid = aid
        UserDefaults.standard.set(aid.rawValue, forKey: ReadingAid.storageKey)
        reflowDocumentsForDisplayChange()
        displayRevision &+= 1
        AccessibilitySupport.announce("Reading aid: \(aid.label)")
    }

    /// Switches the colour-vision palette. Authored colours are kept in the
    /// note; the palette is applied only while drawing.
    func setColorVision(_ mode: ColorVisionMode) {
        guard mode != colorVision else { return }
        colorVision = mode
        UserDefaults.standard.set(mode.rawValue, forKey: ColorVisionMode.storageKey)
        displayRevision &+= 1
        AccessibilitySupport.announce("Colour vision: \(mode.label)")
    }

    func resetDisplayModes() {
        setReadingAid(.standard)
        setColorVision(.standard)
    }

    /// Re-measures every cached note after a typography change. Heights are
    /// stored in documents, so both the cache and the active note must be
    /// refreshed or paragraphs would clip until their next edit.
    private func reflowDocumentsForDisplayChange() {
        for id in Array(cache.keys) {
            guard var document = cache[id] else { continue }
            normalizeTextBoxFrames(in: &document)
            reflowParagraphs(in: &document)
            cache[id] = document
        }
        guard var document = activeDocument else { return }
        normalizeTextBoxFrames(in: &document)
        reflowParagraphs(in: &document)
        isApplyingCanvasLayout = true
        activeDocument = document
        isApplyingCanvasLayout = false
    }

    func setFrontmatterValue(key: String, value: String?) {
        guard var document = activeDocument else { return }
        checkpoint()
        var properties = document.frontmatter ?? [:]
        let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanKey.isEmpty else { return }
        if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            properties[cleanKey] = value
        } else {
            properties.removeValue(forKey: cleanKey)
        }
        document.frontmatter = properties.isEmpty ? nil : properties
        document.updatedAt = Date()
        activeDocument = document
    }

    func takePendingCaretOffset(for itemID: UUID) -> Int? {
        guard pendingEditCaretParagraphID == itemID,
              let offset = pendingEditCaretOffset else { return nil }
        pendingEditCaretOffset = nil
        pendingEditCaretParagraphID = nil
        return offset
    }

    var allTags: [String] {
        Array(Set(cache.values.flatMap(\.tags))).sorted()
    }

    func wikiLinkTargets(in document: CanvasDocument) -> [String] {
        document.paragraphs.flatMap { item in
            item.paragraph.map { MarkdownParser.wikiLinks(in: $0.markdown) } ?? []
        }
    }

    struct BacklinkSummary: Identifiable, Equatable {
        let id: UUID
        let title: String
        let excerpt: String
        let folder: String
    }

    /// Notes that wiki-link to this document, with a short excerpt of the
    /// linking paragraph. Duplicate targets resolve through the same title /
    /// folder / alias lookup used by ordinary clicks.
    /// Notes that mention the active note's title in prose without using a
    /// wiki link. This is the lightweight Obsidian “unlinked mentions” view.
    func unlinkedMentions(for documentID: UUID) -> [BacklinkSummary] {
        guard let target = cache[documentID]?.title, !target.isEmpty else { return [] }
        let linked = Set(backlinks(for: documentID).map(\.id))
        var results: [BacklinkSummary] = []
        for document in cache.values where document.id != documentID {
            guard !linked.contains(document.id) else { continue }
            let source = (document.paragraphs.compactMap(\.paragraph?.markdown)
                + document.textBoxItems.compactMap(\.textBox?.text))
                .joined(separator: "\n\n")
            let text = MarkdownParser.plainText(source)
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let range = text.range(of: target, options: .caseInsensitive) else { continue }
            let start = text.index(range.lowerBound, offsetBy: -45, limitedBy: text.startIndex)
                ?? text.startIndex
            let end = text.index(range.upperBound, offsetBy: 75, limitedBy: text.endIndex)
                ?? text.endIndex
            results.append(BacklinkSummary(
                id: document.id,
                title: document.title.isEmpty ? "Untitled" : document.title,
                excerpt: String(text[start..<end]),
                folder: urls[document.id].map(repository.folderPath(for:)) ?? ""
            ))
        }
        return results.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }

    /// Wiki-link targets in the active note that do not match any note.
    func unresolvedLinks(for documentID: UUID) -> [String] {
        guard let document = cache[documentID] else { return [] }
        var seen = Set<String>()
        var result: [String] = []
        for raw in wikiLinkTargets(in: document) {
            let target = raw.split(separator: "#", maxSplits: 1)
                .first.map(String.init) ?? raw
            let clean = target.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, noteID(matching: clean) == nil else { continue }
            if seen.insert(clean).inserted { result.append(clean) }
        }
        return result.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func backlinks(for documentID: UUID) -> [BacklinkSummary] {
        var results: [BacklinkSummary] = []
        for document in cache.values where document.id != documentID {
            let sources = document.paragraphs.compactMap(\.paragraph?.markdown)
                + document.textBoxItems.compactMap(\.textBox?.text)
            for markdown in sources where !markdown.isEmpty {
                let links = MarkdownParser.wikiLinks(in: markdown)
                guard links.contains(where: { link in
                    let target = link.split(separator: "#", maxSplits: 1)
                        .first.map(String.init) ?? link
                    return noteIDs(matching: target.trimmingCharacters(in: .whitespaces))
                        .contains(documentID)
                }) else { continue }
                let text = MarkdownParser.plainText(markdown)
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                results.append(BacklinkSummary(
                    id: document.id,
                    title: document.title.isEmpty ? "Untitled" : document.title,
                    excerpt: String(text.prefix(110)),
                    folder: urls[document.id].map(repository.folderPath(for:)) ?? ""
                ))
                break
            }
        }
        return results.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }

    /// Full-document search with optional tag, favourite, pin, and folder filters.
    /// Every labelled display equation in the loaded library, used by Math
    /// Tools and by the `\ref{…}` insertion action.
    var mathReferences: [MathReference] {
        MathReferenceIndex.collect(from: cache.values.sorted { $0.title < $1.title })
    }

    /// Text matches across every loaded note, including prose, headings, and
    /// floating text boxes. The sidebar search filters titles; this powers the
    /// result sheet that can jump to the exact paragraph and caret.
    func searchAllNotes(query: String) -> [SearchHit] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        var documents = cache
        if let activeDocument { documents[activeDocument.id] = activeDocument }
        var hits: [SearchHit] = []
        for document in documents.values.sorted(by: {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }) {
            let title = document.title.isEmpty ? "Untitled" : document.title
            for item in document.items {
                if let paragraph = item.paragraph {
                    appendSearchHits(
                        in: paragraph.markdown,
                        document: document,
                        itemID: item.id,
                        title: title,
                        isTextBox: false,
                        needle: needle,
                        into: &hits
                    )
                } else if let textBox = item.textBox {
                    appendSearchHits(
                        in: textBox.text,
                        document: document,
                        itemID: item.id,
                        title: title,
                        isTextBox: true,
                        needle: needle,
                        into: &hits
                    )
                }
            }
        }
        return hits
    }

    private func appendSearchHits(
        in source: String,
        document: CanvasDocument,
        itemID: UUID,
        title: String,
        isTextBox: Bool,
        needle: String,
        into hits: inout [SearchHit]
    ) {
        guard !source.isEmpty else { return }
        let nsSource = source as NSString
        var searchRange = NSRange(location: 0, length: nsSource.length)
        var found = 0
        while searchRange.length > 0, found < 8, hits.count < 250 {
            let match = nsSource.range(
                of: needle,
                options: [.caseInsensitive, .diacriticInsensitive],
                range: searchRange
            )
            guard match.location != NSNotFound else { break }
            let contextStart = max(0, match.location - 56)
            let contextLength = min(
                nsSource.length - contextStart,
                match.length + 112
            )
            let snippet = nsSource
                .substring(with: NSRange(location: contextStart, length: contextLength))
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            hits.append(SearchHit(
                id: "\(document.id.uuidString)-\(itemID.uuidString)-\(match.location)",
                documentID: document.id,
                itemID: itemID,
                noteTitle: title,
                snippet: snippet,
                sourceOffset: isTextBox ? nil : match.location,
                isTextBox: isTextBox
            ))
            found += 1
            let next = NSMaxRange(match)
            guard next < nsSource.length else { break }
            searchRange = NSRange(location: next, length: nsSource.length - next)
        }
    }

    func revealSearchHit(_ hit: SearchHit) {
        if activeDocument?.id != hit.documentID {
            revealNote(id: hit.documentID)
        }
        guard activeDocument?.id == hit.documentID,
              activeDocument?.item(id: hit.itemID) != nil else { return }
        if let offset = hit.sourceOffset {
            focusHeading(itemID: hit.itemID, sourceOffset: offset)
        } else {
            selectOnly(hit.itemID)
        }
    }

    /// Replaces every occurrence in loaded notes, then flushes the changed
    /// notes through the normal backup/save path. Returns the replaced count.
    @discardableResult
    func replaceAllNotes(query: String, with replacement: String) -> Int {
        let needle = query
        guard !needle.isEmpty else { return 0 }
        finishTextEditing()
        checkpoint()
        var documents = cache
        if let activeDocument { documents[activeDocument.id] = activeDocument }
        var changed: [UUID: CanvasDocument] = [:]
        var replacements = 0
        for (id, var document) in documents {
            var documentChanged = false
            for index in document.items.indices {
                guard !document.items[index].isLocked else { continue }
                if let paragraph = document.items[index].paragraph {
                    let updated = paragraph.markdown.replacingOccurrences(
                        of: needle,
                        with: replacement,
                        options: [.caseInsensitive, .diacriticInsensitive]
                    )
                    if updated != paragraph.markdown {
                        replacements += occurrenceCount(of: needle, in: paragraph.markdown)
                        var copy = paragraph
                        copy.markdown = updated
                        document.items[index].kind = .paragraph(copy)
                        documentChanged = true
                    }
                } else if let textBox = document.items[index].textBox {
                    let updated = textBox.text.replacingOccurrences(
                        of: needle,
                        with: replacement,
                        options: [.caseInsensitive, .diacriticInsensitive]
                    )
                    if updated != textBox.text {
                        replacements += occurrenceCount(of: needle, in: textBox.text)
                        var copy = textBox
                        copy.text = updated
                        document.items[index].kind = .textBox(copy)
                        documentChanged = true
                    }
                }
            }
            guard documentChanged else { continue }
            reflowParagraphs(in: &document)
            document.updatedAt = Date()
            cache[id] = document
            changed[id] = document
        }
        guard !changed.isEmpty else { return 0 }
        if let activeID = activeDocument?.id, let updated = changed[activeID] {
            activeDocument = updated
        }
        dirtyDocumentIDs.formUnion(changed.keys)
        rebuildNotes()
        saveNow()
        return replacements
    }

    private func occurrenceCount(of needle: String, in source: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        var count = 0
        var range = NSRange(location: 0, length: (source as NSString).length)
        while range.length > 0 {
            let found = (source as NSString).range(
                of: needle,
                options: [.caseInsensitive, .diacriticInsensitive],
                range: range
            )
            guard found.location != NSNotFound else { break }
            count += 1
            let next = NSMaxRange(found)
            guard next < range.location + range.length else { break }
            range = NSRange(location: next, length: range.location + range.length - next)
        }
        return count
    }

    func notes(matching filter: NoteFilter) -> [NoteSummary] {
        let query = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
        return notes.filter { note in
            if let folder = filter.folder, note.folder != folder { return false }
            if filter.favoritesOnly && !note.isFavorite { return false }
            if filter.pinnedOnly && !note.isPinned { return false }
            if !filter.tags.isEmpty && !filter.tags.isSubset(of: Set(note.tags)) { return false }
            guard !query.isEmpty else { return true }
            if note.title.localizedCaseInsensitiveContains(query) { return true }
            if note.tags.contains(where: { $0.localizedCaseInsensitiveContains(query) }) {
                return true
            }
            // Unsaved edits have not rebuilt their summary yet, and metadata
            // changes (frontmatter or chart titles) must be searchable before
            // the next autosave. Use the corpus only while it is current.
            if !note.searchText.isEmpty,
               let document = cache[note.id],
               document.updatedAt == note.updatedAt {
                return note.searchText.localizedCaseInsensitiveContains(query)
            }
            guard let document = cache[note.id] else { return false }
            return Self.document(document, matchesSearch: query)
        }
        .sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            if lhs.isFavorite != rhs.isFavorite { return lhs.isFavorite }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    private static func document(_ document: CanvasDocument, matchesSearch query: String) -> Bool {
        if document.paragraphs.contains(where: {
            $0.paragraph?.markdown.localizedCaseInsensitiveContains(query) == true
        }) {
            return true
        }
        if document.textBoxItems.contains(where: {
            $0.textBox?.text.localizedCaseInsensitiveContains(query) == true
        }) {
            return true
        }
        if let frontmatter = document.frontmatter,
           frontmatter.contains(where: { key, value in
               key.localizedCaseInsensitiveContains(query)
                   || value.localizedCaseInsensitiveContains(query)
           }) {
            return true
        }
        return document.items.contains { item in
            item.chart?.title.localizedCaseInsensitiveContains(query) == true
                || item.graph?.title.localizedCaseInsensitiveContains(query) == true
        }
    }

    /// A cheap link graph over every loaded note, used by the note-map sheet.
    var noteGraph: NoteGraph {
        let folders = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0.folder) })
        return NoteGraph.build(from: Array(cache.values)) { folders[$0] ?? "" }
    }

    /// Tables in the active note that charts can bind to.
    var availableTables: [TableReferenceOption] {
        let paragraphs = activeDocument?.paragraphs ?? []
        return paragraphs.compactMap { item in
            guard let markdown = item.paragraph?.markdown,
                  let table = MarkdownTable.parse(markdown) else { return nil }
            let title = table.header.first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? "Table"
            return TableReferenceOption(id: item.id, title: title, table: table)
        }
    }

    func recordOpened(_ id: UUID) {
        guard var document = cache[id] else { return }
        document.lastOpenedAt = Date()
        cache[id] = document
        // Keep the active copy in sync so the timestamp reaches disk with the
        // next save instead of being overwritten by an older in-memory copy.
        if activeDocument?.id == id {
            activeDocument = document
        }
    }

    // MARK: Templates and daily notes

    func refreshTemplates() {
        do {
            templateNames = try repository.templateList().map(\.name)
            clearListingWarning()
        } catch {
            reportListingWarning("Couldn’t list templates: \(error.localizedDescription)")
        }
    }

    /// Opens the naming prompt for the current note. Kept in the workspace so
    /// both the File menu and the sidebar can trigger the same alert.
    func beginSavingTemplate() {
        guard let document = activeDocument else { return }
        templateDraftName = document.title == "Untitled" ? "" : document.title
        isSavingTemplate = true
    }

    func confirmSavingTemplate() {
        let name = templateDraftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        saveActiveAsTemplate(named: name)
        isSavingTemplate = false
        templateDraftName = ""
    }

    func saveActiveAsTemplate(named name: String) {
        guard let document = activeDocument else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try repository.saveTemplate(document, name: trimmed)
            refreshTemplates()
            saveState = .saved(Date())
            showNotice("Saved “\(trimmed)” as a template.")
        } catch {
            saveState = .failed("Couldn’t save the template: \(error.localizedDescription)")
        }
    }

    func createNote(fromTemplateNamed name: String) {
        finishTextEditing()
        saveNow()
        guard let template = (try? repository.templateList())?.first(where: { $0.name == name })?.document else {
            reportListingWarning("Couldn’t read the template “\(name)”")
            return
        }
        var copy = template
        copy.id = UUID()
        // Give the new note a useful name immediately; editing its first line
        // still takes over because it remains in the automatic-title set.
        copy.title = copy.suggestedTitle() ?? name
        copy.createdAt = Date()
        copy.updatedAt = Date()
        copy.templateName = name
        copy.lastOpenedAt = Date()
        var itemIDs: [UUID: UUID] = [:]
        for item in copy.items { itemIDs[item.id] = UUID() }
        copy.items = copy.items.map { item in
            var item = item
            item.id = itemIDs[item.id] ?? UUID()
            if var anchor = item.anchor {
                anchor.paragraphID = itemIDs[anchor.paragraphID] ?? anchor.paragraphID
                item.anchor = anchor
            }
            return item
        }
        let validIDs = Set(copy.items.map(\.id))
        copy.items.removeAll { item in
            guard let anchor = item.anchor else { return false }
            return !validIDs.contains(anchor.paragraphID)
        }
        // A chart bound to a table must follow that table's copied identity,
        // otherwise the new note would keep drawing from the template's table.
        for index in copy.items.indices {
            guard var chart = copy.items[index].chart,
                  let sourceID = chart.sourceTableID,
                  let mapped = itemIDs[sourceID] else { continue }
            chart.sourceTableID = mapped
            copy.items[index].kind = .chart(chart)
        }
        let targetFolder = selectedFolder
        do {
            let url = try repository.save(copy, at: nil, folder: targetFolder)
            cache[copy.id] = copy
            autoTitleDocumentIDs.insert(copy.id)
            urls[copy.id] = url
            activeDocument = copy
            clearSelection()
            pendingEditParagraphID = copy.paragraphs.first?.id
            pendingEditCaretOffset = nil
            pendingEditCaretParagraphID = nil
            resetHistory()
            rebuildNotes()
            refreshFolders()
            recordOpened(copy.id)
            saveState = .saved(Date())
        } catch {
            saveState = .failed("Couldn’t create the note: \(error.localizedDescription)")
        }
    }

    func openDailyNote(for date: Date = Date()) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let title = formatter.string(from: date)
        // Prefer the daily note in the folder that is currently selected. A
        // same-titled note elsewhere (for example an imported journal) must
        // not hijack “Today’s Daily Note”.
        if let existing = notes.first(where: {
            $0.title == title && $0.folder == selectedFolder
        }) {
            selectNote(existing.id)
            return
        }
        createNote()
        guard var document = activeDocument else { return }
        let heading = CanvasItem(
            x: Double(layoutMargin),
            y: PageMetrics.contentTop,
            width: Double(layoutWidth),
            height: 52,
            kind: .paragraph(ParagraphData(markdown: "# \(title)\n\n"))
        )
        document.items.insert(heading, at: 0)
        document.title = title
        document.updatedAt = Date()
        activeDocument = document
        renameActiveNote(title)
        pendingEditParagraphID = heading.id
    }

    // MARK: Disk watching, trash, and backups

    private func startWatchingFolder() {
        #if os(macOS)
        guard watcher == nil else { return }
        watcher = NotesFolderWatcher(folderURL: repository.folderURL) { [weak self] in
            Task { @MainActor [weak self] in
                self?.reconcileWithDisk()
            }
        }
        watcher?.start()
        isWatchingFolder = true
        #endif
    }

    func reconcileWithDisk() {
        guard !isReconcilingDisk else { return }
        isReconcilingDisk = true
        defer { isReconcilingDisk = false }
        // A folder event can arrive while the active note still has a debounced
        // save pending. Flush those edits first so reloading the library cannot
        // replace fresh ink or text with the older file on disk.
        if !isEditingText, hasUnsavedChanges {
            saveNow()
        }
        let report = repository.loadAll()
        // Finder can produce two files with the same embedded document ID.
        // Treat the second one as a distinct note instead of letting it
        // overwrite the first in the cache.
        var reportIDs = Set<UUID>()
        let diskDocuments = report.documents.map { stored -> StoredDocument in
            var document = stored.document
            if reportIDs.contains(document.id) {
                document.id = UUID()
            }
            reportIDs.insert(document.id)
            return StoredDocument(document: document, url: stored.url, folder: stored.folder)
        }
        var diskIDs = Set<UUID>()
        let activeID = activeDocument?.id
        if !isEditingText {
            for stored in diskDocuments {
                diskIDs.insert(stored.document.id)
                if stored.document.id == activeID {
                    // A note renamed or moved outside Inkdown keeps its ID but
                    // changes URL; follow it so the next save doesn’t recreate
                    // the old file and leave a duplicate behind.
                    if urls[stored.document.id] != stored.url {
                        urls[stored.document.id] = stored.url
                        selectedFolder = stored.folder
                    }
                    if !hasUnsavedChanges, activeDocument != stored.document {
                        activeDocument = prepareLoadedDocument(stored.document)
                    }
                } else {
                    // Content may be unchanged while the file was moved by
                    // Finder. The URL still has to follow it, otherwise the
                    // next save recreates the note in its old folder.
                    if !dirtyDocumentIDs.contains(stored.document.id),
                       cache[stored.document.id] != stored.document {
                        cache[stored.document.id] = prepareLoadedDocument(stored.document)
                    }
                    urls[stored.document.id] = stored.url
                }
            }
        } else {
            for stored in diskDocuments where stored.document.id != activeID {
                diskIDs.insert(stored.document.id)
                if !dirtyDocumentIDs.contains(stored.document.id),
                   cache[stored.document.id] != stored.document {
                    cache[stored.document.id] = prepareLoadedDocument(stored.document)
                }
                urls[stored.document.id] = stored.url
            }
            if let activeID {
                // Do not replace the text being typed, but still follow an
                // external move so the next save lands in the right file.
                if let stored = diskDocuments.first(where: { $0.document.id == activeID }) {
                    urls[activeID] = stored.url
                    selectedFolder = stored.folder
                }
                diskIDs.insert(activeID)
            }
        }
        for id in cache.keys where !diskIDs.contains(id)
            && id != activeID
            && !dirtyDocumentIDs.contains(id) {
            cache[id] = nil
            urls[id] = nil
        }
        if let warning = report.errors.first { folderWarning = warning }
        refreshFolders()
        rebuildNotes()
    }

    func presentTrash() {
        refreshTrash()
        isShowingTrash = true
    }

    func refreshTrash() {
        let storedDocuments: [StoredDocument]
        do {
            storedDocuments = try repository.trashedDocumentsThrowing()
            clearListingWarning()
        } catch {
            reportListingWarning("Couldn’t list the trash: \(error.localizedDescription)")
            trashedNotes = []
            return
        }
        trashedNotes = storedDocuments.map { stored in
            let modified = (try? stored.url.resourceValues(
                forKeys: [.contentModificationDateKey]
            ).contentModificationDate) ?? stored.document.updatedAt
            return TrashSummary(
                id: stored.document.id,
                title: stored.document.title.isEmpty ? "Untitled" : stored.document.title,
                deletedAt: modified,
                url: stored.url,
                folder: stored.folder
            )
        }
        .sorted { $0.deletedAt > $1.deletedAt }
    }

    func restoreTrashedNote(id: UUID) {
        guard let entry = trashedNotes.first(where: { $0.id == id }) else { return }
        do {
            try repository.restoreTrash(at: entry.url)
            refreshTrash()
            reconcileWithDisk()
            showNotice("Restored “\(entry.title)”")
        } catch {
            saveState = .failed("Couldn’t restore the note: \(error.localizedDescription)")
        }
    }

    func permanentlyDeleteTrashedNote(id: UUID) {
        guard let entry = trashedNotes.first(where: { $0.id == id }) else { return }
        do {
            try repository.deletePermanently(at: entry.url)
            versionStore.deleteAll(for: entry.id)
            cleanupUnreferencedImages(announce: false)
            refreshTrash()
            showNotice("Deleted “\(entry.title)” permanently, including its backups")
        } catch {
            saveState = .failed("Couldn’t delete the note: \(error.localizedDescription)")
        }
    }

    func emptyTrash() {
        do {
            let deletedIDs = trashedNotes.map(\.id)
            try repository.emptyTrash()
            for id in deletedIDs { versionStore.deleteAll(for: id) }
            cleanupUnreferencedImages(announce: false)
            refreshTrash()
            showNotice("Trash and its backups were deleted")
        } catch {
            saveState = .failed("Couldn’t empty the trash: \(error.localizedDescription)")
        }
    }

    func restoreDeletedNotes() {
        finishTextEditing()
        saveNow()
        do {
            let restored = try repository.restoreTrash()
            let report = repository.loadAll()
            for stored in report.documents where restored.contains(stored.url) {
                cache[stored.document.id] = prepareLoadedDocument(stored.document)
                urls[stored.document.id] = stored.url
            }
            rebuildNotes()
            refreshFolders()
            saveState = .saved(Date())
            if restored.isEmpty {
                showNotice("There are no deleted notes to restore.")
            } else {
                showNotice("Restored \(restored.count) deleted note\(restored.count == 1 ? "" : "s")")
            }
        } catch {
            saveState = .failed("Couldn’t restore deleted notes: \(error.localizedDescription)")
        }
    }

    /// The newest backup that actually belongs to this document. Backups are
    /// stored by file name, so two notes with the same title in different
    /// folders can share a namespace; checking the embedded ID prevents one
    /// note from restoring (and then overwriting) the other's text.
    private func latestBackup(for document: CanvasDocument) throws -> (url: URL, document: CanvasDocument)? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        for url in try repository.backupFilesThrowing(
            for: document.title,
            currentURL: urls[document.id]
        ) {
            guard let data = try? Data(contentsOf: url),
                  let restored = CanvasDocumentRecovery.decode(data),
                  restored.id == document.id else { continue }
            return (url, restored)
        }
        return nil
    }

    /// Checks for a backup before asking, so the menu never opens an empty
    /// confirmation for a note that has no history yet.
    func requestLatestBackupRestore() {
        guard let document = activeDocument else { return }
        do {
            guard try latestBackup(for: document) != nil else {
                saveState = .failed("No backup is available for this note.")
                return
            }
        } catch {
            saveState = .failed("Couldn’t check backups: \(error.localizedDescription)")
            return
        }
        isConfirmingBackupRestore = true
    }

    func confirmLatestBackupRestore() {
        isConfirmingBackupRestore = false
        restoreLatestBackup()
    }

    func restoreLatestBackup() {
        guard let document = activeDocument else { return }
        let backup: (url: URL, document: CanvasDocument)
        do {
            guard let found = try latestBackup(for: document) else {
                saveState = .failed("No backup is available for this note.")
                return
            }
            backup = found
        } catch {
            saveState = .failed("Couldn’t check backups: \(error.localizedDescription)")
            return
        }
        finishTextEditing()
        checkpoint()
        let prepared = prepareLoadedDocument(backup.document)
        activeDocument = prepared
        pruneSelection(in: prepared)
        saveNow()
        showNotice("Restored the latest backup of this note.")
    }

    // MARK: Version history

    private func snapshotVersionIfNeeded(_ document: CanvasDocument) {
        do {
            _ = try saveGate.withLock { try versionStore.snapshot(document) }
        } catch {
            folderWarning = "Couldn’t save version history: \(error.localizedDescription)"
        }
    }

    func versions(for documentID: UUID) throws -> [VersionSnapshot] {
        try versionStore.snapshots(for: documentID)
    }

    /// Line diff between a saved version and the current note. The current
    /// document is reused so unsaved edits are included in the comparison.
    func versionDiff(for snapshot: VersionSnapshot) throws -> [DiffLine] {
        guard let current = activeDocument, current.id == snapshot.documentID else {
            return []
        }
        let old = try versionStore.load(snapshot)
        return TextDiff.lines(
            old: old.markdownExport(),
            new: current.markdownExport()
        )
    }

    @discardableResult
    func createVersion(label: String? = nil) throws -> VersionSnapshot? {
        guard let document = activeDocument else { return nil }
        return try versionStore.snapshot(document, label: label, minimumInterval: 0)
    }

    func renameVersion(_ snapshot: VersionSnapshot, label: String?) throws {
        try versionStore.setLabel(label, for: snapshot)
    }

    /// Restoring never destroys history: the current state is snapshotted with
    /// a “Before restore” label first, then pushed onto the undo stack.
    func restoreVersion(_ snapshot: VersionSnapshot) throws {
        finishTextEditing()
        guard let current = activeDocument,
              current.id == snapshot.documentID else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [
                NSLocalizedDescriptionKey: "This version belongs to a different note.",
            ])
        }
        let restored = try versionStore.load(snapshot)
        guard restored.id == current.id else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [
                NSLocalizedDescriptionKey: "The version’s document ID does not match this note.",
            ])
        }
        let label = "Before restore — \(Date().formatted(date: .abbreviated, time: .shortened))"
        try versionStore.snapshot(current, label: label, minimumInterval: 0)
        checkpoint()
        var prepared = prepareLoadedDocument(restored)
        prepared.updatedAt = Date()
        activeDocument = prepared
        cache[prepared.id] = prepared
        dirtyDocumentIDs.insert(prepared.id)
        saveNow()
        _ = try? versionStore.snapshot(
            prepared,
            label: "Restored — \(snapshot.capturedAt.formatted(date: .abbreviated, time: .shortened))",
            minimumInterval: 0
        )
        showNotice("Restored the version from \(snapshot.capturedAt.formatted(date: .abbreviated, time: .shortened)).")
    }

    /// Normalizes the previous free-width paragraphs into the full text column
    /// and turns standalone legacy image references into floating image objects.
    private func prepareLoadedDocument(_ document: CanvasDocument) -> CanvasDocument {
        var copy = document
        migrateStandaloneImages(in: &copy)
        removeConsecutiveEmptyParagraphs(in: &copy)
        normalizeParagraphColumns(in: &copy)
        normalizeTextBoxFrames(in: &copy)
        mergeProseRuns(in: &copy)
        normalizeGraphs(in: &copy)
        synchronizeTableCharts(in: &copy)
        reflowParagraphs(in: &copy)
        return copy
    }

    /// Repeated Returns used to leave a trail of empty paragraphs, each showing
    /// the same "Write something…" prompt. Keep one blank paragraph per run.
    private func removeConsecutiveEmptyParagraphs(in document: inout CanvasDocument) {
        var previousWasEmpty = false
        document.items.removeAll { item in
            guard let paragraph = item.paragraph else {
                previousWasEmpty = false
                return false
            }
            let isEmpty = paragraph.markdown
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty
            if isEmpty {
                guard !previousWasEmpty else { return true }
                previousWasEmpty = true
                return false
            }
            previousWasEmpty = false
            return false
        }
    }

    /// Older documents could store a custom paragraph column. Paragraphs are
    /// now always the full page column; normalize those files when they load.
    private func normalizeParagraphColumns(in document: inout CanvasDocument) {
        for index in document.items.indices where document.items[index].paragraph != nil {
            document.items[index].x = Double(layoutMargin)
            document.items[index].width = Double(layoutWidth)
        }
    }

    /// Older text boxes stored manual frames. Refit them to their content so
    /// loading a note cannot leave stale empty panels around the words.
    private func normalizeTextBoxFrames(in document: inout CanvasDocument) {
        for index in document.items.indices where document.items[index].textBox != nil {
            fitTextBox(at: index, in: &document)
        }
    }

    /// Hand-edited or older documents may carry an inverted viewport or a
    /// duplicate parameter name; repair those before the graph is first drawn.
    private func normalizeGraphs(in document: inout CanvasDocument) {
        for index in document.items.indices where document.items[index].graph != nil {
            guard var graph = document.items[index].graph else { continue }
            graph.normalize()
            document.items[index].kind = .graph(graph)
        }
    }

    private func migrateStandaloneImages(in document: inout CanvasDocument) {
        var index = 0
        while index < document.items.count {
            guard let paragraph = document.items[index].paragraph,
                  let name = standaloneImageName(in: paragraph.markdown),
                  let url = repository.imageURL(named: name),
                                     let image = ImageCache.shared.image(at: url) else {
                index += 1
                continue
            }
            let ratio = image.size.width > 0 ? image.size.height / image.size.width : 0.7
            let preferredWidth = min(max(1, Double(image.size.width)), 320)
            var width = min(max(120, preferredWidth), Double(layoutWidth))
            var height = width * ratio
            if height > 480 {
                height = 480
                width = height / max(0.05, ratio)
            }
            let replacement = CanvasItem(
                x: Double(layoutMargin),
                y: document.items[index].y,
                width: width,
                height: max(60, height),
                kind: .image(ImageData(fileName: name))
            )
            document.items[index] = replacement
            index += 1
        }
    }

    private func standaloneImageName(in markdown: String) -> String? {
        let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix: String
        if trimmed.hasPrefix("![[") {
            prefix = "![["
        } else if trimmed.hasPrefix("[[") {
            prefix = "[["
        } else {
            return nil
        }
        guard trimmed.hasSuffix("]]") else { return nil }
        let start = trimmed.index(trimmed.startIndex, offsetBy: prefix.count)
        let end = trimmed.index(trimmed.endIndex, offsetBy: -2)
        guard start < end else { return nil }
        let name = String(trimmed[start..<end]).trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !name.contains("[["), !name.contains("]]") else { return nil }
        return name
    }

    // MARK: Tabs

    var openTabs: [DocumentTab] {
        openTabIDs.compactMap { id in
            guard let document = cache[id] else { return nil }
            let title = document.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return DocumentTab(id: id, title: title.isEmpty ? "Untitled" : title)
        }
    }

    var canReopenClosedTab: Bool {
        !recentlyClosedTabs.isEmpty
    }

    /// Opens a fresh note in a new tab, just like File ▸ New Tab.
    func newTab() {
        createNote()
    }

    func activateTab(_ id: UUID) {
        selectNote(id)
    }

    /// Closes a tab but keeps the note in the library.
    func closeTab(id: UUID) {
        guard openTabIDs.contains(id) else { return }
        guard activeDocument?.id != id else {
            closeActiveTab()
            return
        }
                    let index = openTabIDs.firstIndex(of: id) ?? openTabIDs.count
            openTabIDs.removeAll { $0 == id }
            rememberClosedTab(id: id, at: index)
        }

    /// Closes every tab except `id`, keeping the note open and active.
    func closeOtherTabs(keeping id: UUID) {
        guard openTabIDs.contains(id) else { return }
        finishTextEditing()
        saveNow()
        for other in openTabIDs where other != id {
            let index = openTabIDs.firstIndex(of: other) ?? openTabIDs.count
            openTabIDs.removeAll { $0 == other }
            rememberClosedTab(id: other, at: index)
        }
        selectNote(id)
    }

    /// Saves and closes the tab in front, then activates its right neighbour
    /// (or the left one when it was the last tab). The note itself stays.
    func closeActiveTab() {
        guard let id = activeDocument?.id,
              let index = openTabIDs.firstIndex(of: id) else { return }
        finishTextEditing()
        saveNow()
        openTabIDs.removeAll { $0 == id }
        rememberClosedTab(id: id, at: index)

        let nextID = openTabIDs.indices.contains(index) ? openTabIDs[index] : openTabIDs.last
        if let nextID {
            selectNote(nextID)
        } else {
            activeDocument = nil
            clearSelection()
            pendingEditParagraphID = nil
            pendingEditCaretOffset = nil
            pendingEditCaretParagraphID = nil
            history.undo.removeAll()
            history.redo.removeAll()
            history.undoBytes = 0
            history.redoBytes = 0
            refreshHistoryAvailability()
            rebuildNotes()
        }
    }

    func reopenLastClosedTab() {
        while !recentlyClosedTabs.isEmpty {
            let closed = recentlyClosedTabs.removeFirst()
            guard cache[closed.id] != nil else { continue }
            if !openTabIDs.contains(closed.id) {
                openTabIDs.insert(closed.id, at: min(closed.index, openTabIDs.count))
            }
            selectNote(closed.id)
            return
        }
    }

    private func ensureTab(for id: UUID) {
        if !openTabIDs.contains(id) {
            openTabIDs.append(id)
        }
        recentlyClosedTabs.removeAll { $0.id == id }
    }

    private func rememberClosedTab(id: UUID, at index: Int) {
        recentlyClosedTabs.removeAll { $0.id == id }
        recentlyClosedTabs.insert(ClosedTab(id: id, index: index), at: 0)
        if recentlyClosedTabs.count > 20 {
            recentlyClosedTabs.removeLast(recentlyClosedTabs.count - 20)
        }
    }

    // MARK: Notes

    var activeSummary: NoteSummary? {
        guard let activeDocument else { return nil }
        return notes.first { $0.id == activeDocument.id }
    }

    var selectedItem: CanvasItem? {
        guard let id = selectedItemID else { return nil }
        return activeDocument?.item(id: id)
    }

    var selectedParagraph: ParagraphData? { selectedItem?.paragraph }
    var selectedDrawing: DrawingData? { selectedItem?.drawing }
    var selectedChart: ChartData? { selectedItem?.chart }
    var selectedGraph: GraphData? { selectedItem?.graph }
    var selectedImage: ImageData? { selectedItem?.image }

    func createNote(in folder: String? = nil) {
        finishTextEditing()
        saveNow()
        let targetFolder = folder ?? selectedFolder
        let newDocument = CanvasDocument.blank()
        autoTitleDocumentIDs.insert(newDocument.id)
        cache[newDocument.id] = newDocument
        do {
            urls[newDocument.id] = try repository.save(
                newDocument,
                at: nil,
                folder: targetFolder
            )
            saveState = .saved(Date())
        } catch {
            saveState = .failed("Couldn’t create the note: \(error.localizedDescription)")
        }
        activeDocument = newDocument
        selectedFolder = targetFolder
        clearSelection()
        selectOnly(newDocument.items.first?.id)
        pendingEditParagraphID = newDocument.items.first?.id
        recordOpened(newDocument.id)
        history.undo.removeAll()
        history.redo.removeAll()
        history.undoBytes = 0
        history.redoBytes = 0
        refreshHistoryAvailability()
        rebuildNotes()
        refreshFolders()
    }

    /// Imports a Markdown/plain-text/`.inkdown` file as a note in the current
    /// folder. Existing notes are never overwritten: the repository assigns a
    /// unique file name when the title is already taken.
    @discardableResult
    func importFile(at url: URL) -> Bool {
        finishTextEditing()
        saveNow()
        let ext = url.pathExtension.lowercased()
        var imported: CanvasDocument?
        do {
            if ext == NotesRepository.fileExtension {
                let data = try Data(contentsOf: url)
                guard var document = CanvasDocumentRecovery.decode(data) else {
                    saveState = .failed("Couldn’t import \(url.lastPathComponent): the document is damaged.")
                    return false
                }
                let rootPath = folderURL.standardizedFileURL.path
                let importedURL = url.standardizedFileURL
                if importedURL.path.hasPrefix(rootPath + "/") {
                    // Re-importing the note that is already open should just
                    // reveal it, not reload and disturb an editing session.
                    if let existingID = urls.first(where: {
                        $0.value.standardizedFileURL == importedURL
                    })?.key {
                        selectNote(existingID)
                        return true
                    }
                    // A Finder copy inside the library carries the original's
                    // embedded ID. Give it a fresh one and write that back so
                    // both notes survive the next launch.
                    let reassignedID = cache[document.id] != nil
                    if reassignedID { document.id = UUID() }
                    let prepared = prepareLoadedDocument(document)
                    if reassignedID {
                        do {
                            urls[prepared.id] = try repository.save(prepared, at: importedURL)
                        } catch {
                            saveState = .failed(
                                "Couldn’t import \(url.lastPathComponent): \(error.localizedDescription)"
                            )
                            return false
                        }
                    } else {
                        urls[prepared.id] = importedURL
                    }
                    cache[prepared.id] = prepared
                    activeDocument = prepared
                    clearSelection()
                    pendingEditParagraphID = nil
                    resetHistory()
                    recordOpened(prepared.id)
                    rebuildNotes()
                    refreshFolders()
                    saveState = .saved(Date())
                    return true
                }
                if cache[document.id] != nil { document.id = UUID() }
                document.updatedAt = Date()
                imported = document
            } else if ext == "md" || ext == "markdown" || ext == "txt" || ext.isEmpty {
                let text = try String(contentsOf: url, encoding: .utf8)
                var document = CanvasDocument.blank()
                document.title = url.deletingPathExtension().lastPathComponent
                var body = text
                if let imported = CanvasDocument.importedMarkdown(text) {
                    document.title = imported.title ?? document.title
                    document.frontmatter = imported.frontmatter
                    body = imported.body
                }
                if let index = document.items.firstIndex(where: { $0.paragraph != nil }),
                   case .paragraph(var paragraph) = document.items[index].kind {
                    paragraph.markdown = body
                    document.items[index].kind = .paragraph(paragraph)
                }
                document.updatedAt = Date()
                imported = document
            }
        } catch {
            saveState = .failed("Couldn’t import \(url.lastPathComponent): \(error.localizedDescription)")
            return false
        }
        guard let document = imported else {
            saveState = .failed("The file type \(ext.isEmpty ? "unknown" : ext) can’t be imported as a note.")
            return false
        }
        do {
            let savedURL = try repository.save(document, at: nil, folder: selectedFolder)
            cache[document.id] = document
            urls[document.id] = savedURL
            activeDocument = document
            clearSelection()
            pendingEditParagraphID = nil
            resetHistory()
            recordOpened(document.id)
            rebuildNotes()
            refreshFolders()
            saveState = .saved(Date())
            return true
        } catch {
            saveState = .failed("Couldn’t save the imported note: \(error.localizedDescription)")
            return false
        }
    }

    func requestImageCleanup() {
        isConfirmingImageCleanup = true
    }

    func confirmImageCleanup() {
        isConfirmingImageCleanup = false
        cleanupUnreferencedImages()
    }

    // MARK: Image cleanup

    private enum ImageCleanupOutcome: Sendable {
        case finished(removed: [String], failure: String?)
        case cancelled
    }

    private var imageCleanupTask: Task<Void, Never>?
    private var imageCleanupScanTask: Task<ImageCleanupOutcome, Never>?

    /// Removes images in `images/` that no note, template, trashed note,
    /// backup, or version snapshot refers to.
    ///
    /// The scan decodes the whole recovery store, so it runs off the main
    /// actor and applies its result back here. `waitForPendingImageCleanup()`
    /// lets callers observe a known disk state.
    func cleanupUnreferencedImages(announce: Bool = true) {
        finishTextEditing()
        saveNow()
        let repository = repository
        let versionStore = versionStore
        let gate = saveGate
        // Snapshot the workspace documents here; the cleanup task must not
        // read mutable workspace state.
        let knownDocuments = cache.values.map { $0 }
        saveState = .saving
        imageCleanupTask?.cancel()
        imageCleanupScanTask?.cancel()
        let scan = Task.detached(priority: .utility) { () -> ImageCleanupOutcome in
            // Hold the save gate for the whole scan and delete so a note that
            // starts referencing an image cannot be written between them.
            gate.withLock {
                if Task.isCancelled { return .cancelled }
                let report = repository.loadAll()
                // If even one note cannot be read, its image references are
                // unknown. Deleting anything in that state could destroy a
                // picture permanently.
                if let error = report.errors.first {
                    return .finished(removed: [], failure: error)
                }
                var documents = report.documents.map(\.document)
                documents.append(contentsOf: knownDocuments)
                do {
                    // A failed scan means some references are unknown. Abort
                    // rather than treating the missing list as proof that an
                    // image is unused.
                    documents.append(contentsOf: try repository.templateList().map(\.document))
                    documents.append(contentsOf: try repository.trashedDocumentsThrowing().map(\.document))
                    documents.append(contentsOf: try repository.backedUpDocumentsThrowing().map(\.document))
                    let documentIDs = Set(knownDocuments.map(\.id))
                        .union(report.documents.map(\.document.id))
                    for documentID in documentIDs {
                        for snapshot in try versionStore.snapshots(for: documentID) {
                            documents.append(try versionStore.load(snapshot))
                        }
                    }
                } catch {
                    return .finished(removed: [], failure: error.localizedDescription)
                }
                if Task.isCancelled { return .cancelled }
                let referenced = ImageReferences.collecting(from: documents)
                do {
                    return .finished(
                        removed: try repository.removeUnreferencedImages(referenced: referenced),
                        failure: nil
                    )
                } catch {
                    return .finished(removed: [], failure: error.localizedDescription)
                }
            }
        }
        imageCleanupScanTask = scan
        imageCleanupTask = Task { [weak self] in
            let outcome = await scan.value
            guard !Task.isCancelled else { return }
            self?.applyImageCleanup(outcome, announce: announce)
        }
    }

    /// Waits for a cleanup started by `cleanupUnreferencedImages()` to finish.
    func waitForPendingImageCleanup() async {
        await imageCleanupTask?.value
    }

    private func applyImageCleanup(_ outcome: ImageCleanupOutcome, announce: Bool) {
        switch outcome {
        case .cancelled:
            saveState = .saved(Date())
        case .finished(let removed, let failure):
            if let failure {
                saveState = .failed("Couldn’t clean up images: \(failure)")
                return
            }
            saveState = .saved(Date())
            folderWarning = nil
            guard announce else { return }
            if removed.isEmpty {
                showNotice("No unreferenced images found.")
            } else {
                showNotice("Removed \(removed.count) unreferenced image\(removed.count == 1 ? "" : "s").")
            }
        }
    }

    /// Moves a folder (including its notes and subfolders) into another
    /// folder. The sidebar uses this for drag-and-drop; the notes themselves
    /// stay in place on disk relative to the moved directory.
    func moveFolder(path: String, to parent: String) {
        finishTextEditing()
        saveNow()
        let sourcePath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sourcePath.isEmpty else { return }
        let currentParent = (sourcePath as NSString).deletingLastPathComponent
        let normalizedParent = currentParent == "." ? "" : currentParent
        guard normalizedParent != parent else { return }
        guard parent != sourcePath,
              !parent.hasPrefix(sourcePath + "/") else {
            folderWarning = "A folder can’t be moved inside itself."
            return
        }

        do {
            let movedPath = try repository.moveFolder(sourcePath, into: parent)
            applyFolderRelocation(from: sourcePath, to: movedPath)
            folderWarning = nil
            saveState = .saved(Date())
            rebuildNotes()
            refreshFolders()
        } catch {
            folderWarning = "Couldn’t move the folder: \(error.localizedDescription)"
        }
    }

    /// Renames a folder while keeping every note and subfolder inside it.
    func renameFolder(path: String, to name: String) {
        finishTextEditing()
        saveNow()
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty, !trimmed.isEmpty else { return }
        do {
            let renamedPath = try repository.renameFolder(path, to: trimmed)
            applyFolderRelocation(from: path, to: renamedPath)
            folderWarning = nil
            saveState = .saved(Date())
            rebuildNotes()
            refreshFolders()
            showNotice("Renamed folder to “\((renamedPath as NSString).lastPathComponent)”")
        } catch {
            folderWarning = "Couldn’t rename the folder: \(error.localizedDescription)"
        }
    }

    /// Deletes a folder only when it has no notes or subfolders. The sidebar
    /// calls this after its confirmation dialog.
    func deleteEmptyFolder(path: String) {
        finishTextEditing()
        saveNow()
        let parent = (path as NSString).deletingLastPathComponent
        let normalizedParent = parent == "." ? "" : parent
        do {
            try repository.removeEmptyFolder(path)
            if selectedFolder == path {
                selectedFolder = normalizedParent
            }
            folderWarning = nil
            saveState = .saved(Date())
            refreshFolders()
            rebuildNotes()
            showNotice("Deleted the empty folder.")
        } catch {
            folderWarning = "Couldn’t delete the folder: \(error.localizedDescription)"
        }
    }

    /// Reveals a note’s file in Finder, matching the note’s place in the
    /// library rather than opening the whole notes folder.
    func revealNote(id: UUID) {
        guard let url = urls[id] else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Applies the in-memory side of a folder rename or move: note URLs, the
    /// selected folder, and the sidebar tree all follow the directory.
    private func applyFolderRelocation(from sourcePath: String, to movedPath: String) {
        let oldFolderURL = repository.folderURL(for: sourcePath).standardizedFileURL
        let newFolderURL = repository.folderURL(for: movedPath).standardizedFileURL
        let oldPrefix = oldFolderURL.path + "/"
        let movedURLs = urls.compactMap { id, url -> (UUID, URL)? in
            let path = url.standardizedFileURL.path
            guard path.hasPrefix(oldPrefix) else { return nil }
            return (id, newFolderURL.appendingPathComponent(
                String(path.dropFirst(oldPrefix.count))
            ))
        }
        for (id, url) in movedURLs {
            urls[id] = url
        }

        if selectedFolder == sourcePath {
            selectedFolder = movedPath
        } else if selectedFolder.hasPrefix(sourcePath + "/") {
            selectedFolder = movedPath + selectedFolder.dropFirst(sourcePath.count)
        }
    }

    /// Creates a folder under `parent` and selects it, so the next new note
    /// lands inside. Returns the relative folder path.
    @discardableResult
    func createFolder(named name: String, in parent: String? = nil) -> String? {
        finishTextEditing()
        saveNow()
        do {
            let path = try repository.createFolder(named: name, in: parent ?? selectedFolder)
            selectedFolder = path
            refreshFolders()
            saveState = .saved(Date())
            return path
        } catch {
            saveState = .failed("Couldn’t create the folder: \(error.localizedDescription)")
            return nil
        }
    }

    func selectNote(_ id: UUID) {
        guard let document = cache[id] else { return }
        ensureTab(for: id)
        guard activeDocument?.id != id else { return }
        finishTextEditing()
        saveNow()
        if let summary = notes.first(where: { $0.id == id }) {
            selectedFolder = summary.folder
        }
        activeDocument = document
        clearSelection()
        pendingEditParagraphID = nil
        recordOpened(id)
        rebuildNotes()
    }

    /// Moves a note's file into another folder, preserving its contents.
    func moveNote(id: UUID, to folder: String) {
        finishTextEditing()
        saveNow()
        guard let document = cache[id],
              let sourceURL = urls[id],
              repository.folderPath(for: sourceURL) != folder else { return }
        do {
            let newURL = try repository.save(document, at: sourceURL, folder: folder)
            urls[id] = newURL
            cache[id] = document
            saveState = .saved(Date())
            if activeDocument?.id == id {
                selectedFolder = folder
            }
            rebuildNotes()
            refreshFolders()
        } catch {
            saveState = .failed("Couldn’t move the note: \(error.localizedDescription)")
        }
    }

    func renameActiveNote(_ newTitle: String) {
        finishTextEditing()
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? "Untitled" : trimmed
        guard var document = activeDocument else { return }
        // Clicking into the title and away again is not a rename. Only an
        // actual change should pin the title and stop it following prose.
        guard document.title != title else { return }
        autoTitleDocumentIDs.remove(document.id)
        checkpoint()
        document.title = title
        document.updatedAt = Date()
        activeDocument = document
        // Commit the rename right away so the note's file name follows now.
        saveNow()
    }

    func renameNote(id: UUID, title: String) {
        finishTextEditing()
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = trimmed.isEmpty ? "Untitled" : trimmed
        // Renaming a note in the background also pins its title, exactly like
        // renaming the open note.
        autoTitleDocumentIDs.remove(id)
        if activeDocument?.id == id {
            renameActiveNote(resolved)
        } else if var document = cache[id] {
            document.title = resolved
            document.updatedAt = Date()
            cache[id] = document
            if let oldURL = urls[id] {
                do {
                    urls[id] = try repository.save(document, at: oldURL)
                    dirtyDocumentIDs.remove(id)
                    saveState = .saved(Date())
                } catch {
                    dirtyDocumentIDs.insert(id)
                    saveState = .failed("Couldn’t rename the note: \(error.localizedDescription)")
                    scheduleSaveRetry()
                }
            }
            rebuildNotes()
        }
    }

    func duplicateNote(id: UUID) {
        finishTextEditing()
        saveNow()
        guard let source = cache[id] else { return }
        var copy = source
        copy.id = UUID()
        copy.title = source.title + " Copy"
        copy.createdAt = Date()
        copy.updatedAt = Date()
        var itemIDs: [UUID: UUID] = [:]
        for item in source.items {
            itemIDs[item.id] = UUID()
        }
        copy.items = source.items.map { item in
            var newItem = item
            newItem.id = itemIDs[item.id] ?? UUID()
            newItem.x += 28
            newItem.y += 28
            if var anchor = newItem.anchor {
                if let mapped = itemIDs[anchor.paragraphID] {
                    anchor.paragraphID = mapped
                    anchor.offsetY += 28
                    newItem.anchor = anchor
                } else {
                    newItem.anchor = nil
                }
            }
            return newItem
        }
        // Keep live chart/table bindings inside the duplicated note.
        for index in copy.items.indices {
            guard var chart = copy.items[index].chart,
                  let sourceID = chart.sourceTableID,
                  let mapped = itemIDs[sourceID] else { continue }
            chart.sourceTableID = mapped
            copy.items[index].kind = .chart(chart)
        }
        let sourceFolder = urls[id].map(repository.folderPath(for:)) ?? ""
        do {
            let url = try repository.save(copy, at: nil, folder: sourceFolder)
            cache[copy.id] = copy
            urls[copy.id] = url
            activeDocument = copy
            selectedFolder = sourceFolder
            clearSelection()
            pendingEditParagraphID = nil
            history.undo.removeAll()
            history.redo.removeAll()
            history.undoBytes = 0
            history.redoBytes = 0
            refreshHistoryAvailability()
            rebuildNotes()
            refreshFolders()
            saveState = .saved(Date())
        } catch {
            saveState = .failed(error.localizedDescription)
        }
    }

    func deleteNote(id: UUID) {
        finishTextEditing()
        let deletingActive = activeDocument?.id == id
        if !deletingActive { saveNow() }

        if let url = urls[id] {
            do {
                try repository.delete(at: url)
            } catch {
                saveState = .failed("Couldn’t delete the note: \(error.localizedDescription)")
                return
            }
        }
        urls[id] = nil
        cache[id] = nil
        dirtyDocumentIDs.remove(id)
        autoTitleDocumentIDs.remove(id)

        if deletingActive {
            let closedIndex = openTabIDs.firstIndex(of: id) ?? 0
            openTabIDs.removeAll { $0 == id }
            recentlyClosedTabs.removeAll { $0.id == id }
            activeDocument = nil
            let neighborID = openTabIDs.indices.contains(closedIndex)
                ? openTabIDs[closedIndex]
                : openTabIDs.last
            let remaining = notes.filter { $0.id != id }
            if let neighborID, let document = cache[neighborID] {
                selectedFolder = notes.first(where: { $0.id == neighborID })?.folder ?? selectedFolder
                activeDocument = document
            } else if let next = remaining.first, let document = cache[next.id] {
                selectedFolder = next.folder
                activeDocument = document
            } else {
                let blank = CanvasDocument.blank()
                cache[blank.id] = blank
                autoTitleDocumentIDs.insert(blank.id)
                activeDocument = blank
                selectedFolder = ""
                if let url = try? repository.save(blank, at: nil) {
                    urls[blank.id] = url
                }
            }
            clearSelection()
            pendingEditParagraphID = nil
            // The deleted note's history is gone; the neighbour's history was
            // restored by the activeDocument switch and must stay intact.
            forgetHistory(for: id)
        }
        rebuildNotes()
        refreshFolders()
    }

    // MARK: Saving

    private static let autosaveMaximumLatency: TimeInterval = 5
    private static let saveRetryInterval: TimeInterval = 5

    /// One save of one note, captured on the main actor so the background
    /// writer never reads mutable workspace state.
    private struct SaveRequest: Sendable {
        let id: UUID
        let document: CanvasDocument
        let url: URL?
        let folder: String
        let renameFile: Bool
    }

    private struct SaveOutcome: Sendable {
        struct Saved: Sendable {
            let id: UUID
            let document: CanvasDocument
            let previousURL: URL?
            let url: URL
            let versionWarning: String?
        }

        var saved: [Saved] = []
        var failure: String?
    }

    /// Serialises the background autosave and the synchronous flush. Both
    /// write the same files, so a manual save must wait for an in-flight
    /// autosave rather than race it.
    private final class SaveGate: @unchecked Sendable {
        private let lock = NSLock()

        func withLock<T>(_ body: () throws -> T) rethrows -> T {
            lock.lock()
            defer { lock.unlock() }
            return try body()
        }
    }

    private let saveGate = SaveGate()
    private var backgroundWriteTask: Task<SaveOutcome, Never>?
    private var backgroundApplyTask: Task<Void, Never>?

    func scheduleSave() {
        saveState = .saving
        pendingSaveTask?.cancel()
        pendingSaveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 550_000_000)
            guard !Task.isCancelled else { return }
            self?.saveInBackground()
        }
    }

    /// Starts an autosave on a background task. The workspace snapshots the
    /// dirty documents here, then the file writes, backups, and version
    /// snapshots run off the main actor. Edits made while the write is in
    /// flight stay dirty and are picked up by the next autosave.
    func saveInBackground() {
        pendingSaveTask?.cancel()
        pendingSaveTask = nil
        retrySaveTask?.cancel()
        retrySaveTask = nil
        cancelBackgroundSave()

        guard hasUnsavedChanges else {
            saveState = .saved(Date())
            return
        }

        var requests: [SaveRequest] = []
        if let document = activeDocument {
            updateSummary(for: document)
            requests.append(SaveRequest(
                id: document.id,
                document: document,
                url: urls[document.id],
                folder: urls[document.id].map(repository.folderPath(for:)) ?? "",
                renameFile: shouldRenameFile(for: document)
            ))
        }
        for id in dirtyDocumentIDs where id != activeDocument?.id {
            guard let document = cache[id] else { continue }
            requests.append(SaveRequest(
                id: id,
                document: document,
                url: urls[id],
                folder: urls[id].map(repository.folderPath(for:)) ?? "",
                renameFile: shouldRenameFile(for: document)
            ))
        }
        guard !requests.isEmpty else {
            saveState = .saved(Date())
            return
        }

        saveState = .saving
        let repository = repository
        let versionStore = versionStore
        let gate = saveGate
        let write = Task.detached(priority: .utility) { () -> SaveOutcome in
            var outcome = SaveOutcome()
            for request in requests {
                // A manual save cancels this task. Check again once the gate
                // is free so an older snapshot never overwrites the newer
                // flush that went first.
                guard !Task.isCancelled else { return outcome }
                do {
                    let url = try gate.withLock {
                        // The manual save cancels this task and then waits for
                        // the gate. Re-check inside the gate so a cancelled
                        // writer cannot slip its older snapshot in first.
                        if Task.isCancelled { throw CancellationError() }
                        return try repository.save(
                            request.document,
                            at: request.url,
                            folder: request.folder,
                            renameFile: request.renameFile
                        )
                    }
                    var warning: String?
                    do {
                        _ = try gate.withLock {
                            try versionStore.snapshot(request.document)
                        }
                    } catch {
                        warning = "Couldn’t save version history: \(error.localizedDescription)"
                    }
                    outcome.saved.append(SaveOutcome.Saved(
                        id: request.id,
                        document: request.document,
                        previousURL: request.url,
                        url: url,
                        versionWarning: warning
                    ))
                } catch is CancellationError {
                    return outcome
                } catch {
                    if outcome.failure == nil { outcome.failure = error.localizedDescription }
                }
            }
            return outcome
        }
        backgroundWriteTask = write
        backgroundApplyTask = Task { [weak self] in
            let outcome = await write.value
            guard !Task.isCancelled else { return }
            self?.applyBackgroundSave(outcome)
        }
    }

    /// Waits for the current background autosave (including its state update).
    /// Used by tests and by any caller that needs a known disk state.
    func waitForPendingBackgroundSave() async {
        _ = await backgroundWriteTask?.value
        await backgroundApplyTask?.value
    }

    private func cancelBackgroundSave() {
        backgroundWriteTask?.cancel()
        backgroundApplyTask?.cancel()
        backgroundWriteTask = nil
        backgroundApplyTask = nil
    }

    private func applyBackgroundSave(_ outcome: SaveOutcome) {
        backgroundWriteTask = nil
        backgroundApplyTask = nil
        for entry in outcome.saved {
            // Only clear the dirty flag when the file that was written still
            // matches memory. An edit made during the write must stay queued.
            let isCurrent = cache[entry.id] == entry.document
            if isCurrent {
                urls[entry.id] = entry.url
                dirtyDocumentIDs.remove(entry.id)
                forceFileRenameDocumentIDs.remove(entry.id)
            } else if urls[entry.id] == nil || urls[entry.id] == entry.previousURL {
                // The rename (or first write) is still the right file even if
                // newer text arrived while it was being written.
                urls[entry.id] = entry.url
            }
            if let warning = entry.versionWarning {
                folderWarning = warning
            }
        }
        if let failure = outcome.failure {
            saveState = .failed(failure)
            scheduleSaveRetry()
        } else if !outcome.saved.isEmpty {
            saveState = .saved(Date())
            lastSavedAt = Date()
            folderWarning = nil
        }
    }

    /// Captures a final snapshot before the process exits so the last editing
    /// session is recoverable even when it was shorter than the autosave
    /// snapshot interval.
    func flushForTermination() {
        finishTextEditing()
        saveNow()
        if let document = activeDocument {
            _ = try? saveGate.withLock {
                _ = try versionStore.snapshot(document, minimumInterval: 0)
            }
        }
    }

    func saveNow() {
        pendingSaveTask?.cancel()
        pendingSaveTask = nil
        retrySaveTask?.cancel()
        retrySaveTask = nil
        cancelBackgroundSave()
        // Tab switches and manual saves should not rewrite a clean file (or
        // report a failure for a folder that has nothing new to write).
        guard hasUnsavedChanges else {
            saveState = .saved(Date())
            return
        }

        var failure: Error?
        if let document = activeDocument {
            updateSummary(for: document)
            do {
                let url = try saveGate.withLock {
                    try repository.save(
                        document,
                        at: urls[document.id],
                        folder: urls[document.id].map(repository.folderPath(for:)) ?? "",
                        renameFile: shouldRenameFile(for: document)
                    )
                }
                urls[document.id] = url
                cache[document.id] = document
                dirtyDocumentIDs.remove(document.id)
                forceFileRenameDocumentIDs.remove(document.id)
                snapshotVersionIfNeeded(document)
            } catch {
                failure = error
            }
        }

        // A failed save used to be forgotten as soon as another tab was
        // selected. Flush every note that still has unwritten edits.
        let backgroundIDs = dirtyDocumentIDs.filter { $0 != activeDocument?.id }
        for id in backgroundIDs {
            guard let document = cache[id] else { continue }
            let url = urls[id]
            do {
                let newURL = try saveGate.withLock {
                    try repository.save(
                        document,
                        at: url,
                        folder: url.map(repository.folderPath(for:)) ?? "",
                        renameFile: shouldRenameFile(for: document)
                    )
                }
                urls[id] = newURL
                cache[id] = document
                updateSummary(for: document)
                dirtyDocumentIDs.remove(id)
                forceFileRenameDocumentIDs.remove(id)
                snapshotVersionIfNeeded(document)
            } catch {
                if failure == nil { failure = error }
            }
        }

        if let failure {
            saveState = .failed(failure.localizedDescription)
            scheduleSaveRetry()
        } else {
            saveState = .saved(Date())
            lastSavedAt = Date()
            folderWarning = nil
        }
    }

    private func shouldRenameFile(for document: CanvasDocument) -> Bool {
        if forceFileRenameDocumentIDs.contains(document.id) { return true }
        if !autoTitleDocumentIDs.contains(document.id) { return true }
        scheduleAutoTitleRename(for: document.id)
        return false
    }

    /// Once automatic titling pauses, commit the title to the file name.
    private func scheduleAutoTitleRename(for id: UUID) {
        autoTitleRenameTask?.cancel()
        autoTitleRenameTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled, let self else { return }
            guard self.autoTitleDocumentIDs.contains(id),
                  self.cache[id] != nil else { return }
            self.forceFileRenameDocumentIDs.insert(id)
            self.dirtyDocumentIDs.insert(id)
            self.saveNow()
        }
    }

    /// A permissions glitch or a full disk can clear on its own. Keep trying
    /// quietly so the note is not left only in memory after the error goes away.
    private func scheduleSaveRetry() {
        guard retrySaveTask == nil, !dirtyDocumentIDs.isEmpty else { return }
        retrySaveTask = Task { [weak self] in
            try? await Task.sleep(
                nanoseconds: UInt64(Self.saveRetryInterval * 1_000_000_000)
            )
            guard !Task.isCancelled else { return }
            self?.retrySaveTask = nil
            self?.saveNow()
        }
    }

    func revealNotesFolder() {
        repository.revealInFinder()
    }

    // MARK: Images

    private static let imageExtensions: Set<String> = Set(NotesRepository.imageExtensions)

    /// True when the pasteboard carries an image file or bitmap, so a paste
    /// that is meant for text can still reach the editor.
    func canPasteImage(from pasteboard: NSPasteboard) -> Bool {
        if pasteboard.data(forType: .png) != nil
            || pasteboard.data(forType: .tiff) != nil {
            return true
        }
        if let objects = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [NSURL] {
            return objects.contains {
                Self.imageExtensions.contains($0.pathExtension?.lowercased() ?? "")
            }
        }
        return false
    }

    /// Saves an image from the pasteboard and places it as a movable object.
    @discardableResult
    func pasteImage(from pasteboard: NSPasteboard, at point: CGPoint) -> UUID? {
        guard canPasteImage(from: pasteboard),
              let name = importPastedImage(from: pasteboard) else { return nil }
        return addImage(fileName: name, at: point)
    }

    /// Adds a floating image object. Text paragraphs wrap around its frame.
    @discardableResult
    func addImage(fileName: String, at point: CGPoint, maxWidth: Double = 320) -> UUID? {
        guard var document = activeDocument else { return nil }
        checkpoint()

        let image = repository.imageURL(named: fileName).flatMap(NSImage.init(contentsOf:))
        let naturalWidth = max(1, image?.size.width ?? 1)
        let naturalHeight = max(1, image?.size.height ?? 0.7)
        let ratio = naturalHeight / naturalWidth
        // Keep small images at their natural size instead of pixelating them
        // up to the default maximum.
        let preferredWidth = min(Double(naturalWidth), maxWidth)
        var width = min(max(120, preferredWidth), Double(layoutWidth))
        var height = width * ratio
        if height > 480 {
            height = 480
            width = height / max(0.05, ratio)
        }
        if height < 60 {
            height = 60
        }

        let x = max(16, min(point.x, layoutWidth - width - 16))
        let y = max(PageMetrics.contentTop, point.y)
        var item = CanvasItem(
            x: x,
            y: y,
            width: width,
            height: height,
            kind: .image(ImageData(fileName: fileName))
        )
        item.anchor = makeAnchor(forY: y, height: height, in: document.items)
        document.items.append(item)
        reflowParagraphs(in: &document)
        document.updatedAt = Date()
        activeDocument = document
        selectOnly(item.id)
        return item.id
    }

    func resizeImage(id: UUID, frame: CGRect) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              document.items[index].image != nil,
              !document.items[index].isLocked else { return }
        document.items[index].x = max(0, frame.minX)
        document.items[index].y = max(0, frame.minY)
        document.items[index].width = max(80, frame.width)
        document.items[index].height = max(60, frame.height)
        refreshAnchorOffset(at: index, in: &document)
        reflowParagraphs(in: &document)
        document.updatedAt = Date()
        activeDocument = document
    }

    /// Points an image object at a freshly saved file after Markup. The frame
    /// keeps its width and adopts the new aspect ratio, so a crop or rotation
    /// is reflected on the canvas immediately.
    func updateImage(id: UUID, fileName: String) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var image = document.items[index].image,
              !document.items[index].isLocked else { return }
        checkpoint()
        image.fileName = fileName
        document.items[index].kind = .image(image)
        if let url = repository.imageURL(named: fileName),
           let size = NSImage(contentsOf: url)?.size,
           size.width > 0, size.height > 0 {
            document.items[index].height = max(
                60,
                document.items[index].width * size.height / size.width
            )
        }
        refreshAnchorOffset(at: index, in: &document)
        reflowParagraphs(in: &document)
        document.updatedAt = Date()
        activeDocument = document
    }

    /// Saves the image currently on the pasteboard into the note's images
    /// folder and returns the name used in a `[[name]]` reference.
    func importPastedImage(from pasteboard: NSPasteboard) -> String? {
        var image: NSImage?

        // Prefer a copied image file over any preview bitmap the pasteboard
        // may carry alongside it.
        if let objects = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [NSURL] {
            for object in objects {
                let url = object as URL
                guard Self.imageExtensions.contains(url.pathExtension.lowercased()) else { continue }
                if let loaded = ImageCache.shared.image(at: url) {
                    image = loaded
                    break
                }
            }
        }
        if image == nil,
           let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) {
            image = NSImage(data: data)
        }

        guard let image, let data = Self.pngData(from: image) else { return nil }
        do {
            return try repository.storeImage(data)
        } catch {
            saveState = .failed("Couldn’t save the pasted image: \(error.localizedDescription)")
            return nil
        }
    }

    private static func pngData(from image: NSImage) -> Data? {
        var rect = NSRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
            return nil
        }
        let maxSide = 2560
        let largest = max(cgImage.width, cgImage.height)
        let source: CGImage
        if largest > maxSide {
            let scale = CGFloat(maxSide) / CGFloat(largest)
            let width = max(1, Int(CGFloat(cgImage.width) * scale))
            let height = max(1, Int(CGFloat(cgImage.height) * scale))
            guard let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            context.interpolationQuality = .high
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let downsampled = context.makeImage() else { return nil }
            source = downsampled
        } else {
            source = cgImage
        }
        let representation = NSBitmapImageRep(cgImage: source)
        return representation.representation(using: .png, properties: [:])
    }

    var repositoryPath: String {
        (folderURL.path as NSString).abbreviatingWithTildeInPath
    }

    // MARK: Undo and editing groups

    func checkpoint() {
        guard !isBootstrapping, let document = activeDocument, textEditingSnapshot == nil else { return }
        history.checkpoint(document)
        refreshHistoryAvailability()
    }

    /// Undo is capped by both entry count and approximate bytes so large notes
    /// cannot grow without bound during a long editing session.
    private func pushUndo(_ document: CanvasDocument) {
        history.pushUndo(document)
    }

    private func pushRedo(_ document: CanvasDocument) {
        history.pushRedo(document)
    }

    func beginTextEditing(id: UUID) {
        guard textEditingSnapshot == nil else { return }
        textEditingSnapshot = activeDocument
        editingParagraphID = id
        selectOnly(id)
    }

    func finishTextEditing() {
        guard let snapshot = textEditingSnapshot else { return }
        textEditingSnapshot = nil
        editingParagraphID = nil
        guard var document = activeDocument else { return }
        // Finishing an editing session is a natural point to commit an
        // automatic title to the file name.
        forceFileRenameDocumentIDs.insert(document.id)
        if textSignature(snapshot) != textSignature(document) {
            pushUndo(snapshot)
            history.redo.removeAll()
            history.redoBytes = 0
            refreshHistoryAvailability()
        }
        // Editing always settles back into the page's single prose flow.
        let before = document.items
        let remap = mergeProseRuns(in: &document)
        synchronizeTableCharts(in: &document)
        reflowParagraphs(in: &document)
        if let selected = selectedItemID, let anchor = remap[selected] {
            selectedItemID = anchor
        }
        if let pending = pendingEditParagraphID, let anchor = remap[pending] {
            pendingEditParagraphID = anchor
        }
        guard document.items != before else { return }
        document.updatedAt = Date()
        activeDocument = document
    }

    func undo() {
        guard !isEditingText,
              let current = activeDocument,
              let previous = history.takeUndo(current: current) else { return }
        restore(previous)
        refreshHistoryAvailability()
    }

    func redo() {
        guard !isEditingText,
              let current = activeDocument,
              let next = history.takeRedo(current: current) else { return }
        restore(next)
        refreshHistoryAvailability()
    }

    func deleteSelectedItem() {
        guard let id = selectedItemID else { return }
        deleteItem(id: id)
    }

    /// Arrow-key movement for a selected floating object. Paragraphs are laid
    /// out from the prose flow, so only canvas objects are nudged.
    func nudgeSelection(dx: Double, dy: Double) {
        guard dx != 0 || dy != 0, var document = activeDocument else { return }
        let ids = selectedItemIDs.isEmpty
            ? Set(selectedItemID.map { [$0] } ?? [])
            : selectedItemIDs
        let movable = document.items.indices.filter { index in
            ids.contains(document.items[index].id)
                && !document.items[index].isLocked
                && document.items[index].paragraph == nil
        }
        guard !movable.isEmpty else { return }
        checkpoint()
        for index in movable {
            translateItem(at: index, dx: dx, dy: dy, in: &document)
        }
        reflowParagraphs(in: &document)
        document.updatedAt = Date()
        activeDocument = document
    }

    /// Tab/Shift-Tab traversal over floating canvas objects. Paragraphs stay
    /// in the prose flow, so they are skipped; ink, charts, graphs, images, and
    /// text boxes are reachable without a mouse.
    func cycleCanvasSelection(forward: Bool = true) {
        guard let document = activeDocument else { return }
        let ordered = document.items
            .filter { $0.isFloating }
            .sorted { lhs, rhs in
                if abs(lhs.y - rhs.y) > 12 { return lhs.y < rhs.y }
                return lhs.x < rhs.x
            }
        guard !ordered.isEmpty else { return }
        let current = selectedItemID.flatMap { id in
            ordered.firstIndex(where: { $0.id == id })
        }
        let next: Int
        if let current {
            next = (current + (forward ? 1 : -1) + ordered.count) % ordered.count
        } else {
            next = forward ? 0 : ordered.count - 1
        }
        selectOnly(ordered[next].id)
    }

    /// Keyboard/accessibility resizing for a selected floating object. A
    /// negative delta shrinks; the minimum keeps the object visible.
    func resizeSelection(dx: Double, dy: Double) {
        guard dx != 0 || dy != 0, var document = activeDocument else { return }
        let ids = selectedItemIDs.isEmpty
            ? Set(selectedItemID.map { [$0] } ?? [])
            : selectedItemIDs
        let resizable = document.items.indices.filter { index in
            ids.contains(document.items[index].id)
                && !document.items[index].isLocked
                && document.items[index].isFloating
        }
        guard !resizable.isEmpty else { return }
        checkpoint()
        for index in resizable {
            document.items[index].width = max(60, document.items[index].width + dx)
            document.items[index].height = max(36, document.items[index].height + dy)
        }
        reflowParagraphs(in: &document)
        document.updatedAt = Date()
        activeDocument = document
    }

    /// Accessibility actions receive the focused item's ID rather than acting
    /// on whatever the mouse selection happened to be. Selecting first keeps
    /// the visible selection and the VoiceOver focus in step.
    func nudgeItem(id: UUID, dx: Double, dy: Double) {
        guard activeDocument?.item(id: id) != nil else { return }
        selectOnly(id)
        nudgeSelection(dx: dx, dy: dy)
    }

    func resizeItem(id: UUID, dx: Double, dy: Double) {
        guard activeDocument?.item(id: id) != nil else { return }
        selectOnly(id)
        resizeSelection(dx: dx, dy: dy)
    }

    func toggleLock(id: UUID) {
        guard let item = activeDocument?.item(id: id) else { return }
        setLocked(id: id, !item.isLocked)
    }

    func deleteSelectedItems() {
        var document = activeDocument
        let ids = selectedItemIDs.isEmpty
            ? Set(selectedItemID.map { [$0] } ?? [])
            : selectedItemIDs
        guard !ids.isEmpty, document != nil else { return }
        checkpoint()
        for id in ids {
            guard document?.item(id: id)?.isLocked != true else { continue }
            document?.items.removeAll { $0.id == id }
        }
        guard var document else { return }
        let remap = mergeProseRuns(in: &document)
        reflowParagraphs(in: &document)
        document.updatedAt = Date()
        activeDocument = document
        clearSelection()
        if let pending = pendingEditParagraphID, let anchor = remap[pending] {
            pendingEditParagraphID = anchor
        }
    }

    func groupSelection() {
        guard var document = activeDocument else { return }
        let ids = selectedItemIDs.isEmpty
            ? Set(selectedItemID.map { [$0] } ?? [])
            : selectedItemIDs
        guard ids.count > 1 else { return }
        checkpoint()
        let group = UUID()
        for index in document.items.indices where ids.contains(document.items[index].id) {
            document.items[index].groupID = group
        }
        document.updatedAt = Date()
        activeDocument = document
    }

    func ungroupSelection() {
        guard var document = activeDocument else { return }
        let ids = selectedItemIDs.isEmpty
            ? Set(selectedItemID.map { [$0] } ?? [])
            : selectedItemIDs
        guard !ids.isEmpty else { return }
        checkpoint()
        for index in document.items.indices where ids.contains(document.items[index].id) {
            document.items[index].groupID = nil
        }
        document.updatedAt = Date()
        activeDocument = document
    }

    func setLocked(id: UUID, _ locked: Bool) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }) else { return }
        checkpoint()
        document.items[index].locked = locked
        document.updatedAt = Date()
        activeDocument = document
    }

    func toggleLockSelection() {
        guard let id = selectedItemID,
              let item = activeDocument?.item(id: id) else { return }
        setLocked(id: id, !item.isLocked)
    }

    func setLayer(id: UUID, layer: Int) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }) else { return }
        checkpoint()
        document.items[index].layer = max(-20, min(20, layer))
        document.updatedAt = Date()
        activeDocument = document
    }

    func bringSelectionForward() {
        guard let item = selectedItem else { return }
        setLayer(id: item.id, layer: item.resolvedLayer + 1)
    }

    func sendSelectionBackward() {
        guard let item = selectedItem else { return }
        setLayer(id: item.id, layer: item.resolvedLayer - 1)
    }

    func alignSelection(_ edge: AlignmentEdge) {
        guard var document = activeDocument else { return }
        let items = selectedItems.filter { !$0.isLocked }
        guard items.count > 1 else { return }
        let minX = items.map(\.x).min() ?? 0
        let maxX = items.map(\.maxX).max() ?? 0
        let minY = items.map(\.y).min() ?? 0
        let maxY = items.map(\.maxY).max() ?? 0
        checkpoint()
        for item in items {
            guard let index = document.items.firstIndex(where: { $0.id == item.id }) else { continue }
            var dx = 0.0
            var dy = 0.0
            switch edge {
            case .left: dx = minX - item.x
            case .horizontalCenter: dx = (minX + maxX) / 2 - (item.x + item.width / 2)
            case .right: dx = maxX - item.maxX
            case .top: dy = minY - item.y
            case .verticalMiddle: dy = (minY + maxY) / 2 - (item.y + item.height / 2)
            case .bottom: dy = maxY - item.maxY
            }
            translateItem(at: index, dx: dx, dy: dy, in: &document)
        }
        reflowParagraphs(in: &document)
        document.updatedAt = Date()
        activeDocument = document
    }

    func distributeSelection(horizontal: Bool) {
        guard var document = activeDocument else { return }
        let items = selectedItems.filter { !$0.isLocked }
        guard items.count > 2 else { return }
        checkpoint()
        let ordered = items.sorted { horizontal ? $0.x < $1.x : $0.y < $1.y }
        let start = horizontal ? (ordered.first?.x ?? 0) : (ordered.first?.y ?? 0)
        let end = horizontal ? (ordered.last?.maxX ?? 0) : (ordered.last?.maxY ?? 0)
        let totalSize = ordered.reduce(0) { $0 + (horizontal ? $1.width : $1.height) }
        let gap = (end - start - totalSize) / Double(ordered.count - 1)
        var cursor = start
        for item in ordered {
            guard let index = document.items.firstIndex(where: { $0.id == item.id }) else { continue }
            let dx = horizontal ? cursor - item.x : 0
            let dy = horizontal ? 0 : cursor - item.y
            translateItem(at: index, dx: dx, dy: dy, in: &document)
            cursor += (horizontal ? item.width : item.height) + gap
        }
        reflowParagraphs(in: &document)
        document.updatedAt = Date()
        activeDocument = document
    }

    private func translateItem(at index: Int, dx: Double, dy: Double, in document: inout CanvasDocument) {
        document.items[index].x += dx
        document.items[index].y += dy
        if var drawing = document.items[index].drawing {
            drawing = drawing.translated(by: Vec2(dx, dy))
            document.items[index].kind = .drawing(drawing)
            let bounds = drawing.bounds
            document.items[index].x = bounds.minX
            document.items[index].y = bounds.minY
            document.items[index].width = bounds.width
            document.items[index].height = bounds.height
        }
        if var anchor = document.items[index].anchor {
            anchor.offsetY += dy
            document.items[index].anchor = anchor
        }
    }

    private func restore(_ document: CanvasDocument) {
        var normalized = document
        mergeProseRuns(in: &normalized)
        reflowParagraphs(in: &normalized)
        activeDocument = normalized
        pruneSelection(in: normalized)
        refreshNotesPreservingOrder()
        historyRevision += 1
        scheduleSave()
    }

    private func textSignature(_ document: CanvasDocument) -> String {
        var parts = [document.title]
        for item in document.items {
            if let paragraph = item.paragraph {
                parts.append(item.id.uuidString)
                parts.append(paragraph.markdown)
            }
            if let chart = item.chart {
                parts.append(item.id.uuidString)
                parts.append(chart.title)
            }
        }
        return parts.joined(separator: "\u{1F}")
    }

    private func refreshHistoryAvailability() {
        canUndo = history.canUndo
        canRedo = history.canRedo
    }

    // MARK: Document mutations

    func updateParagraphMarkdown(id: UUID, markdown: String) {
        guard var document = activeDocument else { return }
        guard let index = document.items.firstIndex(where: { $0.id == id }),
              var paragraph = document.items[index].paragraph,
              paragraph.markdown != markdown else { return }

        // Cell edits inside a table do not change its fixed row height. Avoid
        // re-measuring every paragraph on each keystroke and refit once when
        // text editing ends. Structural changes still reflow immediately.
        // Ordinary prose has no pipe, so skip the table normalization pass.
        let touchesTable = paragraph.markdown.contains("|") || markdown.contains("|")
        let keepsTableHeight = touchesTable
            && MarkdownTable.hasSameTableShape(paragraph.markdown, markdown)

        paragraph.markdown = markdown
        document.items[index].kind = .paragraph(paragraph)
        if !keepsTableHeight {
            reflowParagraphs(in: &document)
        }
        synchronizeTableCharts(in: &document)
        document.updatedAt = Date()
        if autoTitleDocumentIDs.contains(document.id) {
            document.title = document.suggestedTitle() ?? "Untitled"
        }
        activeDocument = document
    }

    /// The native editor identifies images as `![[name]]` embeds. Older notes
    /// used the bare `[[name]]` form, so normalize those references as editing
    /// starts; the preview renderer still accepts both.
    func migrateImageReferences(id: UUID) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var paragraph = document.items[index].paragraph else { return }
        let lines = paragraph.markdown.components(separatedBy: "\n")
        var changed = false
        let migrated = lines.map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("[["),
                  trimmed.hasSuffix("]]"),
                  !trimmed.hasPrefix("![[") else { return line }
            let content = String(trimmed.dropFirst(2).dropLast(2))
            let target = content
                .split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)[0]
                .split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
                .trimmingCharacters(in: .whitespaces)
            // A standalone `[[Note]]` is a link, not a legacy image. Only
            // migrate references that actually resolve to an image file.
            guard isImageAttachment(named: target) else { return line }
            changed = true
            let leading = String(line.prefix { $0 == " " || $0 == "\t" })
            let trailing = String(line.reversed().prefix { $0 == " " || $0 == "\t" }.reversed())
            return leading + "!" + trimmed + trailing
        }
        guard changed else { return }
        paragraph.markdown = migrated.joined(separator: "\n")
        document.items[index].kind = .paragraph(paragraph)
        reflowParagraphs(in: &document)
        document.updatedAt = Date()
        activeDocument = document
    }

    private func isImageAttachment(named target: String) -> Bool {
        guard !target.isEmpty,
              !target.hasPrefix("http://"),
              !target.hasPrefix("https://") else { return false }
        let ext = (target as NSString).pathExtension.lowercased()
        if !ext.isEmpty {
            return Self.imageExtensions.contains(ext)
        }
        if target.contains("/") || target.hasPrefix("~") {
            let path = (target as NSString).expandingTildeInPath
            return NSImage(contentsOfFile: path) != nil
        }
        let images = folderURL.appendingPathComponent("images", isDirectory: true)
        for extensionName in Self.imageExtensions {
            let candidate = images
                .appendingPathComponent(target)
                .appendingPathExtension(extensionName)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return true
            }
        }
        return false
    }

    func setParagraphFontSize(id: UUID, size: Double) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var paragraph = document.items[index].paragraph else { return }
        let clamped = min(32, max(11, size))
        guard abs(paragraph.fontSize - clamped) > 0.01 else { return }
        checkpoint()
        paragraph.fontSize = clamped
        document.items[index].kind = .paragraph(paragraph)
        reflowParagraphs(in: &document)
        document.updatedAt = Date()
        activeDocument = document
    }

    /// Text runs flow downward in one full-width block. Standalone tables are
    /// their own block; floating objects feed the text layout instead of
    /// changing the column width. Anchored objects are repositioned from their
    /// paragraph on every pass so text changes above them carry them along.
    private func reflowParagraphs(in document: inout CanvasDocument) {
        normalizeAnchors(in: &document)
        let indices = document.items.indices
            .filter { document.items[$0].paragraph != nil }
            .sorted { lhs, rhs in
                let left = document.items[lhs].y
                let right = document.items[rhs].y
                if abs(left - right) > 0.001 { return left < right }
                return lhs < rhs
            }
        guard !indices.isEmpty else { return }
        let topY = max(PageMetrics.contentTop, indices.map { document.items[$0].y }.min() ?? 0)
        // A second pass settles cases where moving an anchored object changes
        // the wrapping of a paragraph that was measured earlier in the pass.
        let hasAnchors = document.items.contains { $0.anchor != nil }
        let passes = hasAnchors ? 2 : 1
        for _ in 0..<passes {
            var nextY = topY
            // Floats hold their frames while a pass measures prose, so collect
            // them once. Scanning every item per paragraph made a reflow
            // quadratic in the number of items.
            let wrapFrames = Self.floatFrames(in: document)
            // Anchored objects are grouped by their paragraph once per pass
            // instead of rescanning every item for every paragraph.
            let anchored = hasAnchors ? anchoredIndicesByParagraph(in: document) : [:]
            for (offset, index) in indices.enumerated() {
                guard let paragraph = document.items[index].paragraph else { continue }
                // Prose never moves freely: every pass refits it to the
                // canvas column so the text keeps filling the window. Write
                // only values that actually move; rewriting all three for
                // every paragraph copied the whole item array per keystroke.
                let columnX = Double(layoutMargin)
                let columnWidth = Double(layoutWidth)
                let rowY = offset == 0 ? topY : nextY
                if document.items[index].x != columnX {
                    document.items[index].x = columnX
                }
                if document.items[index].width != columnWidth {
                    document.items[index].width = columnWidth
                }
                if document.items[index].y != rowY {
                    document.items[index].y = rowY
                }
                positionAnchoredItems(
                    anchored[document.items[index].id] ?? [],
                    at: document.items[index].y,
                    in: &document
                )
                let obstacles = Self.wrapObstacles(
                    for: document.items[index],
                    candidates: wrapFrames
                )
                let height = ParagraphMetrics.boxHeight(
                    markdown: paragraph.markdown,
                    width: layoutWidth,
                    fontSize: paragraph.fontSize,
                    noteFolder: folderURL,
                    obstacles: obstacles
                )
                if abs(document.items[index].height - height) > 0.01 {
                    document.items[index].height = height
                }
                nextY = document.items[index].y + height + ParagraphMetrics.paragraphSpacing
            }
        }
    }

    private func nearestParagraph(
        toY y: Double,
        height: Double,
        in items: [CanvasItem]
    ) -> CanvasItem? {
        let paragraphs = items.filter { $0.paragraph != nil }
        guard !paragraphs.isEmpty else { return nil }
        let overlapping = paragraphs.filter { $0.y <= y + height && $0.maxY >= y }
        if let best = overlapping.min(by: { abs($0.y - y) < abs($1.y - y) }) {
            return best
        }
        if let above = paragraphs.filter({ $0.y <= y + 1 }).max(by: { $0.y < $1.y }) {
            return above
        }
        return paragraphs.min(by: { $0.y < $1.y })
    }

    private func makeAnchor(
        forY y: Double,
        height: Double,
        in items: [CanvasItem]
    ) -> CanvasAnchor? {
        guard let paragraph = nearestParagraph(toY: y, height: height, in: items) else { return nil }
        return CanvasAnchor(paragraphID: paragraph.id, offsetY: y - paragraph.y)
    }

    /// Anchored objects grouped by the paragraph they follow, so a reflow pass
    /// positions each one from its own group instead of a full scan.
    private func anchoredIndicesByParagraph(in document: CanvasDocument) -> [UUID: [Int]] {
        var grouped: [UUID: [Int]] = [:]
        for index in document.items.indices {
            guard let anchor = document.items[index].anchor else { continue }
            grouped[anchor.paragraphID, default: []].append(index)
        }
        return grouped
    }

    private func positionAnchoredItems(
        _ indices: [Int],
        at paragraphY: Double,
        in document: inout CanvasDocument
    ) {
        for index in indices {
            guard let anchor = document.items[index].anchor else { continue }
            let y = paragraphY + anchor.offsetY
            if document.items[index].y != y {
                document.items[index].y = y
            }
        }
    }

    private func normalizeAnchors(in document: inout CanvasDocument) {
        guard document.items.contains(where: { $0.anchor != nil }) else { return }
        let paragraphIDs = Set(document.items.filter { $0.paragraph != nil }.map(\.id))
        for index in document.items.indices {
            guard var anchor = document.items[index].anchor else { continue }
            guard document.items[index].canAnchor,
                  paragraphIDs.contains(anchor.paragraphID) else {
                document.items[index].anchor = nil
                continue
            }
            if !anchor.offsetY.isFinite {
                anchor.offsetY = 0
            }
            document.items[index].anchor = anchor
        }
    }

    private func refreshAnchorOffset(at index: Int, in document: inout CanvasDocument) {
        guard var anchor = document.items[index].anchor else { return }
        guard let paragraph = document.items.first(where: {
            $0.id == anchor.paragraphID && $0.paragraph != nil
        }) else {
            document.items[index].anchor = nil
            return
        }
        anchor.offsetY = document.items[index].y - paragraph.y
        document.items[index].anchor = anchor
    }

    /// Separate prose paragraphs are a storage detail. Fold consecutive prose
    /// items into one text block so the page measures, wraps, and edits them as
    /// one continuous passage. A standalone table is a block of its own and
    /// keeps the text on either side in separate runs.
    @discardableResult
    private func mergeProseRuns(in document: inout CanvasDocument) -> [UUID: UUID] {
        let ordered = document.items.indices
            .filter { document.items[$0].paragraph != nil }
            .sorted { lhs, rhs in
                let left = document.items[lhs].y
                let right = document.items[rhs].y
                if abs(left - right) > 0.001 { return left < right }
                return lhs < rhs
            }
        guard ordered.count > 1 else { return [:] }

        var groups: [[Int]] = []
        for index in ordered {
            let fontSize = document.items[index].paragraph?.fontSize
            if isStandaloneTable(document.items[index]) {
                groups.append([index])
            } else if let last = groups.last,
                      !(last.count == 1 && isStandaloneTable(document.items[last[0]])),
                      let previousFont = document.items[last.last!].paragraph?.fontSize,
                      let fontSize,
                      abs(previousFont - fontSize) < 0.01 {
                groups[groups.count - 1].append(index)
            } else {
                groups.append([index])
            }
        }

        var remap: [UUID: UUID] = [:]
        var removed: Set<UUID> = []
        for group in groups where group.count > 1 {
            let anchorIndex = group[0]
            let anchorID = document.items[anchorIndex].id
            guard var paragraph = document.items[anchorIndex].paragraph else { continue }
            paragraph.markdown = group
                .map { document.items[$0].paragraph?.markdown ?? "" }
                .map { $0.trimmingCharacters(in: .newlines) }
                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .joined(separator: "\n\n")
            document.items[anchorIndex].kind = .paragraph(paragraph)
            for index in group.dropFirst() {
                remap[document.items[index].id] = anchorID
                removed.insert(document.items[index].id)
            }
        }
        guard !removed.isEmpty else { return remap }
        for index in document.items.indices {
            guard var anchor = document.items[index].anchor,
                  let mapped = remap[anchor.paragraphID] else { continue }
            anchor.paragraphID = mapped
            document.items[index].anchor = anchor
        }
        document.items.removeAll { removed.contains($0.id) }
        return remap
    }

    private func isStandaloneTable(_ item: CanvasItem) -> Bool {
        guard let markdown = item.paragraph?.markdown,
              markdown.first(where: { !$0.isWhitespace }) == "|" else { return false }
        return MarkdownTable.parse(markdown) != nil
    }

    /// Cached float frames for prose wrapping. A publish re-evaluates every
    /// paragraph view, and each one asks for obstacles; without the cache that
    /// is a scan of every item per paragraph, per keystroke.
    private var cachedFloatFrames: (documentID: UUID, revision: Int, frames: [CGRect])?
    private var floatFrameRevision = 0

    private func invalidateFloatFrameCache() {
        cachedFloatFrames = nil
        floatFrameRevision &+= 1
    }

    private func floatsForWrapping(in document: CanvasDocument) -> [CGRect] {
        if let cached = cachedFloatFrames,
           cached.documentID == document.id,
           cached.revision == floatFrameRevision {
            return cached.frames
        }
        let frames = Self.floatFrames(in: document)
        cachedFloatFrames = (document.id, floatFrameRevision, frames)
        return frames
    }

    func wrapObstacles(for item: CanvasItem) -> [CGRect] {
        guard let document = activeDocument else { return [] }
        return Self.wrapObstacles(for: item, candidates: floatsForWrapping(in: document))
    }

    /// The markdown offset for a click in a paragraph preview. The preview and
    /// the live editor use different text engines, so their line spacing does
    /// not line up; map the click to the preview's block and character, then to
    /// the same position in the markdown that the editor edits.
    func textCaretOffset(for item: CanvasItem, at point: CGPoint) -> Int? {
        guard let paragraph = item.paragraph else { return nil }
        let layout = MarkdownLayoutCache.shared.layout(
            markdown: paragraph.markdown,
            width: ParagraphMetrics.contentWidth(for: item.width),
            fontSize: paragraph.fontSize,
            noteFolder: folderURL,
            obstacles: wrapObstacles(for: item)
        )
        let source = paragraph.markdown as NSString
        let contentPoint = CGPoint(
            x: point.x - ParagraphMetrics.horizontalPadding,
            y: point.y - ParagraphMetrics.verticalPadding
        )

        var top: CGFloat = 0
        var hitTop: CGFloat = 0
        var cursor = 0
        for block in layout.blocks {
            let blockRange = sourceRange(of: block.block, in: source, from: cursor)
            let blockBottom = top + block.height
            let clicked = contentPoint.y >= hitTop && contentPoint.y < blockBottom
            if clicked {
                guard let blockRange else { return min(cursor, source.length) }
                var displayIndex = 0
                if isProse(block.block), let attributed = block.attributed {
                    displayIndex = displayCharacterIndex(
                        attributed: attributed,
                        point: CGPoint(
                            x: min(max(0, contentPoint.x), block.textWidth),
                            y: min(max(0, contentPoint.y - top), block.height)
                        ),
                        width: block.textWidth,
                        exclusionPaths: block.exclusionPaths
                    )
                }
                return caretOffset(
                    in: block.block,
                    blockRange: blockRange,
                    displayIndex: displayIndex,
                    attributed: block.attributed,
                    source: source
                )
            }
            if let blockRange {
                cursor = blockRange.upperBound
            }
            hitTop = blockBottom
            top = blockBottom + block.spacingAfter
        }
        return nil
    }

    /// The table under a click in a mixed prose block, if there is one. The
    /// editor presents this through the cell grid rather than exposing pipe
    /// syntax in the prose editor.
    func tableEditTarget(for item: CanvasItem, at point: CGPoint) -> TableEditTarget? {
        guard let paragraph = item.paragraph else { return nil }
        let width = ParagraphMetrics.contentWidth(for: item.width)
        let layout = MarkdownLayoutCache.shared.layout(
            markdown: paragraph.markdown,
            width: width,
            fontSize: paragraph.fontSize,
            noteFolder: folderURL,
            obstacles: wrapObstacles(for: item)
        )
        let contentPoint = CGPoint(
            x: point.x - ParagraphMetrics.horizontalPadding,
            y: point.y - ParagraphMetrics.verticalPadding
        )
        var top: CGFloat = 0
        var hitTop: CGFloat = 0
        var tableOrdinal = 0
        for block in layout.blocks {
            let bottom = top + block.height
            if contentPoint.y >= hitTop, contentPoint.y < bottom {
                guard contentPoint.x >= 0, contentPoint.x <= block.textWidth,
                      case .table(let headers, _, let rows) = block.block else {
                    return nil
                }
                let ranges = tableRanges(in: paragraph.markdown)
                guard ranges.indices.contains(tableOrdinal) else { return nil }
                let source = (paragraph.markdown as NSString).substring(with: ranges[tableOrdinal])
                // Cell text can be rewritten by the renderer (for example a
                // reference link expands to an inline link), so compare the
                // table's shape rather than its exact cell strings.
                guard let table = MarkdownTable.parse(source),
                      table.columnCount == headers.count,
                      table.rows.count == rows.count else { return nil }
                let tableWidth = block.textWidth
                let headerHeight = MarkdownTableMetrics.rowHeight(
                    headers,
                    width: tableWidth,
                    columns: headers.count,
                    fontSize: 10.5
                )
                var relativeY = max(0, contentPoint.y - top)
                var row = -1
                if relativeY >= headerHeight {
                    relativeY -= headerHeight
                    var resolvedRow: Int?
                    for rowIndex in rows.indices {
                        let height = MarkdownTableMetrics.rowHeight(
                            rows[rowIndex],
                            width: tableWidth,
                            columns: headers.count,
                            fontSize: 11.5
                        )
                        if relativeY < height {
                            resolvedRow = rowIndex
                            break
                        }
                        relativeY -= height
                    }
                    row = resolvedRow ?? max(0, rows.count - 1)
                }
                let columnWidth = block.textWidth / CGFloat(max(1, headers.count))
                let column = min(headers.count - 1, max(0, Int(contentPoint.x / columnWidth)))
                return TableEditTarget(
                    range: ranges[tableOrdinal],
                    markdown: source,
                    row: row,
                    column: column
                )
            }
            if case .table = block.block { tableOrdinal += 1 }
            hitTop = bottom
            top = bottom + block.spacingAfter
        }
        return nil
    }

    func replaceTable(in itemID: UUID, range: NSRange, with markdown: String) {
        guard let item = activeDocument?.item(id: itemID),
              let paragraph = item.paragraph,
              NSMaxRange(range) <= (paragraph.markdown as NSString).length else { return }
        let updated = (paragraph.markdown as NSString).replacingCharacters(in: range, with: markdown)
        guard updated != paragraph.markdown else { return }
        checkpoint()
        updateParagraphMarkdown(id: itemID, markdown: updated)
    }

    /// Ranges of standalone tables inside a larger prose block, in reading
    /// order. Fenced code is ignored so a `|` example cannot be mistaken for a
    /// live table.
    private func tableRanges(in markdown: String) -> [NSRange] {
        let lines = markdown.components(separatedBy: "\n")
        guard lines.count >= 2 else { return [] }
        var starts = [0]
        for line in lines.dropLast() {
            starts.append(starts[starts.count - 1] + (line as NSString).length + 1)
        }
        var ranges: [NSRange] = []
        var inFence = false
        var index = 0
        while index + 1 < lines.count {
            let first = lines[index].trimmingCharacters(in: .whitespaces)
            if first.hasPrefix("```") || first.hasPrefix("~~~") {
                inFence.toggle()
                index += 1
                continue
            }
            if inFence {
                index += 1
                continue
            }
            let separator = lines[index + 1].trimmingCharacters(in: .whitespaces)
            let looksLikeTable = first.contains("|")
                && separator.contains("-")
                && separator.allSatisfy { "|-: \t".contains($0) }
            guard looksLikeTable else {
                index += 1
                continue
            }
            var end = index + 2
            while end < lines.count {
                let row = lines[end].trimmingCharacters(in: .whitespaces)
                guard !row.isEmpty, row.contains("|") else { break }
                end += 1
            }
            let range = NSRange(
                location: starts[index],
                length: starts[end - 1] + (lines[end - 1] as NSString).length - starts[index]
            )
            if MarkdownTable.parse((markdown as NSString).substring(with: range)) != nil {
                ranges.append(range)
                index = end
            } else {
                index += 1
            }
        }
        return ranges
    }

    /// Handles a click on the read-only preview. Checkbox clicks toggle tasks;
    /// link clicks open the destination. Other clicks fall through to editing.
    func handlePreviewInteraction(for item: CanvasItem, at point: CGPoint) -> Bool {
        guard let paragraph = item.paragraph else { return false }
        let layout = MarkdownLayoutCache.shared.layout(
            markdown: paragraph.markdown,
            width: ParagraphMetrics.contentWidth(for: item.width),
            fontSize: paragraph.fontSize,
            noteFolder: folderURL,
            obstacles: wrapObstacles(for: item)
        )
        let contentPoint = CGPoint(
            x: point.x - ParagraphMetrics.horizontalPadding,
            y: point.y - ParagraphMetrics.verticalPadding
        )
        var top: CGFloat = 0
        var hitTop: CGFloat = 0
        var taskOffset = 0
        for block in layout.blocks {
            // `togglingTask` numbers tasks across the whole paragraph, so count
            // the checkboxes rendered by the blocks before this one.
            let offsetBeforeBlock = taskOffset
            defer { taskOffset += renderedTaskCount(in: block.block) }
            let bottom = top + block.height
            guard contentPoint.y >= hitTop, contentPoint.y < bottom else {
                hitTop = bottom
                top = bottom + block.spacingAfter
                continue
            }
            let local = CGPoint(
                x: min(max(0, contentPoint.x), block.textWidth),
                y: min(max(0, contentPoint.y - top), block.height)
            )
            if case .code(_, let content) = block.block,
               contentPoint.y - top <= 24,
               contentPoint.x >= block.textWidth - 10 {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(content, forType: .string)
                return true
            }
            let taskItems: [MarkdownListItem]
            switch block.block {
            case .bulletList(let items), .orderedList(let items): taskItems = items
            default: taskItems = []
            }
            if taskItems.contains(where: { $0.checked != nil }),
               let attributed = block.attributed {
                let displayIndex = displayCharacterIndex(
                    attributed: attributed,
                    point: local,
                    width: block.textWidth,
                    exclusionPaths: block.exclusionPaths
                )
                let displayText = attributed.string as NSString
                guard displayText.length > 0 else { return false }
                let characterIndex = min(displayIndex, displayText.length - 1)
                let lineRange = displayText.lineRange(
                    for: NSRange(location: characterIndex, length: 0)
                )
                let lineText = displayText.substring(with: lineRange) as NSString
                var checkboxOffset: Int?
                for marker in ["☐", "☑"] {
                    let range = lineText.range(of: marker)
                    if range.location != NSNotFound {
                        checkboxOffset = range.location
                        break
                    }
                }
                guard let checkboxOffset,
                      abs(characterIndex - (lineRange.location + checkboxOffset)) <= 1 else {
                    return false
                }
                // Count rendered checkbox rows rather than list items: a
                // wrapped item occupies more than one display line, so the
                // old line-to-item mapping toggled the wrong task.
                let beforeLine = displayText.substring(to: lineRange.location) as NSString
                let localIndex = ["☐", "☑"].reduce(0) { count, marker in
                    count + occurrences(of: marker, in: beforeLine)
                }
                if let updated = MarkdownParser.togglingTask(
                    in: paragraph.markdown,
                    taskIndex: offsetBeforeBlock + localIndex
                ) {
                    updateParagraphMarkdown(id: item.id, markdown: updated)
                    return true
                }
            }
            break
        }
        guard let offset = textCaretOffset(for: item, at: point) else { return false }
        return openLink(in: paragraph.markdown, at: offset)
    }

    private func renderedTaskCount(in block: MarkdownBlock) -> Int {
        switch block {
        case .bulletList(let items), .orderedList(let items):
            return items.filter { $0.checked != nil }.count
        default:
            return 0
        }
    }

    private func occurrences(of marker: String, in text: NSString) -> Int {
        guard text.length > 0 else { return 0 }
        var count = 0
        var searchRange = NSRange(location: 0, length: text.length)
        while searchRange.length > 0 {
            let found = text.range(of: marker, options: [], range: searchRange)
            guard found.location != NSNotFound else { break }
            count += 1
            let next = NSMaxRange(found)
            searchRange = NSRange(location: next, length: text.length - next)
        }
        return count
    }

    /// SwiftUI text links route here too, so attributed Markdown cannot
    /// bypass the same scheme checks used by canvas clicks.
    @discardableResult
    func openExternalURL(_ url: URL) -> Bool {
        if URLPolicy.openWeb(url) { return true }
        if url.isFileURL, URLPolicy.openAsset(url, notesFolder: folderURL) { return true }
        showNotice("This link can’t be opened safely from a note.")
        return false
    }

    private func openLink(in markdown: String, at offset: Int) -> Bool {
        let source = markdown as NSString
        let range = NSRange(location: 0, length: source.length)
        let patterns = [
            "!?\\[\\[([^\\]|]+)(?:\\|([^\\]]+))?\\]\\]",
            "\\[(?:[^\\]]*)\\]\\(([^)]+)\\)",
            "<((?:https?|mailto|file):[^>]+)>",
            "((?:https?|mailto)://?[^\\s<>\"']+)",
            "\\[\\^([^\\]]+)\\]",
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: markdown, range: range) {
                let matchRange = match.range
                guard offset >= matchRange.location,
                      offset <= matchRange.location + matchRange.length else { continue }
                guard match.numberOfRanges > 1,
                      let destinationRange = Range(match.range(at: 1), in: markdown) else { continue }
                let rawDestination = String(markdown[destinationRange])
                    .trimmingCharacters(in: .whitespacesAndNewlines)

                if pattern.hasPrefix("!?") {
                    let targetParts = rawDestination.components(separatedBy: "#")
                    let target = targetParts.first?
                        .trimmingCharacters(in: .whitespaces) ?? rawDestination
                    // Resolve an exact note title before applying any file
                    // extension heuristic: “Release 1.2” is a note, not a
                    // media file with extension “2”.
                    if let id = noteID(matching: target) {
                        selectNote(id)
                        focusFragment(targetParts.count > 1 ? targetParts[1] : nil, in: id)
                        return true
                    }
                    continue
                }

                if pattern.hasPrefix("\\[\\^") {
                    if let id = activeDocument?.id {
                        focusFootnote(rawDestination, in: id)
                        return true
                    }
                    continue
                }

                var destination = rawDestination
                if destination.hasPrefix("<"), destination.hasSuffix(">") {
                    destination = String(destination.dropFirst().dropLast())
                }
                // Markdown destinations may carry a quoted title.
                if let titleStart = destination.range(
                    of: #"\s+["']"#,
                    options: .regularExpression
                ) {
                    destination = String(destination[..<titleStart.lowerBound])
                }
                if let url = URL(string: destination) {
                    if URLPolicy.openWeb(url) { return true }
                    if url.isFileURL, URLPolicy.openAsset(url, notesFolder: folderURL) {
                        return true
                    }
                    showNotice("This link can’t be opened safely from a note.")
                    return true
                }
            }
        }
        return false
    }

    /// Moves the editor caret to a heading or block reference in another note.
    /// Jumps to a heading by paragraph and source offset, so duplicate heading
    /// titles remain individually addressable from the outline.
    func focusHeading(itemID: UUID, sourceOffset: Int) {
        guard let document = activeDocument,
              let markdown = document.item(id: itemID)?.paragraph?.markdown else { return }
        let length = (markdown as NSString).length
        guard sourceOffset >= 0, sourceOffset <= length else { return }
        pendingEditParagraphID = itemID
        pendingEditCaretOffset = sourceOffset
        pendingEditCaretParagraphID = itemID
    }

    private func focusFragment(_ fragment: String?, in documentID: UUID) {
        guard let fragment = fragment?.trimmingCharacters(in: .whitespacesAndNewlines),
              !fragment.isEmpty,
              let document = cache[documentID] else { return }
        for item in document.paragraphs {
            guard let markdown = item.paragraph?.markdown else { continue }
            if fragment.hasPrefix("^") {
                let blockID = String(fragment.dropFirst())
                let pattern = "\\^" + NSRegularExpression.escapedPattern(for: blockID) + "\\b"
                if let range = markdown.range(of: pattern, options: .regularExpression) {
                    pendingEditParagraphID = item.id
                    pendingEditCaretOffset = markdown.utf16.distance(
                        from: markdown.startIndex,
                        to: range.lowerBound
                    )
                    pendingEditCaretParagraphID = item.id
                    return
                }
            } else if let heading = MarkdownSyntax.headings(in: markdown).first(where: {
                $0.title.caseInsensitiveCompare(fragment) == .orderedSame
            }) {
                pendingEditParagraphID = item.id
                pendingEditCaretOffset = heading.sourceOffset
                pendingEditCaretParagraphID = item.id
                return
            }
        }
    }

    private func focusFootnote(_ id: String, in documentID: UUID) {
        guard let document = cache[documentID] else { return }
        for item in document.paragraphs {
            guard let markdown = item.paragraph?.markdown else { continue }
            let pattern = "(?m)^\\[\\^" + NSRegularExpression.escapedPattern(for: id) + "\\]"
            if let range = markdown.range(of: pattern, options: .regularExpression) {
                pendingEditParagraphID = item.id
                pendingEditCaretOffset = markdown.utf16.distance(
                    from: markdown.startIndex,
                    to: range.lowerBound
                )
                pendingEditCaretParagraphID = item.id
                return
            }
        }
    }

    private func noteID(matching target: String) -> UUID? {
        noteIDs(matching: target).first
    }

    /// All candidates for a wiki-link target. A plain title shared by notes in
    /// different folders should feed every candidate's backlink panel instead
    /// of silently choosing the first one; folder-qualified targets stay exact.
    private func noteIDs(matching target: String) -> [UUID] {
        let clean = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return [] }
        if clean.contains("/") {
            let folder = (clean as NSString).deletingLastPathComponent
            let title = (clean as NSString).lastPathComponent
            let exact = notes.filter {
                $0.title.caseInsensitiveCompare(title) == .orderedSame
                    && $0.folder.caseInsensitiveCompare(folder) == .orderedSame
            }
            if !exact.isEmpty { return exact.map(\.id) }
        }
        let titles = notes.filter {
            $0.title.caseInsensitiveCompare(clean) == .orderedSame
        }
        if !titles.isEmpty { return titles.map(\.id) }
        return cache.values.compactMap { document in
            guard let aliases = document.frontmatterValue("aliases")
                ?? document.frontmatterValue("alias"),
                aliases.split(separator: ",").contains(where: {
                    $0.trimmingCharacters(in: .whitespacesAndNewlines)
                        .caseInsensitiveCompare(clean) == .orderedSame
                }) else { return nil }
            return document.id
        }
    }

    private func isProse(_ block: MarkdownBlock) -> Bool {
        switch block {
        case .heading, .paragraph: true
        default: false
        }
    }

    /// Converts a caret position in the rendered block into the markdown the
    /// editor edits. Inline markers (`**`, backticks, link destinations) are
    /// hidden in the preview, so rendered offsets sit earlier than their
    /// source without this correction.
    private func caretOffset(
        in block: MarkdownBlock,
        blockRange: NSRange,
        displayIndex: Int,
        attributed: NSAttributedString?,
        source: NSString
    ) -> Int {
        let fallback = min(blockRange.location + displayIndex, source.length)
        guard let inlineText = inlineSourceText(of: block),
              source.substring(with: blockRange) == inlineText else { return fallback }
        let map = MarkdownInlineMap(source: inlineText)
        guard let attributed, map.displayLength == attributed.length else { return fallback }
        return min(
            blockRange.location + map.sourceOffset(forDisplayOffset: displayIndex),
            source.length
        )
    }

    private func inlineSourceText(of block: MarkdownBlock) -> String? {
        switch block {
        case .heading(_, let text), .paragraph(let text): return text
        default: return nil
        }
    }

    private func displayCharacterIndex(
        attributed: NSAttributedString,
        point: CGPoint,
        width: CGFloat,
        exclusionPaths: [CGRect]
    ) -> Int {
        guard attributed.length > 0 else { return 0 }
        let storage = NSTextStorage(attributedString: attributed)
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(
            size: NSSize(width: max(1, width), height: .greatestFiniteMagnitude)
        )
        container.lineFragmentPadding = 0
        container.exclusionPaths = exclusionPaths.map { NSBezierPath(rect: $0) }
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        layoutManager.ensureLayout(for: container)
        var fraction: CGFloat = 0
        let index = layoutManager.characterIndex(
            for: point,
            in: container,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        )
        return min(index + (fraction > 0.5 ? 1 : 0), attributed.length)
    }

    /// Finds a block's text in the markdown, in reading order, so duplicate
    /// headings and repeated words still resolve to the clicked one.
    private func sourceRange(
        of block: MarkdownBlock,
        in source: NSString,
        from cursor: Int
    ) -> NSRange? {
        let start = min(max(0, cursor), source.length)
        let searchRange = NSRange(location: start, length: source.length - start)
        func find(_ needle: String) -> NSRange? {
            guard !needle.isEmpty, source.length > 0 else { return nil }
            let range = source.range(of: needle, options: [], range: searchRange)
            return range.location == NSNotFound ? nil : range
        }
        func firstLine(_ text: String) -> String {
            text.split(separator: "\n", omittingEmptySubsequences: false)
                .first.map(String.init) ?? text
        }

        switch block {
        case .heading(_, let text):
            return find(text)
        case .paragraph(let text):
            return find(text) ?? find(firstLine(text))
        case .quote(let text):
            return find(firstLine(text))
        case .bulletList(let items), .orderedList(let items):
            return find(items.first?.text ?? "")
        case .code(_, let content):
            return find(firstLine(content))
        case .math(let latex):
            return find(firstLine(latex))
        case .table(let headers, _, _):
            return find(headers.first ?? "")
        case .image(let alt, let sourcePath):
            return find(sourcePath.isEmpty ? alt : sourcePath)
        case .html(let html):
            return find(firstLine(html))
        case .mermaid(let source):
            return find("```mermaid") ?? find(firstLine(source))
        case .embed(let embed):
            return find("![[\(embed.raw)]]") ?? find(embed.target)
        case .callout(_, let title, let text, _):
            return find(title) ?? find(firstLine(text))
        case .footnote(let id, let text):
            return find("[^\(id)]") ?? find(firstLine(text))
        case .frontmatter:
            return nil
        case .rule:
            return find("---") ?? find("***") ?? find("___")
        }
    }

    /// Floating image/chart frames, grown by the wrap gap so lines do not touch
    /// the object. Collected once per reflow pass or document revision.
    private static func floatFrames(in document: CanvasDocument) -> [CGRect] {
        document.items.compactMap { other -> CGRect? in
            guard other.image != nil || other.chart != nil || other.graph != nil else { return nil }
            return other.frame.insetBy(
                dx: -ParagraphMetrics.wrapGap,
                dy: -ParagraphMetrics.wrapGap
            )
        }
    }

    /// Float frames translated into a paragraph's text-container coordinates.
    private static func wrapObstacles(for item: CanvasItem, candidates: [CGRect]) -> [CGRect] {
        guard item.paragraph != nil else { return [] }
        let originX = item.x + ParagraphMetrics.horizontalPadding
        let originY = item.y + ParagraphMetrics.verticalPadding
        let contentWidth = ParagraphMetrics.contentWidth(for: item.width)
        let obstacles = candidates.compactMap { frame -> CGRect? in
            let minX = max(0, frame.minX - originX)
            let maxX = min(contentWidth, frame.maxX - originX)
            guard maxX > minX, frame.maxY - originY > 0 else { return nil }
            return CGRect(
                x: minX,
                y: frame.minY - originY,
                width: maxX - minX,
                height: frame.height
            )
        }
        guard !obstacles.isEmpty else { return [] }

        // Merge floats that overlap vertically into clusters. If a cluster
        // leaves only a sliver of text on either side, let the cluster occupy
        // the full column and move the text beneath it instead of squeezing
        // lines into a one-word column. Separate clusters stay independent so
        // a float near the bottom cannot disrupt wrapping near the top.
        let sorted = obstacles.sorted { $0.minY < $1.minY }
        var clusters: [[CGRect]] = []
        for obstacle in sorted {
            if var last = clusters.last,
               let lastMaxY = last.map(\.maxY).max(),
               obstacle.minY < lastMaxY {
                last.append(obstacle)
                clusters[clusters.count - 1] = last
            } else {
                clusters.append([obstacle])
            }
        }

        var result: [CGRect] = []
        for cluster in clusters {
            var freeIntervals: [(min: CGFloat, max: CGFloat)] = [(0, contentWidth)]
            for obstacle in cluster {
                freeIntervals = freeIntervals.flatMap { interval -> [(min: CGFloat, max: CGFloat)] in
                    guard obstacle.maxX > interval.min, obstacle.minX < interval.max else {
                        return [interval]
                    }
                    var pieces: [(min: CGFloat, max: CGFloat)] = []
                    if obstacle.minX > interval.min {
                        pieces.append((interval.min, obstacle.minX))
                    }
                    if obstacle.maxX < interval.max {
                        pieces.append((obstacle.maxX, interval.max))
                    }
                    return pieces
                }
            }
            let widestFree = freeIntervals.map { $0.max - $0.min }.max() ?? 0
            if widestFree < ParagraphMetrics.minimumWrapWidth {
                let minY = cluster.map(\.minY).min() ?? 0
                let maxY = cluster.map(\.maxY).max() ?? 0
                result.append(CGRect(
                    x: 0,
                    y: minY,
                    width: contentWidth,
                    height: maxY - minY
                ))
            } else {
                result.append(contentsOf: cluster)
            }
        }
        return result
    }

    @discardableResult
    func addParagraph(at point: CGPoint? = nil, after anchorID: UUID? = nil) -> UUID? {
        guard var document = activeDocument else { return nil }
        checkpoint()
        let anchorItem = anchorID.flatMap { id in document.items.first { $0.id == id } }
        // Just after the anchor keeps the new paragraph next in reading order until reflow runs.
        let y = anchorItem.map { $0.y + 0.25 }
            ?? point.map { max(PageMetrics.contentTop, $0.y) }
            ?? max(96, document.maxContentY + 42)
        let item = CanvasItem(
            x: Double(layoutMargin),
            y: y,
            width: Double(layoutWidth),
            height: ParagraphMetrics.minimumHeight,
            kind: .paragraph(ParagraphData())
        )
        if let anchorID,
           let anchorIndex = document.items.firstIndex(where: { $0.id == anchorID }) {
            document.items.insert(item, at: anchorIndex + 1)
        } else if let point,
                  let insertIndex = document.items.firstIndex(where: {
                      $0.paragraph != nil && $0.y > point.y
                  }) {
            document.items.insert(item, at: insertIndex)
        } else {
            document.items.append(item)
        }
        reflowParagraphs(in: &document)
        document.updatedAt = Date()
        activeDocument = document
        selectOnly(item.id)
        pendingEditParagraphID = item.id
        return item.id
    }

    // MARK: Text boxes

    /// Places a free-standing text box at a page coordinate. The box hugs its
    /// text, so only the words are drawn on the page; it is deliberately
    /// excluded from the prose flow.
    @discardableResult
    func addTextBox(at point: CGPoint, text: String = "") -> UUID? {
        guard var document = activeDocument else { return nil }
        checkpoint()
        let x = max(16, min(point.x, layoutWidth - 64))
        let box = TextBoxData(text: text)
        let size = fittedTextBoxSize(text: text, fontSize: box.fontSize, atX: x)
        let item = CanvasItem(
            x: x,
            y: max(PageMetrics.contentTop, point.y),
            width: size.width,
            height: size.height,
            kind: .textBox(box)
        )
        document.items.append(item)
        document.updatedAt = Date()
        activeDocument = document
        selectOnly(item.id)
        pendingEditParagraphID = nil
        return item.id
    }

    func updateTextBoxText(id: UUID, text: String) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var box = document.items[index].textBox,
              box.text != text else { return }
        box.text = text
        document.items[index].kind = .textBox(box)
        fitTextBox(at: index, in: &document)
        document.updatedAt = Date()
        activeDocument = document
    }

    func setTextBoxFontSize(id: UUID, size: Double) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var box = document.items[index].textBox else { return }
        let clamped = min(48, max(10, size))
        guard box.fontSize != clamped else { return }
        checkpoint()
        box.fontSize = clamped
        document.items[index].kind = .textBox(box)
        fitTextBox(at: index, in: &document)
        document.updatedAt = Date()
        activeDocument = document
    }

    private static let textBoxTextInset: CGFloat = 8
    /// SwiftUI's TextEditor adds 5pt of line-fragment padding on each side.
    /// Reserve it in the fitted width so editing never wraps or clips text.
    private static let textBoxEditorLinePadding: CGFloat = 5
    private static let textBoxMinimumWidth: CGFloat = 64
    private static let textBoxMinimumHeight: CGFloat = 32

    /// Sizes a text box to its content. Long lines wrap at the available page
    /// width; short lines keep the box compact. The insets match the preview
    /// and the live editor so the visible text always fits without clipping.
    private func fittedTextBoxSize(text: String, fontSize: Double, atX x: Double) -> CGSize {
        let inset = Self.textBoxTextInset
        let chrome = (inset + Self.textBoxEditorLinePadding) * 2
        let available = max(120, layoutWidth - CGFloat(x) - 16)
        // Text boxes follow the dyslexia reading aid's size and spacing; the
        // measurement below must use the same values as the preview.
        let scaledSize = CGFloat(fontSize) * ReadingTypography.scale
        let baseFont = NSFont.systemFont(ofSize: scaledSize, weight: .regular)
        let font: NSFont
        if let serif = baseFont.fontDescriptor.withDesign(.serif).flatMap({
            NSFont(descriptor: $0, size: baseFont.pointSize)
        }) {
            font = serif
        } else {
            font = baseFont
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = ReadingTypography.lineSpacing(2)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .paragraphStyle: paragraph,
        ]
        let displayText = text.isEmpty ? "Text" : text
        let singleLine = (displayText as NSString).boundingRect(
            with: NSSize(
                width: CGFloat.greatestFiniteMagnitude,
                height: CGFloat.greatestFiniteMagnitude
            ),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes
        )
        let minimumWidth = text.isEmpty ? 120 : Self.textBoxMinimumWidth
        let width = min(available, max(minimumWidth, ceil(singleLine.width) + chrome))
        let wrapped = (displayText as NSString).boundingRect(
            with: NSSize(
                width: max(1, width - chrome),
                height: CGFloat.greatestFiniteMagnitude
            ),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes
        )
        return CGSize(
            width: ceil(width),
            height: max(Self.textBoxMinimumHeight, ceil(wrapped.height) + inset * 2 + 2)
        )
    }


    private func fitTextBox(at index: Int, in document: inout CanvasDocument) {
        guard let box = document.items[index].textBox else { return }
        let size = fittedTextBoxSize(
            text: box.text,
            fontSize: box.fontSize,
            atX: document.items[index].x
        )
        document.items[index].width = size.width
        document.items[index].height = size.height
    }

    @discardableResult
    func addChart(at point: CGPoint, data: ChartData = .starter(), size: CGSize = CGSize(width: 540, height: 340)) -> UUID? {
        guard var document = activeDocument else { return nil }
        checkpoint()
        var chart = data
        chart.normalize()
        let width = min(max(300, size.width), max(300, layoutWidth - 32))
        let x = max(16, min(point.x, layoutWidth - width - 16))
        let y = max(PageMetrics.contentTop, point.y)
        var item = CanvasItem(
            x: x,
            y: y,
            width: width,
            height: max(200, size.height),
            kind: .chart(chart)
        )
        item.anchor = makeAnchor(forY: item.y, height: item.height, in: document.items)
        document.items.append(item)
        reflowParagraphs(in: &document)
        document.updatedAt = Date()
        activeDocument = document
        selectOnly(item.id)
        return item.id
    }

    @discardableResult
    func addChartBelowContent() -> UUID? {
        guard let document = activeDocument else { return nil }
        let point = CGPoint(x: layoutMargin, y: max(120, document.maxContentY + 48))
        return addChart(at: point)
    }

    /// Builds a live chart from a standalone table in the active note.
    @discardableResult
    func addChart(fromTableID tableID: UUID, at point: CGPoint? = nil) -> UUID? {
        guard let document = activeDocument,
              let tableItem = document.item(id: tableID),
              let markdown = tableItem.paragraph?.markdown,
              let table = MarkdownTable.parse(markdown) else { return nil }
        let chart = ChartTableBinding.chart(
            from: table,
            title: table.header.dropFirst().first ?? "Table chart",
            sourceTableID: tableID
        )
        let origin = point ?? CGPoint(
            x: tableItem.x,
            y: tableItem.y + tableItem.height + 24
        )
        return addChart(at: origin, data: chart, size: CGSize(width: 520, height: 330))
    }

    /// Creates a chart from comma-separated text and places it on the page.
    @discardableResult
    func importCSV(_ text: String, at point: CGPoint, title: String = "Imported data") -> UUID? {
        guard let chart = ChartCSV.parseChart(text, title: title) else { return nil }
        return addChart(at: point, data: chart, size: CGSize(width: 520, height: 330))
    }

    private func synchronizeTableCharts(in document: inout CanvasDocument) {
        // Only a chart bound to a table needs a parsed table, so find those
        // bindings first. Parsing every paragraph on every keystroke was a
        // measurable share of the typing cost in long notes.
        let liveSourceIDs = Set(document.items.compactMap { item -> UUID? in
            guard let chart = item.chart,
                  chart.liveSource != false else { return nil }
            return chart.sourceTableID
        })
        guard !liveSourceIDs.isEmpty else { return }

        var tables: [UUID: MarkdownTable] = [:]
        for item in document.items where liveSourceIDs.contains(item.id) {
            guard let markdown = item.paragraph?.markdown,
                  let table = MarkdownTable.parse(markdown) else { continue }
            tables[item.id] = table
        }
        for index in document.items.indices {
            guard var chart = document.items[index].chart,
                  chart.liveSource != false,
                  let tableID = chart.sourceTableID,
                  let table = tables[tableID] else { continue }
            chart = ChartTableBinding.updating(chart, from: table)
            document.items[index].kind = .chart(chart)
        }
    }

    func setChartLogarithmic(id: UUID, x: Bool, y: Bool) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var chart = document.items[index].chart else { return }
        checkpoint()
        chart.logarithmicX = x
        chart.logarithmicY = y
        document.items[index].kind = .chart(chart)
        document.updatedAt = Date()
        activeDocument = document
    }

    func setChartAxisLabels(id: UUID, x: String?, y: String?) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var chart = document.items[index].chart else { return }
        checkpoint()
        chart.xAxisLabel = x
        chart.yAxisLabel = y
        document.items[index].kind = .chart(chart)
        document.updatedAt = Date()
        activeDocument = document
    }

    func setChartRanges(id: UUID, x: ChartAxisRange?, y: ChartAxisRange?) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var chart = document.items[index].chart else { return }
        checkpoint()
        chart.xAxisRange = x?.normalized
        chart.yAxisRange = y?.normalized
        document.items[index].kind = .chart(chart)
        document.updatedAt = Date()
        activeDocument = document
    }

    func setChartTrendLine(id: UUID, trend: ChartTrendLine?) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var chart = document.items[index].chart else { return }
        checkpoint()
        chart.trendLine = trend
        chart.normalize()
        document.items[index].kind = .chart(chart)
        document.updatedAt = Date()
        activeDocument = document
    }

    @discardableResult
    func addGraph(
        at point: CGPoint,
        data: GraphData = .starter(),
        size: CGSize = CGSize(width: 540, height: 370)
    ) -> UUID? {
        guard var document = activeDocument else { return nil }
        checkpoint()
        var graph = data
        graph.normalize()
        let width = min(max(330, size.width), max(330, layoutWidth - 32))
        var item = CanvasItem(
            x: max(16, min(point.x, layoutWidth - width - 16)),
            y: max(PageMetrics.contentTop, point.y),
            width: width,
            height: max(250, size.height),
            kind: .graph(graph)
        )
        item.anchor = makeAnchor(forY: item.y, height: item.height, in: document.items)
        document.items.append(item)
        reflowParagraphs(in: &document)
        document.updatedAt = Date()
        activeDocument = document
        selectOnly(item.id)
        return item.id
    }

    @discardableResult
    func addGraphBelowContent() -> UUID? {
        guard let document = activeDocument else { return nil }
        let point = CGPoint(x: layoutMargin, y: max(120, document.maxContentY + 48))
        return addGraph(at: point)
    }

    /// Inserts a standalone table paragraph and prepares it for inline editing.
    @discardableResult
    func addTable(at point: CGPoint? = nil, after anchorID: UUID? = nil) -> UUID? {
        guard let id = addParagraph(at: point, after: anchorID) else { return nil }
        updateParagraphMarkdown(id: id, markdown: MarkdownTable.starter.markdown)
        pendingEditParagraphID = id
        selectOnly(id)
        return id
    }

    /// Inserts an Obsidian callout paragraph. The returned caret sits at the
    /// start of the callout body so the next keystrokes go inside the callout.
    @discardableResult
    func addCallout(
        style: CalloutStyle = .note,
        at point: CGPoint? = nil,
        after anchorID: UUID? = nil
    ) -> UUID? {
        guard let id = addParagraph(at: point, after: anchorID) else { return nil }
        let markdown = style.markdown
        updateParagraphMarkdown(id: id, markdown: markdown)
        pendingEditParagraphID = id
        pendingEditCaretOffset = markdown.utf16.count
        pendingEditCaretParagraphID = id
        selectOnly(id)
        return id
    }

    // MARK: Clipboard

    private static let canvasItemPasteboardType = NSPasteboard.PasteboardType("com.inkdown.canvas-item")

    var canPasteItem: Bool {
        let pasteboard = NSPasteboard.general
        return pasteboard.data(forType: Self.canvasItemPasteboardType) != nil
            || pasteboard.string(forType: .string) != nil
            || canPasteImage(from: pasteboard)
    }

    func copyItem(id: UUID) {
        guard let item = activeDocument?.item(id: id) else { return }
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(item) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(data, forType: Self.canvasItemPasteboardType)
        if let paragraph = item.paragraph {
            pasteboard.setString(paragraph.markdown, forType: .string)
        } else if let chart = item.chart {
            pasteboard.setString(chart.title, forType: .string)
        } else if let graph = item.graph {
            pasteboard.setString(graph.title, forType: .string)
        } else if let image = item.image {
            pasteboard.setString(image.fileName, forType: .string)
        } else if let textBox = item.textBox {
            pasteboard.setString(textBox.text, forType: .string)
        }
    }

    func cutItem(id: UUID) {
        copyItem(id: id)
        deleteItem(id: id)
    }

    /// Pastes an Inkdown object, plain text, or an image. Returns the new item.
    @discardableResult
    func pasteItem(at point: CGPoint? = nil) -> UUID? {
        let pasteboard = NSPasteboard.general
        if let data = pasteboard.data(forType: Self.canvasItemPasteboardType),
           var item = try? JSONDecoder().decode(CanvasItem.self, from: data),
           var document = activeDocument {
            checkpoint()
            item.id = UUID()
            let target = point ?? CGPoint(
                x: layoutMargin,
                y: max(96, document.maxContentY + 42)
            )
            if item.paragraph != nil {
                item.x = Double(layoutMargin)
                item.width = Double(layoutWidth)
                item.y = max(PageMetrics.contentTop, target.y)
                let index = document.items.firstIndex { other in
                    other.paragraph != nil && other.y > item.y + 1
                } ?? document.items.endIndex
                document.items.insert(item, at: index)
                reflowParagraphs(in: &document)
                pendingEditParagraphID = item.id
            } else {
                item.x = max(16, min(target.x, layoutWidth - item.width - 16))
                item.y = max(PageMetrics.contentTop, target.y)
                item.anchor = item.canAnchor
                    ? makeAnchor(forY: item.y, height: item.height, in: document.items)
                    : nil
                document.items.append(item)
                if item.canAnchor { reflowParagraphs(in: &document) }
                pendingEditParagraphID = nil
            }
            document.updatedAt = Date()
            activeDocument = document
            selectOnly(item.id)
            return item.id
        }

        if let text = pasteboard.string(forType: .string), !text.isEmpty {
            guard let id = addParagraph(at: point) else { return nil }
            updateParagraphMarkdown(id: id, markdown: text)
            return id
        }

        if canPasteImage(from: pasteboard) {
            let target = point ?? CGPoint(x: layoutMargin + 90, y: PageMetrics.contentTop + 40)
            return pasteImage(from: pasteboard, at: target)
        }
        return nil
    }

    @discardableResult
    func addDrawing(_ drawing: DrawingData, select: Bool = true) -> UUID? {
        guard var document = activeDocument else { return nil }
        let bounds = drawing.bounds
        let item = CanvasItem(
            x: bounds.minX,
            y: bounds.minY,
            width: bounds.width,
            height: bounds.height,
            kind: .drawing(drawing)
        )
        document.items.append(item)
        document.updatedAt = Date()
        activeDocument = document
        if select { selectOnly(item.id) }
        return item.id
    }

    /// Used by the eraser; the ink layer groups a whole eraser drag into one
    /// undo step. Freehand strokes split around the erased point instead of
    /// disappearing whole.
    @discardableResult
    func eraseDrawing(id: UUID, at point: Vec2? = nil, tolerance: Double = 9) -> Bool {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              let drawing = document.items[index].drawing,
              !document.items[index].isLocked else { return false }
        let layer = document.items[index].layer

        guard let point, drawing.tool.isFreehand, drawing.points.count > 2 else {
            document.items.removeAll { $0.id == id }
            document.updatedAt = Date()
            activeDocument = document
            if selectedItemID == id { clearSelection() }
            return true
        }

        var runs: [[Vec2]] = []
        var current: [Vec2] = []
        for strokePoint in drawing.points {
            if strokePoint.distance(to: point) <= tolerance + drawing.lineWidth / 2 {
                if current.count > 1 { runs.append(current) }
                current.removeAll(keepingCapacity: true)
            } else {
                current.append(strokePoint)
            }
        }
        if current.count > 1 { runs.append(current) }

        document.items.removeAll { $0.id == id }
        for (runIndex, run) in runs.enumerated() {
            var copy = drawing
            copy.points = run
            copy.start = run.first ?? drawing.start
            copy.end = run.last ?? drawing.end
            let bounds = copy.bounds
            let item = CanvasItem(
                id: runIndex == 0 ? id : UUID(),
                x: bounds.minX,
                y: bounds.minY,
                width: bounds.width,
                height: bounds.height,
                kind: .drawing(copy),
                layer: layer
            )
            document.items.append(item)
        }
        document.updatedAt = Date()
        activeDocument = document
        if selectedItemID == id { clearSelection() }
        return true
    }

    /// Scales a selected ink object from its current bounds to `frame`.
    func resizeDrawing(id: UUID, frame: CGRect) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              let drawing = document.items[index].drawing,
              !document.items[index].isLocked else { return }
        let bounds = drawing.bounds
        guard bounds.width > 0, bounds.height > 0,
              frame.width >= 8, frame.height >= 8 else { return }
        let scaleX = frame.width / bounds.width
        let scaleY = frame.height / bounds.height
        func transform(_ point: Vec2) -> Vec2 {
            Vec2(
                frame.minX + (point.x - bounds.minX) * scaleX,
                frame.minY + (point.y - bounds.minY) * scaleY
            )
        }
        var copy = drawing
        copy.points = drawing.points.map(transform)
        copy.start = transform(drawing.start)
        copy.end = transform(drawing.end)
        let newBounds = copy.bounds
        document.items[index].kind = .drawing(copy)
        document.items[index].x = newBounds.minX
        document.items[index].y = newBounds.minY
        document.items[index].width = newBounds.width
        document.items[index].height = newBounds.height
        document.updatedAt = Date()
        activeDocument = document
    }

    /// Selects every drawing whose visible path falls inside a lasso polygon.
    func selectDrawings(in lasso: [CGPoint]) {
        guard lasso.count > 2, let document = activeDocument else { return }
        let points = lasso.map { Vec2($0.x, $0.y) }
        var selected = Set<UUID>()
        for item in document.drawingItems where !item.isLocked {
            guard let drawing = item.drawing else { continue }
            let samples = drawing.tool.isFreehand ? drawing.points : [drawing.start, drawing.end]
            if samples.contains(where: { pointInside($0, polygon: points) }) {
                selected.insert(item.id)
            }
        }
        selectedItemIDs = selected
        selectedItemID = selected.first
    }

    private func pointInside(_ point: Vec2, polygon: [Vec2]) -> Bool {
        var inside = false
        var previous = polygon.last!
        for current in polygon {
            let intersects = (current.y > point.y) != (previous.y > point.y)
                && point.x < (previous.x - current.x) * (point.y - current.y) / (previous.y - current.y + 1e-12) + current.x
            if intersects { inside.toggle() }
            previous = current
        }
        return inside
    }

    func setDrawing(id: UUID, drawing: DrawingData) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              !document.items[index].isLocked else { return }
        let bounds = drawing.bounds
        document.items[index].kind = .drawing(drawing)
        document.items[index].x = bounds.minX
        document.items[index].y = bounds.minY
        document.items[index].width = bounds.width
        document.items[index].height = bounds.height
        document.updatedAt = Date()
        activeDocument = document
    }

    func updateDrawingStyle(id: UUID, colorHex: String? = nil, lineWidth: Double? = nil, filled: Bool? = nil) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var drawing = document.items[index].drawing else { return }
        checkpoint()
        if let colorHex { drawing.colorHex = colorHex }
        if let lineWidth { drawing.lineWidth = min(40, max(0.5, lineWidth)) }
        if let filled { drawing.filled = filled }
        document.items[index].kind = .drawing(drawing)
        document.updatedAt = Date()
        activeDocument = document
    }

    func clearGuides() {
        if !verticalGuides.isEmpty { verticalGuides = [] }
        if !horizontalGuides.isEmpty { horizontalGuides = [] }
    }

    /// Snaps a dragged object to the page margins, the centres of other
    /// objects, and the grid. The matched lines are published so the canvas can
    /// draw alignment guides.
    private func snappedPoint(_ point: CGPoint, for index: Int, in document: CanvasDocument) -> CGPoint {
        guard snappingEnabled else {
            clearGuides()
            return point
        }
        let item = document.items[index]
        let threshold = 7.0
        let grid = max(4, gridSpacing)
        let pageWidth = Double(layoutWidth)

        var verticalLines: [Double] = [Double(layoutMargin), pageWidth / 2, pageWidth - Double(layoutMargin)]
        var horizontalLines: [Double] = [PageMetrics.contentTop]
        for other in document.items where other.id != item.id {
            if let group = item.groupID, other.groupID == group { continue }
            guard other.paragraph != nil || other.canAnchor || other.textBox != nil else { continue }
            verticalLines.append(contentsOf: [other.x, other.x + other.width / 2, other.x + other.width])
            horizontalLines.append(contentsOf: [other.y, other.y + other.height / 2, other.y + other.height])
        }

        var result = point
        var bestX = threshold
        var matchedX: Double?
        for line in verticalLines {
            for offset in [0.0, item.width / 2, item.width] {
                let candidate = line - offset
                let distance = abs(candidate - point.x)
                if distance < bestX {
                    bestX = distance
                    result.x = candidate
                    matchedX = line
                }
            }
        }
        var bestY = threshold
        var matchedY: Double?
        for line in horizontalLines {
            for offset in [0.0, item.height / 2, item.height] {
                let candidate = line - offset
                let distance = abs(candidate - point.y)
                if distance < bestY {
                    bestY = distance
                    result.y = candidate
                    matchedY = line
                }
            }
        }
        if matchedX == nil {
            let candidate = (point.x / grid).rounded() * grid
            if abs(candidate - point.x) < 4 {
                result.x = candidate
                matchedX = candidate
            }
        }
        if matchedY == nil {
            let candidate = (point.y / grid).rounded() * grid
            if abs(candidate - point.y) < 4 {
                result.y = candidate
                matchedY = candidate
            }
        }
        verticalGuides = matchedX.map { [$0] } ?? []
        horizontalGuides = matchedY.map { [$0] } ?? []
        return result
    }

    func moveItem(id: UUID, to point: CGPoint) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }) else { return }
        guard !document.items[index].isLocked else { return }
        let point = snappedPoint(point, for: index, in: document)
        if let group = document.items[index].groupID {
            let dx = point.x - document.items[index].x
            let dy = point.y - document.items[index].y
            for memberIndex in document.items.indices where document.items[memberIndex].groupID == group {
                guard !document.items[memberIndex].isLocked else { continue }
                translateItem(at: memberIndex, dx: dx, dy: dy, in: &document)
            }
            reflowParagraphs(in: &document)
        } else {
            document.items[index].x = point.x
            document.items[index].y = point.y
            refreshAnchorOffset(at: index, in: &document)
            if document.items[index].canAnchor {
                reflowParagraphs(in: &document)
            }
        }
        document.updatedAt = Date()
        activeDocument = document
    }

    func resizeGraph(id: UUID, frame: CGRect) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              document.items[index].graph != nil,
              !document.items[index].isLocked else { return }
        document.items[index].x = frame.minX
        document.items[index].y = frame.minY
        document.items[index].width = max(330, frame.width)
        document.items[index].height = max(250, frame.height)
        refreshAnchorOffset(at: index, in: &document)
        reflowParagraphs(in: &document)
        document.updatedAt = Date()
        activeDocument = document
    }

    func resizeChart(id: UUID, frame: CGRect) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              document.items[index].chart != nil,
              !document.items[index].isLocked else { return }
        document.items[index].x = frame.minX
        document.items[index].y = frame.minY
        document.items[index].width = max(280, frame.width)
        document.items[index].height = max(190, frame.height)
        refreshAnchorOffset(at: index, in: &document)
        reflowParagraphs(in: &document)
        document.updatedAt = Date()
        activeDocument = document
    }

    func setPageSize(_ size: CanvasPageSize) {
        guard var document = activeDocument, document.pageSize != size else { return }
        checkpoint()
        document.pageSize = size
        document.updatedAt = Date()
        activeDocument = document
    }

    func updateChart(id: UUID, chart: ChartData) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              document.items[index].chart != nil,
              !document.items[index].isLocked else { return }
        checkpoint()
        var normalized = chart
        if let sourceID = normalized.sourceTableID,
           normalized.liveSource == true,
           let table = MarkdownTable.parse(
               document.items.first(where: { $0.id == sourceID })?.paragraph?.markdown ?? ""
           ) {
            normalized = ChartTableBinding.updating(normalized, from: table)
        }
        normalized.normalize()
        document.items[index].kind = .chart(normalized)
        document.updatedAt = Date()
        activeDocument = document
    }

    func setChartKind(id: UUID, kind: ChartKind) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var chart = document.items[index].chart,
              !document.items[index].isLocked,
              chart.kind != kind else { return }
        checkpoint()
        chart.kind = kind
        document.items[index].kind = .chart(chart)
        document.updatedAt = Date()
        activeDocument = document
    }

    func setChartLegend(id: UUID, visible: Bool) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var chart = document.items[index].chart,
              !document.items[index].isLocked,
              chart.showLegend != visible else { return }
        checkpoint()
        chart.showLegend = visible
        document.items[index].kind = .chart(chart)
        document.updatedAt = Date()
        activeDocument = document
    }

    func updateGraph(id: UUID, graph: GraphData) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              document.items[index].graph != nil,
              !document.items[index].isLocked else { return }
        checkpoint()
        var normalized = graph
        normalized.normalize()
        document.items[index].kind = .graph(normalized)
        document.updatedAt = Date()
        activeDocument = document
    }

    /// Called continuously while panning or zooming, so it deliberately avoids
    /// a checkpoint and a full paragraph reflow: only the mathematical window
    /// changes, never the object's frame.
    func setGraphViewport(id: UUID, viewport: GraphViewport) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var graph = document.items[index].graph,
              !document.items[index].isLocked else { return }
        let normalized = viewport.normalized()
        guard graph.viewport != normalized else { return }
        graph.viewport = normalized
        document.items[index].kind = .graph(graph)
        document.updatedAt = Date()
        activeDocument = document
    }

    func setGraphParameter(id: UUID, parameterID: UUID, value: Double) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var graph = document.items[index].graph,
              !document.items[index].isLocked,
              let parameterIndex = graph.parameters.firstIndex(where: { $0.id == parameterID }) else {
            return
        }
        graph.parameters[parameterIndex].value = value
        graph.parameters[parameterIndex].clamp()
        document.items[index].kind = .graph(graph)
        document.updatedAt = Date()
        activeDocument = document
    }

    /// Moves a construction point while its dependent segments and circles
    /// follow on the next draw. One drag is checkpointed by GraphBox.
    func moveGraphConstructionPoint(
        id: UUID,
        constructionID: UUID,
        pointID: UUID,
        to point: Vec2
    ) {
        guard point.x.isFinite, point.y.isFinite,
              var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var graph = document.items[index].graph,
              !document.items[index].isLocked,
              var constructions = graph.constructions,
              let constructionIndex = constructions.firstIndex(where: { $0.id == constructionID }),
              let pointIndex = constructions[constructionIndex].points.firstIndex(where: { $0.id == pointID }) else {
            return
        }
        constructions[constructionIndex].points[pointIndex].x = point.x
        constructions[constructionIndex].points[pointIndex].y = point.y
        graph.constructions = constructions
        document.items[index].kind = .graph(graph)
        document.updatedAt = Date()
        activeDocument = document
    }

    func setGraphGrid(id: UUID, visible: Bool) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var graph = document.items[index].graph,
              !document.items[index].isLocked,
              graph.showsGrid != visible else { return }
        checkpoint()
        graph.showsGrid = visible
        document.items[index].kind = .graph(graph)
        document.updatedAt = Date()
        activeDocument = document
    }

    func setGraphKeyPoints(id: UUID, visible: Bool) {
        guard var document = activeDocument,
              let index = document.items.firstIndex(where: { $0.id == id }),
              var graph = document.items[index].graph,
              !document.items[index].isLocked,
              graph.showsKeyPoints != visible else { return }
        checkpoint()
        graph.showsKeyPoints = visible
        document.items[index].kind = .graph(graph)
        document.updatedAt = Date()
        activeDocument = document
    }

    func deleteItem(id: UUID) {
        guard var document = activeDocument, let deleted = document.item(id: id) else { return }
        guard !deleted.isLocked else { return }
        checkpoint()
        let wasParagraph = deleted.paragraph != nil
        document.items.removeAll { $0.id == id }
        if wasParagraph {
            for index in document.items.indices {
                if document.items[index].anchor?.paragraphID == id {
                    document.items[index].anchor = nil
                }
            }
        }
        let remap = mergeProseRuns(in: &document)
        synchronizeTableCharts(in: &document)
        reflowParagraphs(in: &document)
        document.updatedAt = Date()
        activeDocument = document
        selectedItemIDs.remove(id)
        if let selected = selectedItemID, let anchor = remap[selected] {
            selectedItemID = anchor
            selectedItemIDs.insert(anchor)
        } else if selectedItemID == id {
            selectedItemID = selectedItemIDs.first
        }
        selectedItemIDs.formIntersection(Set(document.items.map(\.id)))
        if let pending = pendingEditParagraphID, let anchor = remap[pending] {
            pendingEditParagraphID = anchor
        } else if pendingEditParagraphID == id {
            pendingEditParagraphID = nil
        }
    }

    func duplicateItem(id: UUID) {
        guard var document = activeDocument, let source = document.item(id: id) else { return }
        checkpoint()
        var copy = source
        copy.id = UUID()
        var paragraphRemap: [UUID: UUID] = [:]
        if copy.paragraph != nil {
            if let sourceIndex = document.items.firstIndex(where: { $0.id == id }) {
                document.items.insert(copy, at: sourceIndex + 1)
            } else {
                document.items.append(copy)
            }
            paragraphRemap = mergeProseRuns(in: &document)
            reflowParagraphs(in: &document)
        } else {
            copy.x += 26
            copy.y += 26
            if var anchor = copy.anchor {
                anchor.offsetY += 26
                copy.anchor = anchor
            }
            if var drawing = copy.drawing {
                drawing = drawing.translated(by: Vec2(26, 26))
                copy.kind = .drawing(drawing)
                let bounds = drawing.bounds
                copy.x = bounds.minX
                copy.y = bounds.minY
                copy.width = bounds.width
                copy.height = bounds.height
            }
            document.items.append(copy)
            if copy.canAnchor {
                reflowParagraphs(in: &document)
            }
        }
        document.updatedAt = Date()
        activeDocument = document
        selectOnly(paragraphRemap[copy.id] ?? copy.id)
    }

    // MARK: Session persistence

    private func persistSession() {
        guard !isBootstrapping else { return }
        let signature = openTabIDs.map(\.uuidString).joined(separator: ",")
            + "|" + (activeDocument?.id.uuidString ?? "")
        guard signature != lastPersistedSessionSignature else { return }
        lastPersistedSessionSignature = signature
        sessionStore.save(SessionStore.State(
            tabs: openTabIDs,
            active: activeDocument?.id
        ))
    }

    // MARK: Internals

    private func switchHistory(from previousID: UUID?, to nextID: UUID?) {
        if let previousID {
            archivedHistories[previousID] = history.state
            historyOrder.removeAll { $0 == previousID }
            historyOrder.append(previousID)
            pruneArchivedHistories()
        }
        history.reset()
        if let nextID, let state = archivedHistories.removeValue(forKey: nextID) {
            history.restore(state)
            historyOrder.removeAll { $0 == nextID }
        }
        refreshHistoryAvailability()
    }

    private func pruneArchivedHistories() {
        var total = archivedHistories.values.reduce(0) { $0 + $1.totalBytes }
        while total > Self.archivedHistoryBudget, historyOrder.count > 1 {
            let oldest = historyOrder.removeFirst()
            if let state = archivedHistories.removeValue(forKey: oldest) {
                total -= state.totalBytes
            }
        }
    }

    private func forgetHistory(for id: UUID) {
        archivedHistories[id] = nil
        historyOrder.removeAll { $0 == id }
    }

    private func resetHistory() {
        history.reset()
        if let id = activeDocument?.id { forgetHistory(for: id) }
        refreshHistoryAvailability()
    }

    private func showNotice(_ message: String) {
        notice = message
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    /// A pristine “Untitled” note from an older version should still pick up
    /// its first line. A note the writer deliberately named “Untitled” must
    /// not, so only content-free documents are seeded here.
    private func seedAutoTitleIfNeeded(_ document: CanvasDocument) {
        guard document.title == "Untitled" else { return }
        let hasContent = document.paragraphs.contains {
            !($0.paragraph?.markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        }
        guard !hasContent else { return }
        autoTitleDocumentIDs.insert(document.id)
    }

    private func documentChanged() {
        guard !isBootstrapping, let document = activeDocument else { return }
        ensureTab(for: document.id)
        cache[document.id] = document
        guard !isApplyingCanvasLayout, !isReconcilingDisk else { return }
        dirtyDocumentIDs.insert(document.id)
        // Debounce ordinary typing, but never let a long uninterrupted session
        // sit unsaved: flush at least once every few seconds.
        if Date().timeIntervalSince(lastSavedAt) >= Self.autosaveMaximumLatency {
            saveInBackground()
        } else {
            // The sidebar preview and word count are derived from the whole
            // note, so refresh them with the debounced save, not every keystroke.
            scheduleSave()
        }
    }

    private func updateSummary(for document: CanvasDocument) {
        let summary = makeSummary(document)
        if let index = notes.firstIndex(where: { $0.id == document.id }) {
            notes[index] = summary
        } else {
            notes.insert(summary, at: 0)
        }
    }

    private func rebuildNotes() {
        openTabIDs.removeAll { cache[$0] == nil }
        recentlyClosedTabs.removeAll { cache[$0.id] == nil }
        notes = cache.values
            .map(makeSummary)
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    private func refreshNotesPreservingOrder() {
        notes = notes.compactMap { summary in
            guard let document = cache[summary.id] else { return nil }
            return makeSummary(document)
        }
    }

    private func refreshFolders() {
        let current: [String]
        do {
            current = try repository.listFoldersThrowing()
            clearListingWarning()
        } catch {
            reportListingWarning("Couldn’t list folders: \(error.localizedDescription)")
            return
        }
        folders = current
        if !selectedFolder.isEmpty, !current.contains(selectedFolder) {
            selectedFolder = ""
        }
    }

    private static let listingWarningPrefix = "Couldn’t list"

    private func reportListingWarning(_ message: String) {
        folderWarning = message
    }

    private func clearListingWarning() {
        if folderWarning?.hasPrefix(Self.listingWarningPrefix) == true {
            folderWarning = nil
        }
    }

    /// Internal rather than private so the performance suite can benchmark
    /// summary building without mounting a window.
    func makeSummary(_ document: CanvasDocument) -> NoteSummary {
        let orderedParagraphs = document.paragraphs.sorted { lhs, rhs in
            if abs(lhs.y - rhs.y) > 16 { return lhs.y < rhs.y }
            return lhs.x < rhs.x
        }
        // Parse each paragraph once and reuse the text for the preview and the
        // word count; the old path ran plainText twice per paragraph.
        var plainTexts: [UUID: String] = [:]
        var words = 0
        for item in document.items {
            if let paragraph = item.paragraph {
                let text = MarkdownParser.plainText(paragraph.markdown)
                plainTexts[item.id] = text
                words += text.split { $0.isWhitespace || $0.isNewline }.count
            } else if let box = item.textBox {
                words += box.text.split { $0.isWhitespace || $0.isNewline }.count
            }
        }
        var preview = "Empty canvas"
        for item in orderedParagraphs {
            let text = (plainTexts[item.id] ?? "")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                preview = String(text.prefix(90))
                break
            }
        }
        if preview == "Empty canvas", let chart = document.items.compactMap(\.chart).first {
            preview = "Chart · \(chart.title)"
        }
        if preview == "Empty canvas", let graph = document.items.compactMap(\.graph).first {
            preview = "Graph · \(graph.title)"
        }
        if preview == "Empty canvas", let box = document.textBoxItems.first,
           let text = box.textBox?.text.trimmingCharacters(in: .whitespacesAndNewlines),
           !text.isEmpty {
            preview = String(text.replacingOccurrences(of: "\n", with: " ").prefix(90))
        }
        let folder = urls[document.id].map(repository.folderPath(for:)) ?? ""
        // Build the searchable corpus once, when the summary changes. Sidebar
        // filtering then compares against one string per note instead of
        // walking every paragraph, text box, and property for each keypress.
        var searchParts = [document.title]
        for item in document.items {
            if item.paragraph != nil {
                searchParts.append(plainTexts[item.id] ?? "")
            } else if let box = item.textBox {
                searchParts.append(box.text)
            } else if let chart = item.chart {
                searchParts.append(chart.title)
            } else if let graph = item.graph {
                searchParts.append(graph.title)
            }
        }
        if let values = document.frontmatter {
            for (key, value) in values {
                searchParts.append(key)
                searchParts.append(value)
            }
        }
        searchParts.append(contentsOf: document.tags)
        let searchText = searchParts.joined(separator: "\n").lowercased()
        return NoteSummary(
            id: document.id,
            title: document.title.isEmpty ? "Untitled" : document.title,
            preview: preview,
            updatedAt: document.updatedAt,
            wordCount: words,
            folder: folder,
            tags: document.tags,
            isFavorite: document.favorite,
            isPinned: document.pinned,
            lastOpenedAt: document.lastOpenedAt,
            searchText: searchText
        )
    }
}

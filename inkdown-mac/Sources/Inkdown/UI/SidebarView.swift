import SwiftUI
import UniformTypeIdentifiers

/// Internal drag payload used to move notes and folders in the sidebar.
private enum SidebarDragItem: Equatable {
    case note(UUID)
    case folder(String)
}

/// Holds the item being dragged for the duration of one drag session. A plain
/// reference type avoids invalidating the sidebar while a drag is starting.
private final class SidebarDragSession {
    var item: SidebarDragItem?
}

struct SidebarView: View {
    @ObservedObject var workspace: Workspace
    @Binding var searchText: String

    @State private var renameTarget: Workspace.NoteSummary?
    @State private var renameText = ""
    @State private var deleteTarget: Workspace.NoteSummary?
    @State private var renameFolderTarget: String?
    @State private var renameFolderText = ""
    @State private var deleteFolderTarget: String?
    @State private var newFolderParent = ""
    @State private var newFolderName = ""
    @State private var showNewFolder = false
    @State private var collapsedFolders: Set<String> = []
    @State private var selectedTags: Set<String> = []
    @State private var favoritesOnly = false
    @State private var pinnedOnly = false
    @State private var dropTarget: DropTarget?
    @State private var dragSession = SidebarDragSession()
    @State private var effectiveSearchText = ""
    @Environment(\.inkTextScale) private var textScale
    @Environment(\.colorSchemeContrast) private var contrast

    /// A private drag type keeps note and folder moves separate from ordinary
    /// text drags. The type is declared in Info.plist.
    private static let sidebarItemType = UTType(exportedAs: "com.inkdown.canvas.sidebar-item")

    private enum DropTarget: Equatable {
        case folder(String)
        case note(UUID)
    }

    private var searchQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        !searchQuery.isEmpty || !selectedTags.isEmpty || favoritesOnly || pinnedOnly
    }

    private var hasFilters: Bool {
        !selectedTags.isEmpty || favoritesOnly || pinnedOnly
    }

    private var activeFilter: Workspace.NoteFilter {
        Workspace.NoteFilter(
            query: effectiveSearchText.trimmingCharacters(in: .whitespacesAndNewlines),
            tags: selectedTags,
            favoritesOnly: favoritesOnly,
            pinnedOnly: pinnedOnly
        )
    }

    private var filteredNotes: [Workspace.NoteSummary] {
        workspace.notes(matching: activeFilter)
    }

    /// Keep the active note visible when tabs, search results, or folders
    /// change selection. A missing row (filtered out or collapsed) is a no-op.
    private func reveal(_ id: UUID?, with proxy: ScrollViewProxy) {
        guard let id else { return }
        let rowID = "note:\(id.uuidString)"
        withAnimation(.easeInOut(duration: 0.18)) {
            proxy.scrollTo(rowID, anchor: .center)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            sidebarToolbar

            Divider()
                .opacity(0.6)

            if hasFilters {
                filterBar
                Divider()
                    .opacity(0.6)
            }

            ScrollViewReader { proxy in
                List {
                    if isSearching {
                        searchResults
                    } else {
                        library
                    }
                }
                .listStyle(.sidebar)
                .environment(\.defaultMinListRowHeight, 22 * textScale)
                .scrollContentBackground(.hidden)
                .background(Theme.sidebarBackground)
                .onChange(of: workspace.activeDocument?.id) { _, id in
                    if let id, let note = workspace.notes.first(where: { $0.id == id }) {
                        expand(note.folder)
                    }
                    reveal(id, with: proxy)
                }
                .onChange(of: workspace.selectedFolder) { _, _ in
                    reveal(workspace.activeDocument?.id, with: proxy)
                }
            }
            .searchable(text: $searchText, placement: .sidebar, prompt: "Search notes")
            .task(id: searchText) {
                let requested = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                if requested.isEmpty {
                    effectiveSearchText = ""
                    return
                }
                // Scanning every paragraph for each keypress makes typing in a
                // large library feel sticky. Wait for a short pause.
                try? await Task.sleep(nanoseconds: 180_000_000)
                guard !Task.isCancelled else { return }
                effectiveSearchText = requested
            }

            footer
        }
        .navigationSplitViewColumnWidth(min: 215, ideal: 250, max: 330)
        .onChange(of: workspace.selectedFolder) { _, path in
            // Selecting a note in a collapsed folder should reveal it in the
            // tree, just like selecting its folder directly.
            if !path.isEmpty { expand(path) }
        }
        .alert(
            "Rename Note",
            isPresented: Binding(
                get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } }
            )
        ) {
            TextField("Title", text: $renameText)
            Button("Cancel", role: .cancel) {
                renameTarget = nil
            }
            Button("Rename") {
                if let target = renameTarget {
                    workspace.renameNote(id: target.id, title: renameText)
                }
                renameTarget = nil
            }
        } message: {
            Text("The note’s file name follows its title.")
        }
        .alert("New Folder", isPresented: $showNewFolder) {
            TextField("Folder name", text: $newFolderName)
            Button("Cancel", role: .cancel) {
                newFolderName = ""
            }
            Button("Create") {
                if let path = workspace.createFolder(named: newFolderName, in: newFolderParent) {
                    expand(path)
                    newFolderName = ""
                    _ = path
                }
            }
            .disabled(newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("Folders are real directories inside your notes folder.")
        }
        .alert(
            "Rename Folder",
            isPresented: Binding(
                get: { renameFolderTarget != nil },
                set: { if !$0 { renameFolderTarget = nil } }
            )
        ) {
            TextField("Folder name", text: $renameFolderText)
            Button("Cancel", role: .cancel) {
                renameFolderTarget = nil
            }
            Button("Rename") {
                if let target = renameFolderTarget {
                    workspace.renameFolder(path: target, to: renameFolderText)
                }
                renameFolderTarget = nil
            }
            .disabled(renameFolderText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("Notes and subfolders move with the folder.")
        }
        .alert(
            "Delete Folder",
            isPresented: Binding(
                get: { deleteFolderTarget != nil },
                set: { if !$0 { deleteFolderTarget = nil } }
            )
        ) {
            Button("Cancel", role: .cancel) {
                deleteFolderTarget = nil
            }
            Button("Delete", role: .destructive) {
                if let target = deleteFolderTarget {
                    workspace.deleteEmptyFolder(path: target)
                }
                deleteFolderTarget = nil
            }
        } message: {
            Text("This removes the empty folder from disk. Folders that still contain notes or subfolders cannot be deleted.")
        }
        .confirmationDialog(
            deleteTarget.map { "Delete “\($0.title)”?" } ?? "Delete this note?",
            isPresented: Binding(
                get: { deleteTarget != nil },
                set: { if !$0 { deleteTarget = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let target = deleteTarget {
                    workspace.deleteNote(id: target.id)
                }
                deleteTarget = nil
            }
            Button("Cancel", role: .cancel) {
                deleteTarget = nil
            }
        } message: {
            Text("The note moves to the hidden trash folder. Use File ▸ Show Trash… and choose Restore to bring it back.")
        }
    }

    // MARK: List content

    @ViewBuilder
    private var searchResults: some View {
        if filteredNotes.isEmpty {
            emptyState(
                title: "No matches",
                detail: "Try a different search or clear the filters."
            )
        } else {
            ForEach(filteredNotes) { note in
                noteListRow(note, depth: 0, showsFolder: true)
                    .id("note:\(note.id.uuidString)")
            }
        }
    }

    @ViewBuilder
    private var library: some View {
        let rows = visibleRows
        if rows.isEmpty {
            emptyState(
                title: "No notes yet",
                detail: "Create your first note with the new tab button above."
            )
        } else {
            ForEach(rows) { row in
                switch row {
                case .folder(let folder, let depth):
                    folderRow(folder, depth: depth)
                case .note(let note, let depth):
                    noteListRow(note, depth: depth, showsFolder: false)
                        .id("note:\(note.id.uuidString)")
                }
            }
        }
    }

    private func emptyState(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .inkFont(11.5, weight: .medium)
            Text(detail)
                .inkFont(10)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
        .listRowSeparator(.hidden)
    }

    // MARK: Tree rows

    private enum SidebarRow: Identifiable {
        case folder(FolderNode, Int)
        case note(Workspace.NoteSummary, Int)

        var id: String {
            switch self {
            case .folder(let folder, _): "folder:\(folder.path)"
            case .note(let note, _): "note:\(note.id.uuidString)"
            }
        }
    }

    private struct FolderNode: Identifiable {
        let path: String
        let name: String
        let folders: [FolderNode]
        let notes: [Workspace.NoteSummary]

        var id: String { path }

        var noteCount: Int {
            notes.count + folders.reduce(0) { $0 + $1.noteCount }
        }
    }

    private var visibleRows: [SidebarRow] {
        let tree = folderTree()
        var rows: [SidebarRow] = []
        for folder in tree.folders {
            append(folder, depth: 0, to: &rows)
        }
        for note in tree.notes {
            rows.append(.note(note, 0))
        }
        return rows
    }

    private func append(_ folder: FolderNode, depth: Int, to rows: inout [SidebarRow]) {
        rows.append(.folder(folder, depth))
        guard !collapsedFolders.contains(folder.path) else { return }
        for child in folder.folders {
            append(child, depth: depth + 1, to: &rows)
        }
        for note in folder.notes {
            rows.append(.note(note, depth + 1))
        }
    }

    /// Builds the folder hierarchy from the repository's folders plus any
    /// folder paths present on notes. This keeps the tree stable if an empty
    /// folder is created before its first note.
    private func folderTree() -> (folders: [FolderNode], notes: [Workspace.NoteSummary]) {
        var paths: Set<String> = Set(workspace.folders)
        for note in workspace.notes where !note.folder.isEmpty {
            paths.insert(note.folder)
        }

        var expandedPaths: Set<String> = []
        for path in paths {
            var current = path
            while !current.isEmpty {
                expandedPaths.insert(current)
                let parent = (current as NSString).deletingLastPathComponent
                current = parent == "." ? "" : parent
            }
        }

        var childrenByParent: [String: [String]] = [:]
        for path in expandedPaths {
            let parent = (path as NSString).deletingLastPathComponent
            childrenByParent[parent == "." ? "" : parent, default: []].append(path)
        }

        func makeNode(_ path: String) -> FolderNode {
            let childPaths = (childrenByParent[path] ?? []).sorted {
                $0.localizedStandardCompare($1) == .orderedAscending
            }
            let folderNotes = workspace.notes
                .filter { $0.folder == path }
                .sorted { lhs, rhs in
                    // “Pin to Top” is literal: pinned notes lead their folder,
                    // then favorites, then the Finder-style alphabetical order.
                    if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
                    if lhs.isFavorite != rhs.isFavorite { return lhs.isFavorite }
                    return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
                }
            return FolderNode(
                path: path,
                name: (path as NSString).lastPathComponent,
                folders: childPaths.map(makeNode),
                notes: folderNotes
            )
        }

        let root = makeNode("")
        return (root.folders, root.notes)
    }

    private func folderRow(_ folder: FolderNode, depth: Int) -> some View {
        let collapsed = collapsedFolders.contains(folder.path)
        let hasChildren = !folder.notes.isEmpty || !folder.folders.isEmpty
        let selected = workspace.selectedFolder == folder.path
        let isDropTarget = dropTarget == .folder(folder.path)

        return HStack(spacing: 4) {
            Button {
                toggle(folder.path)
            } label: {
                Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                    .inkFont(8.5, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .frame(width: 14, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(hasChildren ? 1 : 0)
            .disabled(!hasChildren)
            .accessibilityHidden(true)

            Text(folder.name)
                .inkFont(12, weight: .regular)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 4)
        }
        .padding(.leading, CGFloat(depth) * 16)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            workspace.selectedFolder = folder.path
        }
        .onDrag {
            dragProvider(for: .folder(folder.path), title: folder.name)
        } preview: {
            dragPreview(folder.name, systemImage: "folder")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(folder.name) folder, \(folder.noteCount) notes")
        .accessibilityValue(collapsed ? "Collapsed" : "Expanded")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint("Select this folder. Drag onto another folder to move it.")
        .accessibilityAction { workspace.selectedFolder = folder.path }
        .accessibilityActions {
            if hasChildren {
                Button(collapsed ? "Expand Folder" : "Collapse Folder") {
                    toggle(folder.path)
                }
            }
        }
        .help("Click to select · drag onto another folder to move")
        .onDrop(
            of: [Self.sidebarItemType],
            isTargeted: dropTargetBinding(for: .folder(folder.path), into: folder.path)
        ) { _ in
            handleDrop(into: folder.path)
        }
        .background(alignment: .leading) {
            guideLines(depth: depth)
        }
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6))
        .listRowBackground(
            rowBackground(isSelected: selected, isDropTarget: isDropTarget)
        )
        .contextMenu {
            Button("New Note Here") {
                workspace.createNote(in: folder.path)
            }
            Button("New Folder Inside…") {
                beginNewFolder(in: folder.path)
            }
            Divider()
            Button("Rename Folder…") {
                renameFolderText = folder.name
                renameFolderTarget = folder.path
            }
            Button("Delete Folder…", role: .destructive) {
                guard folder.noteCount == 0, folder.folders.isEmpty else {
                    workspace.folderWarning = "“\(folder.name)” still contains notes or subfolders. Move them out before deleting the folder."
                    return
                }
                deleteFolderTarget = folder.path
            }
            if folder.path.contains("/") {
                Divider()
                Button("Move to Notes (top level)") {
                    workspace.moveFolder(path: folder.path, to: "")
                }
            }
        }
    }

    private func noteListRow(
        _ note: Workspace.NoteSummary,
        depth: Int,
        showsFolder: Bool
    ) -> some View {
        noteRow(note, depth: depth, showsFolder: showsFolder)
            .contentShape(Rectangle())
            .onTapGesture { workspace.selectNote(note.id) }
            .onDrag {
                dragProvider(for: .note(note.id), title: note.title)
            } preview: {
                dragPreview(note.title, systemImage: "doc.text")
            }
            .accessibilityAddTraits(.isButton)
            .onDrop(
                of: [Self.sidebarItemType],
                isTargeted: dropTargetBinding(for: .note(note.id), into: note.folder)
            ) { _ in
                handleDrop(into: note.folder)
            }
            .contextMenu { noteMenu(note) }
    }

    private func noteRow(_ note: Workspace.NoteSummary, depth: Int, showsFolder: Bool) -> some View {
        let isActive = workspace.activeDocument?.id == note.id
        let isDropTarget = dropTarget == .note(note.id)

        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                Text(note.title)
                    .inkFont(12, weight: isActive ? .medium : .regular)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                if note.isPinned {
                    Image(systemName: "pin.fill")
                        .inkFont(7.5)
                        .foregroundStyle(Theme.accent.opacity(0.75))
                }
                if note.isFavorite {
                    Image(systemName: "star.fill")
                        .inkFont(7.5)
                        .foregroundStyle(.orange.opacity(0.8))
                }
            }
            if showsFolder, !note.folder.isEmpty {
                Text(note.folder.replacingOccurrences(of: "/", with: " / "))
                    .inkFont(10)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        // Top-level notes line up with folder names, not their chevrons.
        .padding(.leading, CGFloat(depth) * 16 + 18)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(note.title + ", " + String(note.wordCount) + " words" + (note.isPinned ? ", pinned" : "") + (note.isFavorite ? ", favorite" : ""))
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .accessibilityHint("Activate to open. Drag onto a folder to move this note.")
        .accessibilityAction { workspace.selectNote(note.id) }
        .accessibilityActions {
            Button(note.isFavorite ? "Remove Favorite" : "Favorite") {
                workspace.setFavorite(id: note.id, !note.isFavorite)
            }
            Button(note.isPinned ? "Unpin" : "Pin to Top") {
                workspace.setPinned(id: note.id, !note.isPinned)
            }
            Button("Rename…") {
                renameText = note.title
                renameTarget = note
            }
            Button("Reveal in Finder") {
                workspace.revealNote(id: note.id)
            }
        }
        .help("Click to open · drag onto a folder to move")
        .background(alignment: .leading) {
            guideLines(depth: depth)
        }
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6))
        .listRowBackground(
            rowBackground(isSelected: isActive, isDropTarget: isDropTarget)
        )
    }

    private func rowBackground(isSelected: Bool, isDropTarget: Bool) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(
                isDropTarget
                    ? Theme.accent.opacity(0.2)
                    : (isSelected ? Color.primary.opacity(contrast == .increased ? 0.16 : 0.075) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        contrast == .increased && isSelected ? Theme.accent.opacity(0.55) : Color.clear,
                        lineWidth: 1
                    )
            )
            .padding(.horizontal, 2)
            .padding(.vertical, 1)
    }

    /// Faint vertical rules that trace the folder nesting, like Finder.
    @ViewBuilder
    private func guideLines(depth: Int) -> some View {
        if depth > 0 {
            HStack(spacing: 15) {
                ForEach(Array(0..<depth), id: \.self) { _ in
                    Rectangle()
                        .fill(Color.primary.opacity(0.10))
                        .frame(width: 1)
                }
            }
            .padding(.leading, 7)
            .frame(maxHeight: .infinity)
            .allowsHitTesting(false)
        }
    }

    private func dragPreview(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .inkFont(11)
                .foregroundStyle(.secondary)
            Text(title)
                .inkFont(12)
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Theme.sidebarBackground)
                .shadow(color: .black.opacity(0.18), radius: 4, y: 1)
        )
    }

    private func dragProvider(for item: SidebarDragItem, title: String) -> NSItemProvider {
        dragSession.item = item
        let provider = NSItemProvider()
        provider.suggestedName = title
        provider.registerDataRepresentation(
            forTypeIdentifier: Self.sidebarItemType.identifier,
            visibility: .ownProcess
        ) { completion in
            // NSItemProvider calls this on a background queue, while the
            // completion handler is main-actor isolated. Hop back before
            // handing over the (empty) payload; the drag session itself is
            // plain state and is never touched from here.
            Task { @MainActor in
                completion(Data(), nil)
            }
            return nil
        }
        return provider
    }

    /// Highlights a row only when dropping the dragged item there would really
    /// move it, so a no-op target never lights up.
    private func dropTargetBinding(for target: DropTarget, into folder: String) -> Binding<Bool> {
        Binding(
            get: { dropTarget == target },
            set: { targeted in
                if targeted {
                    guard canDropCurrentDrag(into: folder) else { return }
                    dropTarget = target
                } else if dropTarget == target {
                    dropTarget = nil
                }
            }
        )
    }

    private func canDropCurrentDrag(into folder: String) -> Bool {
        guard let item = dragSession.item else { return false }
        switch item {
        case .note(let id):
            guard let note = workspace.notes.first(where: { $0.id == id }) else { return false }
            return note.folder != folder
        case .folder(let path):
            // Dropping a folder back into the folder that already contains it
            // is a no-op, so don’t light up that row as a destination.
            let parent = (path as NSString).deletingLastPathComponent
            let normalizedParent = parent == "." ? "" : parent
            guard folder != normalizedParent else { return false }
            return canMoveFolder(path, into: folder)
        }
    }

    private func handleDrop(into folder: String) -> Bool {
        defer {
            dropTarget = nil
            dragSession.item = nil
        }
        guard let item = dragSession.item else { return false }
        switch item {
        case .note(let id):
            guard let note = workspace.notes.first(where: { $0.id == id }),
                  note.folder != folder else { return false }
            workspace.moveNote(id: id, to: folder)
            return true
        case .folder(let path):
            guard canMoveFolder(path, into: folder) else { return false }
            workspace.moveFolder(path: path, to: folder)
            return true
        }
    }

    private func canMoveFolder(_ path: String, into folder: String) -> Bool {
        guard !path.isEmpty else { return false }
        return folder != path && !folder.hasPrefix(path + "/")
    }

    @ViewBuilder
    private func noteMenu(_ note: Workspace.NoteSummary) -> some View {
        Button("Rename…") {
            renameText = note.title
            renameTarget = note
        }
        Button("Duplicate") {
            workspace.duplicateNote(id: note.id)
        }
        Button("Reveal in Finder") {
            workspace.revealNote(id: note.id)
        }
        Button(note.isFavorite ? "Remove Favorite" : "Favorite") {
            workspace.setFavorite(id: note.id, !note.isFavorite)
        }
        Button(note.isPinned ? "Unpin" : "Pin to Top") {
            workspace.setPinned(id: note.id, !note.isPinned)
        }
        Menu("Move to Folder") {
            if !note.folder.isEmpty {
                Button("Notes (top level)") {
                    workspace.moveNote(id: note.id, to: "")
                }
            }
            let destinations = workspace.folders.filter { $0 != note.folder }
            if !destinations.isEmpty {
                if !note.folder.isEmpty { Divider() }
                ForEach(destinations, id: \.self) { path in
                    Button(path.replacingOccurrences(of: "/", with: " / ")) {
                        workspace.moveNote(id: note.id, to: path)
                    }
                }
            }
        }
        Divider()
        Button("Delete…", role: .destructive) {
            deleteTarget = note
        }
    }

    // MARK: Toolbar

    private var sidebarToolbar: some View {
        HStack(spacing: 6) {
            Spacer(minLength: 0)

            SidebarIconButton(
                systemName: "square.and.pencil",
                help: "New Tab (⌘T)"
            ) {
                workspace.newTab()
            }

            SidebarIconButton(
                systemName: "folder.badge.plus",
                help: "New Folder"
            ) {
                beginNewFolder(in: workspace.selectedFolder)
            }

            Menu {
                Toggle("Favorites", isOn: $favoritesOnly)
                Toggle("Pinned", isOn: $pinnedOnly)
                if !workspace.allTags.isEmpty {
                    Divider()
                    ForEach(workspace.allTags, id: \.self) { tag in
                        Toggle("#\(tag)", isOn: Binding(
                            get: { selectedTags.contains(tag) },
                            set: { selectedTags.formUnion($0 ? [tag] : []); if !$0 { selectedTags.remove(tag) } }
                        ))
                    }
                }
                if hasFilters {
                    Divider()
                    Button("Clear Filters") {
                        selectedTags = []
                        favoritesOnly = false
                        pinnedOnly = false
                    }
                }
            } label: {
                SidebarIconLabel(
                    systemName: hasFilters
                        ? "line.3.horizontal.decrease.circle.fill"
                        : "line.3.horizontal.decrease.circle",
                    active: hasFilters
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Filter by tags, favorites, and pins")
            .accessibilityLabel("Filters")

            Menu {
                Button("New Note") { workspace.createNote() }
                Button("New Note at Top Level") { workspace.createNote(in: "") }
                Button("New Folder at Top Level…") { beginNewFolder(in: "") }
                if !workspace.templateNames.isEmpty {
                    Menu("New from Template") {
                        ForEach(workspace.templateNames, id: \.self) { name in
                            Button(name) { workspace.createNote(fromTemplateNamed: name) }
                        }
                    }
                }
                Button("Save as Template…") { workspace.beginSavingTemplate() }
                Button("Today’s Daily Note") { workspace.openDailyNote() }
                Divider()
                Button("Reveal Notes Folder") { workspace.revealNotesFolder() }
            } label: {
                SidebarIconLabel(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More note actions")
            .accessibilityLabel("More")

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.top, 7)
        .padding(.bottom, 5)
        .background(Theme.sidebarBackground)
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                if favoritesOnly {
                    filterChip("Favorites", systemImage: "star.fill") { favoritesOnly = false }
                }
                if pinnedOnly {
                    filterChip("Pinned", systemImage: "pin.fill") { pinnedOnly = false }
                }
                ForEach(Array(selectedTags).sorted(), id: \.self) { tag in
                    filterChip("#\(tag)", systemImage: "number") { selectedTags.remove(tag) }
                }
                if hasFilters {
                    Button("Clear") {
                        selectedTags = []
                        favoritesOnly = false
                        pinnedOnly = false
                    }
                    .buttonStyle(.plain)
                    .inkFont(9.5)
                    .foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
        }
    }

    private func filterChip(_ title: String, systemImage: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 3) {
                Image(systemName: systemImage)
                    .inkFont(7.5)
                Text(title)
                    .inkFont(9.5)
                Image(systemName: "xmark")
                    .inkFont(6.5)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Theme.accent.opacity(0.1)))
            .foregroundStyle(Theme.accent)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(title) filter")
        .accessibilityHint("Clears this filter")
    }

    private func beginNewFolder(in parent: String) {
        newFolderParent = parent
        newFolderName = ""
        showNewFolder = true
    }

    /// Keeps a freshly created folder visible by opening it and its ancestors.
    private func expand(_ path: String) {
        var current = path
        while !current.isEmpty {
            collapsedFolders.remove(current)
            let parent = (current as NSString).deletingLastPathComponent
            current = parent == "." ? "" : parent
        }
    }

    private func toggle(_ path: String) {
        if collapsedFolders.contains(path) {
            collapsedFolders.remove(path)
        } else {
            collapsedFolders.insert(path)
        }
    }

    private var footer: some View {
        VStack(spacing: 6) {
            Divider()

            HStack(spacing: 6) {
                if case .saving = workspace.saveState {
                    ProgressView()
                        .controlSize(.mini)
                        .frame(width: 12, height: 12)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: workspace.saveState.symbol)
                        .inkFont(9.5, weight: .medium)
                        .foregroundStyle(saveStateColor)
                        .accessibilityHidden(true)
                }
                Text(workspace.saveState.shortLabel)
                    .inkFont(10)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityLabel("Save status: \(workspace.saveState.shortLabel)")
                Spacer()
                Button {
                    workspace.revealNotesFolder()
                } label: {
                    Image(systemName: "folder")
                        .inkFont(10)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Reveal notes folder in Finder")
                .accessibilityLabel("Reveal notes folder")
            }

            Button {
                workspace.revealNotesFolder()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "internaldrive")
                        .inkFont(8.5)
                    Text(workspace.repositoryPath)
                        .inkFont(10, design: .monospaced)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .help(workspace.repositoryPath)
            .accessibilityLabel("Notes folder: \(workspace.repositoryPath)")
            .accessibilityHint("Reveals the notes folder in Finder")

            if case .failed(let message) = workspace.saveState {
                HStack(alignment: .top, spacing: 6) {
                    Text(message)
                        .inkFont(10)
                        .foregroundStyle(.red)
                        .lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(message)
                    Button("Retry") { workspace.saveNow() }
                        .buttonStyle(.borderless)
                        .inkFont(10, weight: .medium)
                        .help("Try saving again")
                        .accessibilityLabel("Try saving again")
                }
            }

            if let notice = workspace.notice {
                Text(notice)
                    .inkFont(10)
                    .foregroundStyle(Theme.accent)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(notice)
            }

            if let warning = workspace.folderWarning {
                Text(warning)
                    .inkFont(10)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(warning)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 9)
        .padding(.top, 4)
        .background(Theme.sidebarBackground)
    }

    private var saveStateColor: Color {
        switch workspace.saveState {
        case .saved: Theme.accent.opacity(0.85)
        case .saving: Theme.accent
        case .failed: .red
        }
    }
}

// MARK: - Toolbar buttons

private struct SidebarIconLabel: View {
    let systemName: String
    var active = false

    var body: some View {
        Image(systemName: systemName)
            .inkFont(13.5, weight: .regular)
            .foregroundStyle(active ? Theme.accent : Theme.secondaryInk)
            .frame(width: 28, height: 24)
            .contentShape(Rectangle())
    }
}

private struct SidebarIconButton: View {
    let systemName: String
    let help: String
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            SidebarIconLabel(systemName: systemName)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.primary.opacity(hovering ? 0.07 : 0))
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

import AppKit
import Combine
import Foundation
import InkdownCore

/// One open file in the built-in code workspace.
///
/// The text is published so the tab's dirty dot and the status bar update
/// while the reader types. Saving writes the same string back to disk.
@MainActor
final class CodeFile: ObservableObject, Identifiable {
    let id = UUID()

    @Published private(set) var url: URL
    @Published var text: String
    @Published private(set) var savedText: String

    init(url: URL, text: String) {
        self.url = url
        self.text = text
        savedText = text
    }

    var name: String { url.lastPathComponent }
    var language: CodeLanguage { CodeLanguage.detect(fileName: url.lastPathComponent) }
    var directoryURL: URL { url.deletingLastPathComponent() }
    var isDirty: Bool { text != savedText }

    func save() throws {
        try text.write(to: url, atomically: true, encoding: .utf8)
        savedText = text
    }

    func replaceText(fromDisk newText: String) {
        text = newText
        savedText = newText
    }

    func rename(to newURL: URL) {
        url = newURL
    }
}

/// One row in the project browser. Folders carry their children; files have
/// `nil` so `OutlineGroup` does not offer a disclosure arrow.
struct CodeTreeNode: Identifiable, Hashable, Sendable {
    let url: URL
    let name: String
    let isDirectory: Bool
    var children: [CodeTreeNode]?

    var id: URL { url }
}

enum CodeWorkspaceError: LocalizedError {
    case notAFile
    case notUTF8
    case tooLarge
    case binary

    var errorDescription: String? {
        switch self {
        case .notAFile: "The selected item is not a regular file."
        case .notUTF8: "The file is not UTF-8 text."
        case .tooLarge: "The file is larger than 5 MB."
        case .binary: "The file looks binary, not text."
        }
    }
}

/// The model for the built-in code workspace: a chosen project folder, a
/// browsable tree, open file tabs, and the run output for the active file.
///
/// This is intentionally a separate workspace from notes: it edits the files
/// in place, keeps its own security-scoped bookmark, and never loads them
/// into the note canvas.
@MainActor
final class CodeWorkspace: ObservableObject {
    static let windowID = "code-workspace"
    static let windowTitle = "Code"

    static let projectDefaultsKey = "inkdown.code.project-path"
    static let projectBookmarkKey = "inkdown.code.project-bookmark"
    static let sessionFilesKey = "inkdown.code.open-files"
    static let sessionActiveKey = "inkdown.code.active-file"

    private static let maximumTreeEntries = 20_000
    private static let maximumFileSize = 5 * 1024 * 1024
    private static let maximumOpenFiles = 40
    private static let ignoredDirectoryNames: Set<String> = [
        ".git", ".svn", ".hg", ".build", ".swiftpm", ".venv", ".tox",
        ".mypy_cache", ".pytest_cache", ".gradle", ".next", ".cache",
        ".idea", "DerivedData", "build", "dist", "node_modules", "Pods",
        "Carthage", "target", "vendor", "__pycache__", "bin", "obj",
    ]

    let runner = CodeRunner()
    let git = CodeGitService()

    @Published private(set) var projectURL: URL?
    @Published private(set) var projectKind: CodeProjectKind = .unknown
    @Published private(set) var tree: [CodeTreeNode] = []
    @Published private(set) var files: [CodeFile] = []
    @Published var activeFileID: UUID?
    @Published var selectedURL: URL?
    @Published var isShowingOutput = false
    @Published private(set) var notice: String?

    private var hasRestored = false
    private var securityScopeURL: URL?
    private var treeEntryCount = 0

    // MARK: Computed state

    var activeFile: CodeFile? {
        guard let activeFileID else { return nil }
        return files.first { $0.id == activeFileID }
    }

    var canRunActiveFile: Bool {
        activeFile?.language.isRunnable == true
    }

    var canBuildProject: Bool {
        projectURL != nil && projectKind.buildCommand != nil
    }

    var canTestProject: Bool {
        projectURL != nil && projectKind.testCommand != nil
    }

    var canRunProject: Bool {
        projectURL != nil && projectKind.runCommand != nil
    }

    var projectName: String? {
        projectURL?.lastPathComponent
    }

    var activeDirectory: URL? {
        if let selectedURL, isDirectory(selectedURL) { return selectedURL }
        if let activeFile { return activeFile.directoryURL }
        return projectURL
    }

    // MARK: Project lifecycle

    func restoreLastSessionIfNeeded() {
        guard !hasRestored else { return }
        hasRestored = true
        guard projectURL == nil, let url = Self.lastProjectURL() else { return }
        openProject(at: url, restoringSession: true)
    }

    func chooseAndOpenProject() {
        guard let url = Self.chooseProjectFolder() else { return }
        openProject(at: url)
    }

    func openProject(at url: URL, restoringSession: Bool = false) {
        let standardized = url.standardizedFileURL
        guard isDirectory(standardized) else {
            presentError("“\(standardized.lastPathComponent)” is not a folder.")
            return
        }

        if projectURL?.standardizedFileURL == standardized {
            refreshTree()
            return
        }

        guard confirmDiscardChanges() else { return }

        runner.stop()
        runner.clear()
        files.removeAll()
        activeFileID = nil
        selectedURL = nil
        isShowingOutput = false

        projectURL = standardized
        Self.rememberProject(standardized)
        activateSecurityScope(for: standardized)
        refreshTree()

        if restoringSession {
            restoreOpenFiles()
        }
        persistSession()
    }

    func closeProject() {
        guard projectURL != nil else { return }
        guard confirmDiscardChanges() else { return }

        runner.stop()
        runner.clear()
        files.removeAll()
        activeFileID = nil
        selectedURL = nil
        projectURL = nil
        projectKind = .unknown
        tree = []
        isShowingOutput = false
        git.clear()

        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Self.projectDefaultsKey)
        defaults.removeObject(forKey: Self.projectBookmarkKey)
        defaults.removeObject(forKey: Self.sessionFilesKey)
        defaults.removeObject(forKey: Self.sessionActiveKey)
        stopSecurityScope()
        flash("Closed the code project")
    }

    static func chooseProjectFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Open Project"
        panel.message = "Choose a folder to browse and edit as a code project."
        return panel.runModal() == .OK ? panel.url : nil
    }

    // MARK: Browser

    func refreshTree() {
        guard let projectURL else {
            tree = []
            projectKind = .unknown
            git.clear()
            return
        }
        treeEntryCount = 0
        tree = scan(projectURL, depth: 0)
        projectKind = CodeProjectKind.detect(
            fileNames: tree.filter { !$0.isDirectory }.map(\.name)
        )
        git.refresh(projectURL: projectURL)
        if treeEntryCount >= Self.maximumTreeEntries {
            flash("The project tree stopped after \(Self.maximumTreeEntries) files.")
        }
    }

    private func scan(_ directory: URL, depth: Int) -> [CodeTreeNode] {
        guard depth < 48, treeEntryCount < Self.maximumTreeEntries else { return [] }
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: []
        ) else {
            return []
        }

        var nodes: [CodeTreeNode] = []
        for entry in entries {
            guard treeEntryCount < Self.maximumTreeEntries else { break }
            let name = entry.lastPathComponent
            if name == ".DS_Store" { continue }

            let values = try? entry.resourceValues(
                forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
            )
            let isDirectory = values?.isDirectory == true
            if isDirectory {
                if Self.ignoredDirectoryNames.contains(name) { continue }
                if values?.isSymbolicLink == true { continue }
                treeEntryCount += 1
                let children = scan(entry, depth: depth + 1)
                nodes.append(
                    CodeTreeNode(
                        url: entry,
                        name: name,
                        isDirectory: true,
                        children: children
                    )
                )
            } else {
                treeEntryCount += 1
                nodes.append(
                    CodeTreeNode(
                        url: entry,
                        name: name,
                        isDirectory: false,
                        children: nil
                    )
                )
            }
        }

        return nodes.sorted { left, right in
            if left.isDirectory != right.isDirectory { return left.isDirectory }
            return left.name.localizedStandardCompare(right.name) == .orderedAscending
        }
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func revealProject() {
        guard let projectURL else { return }
        reveal(projectURL)
    }

    // MARK: Files and tabs

    func openFile(at url: URL, activate: Bool = true) {
        guard isRegularFile(url) else { return }

        if let existing = files.first(where: {
            $0.url.standardizedFileURL == url.standardizedFileURL
        }) {
            if activate {
                activeFileID = existing.id
                selectedURL = existing.url
            }
            return
        }

        guard files.count < Self.maximumOpenFiles else {
            presentError("Close a tab before opening another file.")
            return
        }

        do {
            let text = try Self.readText(at: url)
            let file = CodeFile(url: url, text: text)
            files.append(file)
            if activate {
                activeFileID = file.id
                selectedURL = url
            }
            persistSession()
        } catch {
            presentError("Could not open “\(url.lastPathComponent)”: \(error.localizedDescription)")
        }
    }

    func activate(_ file: CodeFile) {
        activeFileID = file.id
        selectedURL = file.url
        persistSession()
    }

    func closeActiveFile() {
        guard let activeFileID else { return }
        closeFile(id: activeFileID)
    }

    func closeFile(id: UUID) {
        guard let file = files.first(where: { $0.id == id }) else { return }
        guard confirmClose(file) else { return }

        let closingIndex = files.firstIndex { $0.id == id }
        files.removeAll { $0.id == id }

        if activeFileID == id {
            if let closingIndex, !files.isEmpty {
                let index = min(closingIndex, files.count - 1)
                activeFileID = files[index].id
                selectedURL = files[index].url
            } else {
                activeFileID = files.first?.id
                selectedURL = files.first?.url
            }
        }
        persistSession()
    }

    func closeOtherFiles(keeping id: UUID) {
        let others = files.filter { $0.id != id }
        guard !others.isEmpty else { return }

        if others.contains(where: \.isDirty) {
            let alert = NSAlert()
            alert.messageText = "Save changes to the other open files?"
            alert.informativeText = "Their edits are lost if you close them without saving."
            alert.addButton(withTitle: "Save All")
            alert.addButton(withTitle: "Discard Changes")
            alert.addButton(withTitle: "Cancel")
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                do {
                    try saveAll()
                } catch {
                    presentError("Could not save: \(error.localizedDescription)")
                    return
                }
            case .alertSecondButtonReturn:
                break
            default:
                return
            }
        }

        files = files.filter { $0.id == id }
        activeFileID = id
        selectedURL = files.first?.url
        persistSession()
    }

    func saveActive() {
        guard let file = activeFile else { return }
        do {
            try file.save()
            persistSession()
            git.refresh(projectURL: projectURL)
            flash("Saved \(file.name)")
        } catch {
            presentError("Could not save “\(file.name)”: \(error.localizedDescription)")
        }
    }

    func saveAll() throws {
        for file in files where file.isDirty {
            try file.save()
        }
        persistSession()
        git.refresh(projectURL: projectURL)
    }

    func revertActive() {
        guard let file = activeFile else { return }
        if file.isDirty {
            let alert = NSAlert()
            alert.messageText = "Revert “\(file.name)” to the saved file?"
            alert.informativeText = "Your unsaved edits will be lost."
            alert.addButton(withTitle: "Revert")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        do {
            let text = try Self.readText(at: file.url)
            file.replaceText(fromDisk: text)
            flash("Reverted \(file.name)")
        } catch {
            presentError("Could not reload “\(file.name)”: \(error.localizedDescription)")
        }
    }

    // MARK: File operations

    func promptForNewFile(in directory: URL? = nil) {
        guard projectURL != nil else {
            chooseAndOpenProject()
            return
        }
        guard let parent = directory ?? activeDirectory else { return }
        guard isDirectory(parent) else { return }

        let extensionHint = activeFile?.language.preferredExtension ?? "txt"
        let suggested = extensionHint.isEmpty ? "Untitled" : "Untitled.\(extensionHint)"
        guard let name = promptForName(
            title: "New File",
            message: "Create a file in “\(parent.lastPathComponent)”.",
            initial: suggested
        ) else { return }

        let url = parent.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath: url.path) else {
            presentError("“\(name)” already exists.")
            return
        }
        guard FileManager.default.createFile(atPath: url.path, contents: Data()) else {
            presentError("Could not create “\(name)”.")
            return
        }
        refreshTree()
        openFile(at: url)
    }

    func promptForNewFolder(in directory: URL? = nil) {
        guard projectURL != nil else {
            chooseAndOpenProject()
            return
        }
        guard let parent = directory ?? activeDirectory else { return }
        guard isDirectory(parent) else { return }

        guard let name = promptForName(
            title: "New Folder",
            message: "Create a folder in “\(parent.lastPathComponent)”.",
            initial: "New Folder"
        ) else { return }

        let url = parent.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath: url.path) else {
            presentError("“\(name)” already exists.")
            return
        }
        do {
            try FileManager.default.createDirectory(
                at: url,
                withIntermediateDirectories: false
            )
            refreshTree()
            selectedURL = url
        } catch {
            presentError("Could not create “\(name)”: \(error.localizedDescription)")
        }
    }

    func promptForRename(_ url: URL) {
        let oldName = url.lastPathComponent
        guard let typed = promptForName(
            title: "Rename",
            message: "Rename “\(oldName)”.",
            initial: oldName
        ) else { return }

        var newName = typed
        let oldExtension = (oldName as NSString).pathExtension
        if !isDirectory(url), !oldExtension.isEmpty,
           (newName as NSString).pathExtension.isEmpty {
            newName += ".\(oldExtension)"
        }
        guard newName != oldName else { return }

        let destination = url.deletingLastPathComponent().appendingPathComponent(newName)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            presentError("“\(newName)” already exists.")
            return
        }

        let source = url.standardizedFileURL
        let affected = files.filter { file in
            let path = file.url.standardizedFileURL.path
            return path == source.path || path.hasPrefix(source.path + "/")
        }
        for file in affected where file.isDirty {
            do {
                try file.save()
            } catch {
                presentError("Could not save “\(file.name)” before renaming.")
                return
            }
        }

        do {
            try FileManager.default.moveItem(at: url, to: destination)
            for file in affected {
                let filePath = file.url.standardizedFileURL.path
                let newURL: URL
                if filePath == source.path {
                    newURL = destination
                } else {
                    var suffix = String(filePath.dropFirst(source.path.count))
                    if suffix.hasPrefix("/") { suffix.removeFirst() }
                    newURL = destination.appendingPathComponent(suffix)
                }
                file.rename(to: newURL)
            }
            if selectedURL?.standardizedFileURL == source {
                selectedURL = destination
            }
            refreshTree()
            persistSession()
            flash("Renamed “\(oldName)” to “\(newName)”")
        } catch {
            presentError("Could not rename “\(oldName)”: \(error.localizedDescription)")
        }
    }

    func confirmDelete(_ url: URL) {
        guard url.standardizedFileURL != projectURL?.standardizedFileURL else {
            presentError("Close the project instead of deleting its root folder.")
            return
        }

        let alert = NSAlert()
        alert.messageText = "Move “\(url.lastPathComponent)” to the Trash?"
        alert.informativeText = "You can restore it from the Trash."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Move to Trash")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let source = url.standardizedFileURL
        let affected = files.filter { file in
            let path = file.url.standardizedFileURL.path
            return path == source.path || path.hasPrefix(source.path + "/")
        }
        files.removeAll { file in affected.contains { $0.id == file.id } }
        if !files.contains(where: { $0.id == activeFileID }) {
            activeFileID = files.first?.id
            selectedURL = files.first?.url
        }

        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            if let selectedURL {
                let path = selectedURL.standardizedFileURL.path
                if path == source.path || path.hasPrefix(source.path + "/") {
                    self.selectedURL = url.deletingLastPathComponent()
                }
            }
            refreshTree()
            persistSession()
            flash("Moved “\(url.lastPathComponent)” to the Trash")
        } catch {
            presentError("Could not move “\(url.lastPathComponent)” to the Trash: \(error.localizedDescription)")
        }
    }

    // MARK: Run

    func runActive() {
        guard let file = activeFile else { return }
        guard file.language.isRunnable else {
            isShowingOutput = true
            flash(
                "Run supports Swift, Python, JavaScript, Shell, Ruby, Go, and Java files. \(file.language.displayName) needs a project build."
            )
            return
        }
        do {
            if file.isDirty {
                try file.save()
            }
        } catch {
            presentError("Could not save “\(file.name)” before running: \(error.localizedDescription)")
            return
        }
        isShowingOutput = true
        runner.run(fileURL: file.url, language: file.language)
    }

    func stopRun() {
        runner.stop()
    }

    // MARK: Project commands

    func buildProject() {
        guard let command = projectKind.buildCommand else {
            flash("This project has no build command.")
            return
        }
        runProjectCommand(command)
    }

    func testProject() {
        guard let command = projectKind.testCommand else {
            flash("This project has no test command.")
            return
        }
        runProjectCommand(command)
    }

    func runProject() {
        guard let command = projectKind.runCommand else {
            flash("This project has no run command. Run the active file instead.")
            return
        }
        runProjectCommand(command)
    }

    private func runProjectCommand(_ command: CodeShellCommand) {
        guard let projectURL else { return }
        do {
            try saveAll()
        } catch {
            presentError("Could not save before running: \(error.localizedDescription)")
            return
        }
        isShowingOutput = true
        runner.run(command, in: projectURL)
    }

    // MARK: Session persistence

    private func persistSession() {
        guard projectURL != nil else { return }
        let defaults = UserDefaults.standard
        let paths = files.compactMap { relativePath(for: $0.url) }
        defaults.set(paths, forKey: Self.sessionFilesKey)
        if let activePath = activeFile.flatMap({ relativePath(for: $0.url) }) {
            defaults.set(activePath, forKey: Self.sessionActiveKey)
        } else {
            defaults.removeObject(forKey: Self.sessionActiveKey)
        }
    }

    private func restoreOpenFiles() {
        let defaults = UserDefaults.standard
        let paths = defaults.stringArray(forKey: Self.sessionFilesKey) ?? []
        let activePath = defaults.string(forKey: Self.sessionActiveKey)

        for path in paths {
            guard let url = fileURL(forRelativePath: path) else { continue }
            openFile(at: url, activate: false)
        }

        if let activePath, let url = fileURL(forRelativePath: activePath),
           let file = files.first(where: {
               $0.url.standardizedFileURL == url.standardizedFileURL
           }) {
            activeFileID = file.id
            selectedURL = file.url
        } else if activeFileID == nil {
            activeFileID = files.first?.id
            selectedURL = files.first?.url
        }
    }

    private func relativePath(for url: URL) -> String? {
        guard let root = projectURL?.standardizedFileURL else { return nil }
        let path = url.standardizedFileURL.path
        let base = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard path.hasPrefix(base) else { return nil }
        return String(path.dropFirst(base.count))
    }

    private func fileURL(forRelativePath path: String) -> URL? {
        guard let projectURL else { return nil }
        let root = projectURL.standardizedFileURL
        let candidate = root.appendingPathComponent(path).standardizedFileURL
        let base = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard candidate.path.hasPrefix(base) else { return nil }
        guard isRegularFile(candidate) else { return nil }
        return candidate
    }

    private static func lastProjectURL() -> URL? {
        let defaults = UserDefaults.standard
        if let bookmark = defaults.data(forKey: projectBookmarkKey) {
            var stale = false
            if let url = try? URL(
                resolvingBookmarkData: bookmark,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            ) {
                if stale { rememberProject(url) }
                return url
            }
        }
        if let path = defaults.string(forKey: projectDefaultsKey) {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { return nil }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return nil
    }

    private static func rememberProject(_ url: URL) {
        let standardized = url.standardizedFileURL
        let defaults = UserDefaults.standard
        defaults.set(standardized.path, forKey: projectDefaultsKey)
        if let bookmark = try? standardized.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            defaults.set(bookmark, forKey: projectBookmarkKey)
        }
    }

    // MARK: Security scope

    private func activateSecurityScope(for url: URL) {
        let standardized = url.standardizedFileURL
        if securityScopeURL?.standardizedFileURL == standardized { return }
        securityScopeURL?.stopAccessingSecurityScopedResource()
        securityScopeURL = standardized.startAccessingSecurityScopedResource()
            ? standardized
            : nil
    }

    private func stopSecurityScope() {
        securityScopeURL?.stopAccessingSecurityScopedResource()
        securityScopeURL = nil
    }

    // MARK: Helpers

    private func confirmClose(_ file: CodeFile) -> Bool {
        guard file.isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Save changes to “\(file.name)”?"
        alert.informativeText = "Your edits will be lost if you close without saving."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            do {
                try file.save()
                return true
            } catch {
                presentError("Could not save “\(file.name)”: \(error.localizedDescription)")
                return false
            }
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    private func confirmDiscardChanges() -> Bool {
        let dirty = files.filter(\.isDirty)
        guard !dirty.isEmpty else { return true }
        let alert = NSAlert()
        alert.messageText = "Save changes to \(dirty.count) open file\(dirty.count == 1 ? "" : "s")?"
        alert.informativeText = "Your edits are lost if you continue without saving."
        alert.addButton(withTitle: "Save All")
        alert.addButton(withTitle: "Discard Changes")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            do {
                try saveAll()
                return true
            } catch {
                presentError("Could not save: \(error.localizedDescription)")
                return false
            }
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    private func promptForName(
        title: String,
        message: String,
        initial: String
    ) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = initial
        field.placeholderString = "Name"
        field.font = NSFont.systemFont(ofSize: 13)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        field.selectText(nil)

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        guard !name.contains("/"), !name.contains(":"),
              name != ".", name != ".." else {
            presentError("Use a name without “/” or “:”.")
            return nil
        }
        return name
    }

    private func presentError(_ message: String) {
        flash(message)
        let alert = NSAlert()
        alert.messageText = "Code Workspace"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func flash(_ message: String) {
        notice = message
        let current = message
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard let self, self.notice == current else { return }
            self.notice = nil
        }
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    private func isRegularFile(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && !isDirectory.boolValue
    }

    private static func readText(at url: URL) throws -> String {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true else { throw CodeWorkspaceError.notAFile }
        if let size = values.fileSize, size > maximumFileSize {
            throw CodeWorkspaceError.tooLarge
        }

        let data = try Data(contentsOf: url)
        guard data.count <= maximumFileSize else { throw CodeWorkspaceError.tooLarge }
        if data.prefix(8_192).contains(0) { throw CodeWorkspaceError.binary }
        guard var text = String(data: data, encoding: .utf8) else {
            throw CodeWorkspaceError.notUTF8
        }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        return text
    }
}

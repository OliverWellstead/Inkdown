import Foundation
#if os(macOS)
import AppKit
#endif

public struct StoredDocument: Sendable {
    public var document: CanvasDocument
    public var url: URL
    /// Folder path relative to the notes root, empty for the top level.
    public var folder: String

    public init(document: CanvasDocument, url: URL, folder: String = "") {
        self.document = document
        self.url = url
        self.folder = folder
    }
}

public struct LoadReport: Sendable {
    public var documents: [StoredDocument]
    public var errors: [String]

    public init(documents: [StoredDocument] = [], errors: [String] = []) {
        self.documents = documents
        self.errors = errors
    }
}

/// Reads and writes `.inkdown` documents in one dedicated, user-visible folder.
///
/// The vault engine itself lives in Rust (`Backend/`). This type keeps the
/// Swift-facing API, folder-path helpers, sandbox bookmarks and recovery
/// decoding; every file operation goes through the C ABI in `RustBackend`.
public struct NotesRepository: Sendable {
    public static let fileExtension = "inkdown"
    public static let imagesFolderName = "images"
    public static let trashFolderName = ".trash"
    public static let backupsFolderName = ".backups"
    public static let templatesFolderName = ".templates"
    public static let versionsFolderName = ".versions"
    public static let imageExtensions = [
        "png", "jpg", "jpeg", "gif", "heic", "tiff", "webp", "svg", "avif", "bmp",
    ]

    public let folderURL: URL

    public init(folderURL: URL) {
        self.folderURL = folderURL
    }

    private var backend: RustBackend {
        RustBackend(vaultURL: folderURL)
    }

    /// Pasted images live in a sibling folder so the note files stay small.
    public var imagesURL: URL {
        folderURL.appendingPathComponent(Self.imagesFolderName, isDirectory: true)
    }

    public var trashURL: URL {
        folderURL.appendingPathComponent(Self.trashFolderName, isDirectory: true)
    }

    public var backupsURL: URL {
        folderURL.appendingPathComponent(Self.backupsFolderName, isDirectory: true)
    }

    public var templatesURL: URL {
        folderURL.appendingPathComponent(Self.templatesFolderName, isDirectory: true)
    }

    /// Resolves a stored image reference to the file in `images/`.
    /// References without an extension try the supported image extensions.
    public func imageURL(named name: String) -> URL? {
        let clean = (name as NSString).lastPathComponent
        guard !clean.isEmpty else { return nil }
        let direct = imagesURL.appendingPathComponent(clean)
        if FileManager.default.fileExists(atPath: direct.path) {
            return direct
        }
        guard !clean.contains(".") else { return nil }
        for ext in Self.imageExtensions {
            let candidate = direct.appendingPathExtension(ext)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    /// UserDefaults keys written by Settings when the writer chooses a vault.
    /// The bookmark is what survives an App Sandbox relaunch; the plain path
    /// remains for older installs and for command-line/test runs.
    public static let preferredFolderDefaultsKey = "inkdown.notes-folder"
    public static let preferredFolderBookmarkKey = "inkdown.notes-folder-bookmark"
    public static let recentFoldersDefaultsKey = "inkdown.recent-notes-folders"

    private final class SecurityScopeHolder: @unchecked Sendable {
        let lock = NSLock()
        var url: URL?
    }
    private static let securityScope = SecurityScopeHolder()

    /// Persist both forms of the chosen vault. The bookmark is created with
    /// the security scope so a sandboxed build can reopen it on next launch.
    public static func rememberPreferredFolder(_ url: URL) {
        let standard = UserDefaults.standard
        let standardized = url.standardizedFileURL
        standard.set(standardized.path, forKey: preferredFolderDefaultsKey)
        #if os(macOS)
        if let bookmark = try? standardized.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            standard.set(bookmark, forKey: preferredFolderBookmarkKey)
        }
        #endif
        var recent = standard.stringArray(forKey: recentFoldersDefaultsKey) ?? []
        recent.removeAll { $0 == standardized.path }
        recent.insert(standardized.path, at: 0)
        standard.set(Array(recent.prefix(8)), forKey: recentFoldersDefaultsKey)
    }

    public static func recentFolderURLs() -> [URL] {
        (UserDefaults.standard.stringArray(forKey: recentFoldersDefaultsKey) ?? [])
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            .filter { url in
                var isDirectory: ObjCBool = false
                return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
                    && isDirectory.boolValue
            }
    }

    public static func preferredFolderURL() -> URL? {
        let standard = UserDefaults.standard
        #if os(macOS)
        if let bookmark = standard.data(forKey: preferredFolderBookmarkKey) {
            var stale = false
            if let url = try? URL(
                resolvingBookmarkData: bookmark,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            ) {
                if stale { rememberPreferredFolder(url) }
                activateSecurityScope(for: url)
                return url
            }
        }
        #endif
        guard let path = standard.string(forKey: preferredFolderDefaultsKey),
              !path.isEmpty else { return nil }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return nil }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        #if os(macOS)
        activateSecurityScope(for: url)
        #endif
        return url
    }

    #if os(macOS)
    /// Keep the scope open for the lifetime of the process. Calling
    /// `startAccessingSecurityScopedResource` on every path lookup would leak
    /// balanced accesses and eventually make the folder unreadable.
    private static func activateSecurityScope(for url: URL) {
        securityScope.lock.lock()
        defer { securityScope.lock.unlock() }
        let standardized = url.standardizedFileURL
        if securityScope.url?.standardizedFileURL == standardized { return }
        securityScope.url?.stopAccessingSecurityScopedResource()
        securityScope.url = standardized.startAccessingSecurityScopedResource() ? standardized : nil
    }
    #endif

    /// The user-selected vault when one exists, otherwise `~/Documents/Inkdown`,
    /// falling back to Application Support if Documents is unavailable.
    public static func makeDefault() -> NotesRepository {
        let fileManager = FileManager.default
        let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser
        let preferred = preferredFolderURL()
            ?? documents.appendingPathComponent("Inkdown", isDirectory: true)

        do {
            try fileManager.createDirectory(at: preferred, withIntermediateDirectories: true)
            return NotesRepository(folderURL: preferred)
        } catch {
            let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.homeDirectoryForCurrentUser
            let fallback = support
                .appendingPathComponent("Inkdown", isDirectory: true)
                .appendingPathComponent("Notes", isDirectory: true)
            try? fileManager.createDirectory(at: fallback, withIntermediateDirectories: true)
            return NotesRepository(folderURL: fallback)
        }
    }

    /// Stable identity for this notes folder, used to key session state. The
    /// marker travels with the vault, so moving the folder no longer loses its
    /// open tabs the way an absolute-path key did.
    public var vaultIdentifier: String {
        let marker = folderURL.appendingPathComponent(".inkdown-vault")
        if let existing = try? String(contentsOf: marker, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !existing.isEmpty {
            return existing
        }
        let identifier = UUID().uuidString
        try? identifier.write(to: marker, atomically: true, encoding: .utf8)
        return identifier
    }

    /// True when a folder has no user content. A stray `.DS_Store` does not
    /// count, so selecting a freshly created Finder folder still offers the
    /// copy-existing-notes migration.
    public static func isFolderEmpty(_ url: URL) -> Bool {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: nil
        ) else { return false }
        return contents.allSatisfy { $0.lastPathComponent == ".DS_Store" }
    }

    /// Copies a whole library into an empty destination, including backups,
    /// templates, images, and the vault marker. Used by the Folder migration
    /// action; the source is left untouched so the writer can verify first.
    @discardableResult
    public static func copyLibrary(from source: URL, to destination: URL) throws -> Int {
        let fileManager = FileManager.default
        let source = source.standardizedFileURL
        let destination = destination.standardizedFileURL
        guard source != destination else { return 0 }
        let sourcePath = source.path
        let destinationPath = destination.path
        guard !destinationPath.hasPrefix(sourcePath + "/") else {
            throw CocoaError(.fileWriteInvalidFileName, userInfo: [
                NSLocalizedDescriptionKey: "The destination can’t be inside the current notes folder.",
            ])
        }
        guard isFolderEmpty(destination) else {
            throw CocoaError(.fileWriteFileExists, userInfo: [
                NSLocalizedDescriptionKey: "Choose an empty folder for the copy.",
            ])
        }
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        var copied = 0
        for item in try fileManager.contentsOfDirectory(at: source, includingPropertiesForKeys: nil) {
            guard item.lastPathComponent != ".DS_Store" else { continue }
            let target = destination.appendingPathComponent(item.lastPathComponent)
            try fileManager.copyItem(at: item, to: target)
            copied += 1
        }
        return copied
    }

    public func prepare() throws {
        _ = try backend.call("prepare")
    }

    /// Folder path relative to the notes root. Empty means the top level.
    public func folderPath(for url: URL) -> String {
        let root = folderURL.standardizedFileURL.path
        let path = url.deletingLastPathComponent().standardizedFileURL.path
        guard path != root, path.hasPrefix(root + "/") else { return "" }
        return String(path.dropFirst(root.count + 1))
    }

    public func folderURL(for path: String) -> URL {
        let clean = Self.normalizedFolderPath(path)
        return clean.isEmpty
            ? folderURL
            : folderURL.appendingPathComponent(clean, isDirectory: true)
    }

    /// Every user-created folder under the notes root, sorted for the sidebar.
    /// The throwing variant lets callers surface a folder that disappeared or
    /// became unreadable instead of showing an empty library.
    public func listFolders() -> [String] {
        (try? listFoldersThrowing()) ?? []
    }

    public func listFoldersThrowing() throws -> [String] {
        let payload = try backend.call("list_folders")
        return try backend.decode(BackendFolderList.self, from: payload).folders
    }

    @discardableResult
    public func createFolder(named name: String, in parent: String = "") throws -> String {
        let payload = try backend.call("create_folder", ["name": name, "parent": parent])
        return try backend.decode(BackendPathResult.self, from: payload).path
    }

    /// Moves a folder (and its entire subtree) into `parent`, creating the
    /// parent if needed. A name collision gets a numbered suffix rather than
    /// overwriting the existing folder. Returns the new relative folder path.
    @discardableResult
    public func moveFolder(_ path: String, into parent: String) throws -> String {
        let payload = try backend.call("move_folder", ["path": path, "parent": parent])
        return try backend.decode(BackendPathResult.self, from: payload).path
    }

    /// Renames a folder in place, keeping its notes and subfolders. A name
    /// collision gets a numbered suffix rather than replacing the existing
    /// folder. Returns the new relative folder path.
    @discardableResult
    public func renameFolder(_ path: String, to name: String) throws -> String {
        let payload = try backend.call("rename_folder", ["path": path, "name": name])
        return try backend.decode(BackendPathResult.self, from: payload).path
    }

    /// Removes a folder only when it is empty. Deleting a folder that still
    /// contains notes would destroy them, so that case is rejected.
    public func removeEmptyFolder(_ path: String) throws {
        _ = try backend.call("remove_empty_folder", ["path": path])
    }

    public func loadAll() -> LoadReport {
        var report = LoadReport()
        do {
            let payload = try backend.call("load_all")
            let wire = try backend.decode(BackendLoadReport.self, from: payload)
            let decoder = Self.makeDecoder()
            report.errors.append(contentsOf: wire.errors)
            for entry in wire.documents {
                let url = URL(fileURLWithPath: entry.url)
                let result = Self.decodeDocument(entry, decoder: decoder)
                guard let document = result.document else {
                    report.errors.append(
                        "Couldn’t read \(url.lastPathComponent): the document is not valid JSON."
                    )
                    continue
                }
                report.documents.append(StoredDocument(
                    document: document,
                    url: url,
                    folder: entry.folder
                ))
                if result.recovered {
                    report.errors.append("Recovered readable parts of \(url.lastPathComponent).")
                }
            }
            report.documents.sort { $0.document.updatedAt > $1.document.updatedAt }
        } catch {
            report.errors.append("Couldn’t open \(folderURL.path): \(error.localizedDescription)")
        }
        return report
    }

    /// Saves into the note's current folder, or the top level for a new note.
    @discardableResult
    public func save(_ document: CanvasDocument, at existingURL: URL?) throws -> URL {
        let folder = existingURL.map(folderPath(for:)) ?? ""
        return try save(document, at: existingURL, folder: folder)
    }

    /// Saves into `folder`; when `existingURL` lives in another folder the note
    /// is moved there. Passing the same title into a new folder gets a unique
    /// file name instead of overwriting an existing note.
    @discardableResult
    public func save(
        _ document: CanvasDocument,
        at existingURL: URL?,
        folder: String,
        renameFile: Bool = true
    ) throws -> URL {
        var parameters: [String: Any] = [
            "document": try Self.encode(document),
            "folder": folder,
            "renameFile": renameFile,
        ]
        if let existingURL {
            parameters["existingURL"] = existingURL.path
        }
        let payload = try backend.call("save", parameters)
        let result = try backend.decode(BackendSaveResult.self, from: payload)
        return URL(fileURLWithPath: result.url)
    }

    /// Deletes move into a hidden trash folder so a mistaken deletion can be
    /// undone from the File menu.
    public func delete(at url: URL) throws {
        _ = try backend.call("delete", ["url": url.path])
    }

    public func deletePermanently(at url: URL) throws {
        _ = try backend.call("delete_permanently", ["url": url.path])
    }

    /// A note the user permanently deleted must not survive in its recovery
    /// copies. Backups carry the document UUID, so match on content rather
    /// than on the (possibly disambiguated) file name.
    public func deleteBackups(for documentID: UUID) {
        _ = try? backend.call("delete_backups", ["documentID": documentID.uuidString])
    }

    public func trashedDocuments() -> [StoredDocument] {
        (try? trashedDocumentsThrowing()) ?? []
    }

    public func trashedDocumentsThrowing() throws -> [StoredDocument] {
        let payload = try backend.call("trashed_documents")
        let wire = try backend.decode(BackendDocumentList.self, from: payload)
        return Self.decodeDocuments(wire.documents)
    }

    /// Restore points can still reference images after the live note changes.
    /// They count as durable references until the backup ages out.
    public func backedUpDocuments() -> [StoredDocument] {
        (try? backedUpDocumentsThrowing()) ?? []
    }

    public func backedUpDocumentsThrowing() throws -> [StoredDocument] {
        let payload = try backend.call("backed_up_documents")
        let wire = try backend.decode(BackendDocumentList.self, from: payload)
        return Self.decodeDocuments(wire.documents)
    }

    /// Restores one trashed note to the top level and returns its new URL.
    @discardableResult
    public func restoreTrash(at url: URL) throws -> URL {
        let payload = try backend.call("restore_trash", ["url": url.path])
        let result = try backend.decode(BackendURLResult.self, from: payload)
        return URL(fileURLWithPath: result.url)
    }

    /// Restores every trashed note to the top level. Returns the restored URLs.
    @discardableResult
    public func restoreTrash() throws -> [URL] {
        let payload = try backend.call("restore_trash")
        let result = try backend.decode(BackendURLList.self, from: payload)
        return result.urls.map { URL(fileURLWithPath: $0) }
    }

    public func emptyTrash() throws {
        _ = try backend.call("empty_trash")
    }

    /// Backups for a title, optionally including the name of the file a note
    /// currently occupies. A note whose filename was disambiguated with a UUID
    /// suffix keeps its backups reachable through the second base name.
    public func backupFiles(for documentTitle: String, currentURL: URL? = nil) -> [URL] {
        (try? backupFilesThrowing(for: documentTitle, currentURL: currentURL)) ?? []
    }

    public func backupFilesThrowing(for documentTitle: String, currentURL: URL? = nil) throws -> [URL] {
        var parameters: [String: Any] = ["title": documentTitle]
        if let currentURL {
            parameters["currentURL"] = currentURL.path
        }
        let payload = try backend.call("backup_files", parameters)
        let result = try backend.decode(BackendURLList.self, from: payload)
        return result.urls.map { URL(fileURLWithPath: $0) }
    }

    public func saveTemplate(_ document: CanvasDocument, name: String) throws {
        var copy = document
        copy.templateName = name
        copy.isFavorite = nil
        copy.isPinned = nil
        let payload = try backend.call("save_template", [
            "document": try Self.encode(copy),
            "name": name,
        ])
        _ = payload
    }

    public func templates() -> [(name: String, document: CanvasDocument)] {
        (try? templateList()) ?? []
    }

    public func templateList() throws -> [(name: String, document: CanvasDocument)] {
        let payload = try backend.call("templates")
        let wire = try backend.decode(BackendTemplateList.self, from: payload)
        let decoder = Self.makeDecoder()
        return wire.templates.compactMap { entry in
            guard let document = try? decoder.decode(
                CanvasDocument.self,
                from: Data(entry.text.utf8)
            ) else { return nil }
            return (entry.name, document)
        }
    }

    public func imageFiles() -> [URL] {
        guard let payload = try? backend.call("image_files"),
              let result = try? backend.decode(BackendURLList.self, from: payload) else {
            return []
        }
        return result.urls.map { URL(fileURLWithPath: $0) }
    }

    /// Removes image files no document references. Returns the deleted names.
    @discardableResult
    public func removeUnreferencedImages(referenced: Set<String>) throws -> [String] {
        let payload = try backend.call("remove_unreferenced_images", [
            "referenced": referenced.sorted(),
        ])
        return try backend.decode(BackendRemovedResult.self, from: payload).removed
    }

    /// Writes image data into `images/` and returns the generated name
    /// (without extension) used by `[[name]]` references.
    @discardableResult
    public func storeImage(
        _ data: Data,
        fileExtension: String = "png",
        date: Date = Date()
    ) throws -> String {
        try backend.storeImage(data, fileExtension: fileExtension, date: date)
    }

    public func revealInFinder() {
        #if os(macOS)
        NSWorkspace.shared.activateFileViewerSelecting([folderURL])
        #endif
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private static func encode(_ document: CanvasDocument) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return String(decoding: try encoder.encode(document), as: UTF8.self)
    }

    private static func decodeDocument(
        _ entry: BackendDocument,
        decoder: JSONDecoder
    ) -> (document: CanvasDocument?, recovered: Bool) {
        let data = Data(entry.text.utf8)
        if let document = try? decoder.decode(CanvasDocument.self, from: data) {
            return (document, false)
        }
        if let recovered = CanvasDocumentRecovery.decode(data) {
            return (recovered, true)
        }
        return (nil, false)
    }

    private static func decodeDocuments(_ entries: [BackendDocument]) -> [StoredDocument] {
        let decoder = makeDecoder()
        return entries.compactMap { entry in
            guard let document = decodeDocument(entry, decoder: decoder).document else {
                return nil
            }
            return StoredDocument(
                document: document,
                url: URL(fileURLWithPath: entry.url),
                folder: entry.folder
            )
        }
        .sorted { $0.document.updatedAt > $1.document.updatedAt }
    }

    private static func normalizedFolderPath(_ path: String) -> String {
        path.split(separator: "/")
            .map(String.init)
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." }
            .joined(separator: "/")
    }

    public static func sanitizedFilename(_ title: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>\n\r\t")
        var cleaned = title
            .components(separatedBy: forbidden)
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        while cleaned.contains("  ") {
            cleaned = cleaned.replacingOccurrences(of: "  ", with: " ")
        }
        while cleaned.hasPrefix(".") {
            cleaned.removeFirst()
        }
        if cleaned.count > 64 {
            cleaned = String(cleaned.prefix(64)).trimmingCharacters(in: .whitespaces)
        }
        return cleaned.isEmpty ? "Untitled" : cleaned
    }
}

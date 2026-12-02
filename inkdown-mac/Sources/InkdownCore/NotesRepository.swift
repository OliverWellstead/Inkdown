import Foundation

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
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: folderURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: imagesURL, withIntermediateDirectories: true)
        _ = vaultIdentifier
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
        try prepare()
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            throw CocoaError(.fileReadUnknown, userInfo: [
                NSLocalizedDescriptionKey: "Couldn’t read the notes folder.",
            ])
        }

        var paths: Set<String> = []
        for case let url as URL in enumerator {
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                continue
            }
            if url.lastPathComponent == Self.imagesFolderName,
               url.deletingLastPathComponent().standardizedFileURL == folderURL.standardizedFileURL {
                enumerator.skipDescendants()
                continue
            }
            let relative = folderPath(forDirectory: url)
            if !relative.isEmpty { paths.insert(relative) }
        }
        return paths.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    @discardableResult
    public func createFolder(named name: String, in parent: String = "") throws -> String {
        try prepare()
        let component = Self.sanitizedFilename(name)
        guard component != "Untitled" || !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let parentPath = Self.normalizedFolderPath(parent)
        let parentURL = folderURL(for: parentPath)
        // Creating “Archive” twice should make two distinct folders, not
        // silently reopen the first one.
        var url = parentURL.appendingPathComponent(component, isDirectory: true)
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = parentURL.appendingPathComponent("\(component) \(counter)", isDirectory: true)
            counter += 1
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return folderPath(forDirectory: url)
    }

    /// Moves a folder (and its entire subtree) into `parent`, creating the
    /// parent if needed. A name collision gets a numbered suffix rather than
    /// overwriting the existing folder. Returns the new relative folder path.
    @discardableResult
    public func moveFolder(_ path: String, into parent: String) throws -> String {
        try prepare()
        let sourcePath = Self.normalizedFolderPath(path)
        let parentPath = Self.normalizedFolderPath(parent)
        guard !sourcePath.isEmpty else {
            throw CocoaError(.fileWriteInvalidFileName, userInfo: [
                NSLocalizedDescriptionKey: "The notes root can’t be moved.",
            ])
        }
        guard parentPath != sourcePath,
              !parentPath.hasPrefix(sourcePath + "/") else {
            throw CocoaError(.fileWriteInvalidFileName, userInfo: [
                NSLocalizedDescriptionKey: "A folder can’t be moved inside itself.",
            ])
        }

        let fileManager = FileManager.default
        let sourceURL = folderURL(for: sourcePath)
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: sourceURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw CocoaError(.fileNoSuchFile, userInfo: [
                NSLocalizedDescriptionKey: "The folder no longer exists.",
            ])
        }

        let currentParent = sourceURL.deletingLastPathComponent().standardizedFileURL
        let destinationParent = folderURL(for: parentPath)
        if currentParent == destinationParent.standardizedFileURL {
            return sourcePath
        }
        try fileManager.createDirectory(at: destinationParent, withIntermediateDirectories: true)

        let name = sourceURL.lastPathComponent
        // `images` at the root is the attachment store, not a note folder.
        // Moving a folder with that name there must not make its notes vanish.
        let safeName = parentPath.isEmpty && name == Self.imagesFolderName
            ? "\(name) 2"
            : name
        var destination = destinationParent.appendingPathComponent(safeName, isDirectory: true)
        var counter = 2
        while fileManager.fileExists(atPath: destination.path) {
            destination = destinationParent
                .appendingPathComponent("\(safeName) \(counter)", isDirectory: true)
            counter += 1
        }
        try fileManager.moveItem(at: sourceURL, to: destination)
        return folderPath(forDirectory: destination)
    }

    /// Renames a folder in place, keeping its notes and subfolders. A name
    /// collision gets a numbered suffix rather than replacing the existing
    /// folder. Returns the new relative folder path.
    @discardableResult
    public func renameFolder(_ path: String, to name: String) throws -> String {
        try prepare()
        let sourcePath = Self.normalizedFolderPath(path)
        guard !sourcePath.isEmpty else {
            throw CocoaError(.fileWriteInvalidFileName, userInfo: [
                NSLocalizedDescriptionKey: "The notes root can’t be renamed.",
            ])
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CocoaError(.fileWriteInvalidFileName, userInfo: [
                NSLocalizedDescriptionKey: "A folder needs a name.",
            ])
        }

        let fileManager = FileManager.default
        let sourceURL = folderURL(for: sourcePath)
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: sourceURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw CocoaError(.fileNoSuchFile, userInfo: [
                NSLocalizedDescriptionKey: "The folder no longer exists.",
            ])
        }

        let component = Self.sanitizedFilename(trimmed)
        if component == sourceURL.lastPathComponent {
            return sourcePath
        }
        let parentPath = Self.normalizedFolderPath((sourcePath as NSString).deletingLastPathComponent)
        let destinationParent = folderURL(for: parentPath)
        var destination = destinationParent.appendingPathComponent(component, isDirectory: true)

        // A case-insensitive volume reports the case-only destination as
        // existing because it is the same directory. Rename through a
        // temporary name so changing “Archive” to “archive” actually works.
        if sourceURL.lastPathComponent.caseInsensitiveCompare(component) == .orderedSame {
            let temporary = destinationParent.appendingPathComponent(
                ".rename-\(UUID().uuidString)",
                isDirectory: true
            )
            try fileManager.moveItem(at: sourceURL, to: temporary)
            do {
                try fileManager.moveItem(at: temporary, to: destination)
                return folderPath(forDirectory: destination)
            } catch {
                // Another folder really does own that name on a case-sensitive
                // volume. Put the source back and fall through to a suffix.
                try? fileManager.moveItem(at: temporary, to: sourceURL)
            }
        }

        var counter = 2
        while fileManager.fileExists(atPath: destination.path) {
            destination = destinationParent
                .appendingPathComponent("\(component) \(counter)", isDirectory: true)
            counter += 1
        }
        try fileManager.moveItem(at: sourceURL, to: destination)
        return folderPath(forDirectory: destination)
    }

    /// Removes a folder only when it is empty. Deleting a folder that still
    /// contains notes would destroy them, so that case is rejected.
    public func removeEmptyFolder(_ path: String) throws {
        try prepare()
        let clean = Self.normalizedFolderPath(path)
        guard !clean.isEmpty else {
            throw CocoaError(.fileWriteInvalidFileName, userInfo: [
                NSLocalizedDescriptionKey: "The notes root can’t be deleted.",
            ])
        }
        let url = folderURL(for: clean)
        let contents = try FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: nil
        )
        guard contents.isEmpty else {
            throw NSError(
                domain: "Inkdown",
                code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey: "The folder still contains notes or folders. Move them out first.",
                ]
            )
        }
        try FileManager.default.removeItem(at: url)
    }

    public func loadAll() -> LoadReport {
        var report = LoadReport()
        let fileManager = FileManager.default

        do {
            try prepare()
            let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey]
            guard let enumerator = fileManager.enumerator(
                at: folderURL,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else {
                return report
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601

            for case let url as URL in enumerator {
                // One unreadable entry should never hide the rest of the library.
                guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
                if values.isDirectory == true {
                    if [Self.imagesFolderName, Self.trashFolderName, Self.backupsFolderName, Self.templatesFolderName].contains(url.lastPathComponent),
                       url.deletingLastPathComponent().standardizedFileURL == folderURL.standardizedFileURL {
                        enumerator.skipDescendants()
                    }
                    continue
                }
                guard url.pathExtension.lowercased() == Self.fileExtension else { continue }
                do {
                    let data = try Data(contentsOf: url)
                    if let document = try? decoder.decode(CanvasDocument.self, from: data) {
                        report.documents.append(StoredDocument(
                            document: document,
                            url: url,
                            folder: folderPath(for: url)
                        ))
                    } else if let recovered = CanvasDocumentRecovery.decode(data) {
                        report.documents.append(StoredDocument(
                            document: recovered,
                            url: url,
                            folder: folderPath(for: url)
                        ))
                        report.errors.append("Recovered readable parts of \(url.lastPathComponent).")
                    } else {
                        report.errors.append("Couldn’t read \(url.lastPathComponent): the document is not valid JSON.")
                    }
                } catch {
                    report.errors.append("Couldn’t read \(url.lastPathComponent): \(error.localizedDescription)")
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
        try prepare()
        let fileManager = FileManager.default
        let directory = folderURL(for: folder)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let desiredBase = Self.sanitizedFilename(document.title)
        let targetURL: URL

        if let existingURL {
            let existingBase = existingURL.deletingPathExtension().lastPathComponent
            let sameFolder = existingURL.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL
            if sameFolder && (existingBase == desiredBase || existingBase.hasPrefix(desiredBase + " (")) {
                targetURL = existingURL
            } else if sameFolder && !renameFile {
                // Automatic-title notes update the in-memory title on every
                // keystroke; keep the existing file name until the rename is
                // deliberately committed instead of churning the disk.
                targetURL = existingURL
            } else {
                targetURL = uniqueURL(base: desiredBase, id: document.id, in: directory)
            }
        } else {
            targetURL = uniqueURL(base: desiredBase, id: document.id, in: directory)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(document)

        if fileManager.fileExists(atPath: targetURL.path) {
            try backupFile(at: targetURL)
        }
        try data.write(to: targetURL, options: .atomic)

        if let existingURL, existingURL != targetURL {
            try? fileManager.removeItem(at: existingURL)
        }
        return targetURL
    }

    /// Deletes move into a hidden trash folder so a mistaken deletion can be
    /// undone from the File menu.
    public func delete(at url: URL) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: trashURL, withIntermediateDirectories: true)
        let base = url.deletingPathExtension().lastPathComponent
        var destination = trashURL.appendingPathComponent(base).appendingPathExtension(Self.fileExtension)
        var counter = 2
        while fileManager.fileExists(atPath: destination.path) {
            destination = trashURL
                .appendingPathComponent("\(base)-\(counter)")
                .appendingPathExtension(Self.fileExtension)
            counter += 1
        }
        try fileManager.moveItem(at: url, to: destination)
    }

    public func deletePermanently(at url: URL) throws {
        let documentID = trashedDocuments()
            .first { $0.url.standardizedFileURL == url.standardizedFileURL }?
            .document.id
        try FileManager.default.removeItem(at: url)
        if let documentID { deleteBackups(for: documentID) }
    }

    /// A note the user permanently deleted must not survive in its recovery
    /// copies. Backups carry the document UUID, so match on content rather
    /// than on the (possibly disambiguated) file name.
    public func deleteBackups(for documentID: UUID) {
        let fileManager = FileManager.default
        guard let urls = try? fileManager.contentsOfDirectory(
            at: backupsURL,
            includingPropertiesForKeys: nil
        ) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        for url in urls where url.pathExtension.lowercased() == Self.fileExtension {
            guard let data = try? Data(contentsOf: url),
                  let document = (try? decoder.decode(CanvasDocument.self, from: data))
                    ?? CanvasDocumentRecovery.decode(data),
                  document.id == documentID else { continue }
            try? fileManager.removeItem(at: url)
        }
    }

    public func trashedDocuments() -> [StoredDocument] {
        (try? trashedDocumentsThrowing()) ?? []
    }

    public func trashedDocumentsThrowing() throws -> [StoredDocument] {
        try documentsThrowing(in: trashURL)
    }

    /// Restore points can still reference images after the live note changes.
    /// They count as durable references until the backup ages out.
    public func backedUpDocuments() -> [StoredDocument] {
        (try? backedUpDocumentsThrowing()) ?? []
    }

    public func backedUpDocumentsThrowing() throws -> [StoredDocument] {
        try documentsThrowing(in: backupsURL)
    }

    private func documentsThrowing(in directory: URL) throws -> [StoredDocument] {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: directory.path) else { return [] }
        let urls = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return urls.compactMap { url in
            guard url.pathExtension.lowercased() == Self.fileExtension,
                  let data = try? Data(contentsOf: url),
                  let document = (try? decoder.decode(CanvasDocument.self, from: data)) ?? CanvasDocumentRecovery.decode(data) else {
                return nil
            }
            return StoredDocument(document: document, url: url, folder: "")
        }
        .sorted { $0.document.updatedAt > $1.document.updatedAt }
    }

    /// Restores one trashed note to the top level and returns its new URL.
    @discardableResult
    public func restoreTrash(at url: URL) throws -> URL {
        let fileManager = FileManager.default
        guard url.standardizedFileURL.deletingLastPathComponent()
            == trashURL.standardizedFileURL else {
            throw CocoaError(.fileNoSuchFile)
        }
        let base = url.deletingPathExtension().lastPathComponent
        var destination = folderURL
            .appendingPathComponent(base)
            .appendingPathExtension(Self.fileExtension)
        var counter = 2
        while fileManager.fileExists(atPath: destination.path) {
            destination = folderURL
                .appendingPathComponent("\(base)-\(counter)")
                .appendingPathExtension(Self.fileExtension)
            counter += 1
        }
        try fileManager.moveItem(at: url, to: destination)
        return destination
    }

    /// Restores every trashed note to the top level. Returns the restored URLs.
    @discardableResult
    public func restoreTrash() throws -> [URL] {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: trashURL.path) else { return [] }
        let files = try fileManager.contentsOfDirectory(at: trashURL, includingPropertiesForKeys: nil)
        var restored: [URL] = []
        for file in files where file.pathExtension.lowercased() == Self.fileExtension {
            restored.append(try restoreTrash(at: file))
        }
        return restored
    }

    public func emptyTrash() throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: trashURL.path) else { return }
        let deletedIDs = trashedDocuments().map(\.document.id)
        for file in try fileManager.contentsOfDirectory(
            at: trashURL,
            includingPropertiesForKeys: nil
        ) where file.pathExtension.lowercased() == Self.fileExtension {
            try fileManager.removeItem(at: file)
        }
        for id in deletedIDs { deleteBackups(for: id) }
    }

    /// Backups for a title, optionally including the name of the file a note
    /// currently occupies. A note whose filename was disambiguated with a UUID
    /// suffix keeps its backups reachable through the second base name.
    public func backupFiles(for documentTitle: String, currentURL: URL? = nil) -> [URL] {
        (try? backupFilesThrowing(for: documentTitle, currentURL: currentURL)) ?? []
    }

    public func backupFilesThrowing(for documentTitle: String, currentURL: URL? = nil) throws -> [URL] {
        var bases = [Self.sanitizedFilename(documentTitle)]
        if let currentURL {
            let currentBase = currentURL.deletingPathExtension().lastPathComponent
            if !bases.contains(currentBase) { bases.append(currentBase) }
        }
        guard FileManager.default.fileExists(atPath: backupsURL.path) else { return [] }
        let files = try FileManager.default.contentsOfDirectory(
            at: backupsURL,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )
        return files
            .filter { url in
                guard url.pathExtension == Self.fileExtension else { return false }
                let stem = url.deletingPathExtension().lastPathComponent
                // Only accept our timestamp suffix. Without this, the note
                // “Note” would also claim backups belonging to “Note-2”.
                return bases.contains { base in
                    let prefix = base + "-"
                    guard stem.hasPrefix(prefix) else { return false }
                    let stamp = stem.dropFirst(prefix.count)
                    return stamp.range(
                        of: "^\\d{8}-\\d{6}-\\d{3}$",
                        options: .regularExpression
                    ) != nil
                }
            }
            .sorted { lhs, rhs in
                let left = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let right = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return left > right
            }
    }

    public func saveTemplate(_ document: CanvasDocument, name: String) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: templatesURL, withIntermediateDirectories: true)
        var copy = document
        copy.templateName = name
        copy.isFavorite = nil
        copy.isPinned = nil
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(copy)
        let base = Self.sanitizedFilename(name)
        var url = templatesURL.appendingPathComponent(base).appendingPathExtension(Self.fileExtension)

        // Two display names can sanitise to the same file name. Only overwrite
        // when this is genuinely the same template; otherwise keep both.
        if fileManager.fileExists(atPath: url.path) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let existingName = (try? Data(contentsOf: url)).flatMap { data in
                (try? decoder.decode(CanvasDocument.self, from: data))?.templateName
            }
            if existingName != name {
                var counter = 2
                repeat {
                    url = templatesURL
                        .appendingPathComponent("\(base) \(counter)")
                        .appendingPathExtension(Self.fileExtension)
                    counter += 1
                } while fileManager.fileExists(atPath: url.path)
            }
        }
        try data.write(to: url, options: .atomic)
    }

    public func templates() -> [(name: String, document: CanvasDocument)] {
        (try? templateList()) ?? []
    }

    public func templateList() throws -> [(name: String, document: CanvasDocument)] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard FileManager.default.fileExists(atPath: templatesURL.path) else { return [] }
        let files = try FileManager.default.contentsOfDirectory(
            at: templatesURL,
            includingPropertiesForKeys: nil
        )
        return files.compactMap { url in
            guard url.pathExtension.lowercased() == Self.fileExtension,
                  let data = try? Data(contentsOf: url),
                  let document = try? decoder.decode(CanvasDocument.self, from: data) else { return nil }
            return (document.templateName ?? url.deletingPathExtension().lastPathComponent, document)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func imageFiles() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: imagesURL,
            includingPropertiesForKeys: nil
        )) ?? []
    }

    /// Removes image files no document references. Returns the deleted names.
    @discardableResult
    public func removeUnreferencedImages(referenced: Set<String>) throws -> [String] {
        let files = imageFiles().filter {
            Self.imageExtensions.contains($0.pathExtension.lowercased())
        }
        var removed: [String] = []
        for file in files {
            let base = file.deletingPathExtension().lastPathComponent
            let full = file.lastPathComponent
            guard !referenced.contains(base), !referenced.contains(full) else { continue }
            try FileManager.default.removeItem(at: file)
            removed.append(full)
        }
        return removed
    }

    /// Autosave runs often; copying the previous file on every keystroke pause
    /// would churn the disk and crowd real history out of the five slots. One
    /// backup every five minutes keeps a useful trail without the overhead.
    private static let backupInterval: TimeInterval = 5 * 60
    /// Seeded from disk the first time a base name is saved, then kept in
    /// memory so the usual no-backup-due autosave never scans `.backups/`.
    private final class BackupClock: @unchecked Sendable {
        private let lock = NSLock()
        private var lastBackupAt: [String: Date] = [:]

        func last(_ key: String) -> Date? {
            lock.lock()
            defer { lock.unlock() }
            return lastBackupAt[key]
        }

        func set(_ date: Date, for key: String) {
            lock.lock()
            lastBackupAt[key] = date
            lock.unlock()
        }
    }
    private let backupClock = BackupClock()

    private func backupFile(at url: URL) throws {
        let fileManager = FileManager.default
        let base = url.deletingPathExtension().lastPathComponent
        let now = Date()
        if let last = backupClock.last(base) {
            if now.timeIntervalSince(last) < Self.backupInterval { return }
        } else if let newest = backupFiles(for: base).first,
                  let modified = try? newest.resourceValues(
                      forKeys: [.contentModificationDateKey]
                  ).contentModificationDate {
            backupClock.set(modified, for: base)
            if now.timeIntervalSince(modified) < Self.backupInterval { return }
        }
        try fileManager.createDirectory(at: backupsURL, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let destination = backupsURL
            .appendingPathComponent("\(base)-\(formatter.string(from: now))")
            .appendingPathExtension(Self.fileExtension)
        // A silently failed backup leaves the writer believing there is a
        // recovery copy when there is none. Let the save surface the error.
        try fileManager.copyItem(at: url, to: destination)
        backupClock.set(now, for: base)

        let files = backupFiles(for: base)
        for old in files.dropFirst(5) {
            try? fileManager.removeItem(at: old)
        }
    }

    /// Writes image data into `images/` and returns the generated name
    /// (without extension) used by `[[name]]` references.
    @discardableResult
    public func storeImage(
        _ data: Data,
        fileExtension: String = "png",
        date: Date = Date()
    ) throws -> String {
        try prepare()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let cleaned = fileExtension.lowercased().filter { $0.isLetter || $0.isNumber }
        let ext = cleaned.isEmpty ? "png" : cleaned
        let base = "image-\(formatter.string(from: date))"
        var name = base
        var counter = 2
        var url = imagesURL.appendingPathComponent(name).appendingPathExtension(ext)
        while FileManager.default.fileExists(atPath: url.path) {
            name = "\(base)-\(counter)"
            counter += 1
            url = imagesURL.appendingPathComponent(name).appendingPathExtension(ext)
        }
        try data.write(to: url, options: .atomic)
        return name
    }

    public func revealInFinder() {
        #if os(macOS)
        NSWorkspace.shared.activateFileViewerSelecting([folderURL])
        #endif
    }

    private func uniqueURL(base: String, id: UUID, in directory: URL) -> URL {
        let fileManager = FileManager.default
        let plain = directory.appendingPathComponent(base).appendingPathExtension(Self.fileExtension)
        if !fileManager.fileExists(atPath: plain.path) {
            return plain
        }
        // Short UUID prefixes make filenames readable, but two notes can share
        // one. Keep probing until the name is genuinely free so a duplicate or
        // a move can never overwrite an unrelated note.
        let suffix = id.uuidString.prefix(4)
        var candidate = directory
            .appendingPathComponent("\(base) (\(suffix))")
            .appendingPathExtension(Self.fileExtension)
        var counter = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = directory
                .appendingPathComponent("\(base) (\(suffix)) \(counter)")
                .appendingPathExtension(Self.fileExtension)
            counter += 1
        }
        return candidate
    }

    private func folderPath(forDirectory url: URL) -> String {
        let root = folderURL.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        guard path != root, path.hasPrefix(root + "/") else { return "" }
        return String(path.dropFirst(root.count + 1))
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

#if os(macOS)
import AppKit
#endif

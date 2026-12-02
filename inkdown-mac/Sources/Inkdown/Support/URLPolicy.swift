import AppKit
import Foundation

/// One policy for every link click. Notes are documents, not a launcher:
/// web/mail links may leave the app, but local files are only opened when they
/// are ordinary media documents inside the notes folder.
enum URLPolicy {
    private static let webSchemes: Set<String> = ["http", "https", "mailto"]
    private static let safeAssetExtensions: Set<String> = [
        // SVG is deliberately absent: opening one in a browser can execute
        // embedded script, which is exactly what this policy is preventing.
        "pdf", "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tif", "tiff",
        "mp3", "m4a", "aac", "wav", "aiff", "mp4", "mov", "m4v", "webm",
        "txt", "md", "markdown", "inkdown", "csv", "json",
    ]

    static func webURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return webSchemes.contains(scheme)
    }

    static func webURL(from destination: String) -> URL? {
        guard let url = URL(string: destination), webURL(url) else { return nil }
        return url
    }

    static func canOpenAsset(_ url: URL, notesFolder: URL?) -> Bool {
        guard url.isFileURL,
              let notesFolder else { return false }
        // Resolve symlinks before checking containment. Otherwise a link that
        // lives inside the vault could point at an application or a file
        // outside it while still passing the prefix and extension checks.
        let root = notesFolder.resolvingSymlinksInPath().standardizedFileURL.path
        let resolved = url.resolvingSymlinksInPath()
        let path = resolved.standardizedFileURL.path
        guard path != root, path.hasPrefix(root + "/") else { return false }
        let extensionName = resolved.pathExtension.lowercased()
        guard safeAssetExtensions.contains(extensionName) else { return false }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              !isDirectory.boolValue else { return false }
        return true
    }

    /// Opens a web/mail link, returning false for anything else.
    @discardableResult
    static func openWeb(_ url: URL) -> Bool {
        guard webURL(url) else { return false }
        return NSWorkspace.shared.open(url)
    }

    @discardableResult
    static func openAsset(_ url: URL, notesFolder: URL?) -> Bool {
        guard canOpenAsset(url, notesFolder: notesFolder) else { return false }
        return NSWorkspace.shared.open(url.resolvingSymlinksInPath())
    }
}

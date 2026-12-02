import CryptoKit
import Foundation

/// One saved state of a note. Files live under `.versions/<document-id>/` so
/// renaming a note or moving it between folders never loses its history.
public struct VersionSnapshot: Identifiable, Equatable, Sendable {
    public var id: String { fileURL.lastPathComponent }
    public let fileURL: URL
    public let documentID: UUID
    public let capturedAt: Date
    public let label: String?
    public let byteCount: Int
    public let contentHash: String

    public init(
        fileURL: URL,
        documentID: UUID,
        capturedAt: Date,
        label: String?,
        byteCount: Int,
        contentHash: String
    ) {
        self.fileURL = fileURL
        self.documentID = documentID
        self.capturedAt = capturedAt
        self.label = label
        self.byteCount = byteCount
        self.contentHash = contentHash
    }

    public var displayName: String {
        label?.isEmpty == false ? label! : capturedAt.formatted(date: .abbreviated, time: .shortened)
    }
}

/// Timestamped snapshots stored by document UUID. The store only keeps files,
/// labels, and a retention policy; diffing and UI live elsewhere.
public struct VersionStore: Sendable {
    public let rootURL: URL
    private static let stampFormat = "yyyyMMdd-HHmmss-SSS"

    public init(folderURL: URL) {
        rootURL = folderURL
            .appendingPathComponent(NotesRepository.versionsFolderName, isDirectory: true)
    }

    public var versionsURL: URL { rootURL }

    private func directory(for documentID: UUID) -> URL {
        rootURL.appendingPathComponent(documentID.uuidString, isDirectory: true)
    }

    private static func makeStampFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = stampFormat
        return formatter
    }

    private static func hash(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Writes a snapshot when the content differs, subject to the autosave
    /// interval. A named snapshot (`label != nil`) is always written.
    @discardableResult
    public func snapshot(
        _ document: CanvasDocument,
        label: String? = nil,
        minimumInterval: TimeInterval = 60,
        now: Date = Date()
    ) throws -> VersionSnapshot? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(document)
        let hash = Self.hash(of: data)
        let existing = try snapshots(for: document.id)
        if label == nil {
            if let latest = existing.first {
                // Compare bytes rather than only the filename hash: a hash
                // collision or an unusual filename must never create a
                // duplicate, and decoding the file is cheap at this size.
                if let latestData = try? Data(contentsOf: latest.fileURL), latestData == data {
                    return nil
                }
                if now.timeIntervalSince(latest.capturedAt) < minimumInterval { return nil }
            }
        }

        let directory = directory(for: document.id)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let stamp = Self.makeStampFormatter().string(from: now)
        let base = "\(stamp)-\(hash.prefix(8))"
        let fileURL = directory
            .appendingPathComponent(base)
            .appendingPathExtension(NotesRepository.fileExtension)
        if FileManager.default.fileExists(atPath: fileURL.path) {
            if label == nil { return existing.first }
        } else {
            try data.write(to: fileURL, options: .atomic)
        }
        if let label, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            try setLabel(label, forFileAt: fileURL)
        }
        try prune(for: document.id, now: now)
        return try snapshots(for: document.id).first {
            $0.fileURL.lastPathComponent == fileURL.lastPathComponent
        }
    }

    public func snapshots(for documentID: UUID) throws -> [VersionSnapshot] {
        let directory = directory(for: documentID)
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let files = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey, .creationDateKey],
            options: [.skipsHiddenFiles]
        )
        let stampFormatter = Self.makeStampFormatter()
        return files.compactMap { url -> VersionSnapshot? in
            guard url.pathExtension.lowercased() == NotesRepository.fileExtension else { return nil }
            let base = url.deletingPathExtension().lastPathComponent
            let parts = base.split(separator: "-")
            guard parts.count >= 4 else { return nil }
            let stamp = parts.prefix(3).joined(separator: "-")
            let capturedAt = stampFormatter.date(from: stamp)
                ?? (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate)
                ?? .distantPast
            let hash = parts.last.map(String.init) ?? ""
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return VersionSnapshot(
                fileURL: url,
                documentID: documentID,
                capturedAt: capturedAt,
                label: label(forFileAt: url),
                byteCount: size,
                contentHash: hash
            )
        }
        .sorted { $0.capturedAt > $1.capturedAt }
    }

    public func load(_ snapshot: VersionSnapshot) throws -> CanvasDocument {
        let data = try Data(contentsOf: snapshot.fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let document = try? decoder.decode(CanvasDocument.self, from: data) {
            return document
        }
        guard let recovered = CanvasDocumentRecovery.decode(data) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return recovered
    }

    public func setLabel(_ label: String?, for snapshot: VersionSnapshot) throws {
        try setLabel(label, forFileAt: snapshot.fileURL)
    }

    private func label(forFileAt url: URL) -> String? {
        let sidecar = url.deletingPathExtension().appendingPathExtension("label")
        guard let text = try? String(contentsOf: sidecar, encoding: .utf8) else { return nil }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    private func setLabel(_ label: String?, forFileAt url: URL) throws {
        let sidecar = url.deletingPathExtension().appendingPathExtension("label")
        let clean = label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if clean.isEmpty {
            try? FileManager.default.removeItem(at: sidecar)
        } else {
            try clean.write(to: sidecar, atomically: true, encoding: .utf8)
        }
    }

    public func deleteAll(for documentID: UUID) {
        try? FileManager.default.removeItem(at: directory(for: documentID))
    }

    /// Keeps every labelled snapshot and applies age-based thinning: all
    /// snapshots from the last day, one per hour for a week, then one per day.
    public func prune(for documentID: UUID, now: Date = Date()) throws {
        let all = try snapshots(for: documentID)
        guard all.count > 1 else { return }
        var kept: Set<String> = []
        var hourlyBuckets: Set<Int> = []
        var dailyBuckets: Set<Int> = []
        for snapshot in all { // newest first
            if snapshot.label != nil {
                kept.insert(snapshot.fileURL.lastPathComponent)
                continue
            }
            let age = now.timeIntervalSince(snapshot.capturedAt)
            if age < 86_400 {
                kept.insert(snapshot.fileURL.lastPathComponent)
            } else if age < 7 * 86_400 {
                let bucket = Int(snapshot.capturedAt.timeIntervalSince1970 / 3_600)
                if hourlyBuckets.insert(bucket).inserted {
                    kept.insert(snapshot.fileURL.lastPathComponent)
                }
            } else {
                let bucket = Int(snapshot.capturedAt.timeIntervalSince1970 / 86_400)
                if dailyBuckets.insert(bucket).inserted {
                    kept.insert(snapshot.fileURL.lastPathComponent)
                }
            }
        }
        // Never let an aggressive clock or corrupt timestamps erase everything.
        if kept.isEmpty, let newest = all.first {
            kept.insert(newest.fileURL.lastPathComponent)
        }
        for snapshot in all where !kept.contains(snapshot.fileURL.lastPathComponent) {
            try? FileManager.default.removeItem(at: snapshot.fileURL)
            try? FileManager.default.removeItem(
                at: snapshot.fileURL.deletingPathExtension().appendingPathExtension("label")
            )
        }
    }
}

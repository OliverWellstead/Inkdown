import Foundation

/// Best-effort decoding for hand-edited, truncated, or partially corrupt notes.
/// A document with one bad object should still open with its readable objects.
public enum CanvasDocumentRecovery {
    public static func decode(_ data: Data) -> CanvasDocument? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let document = try? decoder.decode(CanvasDocument.self, from: data) {
            return document
        }

        for candidate in repairedJSONCandidates(from: data) {
            if let object = try? JSONSerialization.jsonObject(with: candidate) as? [String: Any],
               let document = document(from: object, decoder: decoder) {
                return document
            }
        }

        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return document(from: object, decoder: decoder)
    }

    private static func document(
        from object: [String: Any],
        decoder: JSONDecoder
    ) -> CanvasDocument? {
        let id = (object["id"] as? String).flatMap(UUID.init(uuidString:)) ?? UUID()
        let title = object["title"] as? String ?? "Recovered note"
        let createdAt = (object["createdAt"] as? String).flatMap(ISO8601DateFormatter().date(from:)) ?? Date()
        let updatedAt = (object["updatedAt"] as? String).flatMap(ISO8601DateFormatter().date(from:)) ?? Date()

        var items: [CanvasItem] = []
        if let rawItems = object["items"] as? [[String: Any]] {
            for raw in rawItems {
                guard let itemData = try? JSONSerialization.data(withJSONObject: raw),
                      let item = try? decoder.decode(CanvasItem.self, from: itemData) else { continue }
                items.append(item)
            }
        }

        let frontmatter = object["frontmatter"] as? [String: String]
        let favorite = object["isFavorite"] as? Bool
        let pinned = object["isPinned"] as? Bool
        let pageSize = (object["pageSize"] as? String).flatMap(CanvasPageSize.init(rawValue:))
        let templateName = object["templateName"] as? String

        guard !items.isEmpty || object["title"] != nil else { return nil }
        return CanvasDocument(
            id: id,
            title: title,
            createdAt: createdAt,
            updatedAt: updatedAt,
            items: items,
            frontmatter: frontmatter,
            isFavorite: favorite,
            isPinned: pinned,
            pageSize: pageSize,
            templateName: templateName
        )
    }

    /// A truncated write often leaves one incomplete trailing object. Try
    /// closing the top-level container at each earlier object boundary.
    private static func repairedJSONCandidates(from data: Data) -> [Data] {
        guard var text = String(data: data, encoding: .utf8) else { return [] }
        var candidates: [Data] = []
        if !text.hasSuffix("}") {
            text += "\n}"
            if let data = text.data(using: .utf8) { candidates.append(data) }
        }
        let separators = ["},", "}\n", "} "]
        for separator in separators {
            var searchRange = text.startIndex..<text.endIndex
            var attempts = 0
            while attempts < 24,
                  let range = text.range(of: separator, options: .backwards, range: searchRange) {
                let prefix = String(text[..<range.lowerBound]) + "}"
                let repaired = prefix + "\n]\n}"
                if let data = repaired.data(using: .utf8) { candidates.append(data) }
                searchRange = text.startIndex..<range.lowerBound
                attempts += 1
            }
        }
        return candidates
    }
}

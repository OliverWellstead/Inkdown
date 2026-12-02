import Foundation

public struct NoteGraphNode: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var folder: String
    public var tags: [String]
    public var isFavorite: Bool

    /// The alphabetically first tag groups and colours the node. This is
    /// deterministic regardless of where tags appear in the prose; use an
    /// explicit `group:` frontmatter key when stable grouping matters.
    public var group: String? { tags.first }
}

public struct NoteGraphEdge: Identifiable, Equatable, Sendable {
    public var id: String
    public var source: UUID
    public var target: UUID
    public var kind: String
}

public struct NoteGraph: Equatable, Sendable {
    public var nodes: [NoteGraphNode]
    public var edges: [NoteGraphEdge]

    public init(nodes: [NoteGraphNode] = [], edges: [NoteGraphEdge] = []) {
        self.nodes = nodes
        self.edges = edges
    }

    public static func build(from documents: [CanvasDocument], folderFor: (UUID) -> String = { _ in "" }) -> NoteGraph {
        let nodes = documents.map {
            NoteGraphNode(
                id: $0.id,
                title: $0.title,
                folder: folderFor($0.id),
                tags: $0.tags,
                isFavorite: $0.favorite
            )
        }
        var byTitle: [String: [UUID]] = [:]
        var byFolderAndTitle: [String: [UUID]] = [:]
        for document in documents {
            let title = document.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            byTitle[title, default: []].append(document.id)
            let folder = folderFor(document.id)
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                .lowercased()
            if !folder.isEmpty {
                byFolderAndTitle["\(folder)/\(title)", default: []].append(document.id)
            }
        }
        var edges: [NoteGraphEdge] = []
        var seenEdges = Set<String>()
        for document in documents {
            let markdowns = document.paragraphs.compactMap { $0.paragraph?.markdown }
                + document.textBoxItems.compactMap { $0.textBox?.text }
            for markdown in markdowns {
                for rawTarget in MarkdownParser.wikiLinks(in: markdown) {
                    let target = rawTarget
                        .split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .lowercased()
                    guard !target.isEmpty else { continue }
                    // A folder-qualified target resolves first; otherwise every
                    // note sharing that title receives an explicit edge rather
                    // than one duplicate silently winning.
                    let candidates = byFolderAndTitle[target] ?? byTitle[target] ?? []
                    for targetID in candidates where targetID != document.id {
                        let edge = NoteGraphEdge(
                            id: "\(document.id.uuidString)-\(targetID.uuidString)-\(target)",
                            source: document.id,
                            target: targetID,
                            kind: "wiki"
                        )
                        if seenEdges.insert(edge.id).inserted {
                            edges.append(edge)
                        }
                    }
                }
            }
        }
        return NoteGraph(nodes: nodes, edges: edges)
    }
}

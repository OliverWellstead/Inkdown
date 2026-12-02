import InkdownCore
import SwiftUI

/// An Obsidian-style map of every note, the wiki links between them, and the
/// `#group` tags that colour their nodes.
struct NoteGraphView: View {
    private typealias PositionedNode = NoteGraphPosition
    @EnvironmentObject private var workspace: Workspace
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var showFavoritesOnly = false
    @State private var selectedGroup: String?
    @State private var selectedID: UUID?
    @State private var layoutCache = LayoutCache()

    /// Hovering a node changes `selectedID`; recomputing the force layout for
    /// that would be O(n²) on every mouse move. Cache it per graph/size instead.
    @MainActor
    private final class LayoutCache {
        private struct Key: Equatable {
            let nodes: [NoteGraphNode]
            let edges: [NoteGraphEdge]
            let size: CGSize
        }

        private var key: Key?
        private var cached: [NoteGraphPosition] = []

        func layout(
            nodes: [NoteGraphNode],
            edges: [NoteGraphEdge],
            size: CGSize
        ) -> [NoteGraphPosition] {
            let key = Key(nodes: nodes, edges: edges, size: size)
            if key != self.key {
                self.key = key
                cached = NoteGraphLayout.compute(nodes: nodes, edges: edges, in: size)
            }
            return cached
        }
    }

    private static let groupPalette = [
        "#B4553D", "#3F7D62", "#4B6FA8", "#8A5A9E",
        "#A5732C", "#2F7F85", "#A34A6B", "#68734B",
    ]

    private var graph: NoteGraph {
        workspace.noteGraph
    }

    private var groups: [String] {
        Array(Set(graph.nodes.compactMap(\.group))).sorted()
    }

    private var groupCounts: [String: Int] {
        Dictionary(grouping: graph.nodes.compactMap(\.group), by: { $0 }).mapValues(\.count)
    }

    private var visibleNodes: [NoteGraphNode] {
        graph.nodes.filter { node in
            guard !showFavoritesOnly || node.isFavorite else { return false }
            if let selectedGroup, node.group != selectedGroup { return false }
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return true }
            return node.title.localizedCaseInsensitiveContains(trimmed)
                || node.folder.localizedCaseInsensitiveContains(trimmed)
                || node.tags.contains { $0.localizedCaseInsensitiveContains(trimmed) }
        }
    }

    private var visibleEdges: [NoteGraphEdge] {
        let visibleIDs = Set(visibleNodes.map(\.id))
        return graph.edges.filter {
            visibleIDs.contains($0.source) && visibleIDs.contains($0.target)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            GeometryReader { proxy in
                let nodes = visibleNodes
                let edges = visibleEdges
                let layout = layoutCache.layout(nodes: nodes, edges: edges, size: proxy.size)
                ZStack {
                    Theme.page
                    Canvas { context, _ in
                        let positions = Dictionary(
                            uniqueKeysWithValues: layout.map { ($0.id, $0) }
                        )
                        for edge in edges {
                            guard let source = positions[edge.source],
                                  let target = positions[edge.target] else { continue }
                            let active = selectedID == edge.source || selectedID == edge.target
                            var path = Path()
                            path.move(to: source.point)
                            path.addLine(to: target.point)
                            context.stroke(
                                path,
                                with: .color(groupColor(source.node.group).opacity(active ? 0.55 : 0.17)),
                                lineWidth: active ? 1.5 : 0.8
                            )
                        }
                    }
                    ForEach(layout) { item in
                        nodeView(item)
                            .position(item.point)
                    }
                    if layout.isEmpty {
                        emptyState
                    }
                }
            }
            .overlay(alignment: .bottomLeading) {
                legend
                    .padding(12)
            }
        }
        .frame(minWidth: 760, minHeight: 560)
        .background(Theme.page)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .foregroundStyle(Theme.accent)
            Text("Graph View")
                .inkFont(15, weight: .semibold)
            TextField("Filter notes", text: $query)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 240)
            Toggle(isOn: $showFavoritesOnly) {
                Label("Favorites", systemImage: "star")
                    .inkFont(11)
            }
            .toggleStyle(.button)
            .controlSize(.small)
            Spacer()
            Button("Done") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(12)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "circle.hexagongrid")
                .inkFont(26, weight: .light)
                .foregroundStyle(Theme.accent.opacity(0.55))
            Text("No notes in this view")
                .inkFont(13, weight: .medium)
                .accessibilityAddTraits(.isHeader)
            Text("Clear the filter or choose another group.")
                .inkFont(10.5)
                .foregroundStyle(.secondary)
        }
        .allowsHitTesting(false)
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !groups.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        groupChip(nil, title: "All", count: graph.nodes.count)
                        ForEach(groups, id: \.self) { group in
                            groupChip(group, title: "#\(group)", count: groupCounts[group] ?? 0)
                        }
                    }
                }
                .frame(maxWidth: 560)
            }
            HStack(spacing: 5) {
                Text("\(visibleNodes.count) notes · \(visibleEdges.count) links")
                    .inkFont(10)
                    .foregroundStyle(.secondary)
                Text("Add #group anywhere in a note to recolour it.")
                    .inkFont(9.5)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.hairline.opacity(0.8), lineWidth: 0.7))
    }

    private func groupChip(_ group: String?, title: String, count: Int) -> some View {
        let active = selectedGroup == group
        let color = group == nil ? Theme.accent : groupColor(group)
        return Button {
            selectedGroup = active ? nil : group
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
                Text(title)
                    .inkFont(10, weight: active ? .semibold : .regular)
                    .lineLimit(1)
                Text("\(count)")
                    .inkFont(9, design: .monospaced)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(color.opacity(active ? 0.16 : 0.06))
            )
            .overlay(
                Capsule().stroke(color.opacity(active ? 0.55 : 0.18), lineWidth: 0.7)
            )
        }
        .buttonStyle(.plain)
        .help(group == nil ? "Show every note" : "Only show notes grouped by #\(group ?? "")")
        .accessibilityLabel("\(title), \(count) notes")
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityHint(group == nil ? "Shows every note" : "Shows only notes in this group")
    }

    private func nodeView(_ item: PositionedNode) -> some View {
        let selected = selectedID == item.id
        let color = groupColor(item.node.group)
        return Button {
            workspace.selectNote(item.id)
            dismiss()
        } label: {
            VStack(spacing: 2) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(color)
                        .frame(width: 5, height: 5)
                    Text(item.node.title)
                        .inkFont(10.5, weight: selected ? .semibold : .regular)
                        .lineLimit(1)
                        .foregroundStyle(selected ? Theme.ink : Theme.ink.opacity(0.92))
                }
                if let group = item.node.group {
                    Text("#\(group)")
                        .inkFont(8, design: .monospaced)
                        .foregroundStyle(color)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                Capsule().fill(color.opacity(selected ? 0.24 : 0.12))
            )
            .overlay(
                Capsule().stroke(color.opacity(selected ? 0.8 : 0.42), lineWidth: selected ? 1.2 : 0.8)
            )
            .frame(maxWidth: 148)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering { selectedID = item.id }
        }
        .help(nodeHelp(item.node))
        .accessibilityLabel(nodeHelp(item.node))
        .accessibilityHint("Opens this note")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func nodeHelp(_ node: NoteGraphNode) -> String {
        var parts = [node.folder.isEmpty ? node.title : "\(node.folder)/\(node.title)"]
        if !node.tags.isEmpty {
            parts.append(node.tags.map { "#\($0)" }.joined(separator: " "))
        }
        return parts.joined(separator: " · ")
    }

    /// Deterministic colour: the same group name gets the same colour on every
    /// launch, and different names mostly land on different swatches.
    private func groupColor(_ group: String?) -> Color {
        guard let group, !group.isEmpty else {
            return Theme.secondaryInk.opacity(0.7)
        }
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in group.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return Theme.mappedColor(for: Self.groupPalette[Int(hash % UInt64(Self.groupPalette.count))])
    }

}

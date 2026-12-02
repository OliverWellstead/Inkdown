import SwiftUI

/// Incoming wiki links, unlinked title mentions, and unresolved targets for
/// the current note.
struct BacklinksView: View {
    @ObservedObject var workspace: Workspace
    let documentID: UUID

    private var links: [Workspace.BacklinkSummary] {
        workspace.backlinks(for: documentID)
    }

    private var mentions: [Workspace.BacklinkSummary] {
        workspace.unlinkedMentions(for: documentID)
    }

    private var unresolved: [String] {
        workspace.unresolvedLinks(for: documentID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Links", systemImage: "arrow.turn.up.left")
                    .inkFont(12, weight: .semibold)
                Spacer()
                Text("\(links.count + mentions.count)")
                    .inkFont(10, design: .monospaced)
                    .foregroundStyle(Theme.secondaryInk)
            }
            .padding(12)

            Divider()

            if links.isEmpty && mentions.isEmpty && unresolved.isEmpty {
                Text("No notes link here yet.")
                    .inkFont(11)
                    .foregroundStyle(Theme.secondaryInk)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(16)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if !links.isEmpty {
                            sectionHeader("Backlinks")
                            ForEach(links) { row($0) }
                        }
                        if !mentions.isEmpty {
                            sectionHeader("Unlinked mentions")
                            ForEach(mentions) { row($0) }
                        }
                        if !unresolved.isEmpty {
                            sectionHeader("Unresolved links")
                            ForEach(unresolved, id: \.self) { target in
                                Label(target, systemImage: "questionmark.circle")
                                    .inkFont(10.5)
                                    .foregroundStyle(Theme.secondaryInk)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5)
                                    .accessibilityLabel("Unresolved link: \(target)")
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .frame(width: 300, height: 360)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .inkFont(9.5, weight: .semibold, design: .monospaced)
            .foregroundStyle(Theme.secondaryInk)
            .padding(.horizontal, 12)
            .padding(.top, 9)
            .padding(.bottom, 3)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ link: Workspace.BacklinkSummary) -> some View {
        Button {
            workspace.selectNote(link.id)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(link.title)
                        .inkFont(11.5, weight: .medium)
                        .lineLimit(1)
                    if !link.folder.isEmpty {
                        Text(link.folder)
                            .inkFont(9, design: .monospaced)
                            .foregroundStyle(Theme.secondaryInk)
                            .lineLimit(1)
                    }
                }
                if !link.excerpt.isEmpty {
                    Text(link.excerpt)
                        .inkFont(10.5)
                        .foregroundStyle(Theme.secondaryInk)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open \(link.title)")
        .accessibilityLabel(
            "\(link.title)\(link.folder.isEmpty ? "" : ", in \(link.folder)")"
        )
        .accessibilityHint("Opens this note")
    }
}

import InkdownCore
import SwiftUI

/// A quick outline of the active note's prose headings. Each entry carries its
/// paragraph and source offset, so two “Summary” headings jump separately.
struct OutlineView: View {
    @ObservedObject var workspace: Workspace

    private struct Entry: Identifiable {
        let id: String
        let paragraphID: UUID
        let offset: Int
        let level: Int
        let title: String
    }

    private var entries: [Entry] {
        guard let document = workspace.activeDocument else { return [] }
        var result: [Entry] = []
        for item in document.paragraphs {
            guard let markdown = item.paragraph?.markdown else { continue }
            for heading in MarkdownSyntax.headings(in: markdown) {
                let clean = heading.title
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else { continue }
                result.append(Entry(
                    id: "\(item.id.uuidString):\(heading.sourceOffset)",
                    paragraphID: item.id,
                    offset: heading.sourceOffset,
                    level: heading.level,
                    title: clean
                ))
            }
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label("Outline", systemImage: "list.bullet.indent")
                .inkFont(12, weight: .semibold)
                .padding(12)
            Divider()

            if entries.isEmpty {
                Text("Add headings to build an outline.")
                    .inkFont(11)
                    .foregroundStyle(Theme.secondaryInk)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(16)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(entries) { entry in
                            Button {
                                workspace.focusHeading(
                                    itemID: entry.paragraphID,
                                    sourceOffset: entry.offset
                                )
                            } label: {
                                HStack(spacing: 6) {
                                    Text(String(repeating: "  ", count: max(0, entry.level - 1)))
                                        .accessibilityHidden(true)
                                    Text(entry.title)
                                        .inkFont(
                                            entry.level <= 2 ? 11.5 : 10.5,
                                            weight: entry.level <= 2 ? .medium : .regular
                                        )
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Jump to \(entry.title)")
                            .accessibilityLabel("Heading level \(entry.level): \(entry.title)")
                            .accessibilityHint("Jump to this heading")
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .frame(width: 270, height: 340)
    }
}

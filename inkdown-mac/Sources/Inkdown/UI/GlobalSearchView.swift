import SwiftUI

/// Vault-wide text search with match snippets and navigation. The sidebar
/// search filters notes by title/metadata; this sheet answers “where does this
/// word occur?” and can replace it everywhere after confirmation.
struct GlobalSearchView: View {
    @ObservedObject var workspace: Workspace
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var replacement = ""
    @State private var hits: [Workspace.SearchHit] = []
    @State private var showReplace = false
    @State private var confirmReplace = false
    @State private var lastCount: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Search All Notes", systemImage: "magnifyingglass")
                    .font(.headline)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            TextField("Search every note", text: $query)
                .textFieldStyle(.roundedBorder)
                .inkFont(13)
                .accessibilityLabel("Search all notes")

            if showReplace {
                HStack(spacing: 8) {
                    TextField("Replace with", text: $replacement)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Replace with")
                    Button("Replace All…") {
                        confirmReplace = true
                    }
                    .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            HStack {
                Text(hits.isEmpty ? "No matches" : "\(hits.count) match\(hits.count == 1 ? "" : "es")")
                    .inkFont(11)
                    .foregroundStyle(.secondary)
                Spacer()
                Toggle("Replace", isOn: $showReplace)
                    .toggleStyle(.checkbox)
                    .inkFont(11)
                if let lastCount {
                    Text("Replaced \(lastCount)")
                        .inkFont(11)
                        .foregroundStyle(Theme.accent)
                }
            }

            Divider()

            if hits.isEmpty {
                ContentUnavailableView(
                    query.isEmpty ? "Find Text Anywhere" : "No Matches",
                    systemImage: "text.magnifyingglass",
                    description: Text(
                        query.isEmpty
                            ? "Type a word or phrase to search prose and text boxes in every loaded note."
                            : "No note contains “\(query)”."
                    )
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(hits) { hit in
                    Button {
                        workspace.revealSearchHit(hit)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(hit.noteTitle)
                                    .inkFont(12, weight: .semibold)
                                Text(hit.isTextBox ? "Text box" : "Prose")
                                    .inkFont(9, weight: .medium)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Theme.accent.opacity(0.12), in: Capsule())
                            }
                            Text(hit.snippet)
                                .inkFont(11.5)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        .padding(.vertical, 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        "\(hit.noteTitle), \(hit.isTextBox ? "text box" : "prose"): \(hit.snippet)"
                    )
                    .accessibilityHint("Opens this note at the match")
                }
                .listStyle(.inset)
            }
        }
        .padding(16)
        .frame(width: 700, height: 520)
        .task(id: query) {
            let requested = query
            if !requested.isEmpty {
                try? await Task.sleep(nanoseconds: 120_000_000)
            }
            guard !Task.isCancelled else { return }
            hits = workspace.searchAllNotes(query: requested)
        }
        .alert("Replace in Every Note?", isPresented: $confirmReplace) {
            Button("Cancel", role: .cancel) {}
            Button("Replace All", role: .destructive) {
                lastCount = workspace.replaceAllNotes(query: query, with: replacement)
                hits = workspace.searchAllNotes(query: query)
            }
        } message: {
            Text("This replaces every case-insensitive match for “\(query)” in loaded notes. Notes are saved with the normal backup path.")
        }
    }
}

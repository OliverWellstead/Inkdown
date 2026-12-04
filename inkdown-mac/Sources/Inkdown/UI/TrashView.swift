import SwiftUI

/// A real Trash window: notes can be restored individually or removed for
/// good, instead of the old all-or-nothing “Restore All” menu command.
struct TrashView: View {
    @ObservedObject var workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var pendingDelete: Workspace.TrashSummary?
    @State private var isConfirmingEmpty = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Trash")
                    .inkFont(17, weight: .semibold)
                Spacer()
                Button("Restore All") {
                    workspace.restoreDeletedNotes()
                    workspace.refreshTrash()
                }
                .disabled(workspace.trashedNotes.isEmpty)
                .accessibilityHint("Restores every note in the trash")
                Button("Empty Trash", role: .destructive) {
                    isConfirmingEmpty = true
                }
                .disabled(workspace.trashedNotes.isEmpty)
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)

            Divider()

            if workspace.trashedNotes.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "trash")
                        .inkFont(28, weight: .light)
                        .foregroundStyle(Theme.secondaryInk)
                        .accessibilityHidden(true)
                    Text("Trash is empty")
                        .foregroundStyle(Theme.secondaryInk)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(workspace.trashedNotes) { entry in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.title)
                                .lineLimit(1)
                            HStack(spacing: 4) {
                                Text(entry.deletedAt.formatted(date: .abbreviated, time: .shortened))
                                if !entry.folder.isEmpty {
                                    Text("· Restores to \(entry.folder)")
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                            .inkFont(11)
                            .foregroundStyle(Theme.secondaryInk)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(
                            "\(entry.title), deleted \(entry.deletedAt.formatted(date: .abbreviated, time: .shortened))"
                                + (entry.folder.isEmpty ? "" : ", restores to \(entry.folder)")
                        )
                        Spacer()
                        Button("Restore") {
                            workspace.restoreTrashedNote(id: entry.id)
                        }
                        .accessibilityLabel("Restore \(entry.title)")
                        Button {
                            pendingDelete = entry
                        } label: {
                            Image(systemName: "trash")
                        }
                        .help("Delete permanently")
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Delete \(entry.title) permanently")
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.inset)
            }
        }
        .frame(minWidth: 540, minHeight: 420)
        .onAppear { workspace.refreshTrash() }
        .confirmationDialog(
            "Delete “\(pendingDelete?.title ?? "this note")” permanently?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Permanently", role: .destructive) {
                if let entry = pendingDelete {
                    workspace.permanentlyDeleteTrashedNote(id: entry.id)
                }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
        .confirmationDialog(
            "Delete everything in the trash permanently?",
            isPresented: $isConfirmingEmpty,
            titleVisibility: .visible
        ) {
            Button("Empty Trash", role: .destructive) {
                workspace.emptyTrash()
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

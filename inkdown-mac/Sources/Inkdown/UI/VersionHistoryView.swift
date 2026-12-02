import InkdownCore
import SwiftUI

/// Lists timestamped snapshots for the active note, shows a line diff against
/// the current text, and restores or names a version without deleting history.
struct VersionHistoryView: View {
    @ObservedObject var workspace: Workspace
    @Environment(\.dismiss) private var dismiss

    @State private var snapshots: [VersionSnapshot] = []
    @State private var selectedID: String?
    @State private var diff: [DiffLine] = []
    @State private var errorMessage: String?
    @State private var namingVersion = false
    @State private var labelDraft = ""
    @State private var snapshotting = false
    @State private var newVersionLabel = ""
    @State private var confirmRestore = false

    private var selected: VersionSnapshot? {
        snapshots.first { $0.id == selectedID }
    }

    private var summary: (added: Int, removed: Int) {
        TextDiff.summary(diff)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Version History", systemImage: "clock.arrow.circlepath")
                    .font(.headline)
                if let title = workspace.activeDocument?.title {
                    Text(title)
                        .inkFont(11)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Snapshot…") { snapshotting = true }
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            if let errorMessage {
                Text(errorMessage)
                    .inkFont(11)
                    .foregroundStyle(.red)
            }

            HSplitView {
                VStack(spacing: 0) {
                    if snapshots.isEmpty {
                        ContentUnavailableView(
                            "No Versions Yet",
                            systemImage: "clock",
                            description: Text("Versions are captured as the note autosaves.")
                        )
                    } else {
                        List(selection: $selectedID) {
                            ForEach(snapshots) { snapshot in
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 5) {
                                        if snapshot.label != nil {
                                            Image(systemName: "pin.fill")
                                                .inkFont(8)
                                                .foregroundStyle(Theme.accent)
                                                .accessibilityHidden(true)
                                        }
                                        Text(snapshot.displayName)
                                            .inkFont(11.5, weight: snapshot.label == nil ? .regular : .semibold)
                                            .lineLimit(1)
                                    }
                                    Text("\(snapshot.capturedAt.formatted(date: .abbreviated, time: .shortened)) · \(byteText(snapshot.byteCount))")
                                        .inkFont(9.5)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 1)
                                .tag(snapshot.id)
                                .accessibilityElement(children: .combine)
                                .accessibilityLabel(
                                    "\(snapshot.displayName), \(snapshot.capturedAt.formatted(date: .abbreviated, time: .shortened)), \(byteText(snapshot.byteCount))"
                                )
                                .contextMenu {
                                    Button("Name Version…") { startNaming(snapshot) }
                                    if snapshot.label != nil {
                                        Button("Remove Name") { rename(snapshot, to: nil) }
                                    }
                                    Divider()
                                    Button("Restore This Version…") {
                                        selectedID = snapshot.id
                                        confirmRestore = true
                                    }
                                }
                            }
                        }
                        .listStyle(.inset)
                    }

                    Divider()
                    HStack(spacing: 6) {
                        Button("Name…") {
                            if let selected { startNaming(selected) }
                        }
                        .disabled(selected == nil)
                        Button("Restore…") { confirmRestore = true }
                            .disabled(selected == nil)
                        Spacer()
                        Text("\(snapshots.count) saved")
                            .inkFont(10)
                            .foregroundStyle(.secondary)
                    }
                    .padding(8)
                }
                .frame(minWidth: 235, idealWidth: 255, maxWidth: 320)

                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Compared with current text")
                            .inkFont(10.5, weight: .semibold)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !diff.isEmpty {
                            Text("+\(summary.added)")
                                .foregroundStyle(.green)
                                .accessibilityLabel("\(summary.added) lines added")
                            Text("−\(summary.removed)")
                                .foregroundStyle(.red)
                                .accessibilityLabel("\(summary.removed) lines removed")
                        }
                    }
                    .inkFont(10.5, design: .monospaced)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)

                    Divider()

                    if selected == nil {
                        ContentUnavailableView(
                            "Choose a Version",
                            systemImage: "doc.text.magnifyingglass",
                            description: Text("Select a snapshot to see added and removed lines.")
                        )
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(diff) { line in
                                    HStack(alignment: .top, spacing: 6) {
                                        Text(prefix(for: line.kind))
                                            .foregroundStyle(color(for: line.kind))
                                            .frame(width: 10, alignment: .trailing)
                                        Text(line.text.isEmpty ? " " : line.text)
                                            .foregroundStyle(color(for: line.kind))
                                            .textSelection(.enabled)
                                        Spacer(minLength: 0)
                                    }
                                    .inkFont(10.5, design: .monospaced)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 1)
                                    .background(background(for: line.kind))
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel(accessibilityLabel(for: line))
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                .frame(minWidth: 380)
            }
        }
        .padding(16)
        .frame(width: 860, height: 560)
        .onAppear {
            _ = try? workspace.createVersion()
            reload()
        }
        .onChange(of: selectedID) { _, _ in loadDiff() }
        .alert("Name This Version", isPresented: $namingVersion) {
            TextField("e.g. Final draft", text: $labelDraft)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                if let selected { rename(selected, to: labelDraft) }
            }
            if selected?.label != nil {
                Button("Remove Name", role: .destructive) {
                    if let selected { rename(selected, to: nil) }
                }
            }
        } message: {
            Text("Named versions are kept by the retention policy and are never pruned.")
        }
        .alert("Save a Version", isPresented: $snapshotting) {
            TextField("Optional name", text: $newVersionLabel)
            Button("Cancel", role: .cancel) {}
            Button("Save") { snapshotNow() }
        } message: {
            Text("Captures the current note immediately, including unsaved edits.")
        }
        .alert("Restore This Version?", isPresented: $confirmRestore) {
            Button("Cancel", role: .cancel) {}
            Button("Restore", role: .destructive) { restoreSelected() }
        } message: {
            if let selected {
                Text("The current text will be saved as a “Before restore” version, then replaced with the version from \(selected.capturedAt.formatted(date: .abbreviated, time: .shortened)). Undo is still available.")
            }
        }
    }

    private func reload() {
        guard let id = workspace.activeDocument?.id else { return }
        do {
            snapshots = try workspace.versions(for: id)
            if selectedID == nil { selectedID = snapshots.first?.id }
            loadDiff()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadDiff() {
        guard let selected else {
            diff = []
            return
        }
        do {
            diff = try workspace.versionDiff(for: selected)
            errorMessage = nil
        } catch {
            diff = []
            errorMessage = error.localizedDescription
        }
    }

    private func startNaming(_ snapshot: VersionSnapshot) {
        selectedID = snapshot.id
        labelDraft = snapshot.label ?? ""
        namingVersion = true
    }

    private func rename(_ snapshot: VersionSnapshot, to label: String?) {
        do {
            try workspace.renameVersion(snapshot, label: label)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func snapshotNow() {
        do {
            try workspace.createVersion(label: newVersionLabel)
            newVersionLabel = ""
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func restoreSelected() {
        guard let selected else { return }
        do {
            try workspace.restoreVersion(selected)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func accessibilityLabel(for line: DiffLine) -> String {
        switch line.kind {
        case .equal: return "Unchanged: \(line.text)"
        case .added: return "Added: \(line.text)"
        case .removed: return "Removed: \(line.text)"
        }
    }

    private func prefix(for kind: DiffLineKind) -> String {
        switch kind {
        case .equal: return " "
        case .added: return "+"
        case .removed: return "−"
        }
    }

    private func color(for kind: DiffLineKind) -> Color {
        switch kind {
        case .equal: return .primary
        case .added: return .green
        case .removed: return .red
        }
    }

    private func background(for kind: DiffLineKind) -> Color {
        switch kind {
        case .equal: return .clear
        case .added: return .green.opacity(0.09)
        case .removed: return .red.opacity(0.09)
        }
    }
}

import AppKit
import InkdownCore
import SwiftUI

/// The window for the built-in code IDE: a project browser, file tabs, a
/// syntax-highlighted editor, and a run output panel.
struct CodeWorkspaceView: View {
    @ObservedObject var workspace: CodeWorkspace
    @ObservedObject var runner: CodeRunner

    @State private var caretLine = 1
    @State private var caretColumn = 1
    @State private var showingSourceControl = false

    var body: some View {
        NavigationSplitView {
            projectSidebar
                .navigationSplitViewColumnWidth(min: 210, ideal: 260, max: 380)
        } detail: {
            workspaceDetail
        }
        .navigationTitle(workspace.projectName ?? CodeWorkspace.windowTitle)
        .navigationSubtitle(
            workspace.projectURL?.deletingLastPathComponent().path ?? ""
        )
        .frame(minWidth: 900, minHeight: 560)
        .tint(Theme.accent)
        .toolbar { toolbarContent }
        .background(shortcuts)
        .task { workspace.restoreLastSessionIfNeeded() }
        .onChange(of: workspace.selectedURL) { _, url in
            guard let url else { return }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(
                atPath: url.path,
                isDirectory: &isDirectory
            ), !isDirectory.boolValue else { return }
            workspace.openFile(at: url)
        }
        .onChange(of: workspace.activeFileID) { _, _ in
            caretLine = 1
            caretColumn = 1
        }
        .sheet(isPresented: $showingSourceControl) {
            CodeSourceControlSheet(
                service: workspace.git,
                projectURL: workspace.projectURL
            )
            .frame(minWidth: 780, minHeight: 520)
        }
    }

    // MARK: Sidebar

    @ViewBuilder
    private var projectSidebar: some View {
        VStack(spacing: 0) {
            if let projectURL = workspace.projectURL {
                sidebarHeader(projectURL)
                Divider()
                if workspace.tree.isEmpty {
                    emptyProjectSidebar
                } else {
                    projectTree
                }
                Divider()
                sidebarFooter
            } else {
                noProjectSidebar
            }
        }
        .background(Theme.sidebarBackground)
    }

    private func sidebarHeader(_ projectURL: URL) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "folder.fill")
                .inkFont(12, weight: .medium)
                .foregroundStyle(Theme.accent)

            VStack(alignment: .leading, spacing: 1) {
                Text(projectURL.lastPathComponent)
                    .inkFont(12, weight: .semibold)
                    .lineLimit(1)
                Text(projectURL.deletingLastPathComponent().path)
                    .inkFont(9)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Menu {
                Button("Refresh") { workspace.refreshTree() }
                Button("New File…") { workspace.promptForNewFile() }
                Button("New Folder…") { workspace.promptForNewFolder() }
                Divider()
                Button("Reveal in Finder") { workspace.revealProject() }
                Divider()
                Button("Close Project") { workspace.closeProject() }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .inkFont(11.5)
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Project actions")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var projectTree: some View {
        List(selection: $workspace.selectedURL) {
            OutlineGroup(workspace.tree, children: \.children) { node in
                CodeTreeRow(node: node, workspace: workspace)
                    .tag(node.url)
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
    }

    private var emptyProjectSidebar: some View {
        VStack(spacing: 8) {
            Text("This folder is empty")
                .inkFont(11.5)
                .foregroundStyle(.secondary)
            Button("New File…") { workspace.promptForNewFile() }
                .buttonStyle(.bordered)
            Button("New Folder…") { workspace.promptForNewFolder() }
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(20)
    }

    private var sidebarFooter: some View {
        HStack(spacing: 6) {
            if let notice = workspace.notice {
                Text(notice)
                    .inkFont(9.5)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text("\(fileCount(in: workspace.tree)) files")
                    .inkFont(9.5)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            if runner.isRunning {
                ProgressView()
                    .controlSize(.mini)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private var noProjectSidebar: some View {
        VStack(spacing: 12) {
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .inkFont(26, weight: .light)
                .foregroundStyle(Theme.accent.opacity(0.7))
            Text("No project open")
                .inkFont(13, weight: .semibold)
            Text("Open a folder to browse its files and edit them with syntax highlighting and line numbers.")
                .inkFont(11)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 22)
            Button("Open Project Folder…") {
                workspace.chooseAndOpenProject()
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Detail

    @ViewBuilder
    private var workspaceDetail: some View {
        VStack(spacing: 0) {
            if workspace.projectURL == nil {
                openProjectState
            } else {
                CodeTabBar(workspace: workspace)
                Divider()

                if let file = workspace.activeFile {
                    CodeEditorView(file: file) { line, column in
                        caretLine = line
                        caretColumn = column
                    }
                    .id(file.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.page)
                } else {
                    emptyFileState
                }

                if workspace.isShowingOutput {
                    Divider()
                    CodeOutputPanel(
                        runner: runner,
                        isShowing: $workspace.isShowingOutput
                    )
                    .frame(height: 190)
                }

                Divider()
                CodeStatusBar(
                    file: workspace.activeFile,
                    projectKind: workspace.projectKind,
                    line: caretLine,
                    column: caretColumn,
                    isRunning: runner.isRunning,
                    notice: workspace.notice
                )
            }
        }
        .background(Theme.page)
    }

    private var openProjectState: some View {
        VStack(spacing: 12) {
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .inkFont(34, weight: .light)
                .foregroundStyle(Theme.accent.opacity(0.7))
            Text("A built-in code workspace")
                .inkFont(17, weight: .semibold)
            Text("Open a project folder to browse its files, edit with syntax highlighting, and run single-file programs without leaving Inkdown.")
                .inkFont(11.5)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Button("Open Project Folder…") {
                workspace.chooseAndOpenProject()
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.appBackground)
    }

    private var emptyFileState: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.text")
                .inkFont(28, weight: .light)
                .foregroundStyle(Theme.accent.opacity(0.6))
            Text("No file open")
                .inkFont(14, weight: .semibold)
            Text("Choose a file in the project browser to start editing.")
                .inkFont(11)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Toolbar and shortcuts

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button {
                workspace.chooseAndOpenProject()
            } label: {
                Label("Open Project", systemImage: "folder")
            }
            .help("Choose a project folder")

            Button {
                workspace.refreshTree()
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .disabled(workspace.projectURL == nil)
            .help("Refresh the project tree")

            Button {
                showingSourceControl = true
            } label: {
                Label("Source Control", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(workspace.projectURL == nil)
            .help("Review Git changes")
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                workspace.promptForNewFile()
            } label: {
                Label("New File", systemImage: "doc.badge.plus")
            }
            .disabled(workspace.projectURL == nil)
            .help("New file (⌘N)")

            Menu {
                Button("Build Project") { workspace.buildProject() }
                    .disabled(!workspace.canBuildProject)
                Button("Test Project") { workspace.testProject() }
                    .disabled(!workspace.canTestProject)
                Divider()
                Button("Run Project") { workspace.runProject() }
                    .disabled(!workspace.canRunProject)
            } label: {
                Label("Project", systemImage: "hammer")
            }
            .help("Build, test, or run the project")

            Button {
                workspace.saveActive()
            } label: {
                Label("Save", systemImage: "square.and.arrow.down")
            }
            .disabled(!(workspace.activeFile?.isDirty ?? false))
            .help("Save the active file (⌘S)")

            Button {
                workspace.runActive()
            } label: {
                Label("Run", systemImage: "play.fill")
            }
            .disabled(!workspace.canRunActiveFile)
            .help("Run the active file (⌘R)")

            Button {
                runner.stop()
            } label: {
                Label("Stop", systemImage: "stop.fill")
            }
            .disabled(!runner.isRunning)
            .help("Stop the running file (⌘.)")

            Button {
                workspace.isShowingOutput.toggle()
            } label: {
                Label("Output", systemImage: "terminal")
            }
            .help("Show or hide the run output")
        }
    }

    private var shortcuts: some View {
        Group {
            Button("Save File") { workspace.saveActive() }
                .keyboardShortcut("s", modifiers: .command)
            Button("New File") { workspace.promptForNewFile() }
                .keyboardShortcut("n", modifiers: .command)
            Button("New File Tab") { workspace.promptForNewFile() }
                .keyboardShortcut("t", modifiers: .command)
            Button("Close File") { workspace.closeActiveFile() }
                .keyboardShortcut("w", modifiers: .command)
            Button("Run File") { workspace.runActive() }
                .keyboardShortcut("r", modifiers: .command)
            Button("Stop File") { workspace.stopRun() }
                .keyboardShortcut(".", modifiers: .command)
            Button("Build Project") { workspace.buildProject() }
                .keyboardShortcut("b", modifiers: .command)
            Button("Test Project") { workspace.testProject() }
                .keyboardShortcut("u", modifiers: .command)
            Button("Run Project") { workspace.runProject() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Button("Source Control") { showingSourceControl = true }
                .keyboardShortcut("g", modifiers: [.command, .control])
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func fileCount(in nodes: [CodeTreeNode]) -> Int {
        nodes.reduce(0) { count, node in
            count + (node.isDirectory ? fileCount(in: node.children ?? []) : 1)
        }
    }
}

// MARK: - Project browser row

private struct CodeTreeRow: View {
    let node: CodeTreeNode
    let workspace: CodeWorkspace

    var body: some View {
        Label {
            Text(node.name)
                .inkFont(11.5)
                .lineLimit(1)
                .truncationMode(.middle)
        } icon: {
            Image(systemName: node.isDirectory ? "folder" : "doc.text")
                .inkFont(10.5)
                .foregroundStyle(
                    node.isDirectory
                        ? Theme.accent.opacity(0.8)
                        : Color.secondary
                )
        }
        .help(node.url.path)
        .contextMenu {
            if node.isDirectory {
                Button("New File…") { workspace.promptForNewFile(in: node.url) }
                Button("New Folder…") { workspace.promptForNewFolder(in: node.url) }
                Divider()
            }
            Button("Rename…") { workspace.promptForRename(node.url) }
            Button("Move to Trash") { workspace.confirmDelete(node.url) }
            Divider()
            Button("Reveal in Finder") { workspace.reveal(node.url) }
            Button("Refresh") { workspace.refreshTree() }
        }
    }
}

// MARK: - Tabs

private struct CodeTabBar: View {
    @ObservedObject var workspace: CodeWorkspace

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(workspace.files) { file in
                    CodeTabRow(
                        file: file,
                        isActive: workspace.activeFileID == file.id,
                        onSelect: { workspace.activate(file) },
                        onClose: { workspace.closeFile(id: file.id) },
                        onCloseOthers: {
                            workspace.closeOtherFiles(keeping: file.id)
                        }
                    )
                }

                Spacer(minLength: 0)

                Button {
                    workspace.promptForNewFile()
                } label: {
                    Image(systemName: "plus")
                        .inkFont(11, weight: .medium)
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("New File")
                .padding(.trailing, 8)
            }
            .padding(.horizontal, 8)
        }
        .frame(height: 38)
        .background(Theme.chromeBackground)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 1)
        }
    }
}

private struct CodeTabRow: View {
    @ObservedObject var file: CodeFile
    let isActive: Bool
    let onSelect: () -> Void
    let onClose: () -> Void
    let onCloseOthers: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onSelect) {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text")
                        .inkFont(9.5)
                        .foregroundStyle(
                            isActive ? Theme.accent : Color.secondary
                        )
                    Text(file.name)
                        .inkFont(11.5, weight: isActive ? .semibold : .regular)
                        .foregroundStyle(isActive ? Theme.ink : Color.secondary)
                        .lineLimit(1)
                    if file.isDirty {
                        Circle()
                            .fill(Theme.accent)
                            .frame(width: 5, height: 5)
                    }
                }
                .padding(.leading, 9)
                .padding(.trailing, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .inkFont(7.5, weight: .bold)
                    .foregroundStyle(.secondary)
                    .frame(width: 15, height: 15)
                    .background(
                        Circle().fill(
                            Color.primary.opacity(hovering ? 0.10 : 0)
                        )
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Close Tab (⌘W)")
            .padding(.trailing, 5)
        }
        .frame(width: 168, height: 34)
        .background(
            isActive
                ? Theme.page
                : (hovering ? Color.primary.opacity(0.05) : Color.clear)
        )
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Theme.hairline)
                .frame(width: 1, height: 18)
        }
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Close Tab") { onClose() }
            Button("Close Other Tabs") { onCloseOthers() }
            Divider()
            Button("Reveal in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
            }
        }
    }
}

// MARK: - Output

private struct CodeOutputPanel: View {
    @ObservedObject var runner: CodeRunner
    @Binding var isShowing: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(runner.activity)
                    .inkFont(10.5, weight: .semibold)

                if runner.isRunning {
                    ProgressView()
                        .controlSize(.mini)
                } else if let status = runner.exitStatus {
                    Text(status == 0 ? "Succeeded" : "Exited \(status)")
                        .inkFont(9.5)
                        .foregroundStyle(
                            status == 0 ? Color.secondary : Color.red
                        )
                }

                Spacer()

                Button("Clear") { runner.clear() }
                    .buttonStyle(.plain)
                    .inkFont(9.5)
                    .foregroundStyle(.secondary)
                    .help("Clear the output")

                Button {
                    runner.stop()
                } label: {
                    Image(systemName: "stop.fill")
                        .inkFont(9)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(!runner.isRunning)
                .help("Stop")

                Button {
                    isShowing = false
                } label: {
                    Image(systemName: "xmark")
                        .inkFont(9)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Hide output")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.chromeBackground)

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    Text(
                        runner.output.isEmpty
                            ? "Run a file, build, or test the project to see its output here."
                            : runner.output
                    )
                    .inkFont(10.5, design: .monospaced)
                    .foregroundStyle(
                        runner.output.isEmpty ? Color.secondary : Theme.ink
                    )
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .id("outputTail")
                }
                .background(Theme.surface)
                .onChange(of: runner.output) { _, _ in
                    withAnimation(.linear(duration: 0.1)) {
                        proxy.scrollTo("outputTail", anchor: .bottom)
                    }
                }
            }
        }
    }
}

// MARK: - Status bar

private struct CodeStatusBar: View {
    let file: CodeFile?
    let projectKind: CodeProjectKind
    let line: Int
    let column: Int
    let isRunning: Bool
    let notice: String?

    var body: some View {
        HStack(spacing: 12) {
            if let file {
                CodeStatusFile(file: file)
            } else {
                Text("No file")
                    .inkFont(9.5)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if let notice {
                Text(notice)
                    .inkFont(9.5)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if projectKind != .unknown {
                Text(projectKind.displayName)
                    .inkFont(9.5)
                    .foregroundStyle(.tertiary)
            }

            Text("Ln \(line), Col \(column)")
                .inkFont(9.5, design: .monospaced)
                .foregroundStyle(.secondary)
            Text("Spaces: 4")
                .inkFont(9.5)
                .foregroundStyle(.tertiary)
            Text("UTF-8")
                .inkFont(9.5)
                .foregroundStyle(.tertiary)
            if isRunning {
                Text("Running…")
                    .inkFont(9.5)
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(Theme.chromeBackground)
    }
}

private struct CodeStatusFile: View {
    @ObservedObject var file: CodeFile

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "doc.text")
                .inkFont(9)
                .foregroundStyle(Theme.accent)
            Text(file.name)
                .inkFont(9.5)
                .lineLimit(1)
            Text(file.language.displayName)
                .inkFont(9.5)
                .foregroundStyle(.secondary)
            if file.isDirty {
                Text("Edited")
                    .inkFont(9.5)
                    .foregroundStyle(Theme.accent)
            }
        }
    }
}

// MARK: - Source control

private struct CodeSourceControlSheet: View {
    @ObservedObject var service: CodeGitService
    let projectURL: URL?

    @State private var selection: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationSplitView {
            List(service.changes, selection: $selection) { change in
                HStack(spacing: 7) {
                    Text(change.badgeText)
                        .inkFont(8.5, weight: .bold, design: .monospaced)
                        .foregroundStyle(badgeColor(for: change))
                        .frame(width: 21, height: 17)
                        .background(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(badgeColor(for: change).opacity(0.12))
                        )

                    Text(change.path)
                        .inkFont(10.5)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer(minLength: 4)

                    Text(change.statusText)
                        .inkFont(9)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .tag(change.id)
            }
            .listStyle(.sidebar)
            .overlay {
                if service.changes.isEmpty {
                    ContentUnavailableView {
                        Label(
                            service.error ?? "No Changes",
                            systemImage: "checkmark.circle"
                        )
                    } description: {
                        Text(
                            service.error == nil
                                ? "The working tree matches the last commit."
                                : "Open a folder that is inside a Git repository."
                        )
                    }
                }
            }
            .navigationTitle("Source Control")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        service.refresh(projectURL: projectURL)
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .disabled(service.isRefreshing)
                }
            }
        } detail: {
            ScrollView {
                Text(
                    service.diffText.isEmpty
                        ? "Select a changed file to review its diff."
                        : service.diffText
                )
                .inkFont(10.5, design: .monospaced)
                .foregroundStyle(
                    service.diffText.isEmpty ? Color.secondary : Theme.ink
                )
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
            .background(Theme.surface)
            .navigationTitle(service.diffTitle.isEmpty ? "Diff" : service.diffTitle)
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
        }
        .onAppear {
            service.refresh(projectURL: projectURL)
        }
        .onChange(of: selection) { _, id in
            guard let id,
                  let change = service.changes.first(where: { $0.id == id })
            else { return }
            service.loadDiff(for: change)
        }
        .onChange(of: service.changes) { _, newChanges in
            guard selection == nil, let first = newChanges.first else { return }
            selection = first.id
        }
    }

    private func badgeColor(for change: CodeGitChange) -> Color {
        let status = change.indexStatus == " "
            ? change.workTreeStatus
            : change.indexStatus
        switch status {
        case "A": return .green
        case "D": return .red
        case "R", "C": return .blue
        case "U": return .orange
        default: return .secondary
        }
    }
}

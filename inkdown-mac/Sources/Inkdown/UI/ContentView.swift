import AppKit
import SwiftUI

extension Notification.Name {
    static let inkdownShowNoteGraph = Notification.Name("inkdown.showNoteGraph")
    static let inkdownShowGlobalSearch = Notification.Name("inkdown.showGlobalSearch")
    static let inkdownShowMathTools = Notification.Name("inkdown.showMathTools")
    static let inkdownShowVersionHistory = Notification.Name("inkdown.showVersionHistory")
    static let inkdownZoomPageIn = Notification.Name("inkdown.zoomPageIn")
    static let inkdownZoomPageOut = Notification.Name("inkdown.zoomPageOut")
    static let inkdownZoomPageReset = Notification.Name("inkdown.zoomPageReset")
}

struct ContentView: View {
    @ObservedObject var workspace: Workspace
    @Environment(\.openWindow) private var openWindow

    @State private var searchText = ""
    @State private var chartEditorTarget: ChartEditorTarget?
    @State private var graphEditorTarget: GraphEditorTarget?
    @State private var imageMarkupTarget: ImageMarkupTarget?
    @State private var showNoteGraph = false
    @State private var showBacklinks = false
    @State private var showOutline = false
    @State private var showGlobalSearch = false
    @State private var showMathTools = false
    @State private var showVersionHistory = false

    var body: some View {
        NavigationSplitView {
            SidebarView(workspace: workspace, searchText: $searchText)
        } detail: {
            VStack(spacing: 0) {
                DocumentTabBar(workspace: workspace)
                detailView
            }
            .navigationTitle(workspace.activeDocument?.title ?? AppInfo.name)
            .navigationSubtitle(workspace.saveState.shortLabel)
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 980, minHeight: 650)
        .onAppear {
            workspace.presentInitialVaultPickerIfNeeded()
        }
        .tint(Theme.accent)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    openWindow(id: CodeWorkspace.windowID)
                } label: {
                    Label("Code", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                .help("Open the built-in code workspace")

                Button {
                    showNoteGraph = true
                } label: {
                    Label("Graph View", systemImage: "point.3.connected.trianglepath.dotted")
                }
                .help("Map the wiki links between notes (⌘G)")

                if let activeID = workspace.activeDocument?.id {
                    Button {
                        showBacklinks.toggle()
                    } label: {
                        Label("Backlinks", systemImage: "arrow.turn.up.left")
                    }
                    .help("Notes that link to this one")
                    .popover(isPresented: $showBacklinks, arrowEdge: .bottom) {
                        BacklinksView(workspace: workspace, documentID: activeID)
                    }

                    Button {
                        showOutline.toggle()
                    } label: {
                        Label("Outline", systemImage: "list.bullet.indent")
                    }
                    .help("Jump to a heading")
                    .popover(isPresented: $showOutline, arrowEdge: .bottom) {
                        OutlineView(workspace: workspace)
                    }
                }

                Button {
                    workspace.revealNotesFolder()
                } label: {
                    Label("Notes Folder", systemImage: "folder")
                }
                .help("Reveal the notes folder in Finder")
            }
        }
        .sheet(item: $chartEditorTarget) { target in
            ChartEditorView(
                itemID: target.id,
                initialChart: target.chart,
                tableOptions: workspace.availableTables
            ) { updated in
                workspace.updateChart(id: target.id, chart: updated)
            }
        }
        .sheet(item: $graphEditorTarget) { target in
            GraphEditorView(itemID: target.id, initialGraph: target.graph) { updated in
                workspace.updateGraph(id: target.id, graph: updated)
            }
        }
        .sheet(item: $imageMarkupTarget) { target in
            ImageMarkupView(workspace: workspace, target: target) { newName in
                workspace.updateImage(id: target.id, fileName: newName)
            }
        }
        .sheet(isPresented: $showGlobalSearch) {
            GlobalSearchView(workspace: workspace)
        }
        .sheet(isPresented: $showMathTools) {
            MathToolsView(workspace: workspace)
        }
        .sheet(isPresented: $showVersionHistory) {
            VersionHistoryView(workspace: workspace)
        }
        .onReceive(NotificationCenter.default.publisher(for: .inkdownShowGlobalSearch)) { _ in
            showGlobalSearch = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .inkdownShowMathTools)) { _ in
            showMathTools = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .inkdownShowVersionHistory)) { _ in
            showVersionHistory = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            workspace.flushForTermination()
        }
        .sheet(isPresented: $showNoteGraph) {
            NoteGraphView()
                .environmentObject(workspace)
        }
        .sheet(isPresented: $workspace.isShowingTrash) {
            TrashView(workspace: workspace)
        }
        .environment(\.openURL, OpenURLAction { url in
            workspace.openExternalURL(url) ? .handled : .discarded
        })
        .alert("Save as Template", isPresented: $workspace.isSavingTemplate) {
            TextField("Template name", text: $workspace.templateDraftName)
            Button("Cancel", role: .cancel) {
                workspace.isSavingTemplate = false
                workspace.templateDraftName = ""
            }
            Button("Save") {
                workspace.confirmSavingTemplate()
            }
            .disabled(workspace.templateDraftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("Templates appear under New from Template in the File menu and the sidebar.")
        }
        .alert("Restore Latest Backup", isPresented: $workspace.isConfirmingBackupRestore) {
            Button("Cancel", role: .cancel) {
                workspace.isConfirmingBackupRestore = false
            }
            Button("Restore", role: .destructive) {
                workspace.confirmLatestBackupRestore()
            }
        } message: {
            Text("This replaces the current note with its most recent backup. You can undo the change right after restoring.")
        }
        .alert("Clean Up Images", isPresented: $workspace.isConfirmingImageCleanup) {
            Button("Cancel", role: .cancel) {
                workspace.isConfirmingImageCleanup = false
            }
            Button("Delete Unused Images", role: .destructive) {
                workspace.confirmImageCleanup()
            }
        } message: {
            Text("This permanently deletes images in the notes folder that no note references. It cannot be undone.")
        }
        .onOpenURL { url in
            workspace.importFile(at: url)
        }
        .onReceive(NotificationCenter.default.publisher(for: .inkdownShowNoteGraph)) { _ in
            showNoteGraph = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            workspace.saveNow()
        }
        .onDisappear {
            workspace.saveNow()
        }
    }

    @ViewBuilder
    private var detailView: some View {
        if let document = workspace.activeDocument {
            CanvasView(
                workspace: workspace,
                onEditChart: openChartEditor,
                onEditGraph: openGraphEditor,
                onEditImage: openImageMarkup
            )
            .id(document.id)
        } else {
            VStack(spacing: 14) {
                Image(systemName: "square.and.pencil")
                    .inkFont(34, weight: .light)
                    .foregroundStyle(Theme.accent.opacity(0.65))
                Text("No note selected")
                    .inkFont(15, weight: .semibold)
                Text("Choose a note from the sidebar or start a new canvas.")
                    .inkFont(11.5)
                    .foregroundStyle(.secondary)
                Button("New Note") {
                    workspace.createNote()
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.appBackground)
        }
    }

    private func openChartEditor(_ id: UUID) {
        guard let item = workspace.activeDocument?.item(id: id), let chart = item.chart else { return }
        chartEditorTarget = ChartEditorTarget(id: id, chart: chart)
    }

    private func openGraphEditor(_ id: UUID) {
        guard let item = workspace.activeDocument?.item(id: id), let graph = item.graph else { return }
        graphEditorTarget = GraphEditorTarget(id: id, graph: graph)
    }

    private func openImageMarkup(_ id: UUID) {
        guard let item = workspace.activeDocument?.item(id: id), let image = item.image else { return }
        imageMarkupTarget = ImageMarkupTarget(
            id: id,
            fileName: image.fileName,
            altText: image.altText
        )
    }
}

// MARK: - Tabs

/// A browser-style tab strip in the spirit of Chrome: compact, rounded tabs
/// sit directly on top of the page, and the active tab shares the canvas
/// colour so it reads as part of the document below.
private struct DocumentTabBar: View {
    @ObservedObject var workspace: Workspace

    @State private var hoveringNewTab = false

    var body: some View {
        GeometryReader { proxy in
            let count = max(1, workspace.openTabs.count)
            // Shrink tabs as more notes open, then let the strip scroll.
            let usable = max(0, proxy.size.width - 52)
            let tabWidth = min(232, max(112, usable / CGFloat(count)))
            let stripWidth = min(
                max(0, proxy.size.width - 52),
                CGFloat(count) * tabWidth + 16
            )

            ZStack(alignment: .bottom) {
                Theme.chromeBackground

                Rectangle()
                    .fill(Theme.hairline)
                    .frame(height: 1)

                HStack(spacing: 0) {
                    ScrollViewReader { scroller in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .bottom, spacing: 0) {
                                ForEach(workspace.openTabs) { tab in
                                    DocumentTabButton(
                                        title: tab.title,
                                        isActive: workspace.activeDocument?.id == tab.id,
                                        width: tabWidth,
                                        onSelect: { workspace.activateTab(tab.id) },
                                        onClose: { workspace.closeTab(id: tab.id) },
                                        onCloseOthers: { workspace.closeOtherTabs(keeping: tab.id) }
                                    )
                                    .id(tab.id)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.top, 4)
                        }
                        .frame(width: stripWidth)
                        .onChange(of: workspace.activeDocument?.id) { _, id in
                            guard let id else { return }
                            withAnimation(.easeInOut(duration: 0.18)) {
                                scroller.scrollTo(id)
                            }
                        }
                    }

                    // The new-tab control stays put while the tab strip scrolls.
                    newTabButton
                    Spacer(minLength: 0)
                }
                .frame(height: 38)
            }
            .frame(width: proxy.size.width, height: 38)
        }
        .frame(height: 38)
    }

    private var newTabButton: some View {
        Button {
            workspace.newTab()
        } label: {
            Image(systemName: "plus")
                .inkFont(12, weight: .medium)
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .background(
                    Circle().fill(Color.primary.opacity(hoveringNewTab ? 0.08 : 0))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hoveringNewTab = $0 }
        .help("New Tab (⌘T)")
        .accessibilityLabel("New Tab")
        .accessibilityHint("Opens an empty note in a new tab")
        .padding(.leading, 5)
        .padding(.bottom, 4)
    }
}

private struct DocumentTabButton: View {
    let title: String
    let isActive: Bool
    let width: CGFloat
    let onSelect: () -> Void
    let onClose: () -> Void
    let onCloseOthers: () -> Void

    @State private var hovering = false
    @Environment(\.colorSchemeContrast) private var contrast

    private var tabShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 9,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: 9,
            style: .continuous
        )
    }

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onSelect) {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text")
                        .inkFont(10, weight: .medium)
                        .foregroundStyle(isActive ? Theme.accent : Color.secondary.opacity(0.85))

                    Text(title)
                        .inkFont(11.5, weight: isActive ? .semibold : .regular)
                        .foregroundStyle(
                            isActive || contrast == .increased ? Theme.ink : Color.secondary
                        )
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title) tab")
            .accessibilityHint("Switch to this tab")
            .accessibilityAddTraits(isActive ? .isSelected : [])

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .inkFont(7.5, weight: .bold)
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                    .background(
                        Circle().fill(Color.primary.opacity(hovering ? 0.10 : 0))
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(isActive || hovering || contrast == .increased ? 1 : 0.5)
            .help("Close Tab (⌘W)")
            .accessibilityLabel("Close \(title) tab")
        }
        .padding(.leading, 11)
        .padding(.trailing, 6)
        .frame(width: width, height: 34)
        .background(
            tabShape.fill(
                isActive
                    ? Theme.page
                    : (hovering ? Color.primary.opacity(0.06) : Color.clear)
            )
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help(title)
        .contextMenu {
            Button("Close Tab") { onClose() }
            Button("Close Other Tabs") { onCloseOthers() }
        }
    }
}

import AppKit
import InkdownCore
import SwiftUI

struct ParagraphBox: View {
    let item: CanvasItem
    let paragraph: ParagraphData
    @ObservedObject var workspace: Workspace
    let isEditing: Bool
    let tool: CanvasTool
    let onSelect: () -> Void
    /// The click point is in the paragraph's local text coordinates. Programmatic
    /// edits pass nil and keep the editor's default selection.
    let onBeginEdit: (CGPoint?) -> Void
    var onInsertTable: () -> Void = {}
    var onInsertCallout: (Workspace.CalloutStyle) -> Void = { _ in }
    var onInsertChart: () -> Void = {}
    var onInsertGraph: () -> Void = {}
    var onInsertTextBox: (CGPoint) -> Void = { _ in }

    private var contentWidth: CGFloat {
        ParagraphMetrics.contentWidth(for: item.width)
    }

    @State private var initialCaretOffset: Int?
    @State private var tableEditTarget: Workspace.TableEditTarget?
    @State private var tableDraft = ""

    private var displayHeight: CGFloat {
        max(ParagraphMetrics.minimumHeight, item.height)
    }

    /// The preview scales prose inside the layout cache; the live editor needs
    /// the same effective size so switching in and out of editing does not
    /// change the text size under a reading aid.
    private var editingFontSize: CGFloat {
        ReadingTypography.scaledSize(paragraph.fontSize)
    }

    private var isEmpty: Bool {
        paragraph.markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var editableTable: MarkdownTable? {
        // Most paragraphs are prose; checking the first visible character skips
        // a full table parse on every body evaluation for those.
        guard paragraph.markdown.first(where: { !$0.isWhitespace }) == "|" else { return nil }
        return MarkdownTable.parse(paragraph.markdown)
    }

    private var markdownBinding: Binding<String> {
        Binding(
            get: {
                workspace.activeDocument?.item(id: item.id)?.paragraph?.markdown
                    ?? paragraph.markdown
            },
            set: { newValue in
                guard isEditing,
                      workspace.isEditingParagraph(item.id) else { return }
                workspace.updateParagraphMarkdown(id: item.id, markdown: newValue)
            }
        )
    }

    var body: some View {
        Group {
            if isEditing {
                editor
            } else {
                preview
            }
        }
        .frame(width: item.width, alignment: .topLeading)
        .offset(x: item.x, y: item.y)
        .zIndex(isEditing ? 1_000 : Double(item.y))
        .onChange(of: isEditing) { _, editing in
            if editing {
                if initialCaretOffset == nil {
                    initialCaretOffset = workspace.takePendingCaretOffset(for: item.id)
                }
            } else {
                initialCaretOffset = nil
            }
        }
        .sheet(item: $tableEditTarget) { target in
            tableEditorSheet(target)
        }
    }

    private var preview: some View {
        ZStack(alignment: .topLeading) {
            if isEmpty {
                Text("Write something…")
                    .font(.system(size: max(12, editingFontSize * 0.82), weight: .regular, design: .serif))
                    .italic()
                    .foregroundStyle(Theme.secondaryInk.opacity(0.5))
                    .padding(.horizontal, ParagraphMetrics.horizontalPadding + 2)
                    .padding(.vertical, ParagraphMetrics.verticalPadding + 2)
            } else {
                MarkdownPreview(
                    markdown: paragraph.markdown,
                    width: contentWidth,
                    fontSize: paragraph.fontSize,
                    noteFolder: workspace.folderURL,
                    obstacles: workspace.wrapObstacles(for: item),
                    notePreview: { embed in
                        workspace.embeddedNotePreview(for: embed)
                    },
                    onOpenNote: { id in
                        workspace.selectNote(id)
                    }
                )
                .padding(.horizontal, ParagraphMetrics.horizontalPadding)
                .padding(.vertical, ParagraphMetrics.verticalPadding)
            }
        }
        .frame(width: item.width, height: displayHeight, alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(
            SpatialTapGesture(coordinateSpace: .local)
                .onEnded { value in
                    if tool == .text {
                        onSelect()
                        onInsertTextBox(CGPoint(
                            x: item.x + value.location.x,
                            y: item.y + value.location.y
                        ))
                        return
                    }
                    guard tool == .select else { return }
                    guard !item.isLocked else { return }
                    if let target = workspace.tableEditTarget(for: item, at: value.location) {
                        onSelect()
                        if editableTable != nil {
                            // A standalone table edits in place, like Obsidian.
                            initialCaretOffset = nil
                            onBeginEdit(nil)
                        } else {
                            tableDraft = target.markdown
                            tableEditTarget = target
                        }
                        return
                    }
                    if workspace.handlePreviewInteraction(for: item, at: value.location) {
                        return
                    }
                    initialCaretOffset = workspace.textCaretOffset(
                        for: item,
                        at: value.location
                    )
                    onSelect()
                    onBeginEdit(value.location)
                }
        )
        .contextMenu {
            if editableTable != nil {
                Button("Edit Table") { onBeginEdit(nil) }
                    .disabled(item.isLocked)
            } else {
                Button("Edit Text") { onBeginEdit(nil) }
                    .disabled(item.isLocked)
            }
            Menu("Insert Callout") {
                ForEach(Workspace.CalloutStyle.allCases) { style in
                    Button(style.title) { onInsertCallout(style) }
                }
            }
            Button("Insert Table Below") { onInsertTable() }
            Button("Insert Chart") { onInsertChart() }
            Button("Insert Graph") { onInsertGraph() }
            Divider()
            Button("Copy") { workspace.copyItem(id: item.id) }
            Button("Cut") { workspace.cutItem(id: item.id) }
                .disabled(item.isLocked)
            Button("Paste") {
                workspace.pasteItem(at: CGPoint(
                    x: workspace.layoutMargin,
                    y: item.y + item.height + 24
                ))
            }
            .disabled(!workspace.canPasteItem)
            Divider()
            Button("Duplicate") { workspace.duplicateItem(id: item.id) }
            Button("Delete", role: .destructive) { workspace.deleteItem(id: item.id) }
                .disabled(item.isLocked)
        }
        .onHover { inside in
            if inside, (tool == .select || tool == .text), !item.isLocked {
                NSCursor.iBeam.set()
            } else if !inside {
                NSCursor.arrow.set()
            }
        }
    }

    private func tableEditorSheet(_ target: Workspace.TableEditTarget) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Edit Table")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Edit cells directly. The table stays a table in the page.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") {
                    tableEditTarget = nil
                }
                Button("Done") {
                    if tableDraft != target.markdown {
                        workspace.replaceTable(in: item.id, range: target.range, with: tableDraft)
                    }
                    tableEditTarget = nil
                }
                .keyboardShortcut(.defaultAction)
            }

            InlineTableEditor(
                markdown: $tableDraft,
                fontSize: max(12, editingFontSize),
                initialRow: target.row,
                initialColumn: target.column
            )
            .frame(minWidth: 560, minHeight: 220)
        }
        .padding(18)
        .frame(minWidth: 620, minHeight: 360)
        .interactiveDismissDisabled()
    }

    @ViewBuilder
    private var editor: some View {
        if editableTable != nil {
            InlineTableEditor(
                markdown: markdownBinding,
                fontSize: editingFontSize
            )
            .frame(width: item.width, alignment: .topLeading)
        } else {
            WYSIWYGEditor(
                text: markdownBinding,
                fontSize: editingFontSize,
                width: item.width,
                obstacles: workspace.wrapObstacles(for: item),
                initialCaretOffset: initialCaretOffset,
                documentID: item.id.uuidString,
                noteFolder: workspace.folderURL,
                wikiNotes: workspace.notes.map {
                    WikiLinkNote(id: $0.id, title: $0.title, folder: $0.folder)
                },
                onOpenWikiLink: { id in
                    workspace.selectNote(id)
                },
                onPasteImage: { pasteboard in
                    workspace.importPastedImage(from: pasteboard).map { "![[\($0)]]" }
                },
                onInsertTable: onInsertTable,
                onInsertCallout: { style in
                    onInsertCallout(style)
                },
                onInsertChart: onInsertChart,
                onInsertGraph: onInsertGraph
            )
        }
    }
}

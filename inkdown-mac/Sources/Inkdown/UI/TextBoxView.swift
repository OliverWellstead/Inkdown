import AppKit
import InkdownCore
import SwiftUI

/// A free-standing text box. It is not part of the note's prose flow: it keeps
/// its page position, wraps only its own text, and can be dragged. The box has
/// no painted panel or border and sizes itself to its content, so only the
/// words are visible on the page.
struct TextBoxView: View {
    let item: CanvasItem
    let textBox: TextBoxData
    @ObservedObject var workspace: Workspace
    let isEditing: Bool
    let tool: CanvasTool
    let onSelect: () -> Void
    let onBeginEdit: () -> Void
    let onEndEdit: () -> Void

    @State private var dragStart: CGPoint?
    @FocusState private var focused: Bool

    private var current: TextBoxData {
        workspace.activeDocument?.item(id: item.id)?.textBox ?? textBox
    }

    private var textBinding: Binding<String> {
        Binding(
            get: { current.text },
            set: { workspace.updateTextBoxText(id: item.id, text: $0) }
        )
    }

    private var displayText: String {
        current.text.isEmpty ? "Text" : current.text
    }

    /// The reading aid scales text boxes along with note prose; the stored
    /// box font size is untouched.
    private var displayFontSize: CGFloat {
        ReadingTypography.scaledSize(current.fontSize)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if isEditing {
                editor
            } else {
                preview
            }
        }
        .frame(width: item.width, height: item.height, alignment: .topLeading)
        .offset(x: item.x, y: item.y)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Text box")
        .accessibilityValue(current.text)
        .accessibilityHint("Double-click to edit, or drag to move.")
        .contextMenu { menu }
        .onChange(of: isEditing) { _, editing in
            if editing {
                focusEditor()
            } else {
                focused = false
            }
        }
        .onExitCommand {
            if isEditing { onEndEdit() }
        }
    }

    private var preview: some View {
        Text(displayText)
            .font(.system(size: displayFontSize, weight: .regular, design: .serif))
            .foregroundStyle(Theme.textBoxGreen.opacity(current.text.isEmpty ? 0.38 : 1))
            .lineSpacing(ReadingTypography.lineSpacing(2))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(8)
            .frame(width: item.width, height: item.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                guard tool != .eraser, !item.isLocked else { return }
                onSelect()
                onBeginEdit()
            }
            .onTapGesture {
                guard tool != .eraser else { return }
                onSelect()
                if tool == .text, !item.isLocked {
                    onBeginEdit()
                }
            }
            .gesture(dragGesture)
            .onHover { inside in
                guard tool == .select, !isEditing else { return }
                if inside, !item.isLocked {
                    NSCursor.openHand.set()
                } else {
                    NSCursor.arrow.set()
                }
            }
            .help("Text box · double-click to edit")
    }

    private var editor: some View {
        TextEditor(text: textBinding)
            .font(.system(size: displayFontSize, weight: .regular, design: .serif))
            .foregroundStyle(Theme.textBoxGreen)
            .tint(Theme.textBoxGreen)
            .scrollContentBackground(.hidden)
            .background(Color.clear)
            .focused($focused)
            .padding(8)
            .frame(width: item.width, height: item.height, alignment: .topLeading)
            .onAppear(perform: focusEditor)
            .onExitCommand(perform: onEndEdit)
    }


    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(CanvasCoordinateSpace.page))
            .onChanged { value in
                guard tool == .select, !isEditing, !item.isLocked else { return }
                guard abs(value.translation.width) + abs(value.translation.height) > 2 else { return }
                onSelect()
                if dragStart == nil {
                    dragStart = CGPoint(x: item.x, y: item.y)
                    workspace.checkpoint()
                    NSCursor.closedHand.set()
                }
                guard let origin = dragStart else { return }
                workspace.moveItem(
                    id: item.id,
                    to: CGPoint(
                        x: max(0, origin.x + value.translation.width),
                        y: max(0, origin.y + value.translation.height)
                    )
                )
            }
            .onEnded { _ in
                dragStart = nil
                workspace.clearGuides()
                NSCursor.arrow.set()
            }
    }

    @ViewBuilder
    private var menu: some View {
        Button("Edit Text") { onBeginEdit() }
            .disabled(item.isLocked)
        Divider()
        Button("Copy") { workspace.copyItem(id: item.id) }
        Button("Cut") { workspace.cutItem(id: item.id) }
            .disabled(item.isLocked)
        Button("Paste") {
            workspace.pasteItem(at: CGPoint(x: item.x, y: item.y + item.height + 24))
        }
        .disabled(!workspace.canPasteItem)
        Divider()
        Button("Duplicate") { workspace.duplicateItem(id: item.id) }
        Button("Delete", role: .destructive) { workspace.deleteItem(id: item.id) }
            .disabled(item.isLocked)
    }

    private func focusEditor() {
        DispatchQueue.main.async {
            focused = true
        }
    }

}

import AppKit
import InkdownCore
import SwiftUI

/// A live mathematical graph on the page. The plot pans and zooms; the header
/// is the drag handle so those two gestures never fight.
struct GraphBox: View {
    let item: CanvasItem
    let graph: GraphData
    @ObservedObject var workspace: Workspace
    let isSelected: Bool
    let tool: CanvasTool
    let onSelect: () -> Void
    let onEdit: () -> Void

    @State private var dragStart: CGPoint?
    @State private var resizeStart: CGRect?

    private var minimumSize: CGSize { CGSize(width: 330, height: 250) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            GraphPreviewCard(
                graph: graph,
                interactive: tool != .eraser && !item.isLocked,
                onEdit: {
                    guard !item.isLocked else { return }
                    onSelect()
                    onEdit()
                },
                onInteractionBegin: {
                    workspace.checkpoint()
                },
                onViewportChange: { viewport in
                    workspace.setGraphViewport(id: item.id, viewport: viewport)
                },
                onParameterChange: { parameterID, value in
                    workspace.setGraphParameter(id: item.id, parameterID: parameterID, value: value)
                },
                onConstructionPointChange: { constructionID, pointID, point in
                    workspace.moveGraphConstructionPoint(
                        id: item.id,
                        constructionID: constructionID,
                        pointID: pointID,
                        to: point
                    )
                }
            )
            .frame(width: item.width, height: item.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                guard !item.isLocked else { return }
                onSelect()
                onEdit()
            }
            .onTapGesture {
                guard tool != .eraser else { return }
                onSelect()
            }

            headerHandle

            if isSelected {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(Theme.accent.opacity(0.55), lineWidth: 1.1)
                    .frame(width: item.width, height: item.height)
                    .allowsHitTesting(false)
            }

            ResizeOverlay(
                size: CGSize(width: item.width, height: item.height),
                minSize: minimumSize,
                visible: isSelected && tool == .select && !item.isLocked,
                onBegin: beginResize,
                onResize: handleResize,
                onEnd: { resizeStart = nil }
            )
        }
        .frame(width: item.width, height: item.height, alignment: .topLeading)
        .offset(x: item.x, y: item.y)
        .zIndex(Double(item.y))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Graph: \(graph.title.isEmpty ? "untitled" : graph.title)")
        .accessibilityHint("Drag inside the plot to pan, pinch to zoom, or double-click to edit")
        .contextMenu {
            Button("Edit Graph…") { onEdit() }
                .disabled(item.isLocked)
            Button("Reset View") {
                workspace.setGraphViewport(id: item.id, viewport: graph.homeViewport)
            }
            .disabled(item.isLocked)
            Button(item.anchor == nil ? "Anchor to Paragraph" : "Release from Paragraph") {
                workspace.toggleAnchor(id: item.id)
            }
            .disabled(item.isLocked || (item.anchor == nil && !workspace.canAnchor(id: item.id)))
            Divider()
            Toggle("Show Grid", isOn: Binding(
                get: { graph.showsGrid },
                set: { workspace.setGraphGrid(id: item.id, visible: $0) }
            ))
            .disabled(item.isLocked)
            Toggle("Show Key Points", isOn: Binding(
                get: { graph.showsKeyPoints },
                set: { workspace.setGraphKeyPoints(id: item.id, visible: $0) }
            ))
            .disabled(item.isLocked)
            Divider()
            Button("Copy") { workspace.copyItem(id: item.id) }
            Button("Cut") { workspace.cutItem(id: item.id) }
                .disabled(item.isLocked)
            Button("Paste") {
                workspace.pasteItem(at: CGPoint(
                    x: item.x,
                    y: item.y + item.height + 24
                ))
            }
            .disabled(!workspace.canPasteItem)
            Divider()
            Button("Duplicate") { workspace.duplicateItem(id: item.id) }
            Button("Delete", role: .destructive) { workspace.deleteItem(id: item.id) }
                .disabled(item.isLocked)
        }
    }

    /// Transparent strip across the header. It leaves room for the edit button
    /// on the right.
    private var headerHandle: some View {
        Color.clear
            .frame(width: max(20, item.width - 50), height: 34)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 3, coordinateSpace: .named(CanvasCoordinateSpace.page))
                    .onChanged { value in
                        guard tool == .select, !item.isLocked else { return }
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
            )
            .onTapGesture(count: 2) {
                guard !item.isLocked else { return }
                onSelect()
                onEdit()
            }
            .onHover { inside in
                if inside, tool == .select, !item.isLocked {
                    NSCursor.openHand.set()
                } else {
                    NSCursor.arrow.set()
                }
            }
            .help("Drag to move the graph. Drag inside the plot to pan it.")
    }

    private func beginResize() {
        resizeStart = CGRect(x: item.x, y: item.y, width: item.width, height: item.height)
        workspace.checkpoint()
    }

    private func handleResize(edge: ResizeEdge, translation: CGSize) {
        guard let start = resizeStart else { return }
        let frame = edge.newFrame(
            from: start,
            translation: translation,
            minSize: minimumSize
        )
        workspace.resizeGraph(id: item.id, frame: frame)
    }
}

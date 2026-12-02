import AppKit
import InkdownCore
import SwiftUI

struct ChartBox: View {
    let item: CanvasItem
    let chart: ChartData
    @ObservedObject var workspace: Workspace
    let isSelected: Bool
    let tool: CanvasTool
    let onSelect: () -> Void
    let onEdit: () -> Void

    @State private var hovering = false
    @State private var dragStart: CGPoint?
    @State private var resizeStart: CGRect?

    var body: some View {
        ZStack(alignment: .topLeading) {
            ChartPreviewCard(chart: chart, onEdit: {
                guard !item.isLocked else { return }
                onSelect()
                onEdit()
            })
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
                .gesture(
                    DragGesture(minimumDistance: 3, coordinateSpace: .named(CanvasCoordinateSpace.page))
                        .onChanged { value in
                            guard tool == .select, !item.isLocked else { return }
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
                )
                .onHover { inside in
                    hovering = inside
                    if inside, tool == .select, !item.isLocked {
                        NSCursor.openHand.set()
                    } else if !inside {
                        NSCursor.arrow.set()
                    }
                }

            if isSelected {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(Theme.accent.opacity(0.55), lineWidth: 1.1)
                    .frame(width: item.width, height: item.height)
                    .allowsHitTesting(false)
            }

            ResizeOverlay(
                size: CGSize(width: item.width, height: item.height),
                minSize: CGSize(width: 280, height: 190),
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
        .accessibilityLabel("Chart: \(chart.title.isEmpty ? "untitled" : chart.title)")
        .accessibilityHint("Double-click to edit the chart data")
        .contextMenu {
            Button("Edit Chart…") { onEdit() }
                .disabled(item.isLocked)
            Button(item.anchor == nil ? "Anchor to Paragraph" : "Release from Paragraph") {
                workspace.toggleAnchor(id: item.id)
            }
            .disabled(item.isLocked || (item.anchor == nil && !workspace.canAnchor(id: item.id)))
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

    private func beginResize() {
        resizeStart = CGRect(x: item.x, y: item.y, width: item.width, height: item.height)
        workspace.checkpoint()
    }

    private func handleResize(edge: ResizeEdge, translation: CGSize) {
        guard let start = resizeStart else { return }
        let frame = edge.newFrame(
            from: start,
            translation: translation,
            minSize: CGSize(width: 280, height: 190)
        )
        workspace.resizeChart(id: item.id, frame: frame)
    }
}

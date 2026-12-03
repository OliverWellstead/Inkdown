import AppKit
import InkdownCore
import SwiftUI

/// A floating image on the page. Paragraphs wrap around its frame, and it can
/// be dragged and resized like a chart.
struct ImageBox: View {
    let item: CanvasItem
    let image: ImageData
    @ObservedObject var workspace: Workspace
    let isSelected: Bool
    let tool: CanvasTool
    let onSelect: () -> Void
    let onEdit: () -> Void

    @State private var nsImage: NSImage?
    @State private var hovering = false
    @State private var dragStart: CGPoint?
    @State private var resizeStart: CGRect?

    private var naturalRatio: CGFloat {
        guard let nsImage, nsImage.size.width > 0, nsImage.size.height > 0 else {
            return 0.7
        }
        return nsImage.size.height / nsImage.size.width
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            content
                .frame(width: item.width, height: item.height, alignment: .topLeading)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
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
                .help(image.fileName)

            if isSelected {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Theme.accent.opacity(0.7), lineWidth: 1.2)
                    .frame(width: item.width, height: item.height)
                    .allowsHitTesting(false)
            }

            ResizeOverlay(
                size: CGSize(width: item.width, height: item.height),
                minSize: CGSize(width: 80, height: 60),
                visible: isSelected && tool == .select && !item.isLocked,
                onBegin: beginResize,
                onResize: handleResize,
                onEnd: { resizeStart = nil }
            )
        }
        .frame(width: item.width, height: item.height, alignment: .topLeading)
        .offset(x: item.x, y: item.y)
        .zIndex(Double(item.y))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Image\(image.altText.isEmpty ? "" : ": \(image.altText)")")
        .accessibilityHint("Drag to move, use the resize handles, or choose Markup to annotate\(item.anchor == nil ? "" : "; anchored to a paragraph")")
        .onAppear(perform: loadImage)
        .onChange(of: image.fileName) { _, _ in
            loadImage()
        }
        .contextMenu {
            Button("Markup…") { onEdit() }
            Divider()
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

    @ViewBuilder
    private var content: some View {
        if let nsImage {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: item.width, height: item.height)
                .background(Theme.surface.opacity(0.5))
        } else {
            VStack(spacing: 7) {
                Image(systemName: "photo")
                    .font(.system(size: 19, weight: .light))
                Text(image.fileName)
                    .font(.system(size: 10.5, design: .monospaced))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10)
            }
            .foregroundStyle(Theme.secondaryInk)
            .frame(width: item.width, height: item.height)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Theme.surface.opacity(0.8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Theme.hairline, style: StrokeStyle(lineWidth: 0.8, dash: [4, 3]))
                    )
            )
        }
    }

    private func loadImage() {
        let url = workspace.repository.imageURL(named: image.fileName)
        nsImage = url.flatMap { ImageCache.shared.image(at: $0) }
    }

    private func beginResize() {
        resizeStart = item.frame
        workspace.checkpoint()
    }

    private func handleResize(edge: ResizeEdge, translation: CGSize) {
        guard let start = resizeStart else { return }
        let proposed = edge.newFrame(
            from: start,
            translation: translation,
            minSize: CGSize(width: 80, height: 60)
        )
        let ratio = max(0.08, naturalRatio)
        var width = proposed.width
        var height = width * ratio

        let horizontal = edge.includesLeft || edge.includesRight
        let vertical = edge.includesTop || edge.includesBottom
        if vertical && !horizontal {
            height = proposed.height
            width = height / ratio
        } else if horizontal && vertical {
            if proposed.height > proposed.width * ratio * 1.12 {
                height = proposed.height
                width = height / ratio
            }
        }

        width = max(80, width)
        height = max(60, height)

        let x: CGFloat
        if edge.includesLeft {
            x = proposed.maxX - width
        } else if horizontal {
            x = proposed.minX
        } else {
            x = proposed.midX - width / 2
        }

        let y: CGFloat
        if edge.includesTop {
            y = proposed.maxY - height
        } else if vertical {
            y = proposed.minY
        } else {
            y = proposed.midY - height / 2
        }

        workspace.resizeImage(
            id: item.id,
            frame: CGRect(x: max(0, x), y: max(0, y), width: width, height: height)
        )
    }
}

import AppKit
import SwiftUI

// MARK: - Resize handles

enum ResizeEdge: CaseIterable, Identifiable {
    case topLeft
    case top
    case topRight
    case left
    case right
    case bottomLeft
    case bottom
    case bottomRight

    var id: String { String(describing: self) }

    var includesLeft: Bool {
        self == .left || self == .topLeft || self == .bottomLeft
    }

    var includesRight: Bool {
        self == .right || self == .topRight || self == .bottomRight
    }

    var includesTop: Bool {
        self == .top || self == .topLeft || self == .topRight
    }

    var includesBottom: Bool {
        self == .bottom || self == .bottomLeft || self == .bottomRight
    }

    var touchesVertical: Bool {
        includesTop || includesBottom
    }

    func newFrame(from frame: CGRect, translation: CGSize, minSize: CGSize) -> CGRect {
        var minX = frame.minX
        var maxX = frame.maxX
        var minY = frame.minY
        var maxY = frame.maxY

        if includesLeft {
            minX = min(maxX - minSize.width, minX + translation.width)
        }
        if includesRight {
            maxX = max(minX + minSize.width, maxX + translation.width)
        }
        if includesTop {
            minY = min(maxY - minSize.height, minY + translation.height)
        }
        if includesBottom {
            maxY = max(minY + minSize.height, maxY + translation.height)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    func position(in size: CGSize) -> CGPoint {
        let inset: CGFloat = 4.5
        switch self {
        case .topLeft: return CGPoint(x: inset, y: inset)
        case .top: return CGPoint(x: size.width / 2, y: inset)
        case .topRight: return CGPoint(x: size.width - inset, y: inset)
        case .left: return CGPoint(x: inset, y: size.height / 2)
        case .right: return CGPoint(x: size.width - inset, y: size.height / 2)
        case .bottomLeft: return CGPoint(x: inset, y: size.height - inset)
        case .bottom: return CGPoint(x: size.width / 2, y: size.height - inset)
        case .bottomRight: return CGPoint(x: size.width - inset, y: size.height - inset)
        }
    }

    var cursor: NSCursor {
        switch self {
        case .left, .right: .resizeLeftRight
        case .top, .bottom: .resizeUpDown
        default: .crosshair
        }
    }
}

struct ResizeOverlay: View {
    let size: CGSize
    let minSize: CGSize
    let visible: Bool
    let onBegin: () -> Void
    let onResize: (ResizeEdge, CGSize) -> Void
    let onEnd: () -> Void

    var body: some View {
        ZStack {
            ForEach(ResizeEdge.allCases) { edge in
                ResizeHandleView(
                    edge: edge,
                    size: size,
                    onBegin: onBegin,
                    onResize: onResize,
                    onEnd: onEnd
                )
            }
        }
        .frame(width: size.width, height: size.height)
        .opacity(visible ? 1 : 0)
        .allowsHitTesting(visible)
        .animation(.easeOut(duration: 0.12), value: visible)
    }
}

private struct ResizeHandleView: View {
    let edge: ResizeEdge
    let size: CGSize
    let onBegin: () -> Void
    let onResize: (ResizeEdge, CGSize) -> Void
    let onEnd: () -> Void

    @State private var started = false
    @State private var hovering = false

    var body: some View {
        Circle()
            .fill(Color(nsColor: .textBackgroundColor))
            .overlay(
                Circle()
                    .strokeBorder(Theme.accent.opacity(0.9), lineWidth: 1.15)
            )
            .frame(width: hovering ? 9 : 7.5, height: hovering ? 9 : 7.5)
            .shadow(color: .black.opacity(0.16), radius: 1.5, y: 0.8)
            .position(edge.position(in: size))
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(CanvasCoordinateSpace.page))
                    .onChanged { value in
                        if !started {
                            let distance = abs(value.translation.width) + abs(value.translation.height)
                            guard distance > 0.5 else { return }
                            started = true
                            onBegin()
                        }
                        onResize(edge, value.translation)
                    }
                    .onEnded { _ in
                        if started { onEnd() }
                        started = false
                    }
            )
            .onHover { inside in
                hovering = inside
                if inside {
                    edge.cursor.set()
                } else {
                    NSCursor.arrow.set()
                }
            }
            .help("Drag to resize")
            // Eight tiny handles would clutter the VoiceOver rotor. Objects
            // can be resized with Option-arrow and the Object menu instead.
            .accessibilityHidden(true)
    }
}

// MARK: - Color swatches

struct InkSwatchButton: View {
    let hex: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Theme.displayColor(forInk: hex))
                .frame(width: 13, height: 13)
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(0.85), lineWidth: 0.8)
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            isSelected ? Theme.accent : Color.black.opacity(0.12),
                            lineWidth: isSelected ? 2 : 0.7
                        )
                        .padding(isSelected ? -2.5 : 0)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("\(AccessibilitySupport.inkColorName(for: hex)) ink")
        .accessibilityLabel("\(AccessibilitySupport.inkColorName(for: hex)) ink")
        .accessibilityValue(isSelected ? "Selected" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Tool dock

struct ToolDock: View {
    @ObservedObject var workspace: Workspace
    @State private var showWidth = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var widthBinding: Binding<Double> {
        Binding(
            get: {
                workspace.tool == .highlighter ? workspace.highlighterWidth : workspace.strokeWidth
            },
            set: { newValue in
                if workspace.tool == .highlighter {
                    workspace.highlighterWidth = newValue
                } else {
                    workspace.strokeWidth = newValue
                }
            }
        )
    }

    private var widthRange: ClosedRange<Double> {
        workspace.tool == .highlighter ? 4...36 : 0.75...10
    }

    var body: some View {
        HStack(spacing: 3) {
            dockButton(.select, symbol: "cursorarrow")
            dockButton(.lasso, symbol: "lasso")
            dockButton(.text, symbol: "textformat")

            separator

            dockButton(.pen, symbol: "pencil.tip")
            dockButton(.highlighter, symbol: "highlighter")
            dockButton(.eraser, symbol: "eraser")

            separator

            dockButton(.line, symbol: "line.diagonal")
            dockButton(.arrow, symbol: "arrow.up.right")
            dockButton(.rectangle, symbol: "rectangle")
            dockButton(.ellipse, symbol: "circle")
            dockButton(.diamond, symbol: "diamond")

            separator

            dockButton(.chart, symbol: "chart.xyaxis.line")
            dockButton(.graph, symbol: "function")

            if workspace.tool.usesInkColor {
                separator
                HStack(spacing: 5) {
                    ForEach(Theme.inkPalette, id: \.self) { hex in
                        InkSwatchButton(
                            hex: hex,
                            isSelected: workspace.strokeColorHex == hex
                        ) {
                            workspace.strokeColorHex = hex
                        }
                    }

                    Button {
                        showWidth.toggle()
                    } label: {
                        Image(systemName: "lineweight")
                            .inkFont(11.5, weight: .medium)
                            .foregroundStyle(.secondary)
                            .frame(width: 21, height: 21)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.primary.opacity(0.055))
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Stroke width")
                    .accessibilityLabel(
                        workspace.tool == .highlighter ? "Highlighter width" : "Stroke width"
                    )
                    .accessibilityValue(String(format: "%.1f points", widthBinding.wrappedValue))
                    .popover(isPresented: $showWidth, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 11) {
                            HStack {
                                Text(workspace.tool == .highlighter ? "Highlighter width" : "Stroke width")
                                    .inkFont(11.5, weight: .medium)
                                Spacer()
                                Text(String(format: "%.1f", widthBinding.wrappedValue))
                                    .inkFont(10, design: .monospaced)
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: widthBinding, in: widthRange)
                                .frame(width: 190)
                                .accessibilityLabel("Width")
                                .accessibilityValue(String(format: "%.1f points", widthBinding.wrappedValue))
                            Capsule()
                                .fill(Theme.mappedColor(for: workspace.strokeColorHex).opacity(workspace.tool == .highlighter ? 0.48 : 1))
                                .frame(width: widthBinding.wrappedValue * 7, height: max(2, widthBinding.wrappedValue * 0.6))
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 5)
                        }
                        .padding(14)
                    }
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            reduceTransparency
                ? AnyShapeStyle(Theme.chromeBackground)
                : AnyShapeStyle(.regularMaterial),
            in: Capsule()
        )
        .overlay(
            Capsule()
                .stroke(
                    Color.primary.opacity(contrast == .increased ? 0.35 : 0.09),
                    lineWidth: contrast == .increased ? 1.2 : 0.7
                )
        )
        .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
        .animation(.easeInOut(duration: 0.16), value: workspace.tool)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Drawing tools")
    }

    private var separator: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.11))
            .frame(width: 1, height: 17)
            .padding(.horizontal, 3)
            .accessibilityHidden(true)
    }

    private func dockButton(_ tool: CanvasTool, symbol: String) -> some View {
        DockToolButton(
            tool: tool,
            symbol: symbol,
            isSelected: workspace.tool == tool
        ) {
            workspace.tool = tool
        }
    }
}

private struct DockToolButton: View {
    let tool: CanvasTool
    let symbol: String
    let isSelected: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .inkFont(13, weight: .medium)
                .foregroundStyle(isSelected ? Theme.accent : Color.secondary)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            isSelected
                                ? Theme.accent.opacity(0.13)
                                : (hovering ? Color.primary.opacity(0.055) : Color.clear)
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(tool.helpText)
        .accessibilityLabel("\(tool.label) tool")
        .accessibilityHint(tool.helpText)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Misc

struct EmptyCanvasHint: View {
    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: "rectangle.dashed")
                .inkFont(20, weight: .light)
            Text("Select a note to start")
                .inkFont(12)
        }
        .foregroundStyle(.secondary)
    }
}

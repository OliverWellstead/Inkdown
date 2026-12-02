import AppKit
import InkdownCore
import SwiftUI

/// The ink layer sits above text and charts, so drawing can happen anywhere.
/// It only claims mouse events that make sense for the active tool.
struct DrawingLayer: NSViewRepresentable {
    @ObservedObject var workspace: Workspace
    let scale: CGFloat
    let onWillInteract: () -> Void

    func makeNSView(context: Context) -> DrawingCanvasView {
        let view = DrawingCanvasView(workspace: workspace)
        configure(view, force: true)
        return view
    }

    func updateNSView(_ view: DrawingCanvasView, context: Context) {
        view.workspace = workspace
        view.onWillInteract = onWillInteract
        configure(view, force: false)
    }

    private func configure(_ view: DrawingCanvasView, force: Bool) {
        view.scale = scale
        view.tool = workspace.tool
        view.strokeColorHex = workspace.strokeColorHex
        view.strokeWidth = workspace.strokeWidth
        view.highlighterWidth = workspace.highlighterWidth
        view.selectionID = workspace.selectedItemID
        // Workspace publishes on every keystroke. Re-stroking all ink for a
        // prose edit is expensive and unnecessary; only invalidate when the
        // drawing content or geometry actually changed.
        let signature = inkSignature
        if force || view.inkSignature != signature {
            view.inkSignature = signature
            view.refresh()
        }
    }

    private var inkSignature: Int {
        var hasher = Hasher()
        hasher.combine(workspace.activeDocument?.id)
        for item in workspace.activeDocument?.drawingItems ?? [] {
            hasher.combine(item.id)
            hasher.combine(item.x)
            hasher.combine(item.y)
            hasher.combine(item.width)
            hasher.combine(item.height)
            if let drawing = item.drawing {
                hasher.combine(drawing.tool)
                hasher.combine(drawing.colorHex)
                hasher.combine(drawing.lineWidth)
                hasher.combine(drawing.filled)
                hasher.combine(drawing.points.count)
                hasher.combine(drawing.start)
                hasher.combine(drawing.end)
            }
        }
        return hasher.finalize()
    }
}

@MainActor
final class DrawingCanvasView: NSView {
    var workspace: Workspace
    var onWillInteract: (() -> Void)?
    var tool: CanvasTool = .select {
        didSet {
            if tool != oldValue {
                activeDraft = nil
                needsDisplay = true
            }
        }
    }
    var strokeColorHex: String = Theme.defaultInkHex
    var strokeWidth: Double = 2
    var highlighterWidth: Double = 16
    /// Page points per view point. The ink layer is laid out at display size
    /// so AppKit hit testing stays exact while drawings remain in page coordinates.
    var scale: CGFloat = 1 {
        didSet { needsDisplay = true }
    }
    var selectionID: UUID? {
        didSet { needsDisplay = true }
    }

    private struct Draft {
        var tool: DrawingTool
        var start: CGPoint
        var end: CGPoint
        var points: [CGPoint]
        var colorHex: String
        var lineWidth: Double
        var filled: Bool

        var isFreehand: Bool { tool.isFreehand }
    }

    var inkSignature: Int?
    private var activeDraft: Draft?
    private var lassoPoints: [CGPoint] = []
    private var eraserTouched = false
    private var moveOriginal: DrawingData?
    private var moveItemID: UUID?
    private var moveOrigin: CGPoint?
    private var moveCheckpointed = false
    private var resizeItemID: UUID?
    private var resizeStartBounds: CGRect?
    private var resizeCorner: CGPoint?
    private var resizeCheckpointed = false

    init(workspace: Workspace) {
        self.workspace = workspace
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    func refresh() {
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    // MARK: Hit testing

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }

        // Drawing tools own the whole page. Select only owns clicks that land
        // on an existing drawing (or its resize handle); everything else must
        // pass through to paragraphs, tables, callouts, and task checkboxes.
        if tool.isDrawingTool || tool == .eraser || tool == .lasso {
            return self
        }
        if tool == .select {
            let logical = logicalPoint(local)
            if resizeHandle(at: logical) != nil || drawingItem(at: logical) != nil {
                return self
            }
        }
        return nil
    }

    override func resetCursorRects() {
        let cursor: NSCursor = tool.isDrawingTool || tool == .eraser || tool == .lasso ? .crosshair : .arrow
        addCursorRect(bounds, cursor: cursor)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.scaleBy(x: scale, y: scale)
        context.setShouldAntialias(true)

        for item in workspace.activeDocument?.items ?? [] {
            guard case .drawing(let drawing) = item.kind else { continue }
            drawDrawing(drawing, in: context, draft: false)
        }

        if let draft = activeDraft {
            drawDraft(draft, in: context)
        }

        if let selectionID,
           let item = workspace.activeDocument?.item(id: selectionID),
           let drawing = item.drawing {
            drawSelection(for: drawing, in: context, showsHandles: !item.isLocked)
        }

        if lassoPoints.count > 1 {
            let path = CGMutablePath()
            path.move(to: lassoPoints[0])
            for point in lassoPoints.dropFirst() { path.addLine(to: point) }
            path.closeSubpath()
            context.saveGState()
            context.setStrokeColor(NSColor(hex: Theme.accentHex).withAlphaComponent(0.8).cgColor)
            context.setLineWidth(1 / max(scale, 0.01))
            context.setLineDash(phase: 0, lengths: [5 / max(scale, 0.01), 3 / max(scale, 0.01)])
            context.addPath(path)
            context.strokePath()
            context.restoreGState()
        }

        context.restoreGState()
    }

    private func drawDrawing(_ drawing: DrawingData, in context: CGContext, draft: Bool) {
        let color = Theme.drawingColor(for: drawing.colorHex)
        let isHighlighter = drawing.tool == .highlighter
        let lineWidth = CGFloat(max(0.5, drawing.lineWidth))

        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineWidth(lineWidth)
        context.setStrokeColor(color.cgColor)
        context.setAlpha(isHighlighter ? 0.38 : 1)

        let path = CGMutablePath()
        switch drawing.tool {
        case .pen, .highlighter:
            buildFreehand(path, points: drawing.points.map(\.cgPoint))
        case .line, .arrow:
            path.move(to: drawing.start.cgPoint)
            path.addLine(to: drawing.end.cgPoint)
        case .rectangle:
            path.addRect(normalizedRect(drawing.start.cgPoint, drawing.end.cgPoint))
        case .ellipse:
            path.addEllipse(in: normalizedRect(drawing.start.cgPoint, drawing.end.cgPoint))
        case .diamond:
            buildDiamond(path, start: drawing.start.cgPoint, end: drawing.end.cgPoint)
        }

        if drawing.filled, drawing.tool != .pen, drawing.tool != .highlighter, drawing.tool != .line, drawing.tool != .arrow {
            context.setFillColor(color.withAlphaComponent(isHighlighter ? 0.12 : 0.1).cgColor)
            context.addPath(path)
            context.fillPath()
            context.setStrokeColor(color.cgColor)
            context.setAlpha(isHighlighter ? 0.38 : 1)
        }

        context.addPath(path)
        context.strokePath()

        if drawing.tool == .arrow {
            drawArrowhead(
                from: drawing.start.cgPoint,
                to: drawing.end.cgPoint,
                color: color,
                lineWidth: lineWidth,
                context: context
            )
        }

        if drawing.tool == .pen, drawing.points.count == 1, let point = drawing.points.first?.cgPoint {
            context.setFillColor(color.cgColor)
            context.fillEllipse(in: CGRect(
                x: point.x - lineWidth / 2,
                y: point.y - lineWidth / 2,
                width: lineWidth,
                height: lineWidth
            ))
        }
        context.restoreGState()
    }

    private func drawDraft(_ draft: Draft, in context: CGContext) {
        let drawing = DrawingData(
            tool: draft.tool,
            points: draft.points.map { Vec2($0.x, $0.y) },
            start: Vec2(draft.start.x, draft.start.y),
            end: Vec2(draft.end.x, draft.end.y),
            colorHex: draft.colorHex,
            lineWidth: draft.lineWidth,
            filled: draft.filled
        )
        drawDrawing(drawing, in: context, draft: true)
    }

    private func drawSelection(
        for drawing: DrawingData,
        in context: CGContext,
        showsHandles: Bool
    ) {
        let rect = drawing.bounds.insetBy(dx: -4, dy: -4)
        guard rect.width > 0, rect.height > 0 else { return }
        context.saveGState()
        context.setStrokeColor(NSColor(hex: Theme.accentHex).withAlphaComponent(0.7).cgColor)
        context.setLineWidth(1)
        context.setLineDash(phase: 0, lengths: [4, 3])
        context.stroke(rect)
        context.setLineDash(phase: 0, lengths: [])
        guard showsHandles else {
            context.restoreGState()
            return
        }
        let handleSize = 7 / max(scale, 0.01)
        for corner in corners(of: rect) {
            let handle = CGRect(
                x: corner.x - handleSize / 2,
                y: corner.y - handleSize / 2,
                width: handleSize,
                height: handleSize
            )
            context.setFillColor(NSColor(hex: Theme.accentHex).cgColor)
            context.fill(handle)
            context.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
            context.setLineWidth(1 / max(scale, 0.01))
            context.stroke(handle)
        }
        context.restoreGState()
    }

    private func corners(of rect: CGRect) -> [CGPoint] {
        [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY),
        ]
    }

    private func resizeHandle(at point: CGPoint) -> CGPoint? {
        guard let selectionID,
              let item = workspace.activeDocument?.item(id: selectionID),
              !item.isLocked,
              let drawing = item.drawing else { return nil }
        let reach = 10 / max(scale, 0.01)
        let rect = drawing.bounds.insetBy(dx: -4, dy: -4)
        return corners(of: rect).first { hypot($0.x - point.x, $0.y - point.y) <= reach }
    }

    private func drawArrowhead(
        from start: CGPoint,
        to end: CGPoint,
        color: NSColor,
        lineWidth: CGFloat,
        context: CGContext
    ) {
        let angle = atan2(end.y - start.y, end.x - start.x)
        let length = max(9, lineWidth * 4.2)
        let spread = CGFloat.pi / 7
        let left = CGPoint(
            x: end.x - length * cos(angle - spread),
            y: end.y - length * sin(angle - spread)
        )
        let right = CGPoint(
            x: end.x - length * cos(angle + spread),
            y: end.y - length * sin(angle + spread)
        )
        context.setFillColor(color.cgColor)
        context.setAlpha(1)
        let head = CGMutablePath()
        head.move(to: end)
        head.addLine(to: left)
        head.addLine(to: right)
        head.closeSubpath()
        context.addPath(head)
        context.fillPath()
    }

    private func buildFreehand(_ path: CGMutablePath, points: [CGPoint]) {
        guard let first = points.first else { return }
        path.move(to: first)
        guard points.count > 1 else { return }
        if points.count == 2 {
            path.addLine(to: points[1])
            return
        }
        for index in 1..<points.count - 1 {
            let current = points[index]
            let next = points[index + 1]
            let midpoint = CGPoint(x: (current.x + next.x) / 2, y: (current.y + next.y) / 2)
            path.addQuadCurve(to: midpoint, control: current)
        }
        if let last = points.last {
            path.addLine(to: last)
        }
    }

    private func normalizedRect(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(
            x: min(a.x, b.x),
            y: min(a.y, b.y),
            width: abs(b.x - a.x),
            height: abs(b.y - a.y)
        )
    }

    private func buildDiamond(_ path: CGMutablePath, start: CGPoint, end: CGPoint) {
        let rect = normalizedRect(start, end)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let top = CGPoint(x: center.x, y: rect.minY)
        let right = CGPoint(x: rect.maxX, y: center.y)
        let bottom = CGPoint(x: center.x, y: rect.maxY)
        let left = CGPoint(x: rect.minX, y: center.y)
        path.move(to: top)
        path.addLine(to: right)
        path.addLine(to: bottom)
        path.addLine(to: left)
        path.closeSubpath()
    }

    /// Converts a window event into page coordinates.
    private func logicalPoint(from event: NSEvent) -> CGPoint {
        logicalPoint(convert(event.locationInWindow, from: nil))
    }

    private func logicalPoint(_ viewPoint: CGPoint) -> CGPoint {
        guard scale > 0 else { return viewPoint }
        return CGPoint(x: viewPoint.x / scale, y: viewPoint.y / scale)
    }

    // MARK: Mouse input

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        onWillInteract?()
        let point = logicalPoint(from: event)

        if let drawingTool = tool.drawingTool {
            selectionID = nil
            workspace.clearSelection()
            activeDraft = Draft(
                tool: drawingTool,
                start: point,
                end: point,
                points: drawingTool.isFreehand ? [point] : [],
                colorHex: strokeColorHex,
                lineWidth: drawingTool == .highlighter ? highlighterWidth : strokeWidth,
                filled: false
            )
            needsDisplay = true
            return
        }

        switch tool {
        case .lasso:
            lassoPoints = [point]
            needsDisplay = true
        case .select:
            if let zoomedHandle = resizeHandle(at: point),
               let item = workspace.selectedItem,
               let drawing = item.drawing {
                selectionID = item.id
                resizeItemID = item.id
                resizeStartBounds = drawing.bounds
                resizeCorner = zoomedHandle
                resizeCheckpointed = false
                needsDisplay = true
                return
            }
            guard let item = drawingItem(at: point), let drawing = item.drawing else { return }
            selectionID = item.id
            workspace.selectItem(id: item.id, extending: NSEvent.modifierFlags.contains(.shift))
            guard !item.isLocked else {
                needsDisplay = true
                return
            }
            moveOriginal = drawing
            moveItemID = item.id
            moveOrigin = point
            moveCheckpointed = false
            needsDisplay = true
        case .eraser:
            eraserTouched = false
            erase(at: point)
        default:
            break
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = logicalPoint(from: event)

        if var draft = activeDraft {
            if draft.isFreehand {
                if let last = draft.points.last {
                    let distance = hypot(point.x - last.x, point.y - last.y)
                    guard distance > 0.6 else { return }
                }
                draft.points.append(point)
            }
            draft.end = point
            activeDraft = draft
            needsDisplay = true
            return
        }

        if tool == .lasso {
            lassoPoints.append(point)
            needsDisplay = true
            return
        }

        if let id = resizeItemID,
           let start = resizeStartBounds,
           let corner = resizeCorner {
            if !resizeCheckpointed {
                workspace.checkpoint()
                resizeCheckpointed = true
            }
            var minX = start.minX
            var maxX = start.maxX
            var minY = start.minY
            var maxY = start.maxY
            if abs(corner.x - start.minX) < 1 { minX = point.x } else { maxX = point.x }
            if abs(corner.y - start.minY) < 1 { minY = point.y } else { maxY = point.y }
            let frame = CGRect(x: minX, y: minY, width: max(8, maxX - minX), height: max(8, maxY - minY))
            workspace.resizeDrawing(id: id, frame: frame)
            needsDisplay = true
            return
        }

        if tool == .eraser {
            erase(at: point)
            return
        }

        guard tool == .select,
              let id = moveItemID,
              let original = moveOriginal,
              let origin = moveOrigin else { return }
        let delta = Vec2(point.x - origin.x, point.y - origin.y)
        guard abs(delta.x) + abs(delta.y) > 0.8 else { return }
        if !moveCheckpointed {
            workspace.checkpoint()
            moveCheckpointed = true
        }
        workspace.setDrawing(id: id, drawing: original.translated(by: delta))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if !lassoPoints.isEmpty {
            let points = lassoPoints
            lassoPoints = []
            if points.count > 2 {
                workspace.selectDrawings(in: points)
            }
            needsDisplay = true
            return
        }
        if let draft = activeDraft {
            activeDraft = nil
            commit(draft)
            needsDisplay = true
            return
        }
        moveOriginal = nil
        moveItemID = nil
        moveOrigin = nil
        moveCheckpointed = false
        resizeItemID = nil
        resizeStartBounds = nil
        resizeCorner = nil
        resizeCheckpointed = false
        needsDisplay = true
    }

    private func commit(_ draft: Draft) {
        let distance = hypot(draft.end.x - draft.start.x, draft.end.y - draft.start.y)
        if !draft.isFreehand && distance < 3 { return }
        if draft.isFreehand && draft.points.isEmpty { return }

        var points = draft.points
        if draft.isFreehand, points.count == 1, let only = points.first {
            points.append(CGPoint(x: only.x + 0.01, y: only.y + 0.01))
        }
        let drawing = DrawingData(
            tool: draft.tool,
            points: points.map { Vec2($0.x, $0.y) },
            start: Vec2(draft.start.x, draft.start.y),
            end: Vec2(draft.end.x, draft.end.y),
            colorHex: draft.colorHex,
            lineWidth: draft.lineWidth,
            filled: draft.filled
        )
        workspace.checkpoint()
        workspace.addDrawing(drawing, select: false)
        selectionID = nil
    }

    private func erase(at point: CGPoint) {
        var hit: CanvasItem?
        for item in (workspace.activeDocument?.items ?? []).reversed() {
            guard !item.isLocked, let drawing = item.drawing else { continue }
            if drawing.hitTest(Vec2(point.x, point.y), tolerance: 8) {
                hit = item
                break
            }
        }
        guard let item = hit else { return }
        if !eraserTouched {
            workspace.checkpoint()
            eraserTouched = true
        }
        workspace.eraseDrawing(id: item.id, at: Vec2(point.x, point.y), tolerance: 8)
        selectionID = nil
        needsDisplay = true
    }

    private func drawingItem(at point: CGPoint) -> CanvasItem? {
        for item in (workspace.activeDocument?.items ?? []).reversed() {
            guard let drawing = item.drawing else { continue }
            if drawing.hitTest(Vec2(point.x, point.y), tolerance: 7) {
                return item
            }
        }
        return nil
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        let selectedDrawing: CanvasItem? = {
            guard let id = workspace.selectedItemID else { return nil }
            guard let item = workspace.activeDocument?.item(id: id), item.drawing != nil else { return nil }
            return item
        }()

        if event.keyCode == 51 || event.keyCode == 117 {
            if let selectedDrawing {
                workspace.deleteItem(id: selectedDrawing.id)
                needsDisplay = true
                return
            }
        }

        if event.keyCode == 53 {
            if workspace.selectedItemID != nil {
                workspace.clearSelection()
                needsDisplay = true
                return
            }
        }

        if let selectedDrawing, !selectedDrawing.isLocked, let drawing = selectedDrawing.drawing {
            let step: CGFloat = event.modifierFlags.contains(.shift) ? 8 : 1
            var dx: CGFloat = 0
            var dy: CGFloat = 0
            switch event.keyCode {
            case 123: dx = -step
            case 124: dx = step
            case 125: dy = step
            case 126: dy = -step
            default: super.keyDown(with: event); return
            }
            workspace.checkpoint()
            workspace.setDrawing(id: selectedDrawing.id, drawing: drawing.translated(by: Vec2(dx, dy)))
            needsDisplay = true
            return
        }

        super.keyDown(with: event)
    }
}

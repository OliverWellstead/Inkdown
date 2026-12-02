import InkdownCore
import SwiftUI

// MARK: - Geometry

struct GraphGeometry {
    let size: CGSize
    let plot: CGRect

    init(size: CGSize) {
        self.size = size
        let leading: CGFloat = size.width < 280 ? 32 : 42
        let trailing: CGFloat = size.width < 280 ? 8 : 12
        let top: CGFloat = 8
        let bottom: CGFloat = 23
        plot = CGRect(
            x: leading,
            y: top,
            width: max(24, size.width - leading - trailing),
            height: max(24, size.height - top - bottom)
        )
    }

    func point(_ value: Vec2, viewport: GraphViewport) -> CGPoint {
        let view = viewport.normalized()
        let x = plot.minX + CGFloat((value.x - view.xMin) / view.xSpan) * plot.width
        let y = plot.maxY - CGFloat((value.y - view.yMin) / view.ySpan) * plot.height
        return CGPoint(x: x, y: y)
    }

    func xValue(atX position: CGFloat, viewport: GraphViewport) -> Double {
        let view = viewport.normalized()
        let fraction = Double((position - plot.minX) / max(1, plot.width))
        return view.xMin + fraction * view.xSpan
    }

    func value(at point: CGPoint, viewport: GraphViewport) -> Vec2 {
        let view = viewport.normalized()
        let x = view.xMin + Double((point.x - plot.minX) / max(1, plot.width)) * view.xSpan
        let y = view.yMax - Double((point.y - plot.minY) / max(1, plot.height)) * view.ySpan
        return Vec2(x, y)
    }
}

enum GraphFormat {
    static func number(_ value: Double, decimals: Int = 2) -> String {
        guard value.isFinite else { return "—" }
        if abs(value) < 1e-12 { return "0" }
        if abs(value) >= 100_000 || abs(value) < 0.001 {
            return String(format: "%.4g", value)
        }
        var text = String(format: "%.\(max(0, decimals))f", value)
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        return text == "-0" ? "0" : text
    }

    static func tick(_ value: Double, step: Double) -> String {
        if abs(value) < step * 1e-6 { return "0" }
        let decimals: Int
        if step >= 1 {
            decimals = 0
        } else {
            decimals = min(8, max(0, Int(ceil(-log10(step)))))
        }
        var text = String(format: "%.\(decimals)f", value)
        if text == "-0" { text = "0" }
        return text
    }

    static func viewport(_ viewport: GraphViewport) -> String {
        "x ∈ [\(number(viewport.xMin, decimals: 2)), \(number(viewport.xMax, decimals: 2))]  ·  "
            + "y ∈ [\(number(viewport.yMin, decimals: 2)), \(number(viewport.yMax, decimals: 2))]"
    }
}

// MARK: - Sampling cache

/// Hovering changes `hoverPoint` on every mouse move. Curves and key points
/// depend only on the document and plot size, so keep them out of that redraw.
private final class GraphRenderCache {
    private struct CurveKey: Equatable {
        let graph: GraphData
        let size: CGSize
        let sampleCount: Int
    }

    private struct PointKey: Equatable {
        let graph: GraphData
        let sampleCount: Int
    }

    private var curveKey: CurveKey?
    private var pointKey: PointKey?
    private var cachedCurves: [GraphCurve] = []
    private var cachedKeyPoints: [GraphKeyPoint] = []

    func curves(for graph: GraphData, size: CGSize, sampleCount: Int) -> [GraphCurve] {
        let key = CurveKey(graph: graph, size: size, sampleCount: sampleCount)
        if key != curveKey {
            curveKey = key
            cachedCurves = GraphPlotter.curves(for: graph, sampleCount: sampleCount)
        }
        return cachedCurves
    }

    func keyPoints(for graph: GraphData, sampleCount: Int) -> [GraphKeyPoint] {
        let key = PointKey(graph: graph, sampleCount: sampleCount)
        if key != pointKey {
            pointKey = key
            cachedKeyPoints = GraphPlotter.keyPoints(for: graph, sampleCount: sampleCount)
        }
        return cachedKeyPoints
    }
}

// MARK: - Plot

/// A native Core Graphics plot: no web view or graphing library, so the graph
/// is as sharp and immediate as the rest of the page.
struct GraphPlotView: View {
    let graph: GraphData
    var interactive = true
    var showsControls = true
    var onInteractionBegin: (() -> Void)? = nil
    var onViewportChange: ((GraphViewport) -> Void)? = nil
    var onConstructionPointChange: ((UUID, UUID, Vec2) -> Void)? = nil

    @State private var panStart: GraphViewport?
    @State private var constructionDrag: (construction: UUID, point: UUID)?
    @State private var lastMagnification: CGFloat = 1
    @State private var magnifyStarted = false
    @State private var hoverPoint: CGPoint?
    @State private var renderCache = GraphRenderCache()

    private var viewport: GraphViewport { graph.viewport.normalized() }

    var body: some View {
        GeometryReader { proxy in
            let geometry = GraphGeometry(size: proxy.size)
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    draw(context: &context, size: size, geometry: geometry)
                }

                if let trace = traceEntries(at: geometry), !trace.entries.isEmpty {
                    traceLabel(trace, geometry: geometry)
                }

                if interactive, showsControls, let onViewportChange {
                    zoomControls(geometry: geometry, onChange: onViewportChange)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(5)
                }
            }
            .contentShape(Rectangle())
            .gesture(dragGesture(geometry))
            .simultaneousGesture(magnifyGesture)
            .onContinuousHover { phase in
                guard interactive else { return }
                switch phase {
                case .active(let point):
                    hoverPoint = geometry.plot.contains(point) ? point : nil
                case .ended:
                    hoverPoint = nil
                }
            }
        }
        .accessibilityLabel("Interactive function graph")
        .accessibilityHint("Drag to pan, pinch to zoom")
    }

    // MARK: Gestures

    private func dragGesture(_ geometry: GraphGeometry) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                guard interactive else { return }
                if constructionDrag == nil, onConstructionPointChange != nil,
                   let hit = nearestConstructionPoint(at: value.startLocation, geometry: geometry) {
                    onInteractionBegin?()
                    constructionDrag = hit
                }
                if let drag = constructionDrag, let onConstructionPointChange {
                    let next = geometry.value(at: value.location, viewport: viewport)
                    onConstructionPointChange(drag.construction, drag.point, next)
                    return
                }
                guard let onViewportChange else { return }
                if panStart == nil {
                    onInteractionBegin?()
                    panStart = viewport
                }
                guard let start = panStart, geometry.plot.width > 1, geometry.plot.height > 1 else {
                    return
                }
                let dx = -Double(value.translation.width / geometry.plot.width) * start.xSpan
                let dy = Double(value.translation.height / geometry.plot.height) * start.ySpan
                onViewportChange(start.panned(dx: dx, dy: dy))
            }
            .onEnded { _ in
                panStart = nil
                constructionDrag = nil
            }
    }

    private func nearestConstructionPoint(
        at location: CGPoint,
        geometry: GraphGeometry
    ) -> (construction: UUID, point: UUID)? {
        var best: (construction: UUID, point: UUID)?
        var bestDistance: CGFloat = 14
        for construction in graph.constructions ?? [] {
            for point in construction.points where point.isMovable {
                let screen = geometry.point(Vec2(point.x, point.y), viewport: viewport)
                let distance = hypot(screen.x - location.x, screen.y - location.y)
                if distance < bestDistance {
                    bestDistance = distance
                    best = (construction.id, point.id)
                }
            }
        }
        return best
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard interactive, let onViewportChange else { return }
                if !magnifyStarted {
                    magnifyStarted = true
                    lastMagnification = 1
                    onInteractionBegin?()
                }
                let magnification = max(0.05, value.magnification)
                let delta = magnification / max(0.05, lastMagnification)
                lastMagnification = magnification
                guard abs(delta - 1) > 0.005 else { return }
                onViewportChange(viewport.zoomed(by: 1 / delta))
            }
            .onEnded { _ in
                lastMagnification = 1
                magnifyStarted = false
            }
    }

    // MARK: Drawing

    private func draw(context: inout GraphicsContext, size: CGSize, geometry: GraphGeometry) {
        guard size.width > 48, size.height > 48 else { return }
        let plot = geometry.plot
        guard plot.width > 20, plot.height > 20 else { return }

        let sampleCount = max(320, min(2_400, Int(plot.width * 2.2)))
        let curves = renderCache.curves(for: graph, size: size, sampleCount: sampleCount)

        drawGrid(context: &context, geometry: geometry)
        if graph.showsAxes {
            drawAxes(context: &context, geometry: geometry)
        }
        drawCurves(curves, context: &context, geometry: geometry)
        if graph.showsKeyPoints {
            drawKeyPoints(context: &context, geometry: geometry)
        }
        drawAnnotations(context: &context, geometry: geometry)
        drawConstructions(context: &context, geometry: geometry)
        if let trace = traceEntries(at: geometry), !trace.entries.isEmpty {
            drawTrace(trace, context: &context, geometry: geometry)
        }

        if curves.isEmpty {
            let message = graph.functions.contains(where: { !$0.isVisible })
                ? "Show a function to draw it"
                : "Add a function, for example x²"
            context.draw(
                Text(message)
                    .font(.system(size: 10.5, design: .serif))
                    .italic()
                    .foregroundStyle(Theme.secondaryInk.opacity(0.65)),
                at: CGPoint(x: plot.midX, y: plot.midY),
                anchor: .center
            )
        }
    }

    private func drawGrid(context: inout GraphicsContext, geometry: GraphGeometry) {
        guard graph.showsGrid else { return }
        let plot = geometry.plot
        let viewport = self.viewport
        let xStep = niceStep(viewport.xSpan / max(2, Double(plot.width / 64)))
        let yStep = niceStep(viewport.ySpan / max(2, Double(plot.height / 52)))

        let minorColor = Theme.hairline.opacity(0.32)
        let majorColor = Theme.hairline.opacity(0.72)

        // Minor grid at fifths, but only while it stays readable.
        if xStep / viewport.xSpan * Double(plot.width) / 5 >= 7 {
            drawVerticalGrid(step: xStep / 5, color: minorColor, width: 0.4, geometry: geometry, context: &context)
        }
        if yStep / viewport.ySpan * Double(plot.height) / 5 >= 7 {
            drawHorizontalGrid(step: yStep / 5, color: minorColor, width: 0.4, geometry: geometry, context: &context)
        }
        drawVerticalGrid(step: xStep, color: majorColor, width: 0.5, geometry: geometry, context: &context)
        drawHorizontalGrid(step: yStep, color: majorColor, width: 0.5, geometry: geometry, context: &context)

        let labelColor = Theme.secondaryInk.opacity(0.8)
        let fontSize: CGFloat = plot.width < 300 ? 7.5 : 8.5

        // X labels beneath the plot.
        let firstX = Int(ceil(viewport.xMin / xStep))
        let lastX = Int(floor(viewport.xMax / xStep))
        if firstX <= lastX, lastX - firstX <= 200 {
            for index in firstX...lastX {
                let value = Double(index) * xStep
                let x = geometry.point(Vec2(value, 0), viewport: viewport).x
                context.draw(
                    Text(GraphFormat.tick(value, step: xStep))
                        .font(.system(size: fontSize, design: .monospaced))
                        .foregroundStyle(labelColor),
                    at: CGPoint(x: x, y: plot.maxY + 5),
                    anchor: .top
                )
            }
        }

        // Y labels in the left gutter, skipping the origin because the x-axis
        // already labels it.
        let firstY = Int(ceil(viewport.yMin / yStep))
        let lastY = Int(floor(viewport.yMax / yStep))
        if firstY <= lastY, lastY - firstY <= 200 {
            for index in firstY...lastY {
                let value = Double(index) * yStep
                guard abs(value) > yStep * 1e-6 else { continue }
                let y = geometry.point(Vec2(0, value), viewport: viewport).y
                context.draw(
                    Text(GraphFormat.tick(value, step: yStep))
                        .font(.system(size: fontSize, design: .monospaced))
                        .foregroundStyle(labelColor),
                    at: CGPoint(x: plot.minX - 6, y: y),
                    anchor: .trailing
                )
            }
        }
    }

    private func drawVerticalGrid(
        step: Double,
        color: Color,
        width: CGFloat,
        geometry: GraphGeometry,
        context: inout GraphicsContext
    ) {
        let viewport = self.viewport
        let plot = geometry.plot
        let first = Int(ceil(viewport.xMin / step))
        let last = Int(floor(viewport.xMax / step))
        guard first <= last, last - first <= 400 else { return }

        for index in first...last {
            let x = geometry.point(Vec2(Double(index) * step, 0), viewport: viewport).x
            var line = Path()
            line.move(to: CGPoint(x: x, y: plot.minY))
            line.addLine(to: CGPoint(x: x, y: plot.maxY))
            context.stroke(line, with: .color(color), lineWidth: width)
        }
    }

    private func drawHorizontalGrid(
        step: Double,
        color: Color,
        width: CGFloat,
        geometry: GraphGeometry,
        context: inout GraphicsContext
    ) {
        let viewport = self.viewport
        let plot = geometry.plot
        let first = Int(ceil(viewport.yMin / step))
        let last = Int(floor(viewport.yMax / step))
        guard first <= last, last - first <= 400 else { return }

        for index in first...last {
            let y = geometry.point(Vec2(0, Double(index) * step), viewport: viewport).y
            var line = Path()
            line.move(to: CGPoint(x: plot.minX, y: y))
            line.addLine(to: CGPoint(x: plot.maxX, y: y))
            context.stroke(line, with: .color(color), lineWidth: width)
        }
    }

    private func drawAxes(context: inout GraphicsContext, geometry: GraphGeometry) {
        let viewport = self.viewport
        let plot = geometry.plot
        let axisColor = Theme.secondaryInk.opacity(0.5)

        if viewport.yMin <= 0, viewport.yMax >= 0 {
            let y = geometry.point(Vec2(0, 0), viewport: viewport).y
            var line = Path()
            line.move(to: CGPoint(x: plot.minX, y: y))
            line.addLine(to: CGPoint(x: plot.maxX, y: y))
            context.stroke(line, with: .color(axisColor), lineWidth: 1)
        }
        if viewport.xMin <= 0, viewport.xMax >= 0 {
            let x = geometry.point(Vec2(0, 0), viewport: viewport).x
            var line = Path()
            line.move(to: CGPoint(x: x, y: plot.minY))
            line.addLine(to: CGPoint(x: x, y: plot.maxY))
            context.stroke(line, with: .color(axisColor), lineWidth: 1)
        }

        context.draw(
            Text("x").font(.system(size: 10, design: .serif)).italic()
                .foregroundStyle(Theme.secondaryInk.opacity(0.75)),
            at: CGPoint(x: plot.maxX - 3, y: plot.maxY - 4),
            anchor: .bottomTrailing
        )
        context.draw(
            Text("y").font(.system(size: 10, design: .serif)).italic()
                .foregroundStyle(Theme.secondaryInk.opacity(0.75)),
            at: CGPoint(x: plot.minX + 4, y: plot.minY + 2),
            anchor: .topLeading
        )
    }

    private func drawCurves(
        _ curves: [GraphCurve],
        context: inout GraphicsContext,
        geometry: GraphGeometry
    ) {
        let plot = geometry.plot
        let viewport = self.viewport

        context.drawLayer { layer in
            layer.clip(to: Path(plot))
            for curve in curves {
                var path = Path()
                var started = false
                for point in curve.points {
                    let screen = geometry.point(point, viewport: viewport)
                    if started {
                        path.addLine(to: screen)
                    } else {
                        path.move(to: screen)
                        started = true
                    }
                }
                guard started else { continue }
                layer.stroke(
                    path,
                    with: .color(Theme.mappedColor(for: curve.colorHex).opacity(curve.isDerivative ? 0.55 : 1)),
                    style: StrokeStyle(
                        lineWidth: curve.isDerivative ? 1.2 : 1.9,
                        lineCap: .round,
                        lineJoin: .round,
                        dash: curve.isDerivative ? [4, 3] : []
                    )
                )
            }
        }
    }

    private func drawKeyPoints(context: inout GraphicsContext, geometry: GraphGeometry) {
        let points = renderCache.keyPoints(for: graph, sampleCount: 520)
        guard !points.isEmpty else { return }

        for key in points {
            let screen = geometry.point(key.point, viewport: viewport)
            guard geometry.plot.contains(screen) else { continue }
            let rect = CGRect(x: screen.x - 2.7, y: screen.y - 2.7, width: 5.4, height: 5.4)
            let path = Path(ellipseIn: rect)
            context.fill(path, with: .color(Theme.page))
            let color = key.kind == .intersection
                ? Theme.accent.opacity(0.85)
                : Theme.secondaryInk.opacity(0.65)
            context.stroke(path, with: .color(color), lineWidth: 1)
        }
    }

    private func drawAnnotations(context: inout GraphicsContext, geometry: GraphGeometry) {
        for annotation in graph.annotations ?? [] where !annotation.text.isEmpty {
            let point = geometry.point(Vec2(annotation.x, annotation.y), viewport: viewport)
            guard geometry.plot.insetBy(dx: -12, dy: -12).contains(point) else { continue }
            context.draw(
                Text(annotation.text)
                    .font(.system(size: 9.5, design: .serif))
                    .foregroundStyle(Theme.mappedColor(for: annotation.colorHex)),
                at: CGPoint(x: point.x + 5, y: point.y - 5),
                anchor: .bottomLeading
            )
            var dot = Path()
            dot.addEllipse(in: CGRect(x: point.x - 2, y: point.y - 2, width: 4, height: 4))
            context.fill(dot, with: .color(Theme.mappedColor(for: annotation.colorHex)))
        }
    }

    private func drawConstructions(context: inout GraphicsContext, geometry: GraphGeometry) {
        let constructions = graph.constructions ?? []
        guard !constructions.isEmpty else { return }
        context.drawLayer { layer in
            layer.clip(to: Path(geometry.plot))
            for construction in constructions {
                let points = Dictionary(uniqueKeysWithValues: construction.points.map {
                    ($0.id, (point: Vec2($0.x, $0.y), name: $0.name))
                })
                for segment in construction.segments {
                    guard let start = points[segment.startID], let end = points[segment.endID] else { continue }
                    var path = Path()
                    path.move(to: geometry.point(start.point, viewport: viewport))
                    path.addLine(to: geometry.point(end.point, viewport: viewport))
                    layer.stroke(path, with: .color(Theme.mappedColor(for: segment.colorHex)), lineWidth: 1.6)
                }
                for circle in construction.circles {
                    guard let center = points[circle.centerID], let through = points[circle.throughID] else { continue }
                    let radius = center.point.distance(to: through.point)
                    let centerScreen = geometry.point(center.point, viewport: viewport)
                    let radiusX = radius / viewport.xSpan * Double(geometry.plot.width)
                    let radiusY = radius / viewport.ySpan * Double(geometry.plot.height)
                    let rect = CGRect(
                        x: centerScreen.x - radiusX,
                        y: centerScreen.y - radiusY,
                        width: radiusX * 2,
                        height: radiusY * 2
                    )
                    layer.stroke(Path(ellipseIn: rect), with: .color(Theme.mappedColor(for: circle.colorHex)), lineWidth: 1.3)
                }
                for point in construction.points {
                    let screen = geometry.point(Vec2(point.x, point.y), viewport: viewport)
                    let dot = CGRect(x: screen.x - 3.2, y: screen.y - 3.2, width: 6.4, height: 6.4)
                    layer.fill(Path(ellipseIn: dot), with: .color(Theme.page))
                    layer.stroke(Path(ellipseIn: dot), with: .color(Theme.accent), lineWidth: 1.4)
                    layer.draw(
                        Text(point.name)
                            .font(.system(size: 9, weight: .semibold, design: .serif))
                            .foregroundStyle(Theme.accent),
                        at: CGPoint(x: screen.x + 5, y: screen.y - 4),
                        anchor: .bottomLeading
                    )
                }
            }
        }
    }

    // MARK: Trace

    private struct TraceEntry: Identifiable {
        let id: UUID
        let label: String
        let value: Double
        let colorHex: String
    }

    private struct Trace {
        let x: Double
        let entries: [TraceEntry]
    }

    private func traceEntries(at geometry: GraphGeometry) -> Trace? {
        guard interactive, let hoverPoint, geometry.plot.contains(hoverPoint) else { return nil }
        let x = geometry.xValue(atX: hoverPoint.x, viewport: viewport)
        let parameters = graph.parameterValues
        var entries: [TraceEntry] = []

        for function in visibleFunctions {
            guard let value = GraphPlotter.value(of: function, at: x, parameters: parameters) else {
                continue
            }
            guard value >= viewport.yMin, value <= viewport.yMax else { continue }
            entries.append(
                TraceEntry(
                    id: function.id,
                    label: function.displayLabel,
                    value: value,
                    colorHex: function.colorHex
                )
            )
        }
        guard !entries.isEmpty else { return nil }
        return Trace(x: x, entries: entries)
    }

    private func drawTrace(
        _ trace: Trace,
        context: inout GraphicsContext,
        geometry: GraphGeometry
    ) {
        let plot = geometry.plot
        let x = geometry.point(Vec2(trace.x, 0), viewport: viewport).x
        guard x >= plot.minX, x <= plot.maxX else { return }

        var line = Path()
        line.move(to: CGPoint(x: x, y: plot.minY))
        line.addLine(to: CGPoint(x: x, y: plot.maxY))
        context.stroke(
            line,
            with: .color(Theme.secondaryInk.opacity(0.35)),
            style: StrokeStyle(lineWidth: 0.7, dash: [3, 3])
        )

        for entry in trace.entries {
            let screen = geometry.point(Vec2(trace.x, entry.value), viewport: viewport)
            let rect = CGRect(x: screen.x - 3.4, y: screen.y - 3.4, width: 6.8, height: 6.8)
            context.fill(Path(ellipseIn: rect), with: .color(Theme.mappedColor(for: entry.colorHex)))
            context.stroke(
                Path(ellipseIn: rect),
                with: .color(Theme.page),
                lineWidth: 1.2
            )
        }
    }

    private func traceLabel(_ trace: Trace, geometry: GraphGeometry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("x = \(GraphFormat.number(trace.x, decimals: 3))")
                .foregroundStyle(Theme.secondaryInk)
            ForEach(trace.entries) { entry in
                HStack(spacing: 4) {
                    Circle()
                        .fill(Theme.mappedColor(for: entry.colorHex))
                        .frame(width: 5, height: 5)
                    Text("\(entry.label) = \(GraphFormat.number(entry.value, decimals: 3))")
                        .foregroundStyle(Theme.ink)
                }
            }
        }
        .font(.system(size: 9, design: .monospaced))
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Theme.page.opacity(0.94))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.7)
        )
        .padding(.leading, geometry.plot.minX + 7)
        .padding(.top, geometry.plot.minY + 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    // MARK: Controls

    private func zoomControls(
        geometry: GraphGeometry,
        onChange: @escaping (GraphViewport) -> Void
    ) -> some View {
        HStack(spacing: 1) {
            controlButton("minus.magnifyingglass", help: "Zoom out") {
                onInteractionBegin?()
                onChange(viewport.zoomed(by: 1.6))
            }
            controlButton("plus.magnifyingglass", help: "Zoom in") {
                onInteractionBegin?()
                onChange(viewport.zoomed(by: 0.625))
            }
            controlButton("arrow.counterclockwise", help: "Reset view") {
                onInteractionBegin?()
                onChange(graph.homeViewport.normalized())
            }
        }
        .padding(2)
        .background(
            Capsule().fill(Theme.page.opacity(0.92))
        )
        .overlay(
            Capsule().stroke(Theme.hairline.opacity(0.9), lineWidth: 0.6)
        )
    }

    private func controlButton(
        _ symbol: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 8.5, weight: .medium))
                .foregroundStyle(Theme.secondaryInk)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: Helpers

    private var visibleFunctions: [GraphFunction] {
        graph.functions.filter(\.isVisible)
    }

    private func niceStep(_ raw: Double) -> Double {
        guard raw.isFinite, raw > 0 else { return 1 }
        let exponent = floor(log10(raw))
        let magnitude = pow(10, exponent)
        let normalized = raw / magnitude
        let step: Double
        if normalized <= 1 {
            step = 1
        } else if normalized <= 2 {
            step = 2
        } else if normalized <= 5 {
            step = 5
        } else {
            step = 10
        }
        return step * magnitude
    }
}

// MARK: - Card

struct GraphPreviewCard: View {
    let graph: GraphData
    var interactive = true
    var onEdit: (() -> Void)? = nil
    var onInteractionBegin: (() -> Void)? = nil
    var onViewportChange: ((GraphViewport) -> Void)? = nil
    var onParameterChange: ((UUID, Double) -> Void)? = nil
    var onConstructionPointChange: ((UUID, UUID, Vec2) -> Void)? = nil

    private var invalidCount: Int {
        graph.functions.filter { $0.isVisible && !$0.hasValidExpression }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 11)
                .padding(.top, 8)
                .padding(.bottom, 2)

            GraphPlotView(
                graph: graph,
                interactive: interactive,
                onInteractionBegin: onInteractionBegin,
                onViewportChange: onViewportChange,
                onConstructionPointChange: onConstructionPointChange
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !graph.parameters.isEmpty {
                parameterBar
            }
        }
        .padding(.bottom, 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Theme.chartSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Theme.hairline.opacity(0.85), lineWidth: 0.8)
        )
    }

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: "function")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.secondaryInk.opacity(0.7))
            Text(graph.title.isEmpty ? "Function graph" : graph.title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            if invalidCount > 0 {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 8.5))
                    .foregroundStyle(.orange)
                    .help("\(invalidCount) expression\(invalidCount == 1 ? "" : "s") could not be read")
            }
            Spacer(minLength: 4)
            if let onEdit {
                Button(action: onEdit) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Theme.accent.opacity(0.09)))
                }
                .buttonStyle(.plain)
                .help("Edit functions and view")
            }
        }
        .frame(height: 22)
    }

    private var parameterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(graph.parameters) { parameter in
                    HStack(spacing: 5) {
                        Text(parameter.displayName)
                            .font(.system(size: 10.5, design: .serif))
                            .italic()
                            .foregroundStyle(Theme.ink)
                            .frame(width: 9, alignment: .leading)

                        Slider(
                            value: parameterBinding(parameter),
                            in: sliderRange(parameter),
                            step: sliderStep(parameter),
                            onEditingChanged: { editing in
                                if editing { onInteractionBegin?() }
                            }
                        )
                        .controlSize(.mini)
                        .frame(width: 88)
                        .disabled(onParameterChange == nil)

                        Text(GraphFormat.number(parameter.value, decimals: 2))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Theme.secondaryInk)
                            .frame(width: 34, alignment: .trailing)
                    }
                }
            }
            .padding(.horizontal, 11)
            .padding(.top, 3)
            .padding(.bottom, 2)
        }
        .frame(height: 26)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.hairline.opacity(0.7))
                .frame(height: 0.5)
        }
    }

    private func parameterBinding(_ parameter: GraphParameter) -> Binding<Double> {
        Binding(
            get: {
                graph.parameters.first(where: { $0.id == parameter.id })?.value ?? parameter.value
            },
            set: { newValue in
                onParameterChange?(parameter.id, newValue)
            }
        )
    }

    /// The editor can hold an inverted min/max while a field is being typed,
    /// and SwiftUI's Slider traps on an invalid range.
    private func sliderRange(_ parameter: GraphParameter) -> ClosedRange<Double> {
        let lower = min(parameter.minimum, parameter.maximum)
        let upper = max(parameter.minimum, parameter.maximum)
        guard upper - lower > 1e-9 else { return lower...(lower + 1) }
        return lower...upper
    }

    private func sliderStep(_ parameter: GraphParameter) -> Double {
        let range = sliderRange(parameter)
        let step = parameter.step.isFinite && parameter.step > 0
            ? parameter.step
            : (range.upperBound - range.lowerBound) / 100
        return max(step, (range.upperBound - range.lowerBound) / 1_000)
    }
}

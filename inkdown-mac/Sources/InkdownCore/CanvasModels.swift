import CoreGraphics
import Foundation

// MARK: - Geometry

public struct Vec2: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public var cgPoint: CGPoint { CGPoint(x: x, y: y) }

    public func distance(to other: Vec2) -> Double {
        hypot(other.x - x, other.y - y)
    }
}

// MARK: - Page

/// Legacy page geometry at 96 dpi. The canvas no longer draws a sheet: prose
/// is laid out in these point coordinates and refitted to the window, while
/// these constants frame new notes and keep older documents readable.
public enum PageMetrics {
    public static let width: Double = 794
    public static let height: Double = 1123
    /// Default text margin and column inside the page.
    public static let margin: Double = 96
    public static let columnWidth: Double = width - margin * 2
    /// The page title occupies the top strip; flowing content starts below it.
    public static let contentTop: Double = 74
}

/// Paper sizes are stored per document for export and for older files. The
/// canvas itself is continuous and fills the window, so the preset no longer
/// constrains the writing surface.
public enum CanvasPageSize: String, Codable, CaseIterable, Sendable {
    case a4
    case letter
    case a3
    case infinite

    public var displayName: String {
        switch self {
        case .a4: "A4"
        case .letter: "US Letter"
        case .a3: "A3"
        case .infinite: "Infinite canvas"
        }
    }

    public var width: Double {
        switch self {
        case .a4: 794
        case .letter: 816
        case .a3: 1123
        case .infinite: 1600
        }
    }

    public var height: Double {
        switch self {
        case .a4: 1123
        case .letter: 1056
        case .a3: 1587
        case .infinite: 2400
        }
    }

    public var isInfinite: Bool { self == .infinite }
}

// MARK: - Paragraph

public struct ParagraphData: Codable, Equatable, Sendable {
    public var markdown: String
    public var fontSize: Double

    public init(markdown: String = "", fontSize: Double = 16) {
        self.markdown = markdown
        self.fontSize = fontSize
    }
}

// MARK: - Image

public struct ImageData: Codable, Equatable, Sendable {
    /// Name inside the note's `images/` folder, without a required extension.
    public var fileName: String
    public var altText: String

    public init(fileName: String, altText: String = "") {
        self.fileName = fileName
        self.altText = altText
    }
}

// MARK: - Text box

/// A free-standing annotation placed on the page. Unlike paragraphs, text
/// boxes never join the note's prose flow or reflow around other objects.
public struct TextBoxData: Codable, Equatable, Sendable {
    public var text: String
    public var fontSize: Double

    public init(text: String = "", fontSize: Double = 16) {
        self.text = text
        self.fontSize = fontSize
    }
}

// MARK: - Drawing

public enum DrawingTool: String, Codable, CaseIterable, Sendable {
    case pen
    case highlighter
    case line
    case arrow
    case rectangle
    case ellipse
    case diamond

    public var isFreehand: Bool {
        self == .pen || self == .highlighter
    }

    public var displayName: String {
        switch self {
        case .pen: "Pen"
        case .highlighter: "Highlighter"
        case .line: "Line"
        case .arrow: "Arrow"
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        case .diamond: "Diamond"
        }
    }
}

public struct DrawingData: Codable, Equatable, Sendable {
    public var tool: DrawingTool
    /// Points for freehand strokes, in page coordinates.
    public var points: [Vec2]
    /// Start/end for line and shape tools, in page coordinates.
    public var start: Vec2
    public var end: Vec2
    public var colorHex: String
    public var lineWidth: Double
    public var filled: Bool

    public init(
        tool: DrawingTool,
        points: [Vec2] = [],
        start: Vec2 = Vec2(0, 0),
        end: Vec2 = Vec2(0, 0),
        colorHex: String = "#25221C",
        lineWidth: Double = 2,
        filled: Bool = false
    ) {
        self.tool = tool
        self.points = points
        self.start = start
        self.end = end
        self.colorHex = colorHex
        self.lineWidth = lineWidth
        self.filled = filled
    }

    public var bounds: CGRect {
        var minX: Double
        var minY: Double
        var maxX: Double
        var maxY: Double

        if tool.isFreehand {
            guard let first = points.first else {
                return CGRect(x: start.x, y: start.y, width: 0, height: 0)
            }
            minX = first.x
            minY = first.y
            maxX = first.x
            maxY = first.y
            for point in points.dropFirst() {
                minX = min(minX, point.x)
                minY = min(minY, point.y)
                maxX = max(maxX, point.x)
                maxY = max(maxY, point.y)
            }
        } else {
            minX = min(start.x, end.x)
            minY = min(start.y, end.y)
            maxX = max(start.x, end.x)
            maxY = max(start.y, end.y)
        }

        let padding = max(lineWidth, 2) / 2 + 2
        return CGRect(
            x: minX - padding,
            y: minY - padding,
            width: max(maxX - minX + padding * 2, 4),
            height: max(maxY - minY + padding * 2, 4)
        )
    }

    public func translated(by delta: Vec2) -> DrawingData {
        var copy = self
        copy.start = Vec2(start.x + delta.x, start.y + delta.y)
        copy.end = Vec2(end.x + delta.x, end.y + delta.y)
        copy.points = points.map { Vec2($0.x + delta.x, $0.y + delta.y) }
        return copy
    }

    /// Distance-aware hit test used by the ink layer.
    public func hitTest(_ point: Vec2, tolerance: Double = 6) -> Bool {
        let reach = max(lineWidth / 2, 1) + tolerance

        switch tool {
        case .pen, .highlighter:
            guard points.count > 0 else { return false }
            if points.count == 1 {
                return points[0].distance(to: point) <= reach
            }
            for index in 1..<points.count {
                if Self.distanceToSegment(point, points[index - 1], points[index]) <= reach {
                    return true
                }
            }
            return false
        case .line, .arrow:
            return Self.distanceToSegment(point, start, end) <= reach
        case .rectangle:
            let rect = bounds.insetBy(dx: max(lineWidth, 2) / 2 + 2, dy: max(lineWidth, 2) / 2 + 2)
            let edges: [(Vec2, Vec2)] = [
                (Vec2(rect.minX, rect.minY), Vec2(rect.maxX, rect.minY)),
                (Vec2(rect.maxX, rect.minY), Vec2(rect.maxX, rect.maxY)),
                (Vec2(rect.maxX, rect.maxY), Vec2(rect.minX, rect.maxY)),
                (Vec2(rect.minX, rect.maxY), Vec2(rect.minX, rect.minY)),
            ]
            if filled, rect.contains(point.cgPoint) { return true }
            return edges.contains { Self.distanceToSegment(point, $0.0, $0.1) <= reach }
        case .ellipse:
            let center = Vec2((start.x + end.x) / 2, (start.y + end.y) / 2)
            let radiusX = abs(end.x - start.x) / 2
            let radiusY = abs(end.y - start.y) / 2
            guard radiusX > 0, radiusY > 0 else { return false }
            if filled {
                let normalized = pow((point.x - center.x) / radiusX, 2) + pow((point.y - center.y) / radiusY, 2)
                return normalized <= 1.15
            }
            var previous: Vec2?
            for step in 0...48 {
                let angle = Double(step) / 48 * 2 * .pi
                let candidate = Vec2(center.x + cos(angle) * radiusX, center.y + sin(angle) * radiusY)
                if let previous, Self.distanceToSegment(point, previous, candidate) <= reach {
                    return true
                }
                previous = candidate
            }
            return false
        case .diamond:
            let center = Vec2((start.x + end.x) / 2, (start.y + end.y) / 2)
            let halfWidth = abs(end.x - start.x) / 2
            let halfHeight = abs(end.y - start.y) / 2
            let corners = [
                Vec2(center.x, center.y - halfHeight),
                Vec2(center.x + halfWidth, center.y),
                Vec2(center.x, center.y + halfHeight),
                Vec2(center.x - halfWidth, center.y),
            ]
            if filled {
                let path = CGMutablePath()
                path.move(to: corners[0].cgPoint)
                for corner in corners.dropFirst() { path.addLine(to: corner.cgPoint) }
                path.closeSubpath()
                if path.contains(point.cgPoint) { return true }
            }
            for index in 0..<4 {
                if Self.distanceToSegment(point, corners[index], corners[(index + 1) % 4]) <= reach {
                    return true
                }
            }
            return false
        }
    }

    private static func distanceToSegment(_ point: Vec2, _ a: Vec2, _ b: Vec2) -> Double {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return point.distance(to: a) }
        var t = ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared
        t = max(0, min(1, t))
        let projection = Vec2(a.x + t * dx, a.y + t * dy)
        return point.distance(to: projection)
    }
}

// MARK: - Charts

public enum ChartKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case line
    case smoothLine
    case stepLine
    case area
    case stackedArea
    case bar
    case stackedBar
    case horizontalBar
    case scatter
    case pie
    case donut
    case histogram
    case boxPlot
    case dotPlot

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .line: "Line"
        case .smoothLine: "Smooth line"
        case .stepLine: "Step line"
        case .area: "Area"
        case .stackedArea: "Stacked area"
        case .bar: "Bar"
        case .stackedBar: "Stacked bar"
        case .horizontalBar: "Horizontal bar"
        case .scatter: "Scatter"
        case .pie: "Pie"
        case .donut: "Donut"
        case .histogram: "Histogram"
        case .boxPlot: "Box plot"
        case .dotPlot: "Dot plot"
        }
    }

    public var usesMultipleSeries: Bool {
        switch self {
        case .pie, .donut, .histogram: false
        default: true
        }
    }

    /// Only a histogram has a genuinely numeric x axis in the current
    /// renderer. The other kinds use category labels, so hiding Log X is more
    /// honest than saving a setting that cannot take effect.
    public var supportsLogarithmicX: Bool { self == .histogram }

    public var supportsLogarithmicY: Bool {
        switch self {
        case .pie, .donut: false
        default: true
        }
    }

    public var supportsTrendLine: Bool {
        switch self {
        case .line, .smoothLine, .stepLine, .area, .scatter, .bar, .horizontalBar, .dotPlot:
            true
        default:
            false
        }
    }

    public var supportsErrorBars: Bool {
        switch self {
        case .line, .smoothLine, .stepLine, .area, .scatter, .bar, .horizontalBar:
            true
        default:
            false
        }
    }

    public var supportsSecondarySeries: Bool {
        switch self {
        case .line, .smoothLine, .stepLine, .area, .scatter:
            true
        default:
            false
        }
    }
}

public struct ChartSeries: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var values: [Double]
    public var colorHex: String
    /// Optional per-row mathematical expressions. When present, they replace
    /// the numeric value at that row after evaluation.
    public var expressions: [String]?

    public init(
        id: UUID = UUID(),
        name: String,
        values: [Double],
        colorHex: String,
        expressions: [String]? = nil
    ) {
        self.id = id
        self.name = name
        self.values = values
        self.colorHex = colorHex
        self.expressions = expressions
    }

    /// Evaluates expression rows with optional named parameters, leaving the
    /// original numeric value in place when an expression is blank or invalid.
    public func evaluatedValues(parameters: [String: Double] = [:]) -> [Double] {
        guard let expressions else { return values }
        return values.enumerated().map { index, value in
            guard index < expressions.count else { return value }
            let source = expressions[index].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !source.isEmpty,
                  case .success(let expression) = MathExpressionCache.compiled(source) else {
                return value
            }
            var context = parameters
            if context["x"] == nil { context["x"] = Double(index + 1) }
            if context["i"] == nil { context["i"] = Double(index) }
            if context["n"] == nil { context["n"] = Double(values.count) }
            let result = expression.evaluate(context)
            return result.isFinite ? result : value
        }
    }
}

public struct ChartAxisRange: Codable, Equatable, Sendable {
    public var min: Double
    public var max: Double

    public init(min: Double, max: Double) {
        self.min = min
        self.max = max
    }

    public var normalized: ChartAxisRange {
        var copy = self
        if !copy.min.isFinite { copy.min = 0 }
        if !copy.max.isFinite { copy.max = 1 }
        if copy.max <= copy.min { copy.max = copy.min + 1 }
        return copy
    }
}

public struct ChartErrorBar: Codable, Equatable, Sendable {
    public var seriesID: UUID
    public var lower: [Double]
    public var upper: [Double]

    public init(seriesID: UUID, lower: [Double], upper: [Double] = []) {
        self.seriesID = seriesID
        self.lower = lower
        self.upper = upper
    }

    public func lowerValue(at index: Int) -> Double {
        guard index < lower.count else { return 0 }
        return lower[index].isFinite ? lower[index] : 0
    }

    public func upperValue(at index: Int) -> Double {
        guard index < upper.count else { return lowerValue(at: index) }
        return upper[index].isFinite ? upper[index] : 0
    }
}

public struct ChartAnnotation: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var text: String
    public var seriesIndex: Int
    public var pointIndex: Int

    public init(
        id: UUID = UUID(),
        text: String,
        seriesIndex: Int = 0,
        pointIndex: Int = 0
    ) {
        self.id = id
        self.text = text
        self.seriesIndex = seriesIndex
        self.pointIndex = pointIndex
    }
}

public enum ChartTrendKind: String, Codable, CaseIterable, Sendable {
    case linear
    case quadratic
    case exponential

    public var displayName: String {
        switch self {
        case .linear: "Linear"
        case .quadratic: "Quadratic"
        case .exponential: "Exponential"
        }
    }
}

public struct ChartTrendLine: Codable, Equatable, Sendable {
    public var kind: ChartTrendKind
    public var seriesIndex: Int

    public init(kind: ChartTrendKind = .linear, seriesIndex: Int = 0) {
        self.kind = kind
        self.seriesIndex = seriesIndex
    }
}

public struct ChartData: Codable, Equatable, Sendable {
    public var title: String
    public var kind: ChartKind
    public var labels: [String]
    public var series: [ChartSeries]
    public var showLegend: Bool
    public var logarithmicX: Bool?
    public var logarithmicY: Bool?
    public var xAxisRange: ChartAxisRange?
    public var yAxisRange: ChartAxisRange?
    public var secondarySeriesIDs: [UUID]?
    public var errorBars: [ChartErrorBar]?
    public var annotations: [ChartAnnotation]?
    public var trendLine: ChartTrendLine?
    public var sourceTableID: UUID?
    public var liveSource: Bool?
    public var xAxisLabel: String?
    public var yAxisLabel: String?

    public init(
        title: String = "Untitled chart",
        kind: ChartKind = .line,
        labels: [String] = [],
        series: [ChartSeries] = [],
        showLegend: Bool = true,
        logarithmicX: Bool? = nil,
        logarithmicY: Bool? = nil,
        xAxisRange: ChartAxisRange? = nil,
        yAxisRange: ChartAxisRange? = nil,
        secondarySeriesIDs: [UUID]? = nil,
        errorBars: [ChartErrorBar]? = nil,
        annotations: [ChartAnnotation]? = nil,
        trendLine: ChartTrendLine? = nil,
        sourceTableID: UUID? = nil,
        liveSource: Bool? = nil,
        xAxisLabel: String? = nil,
        yAxisLabel: String? = nil
    ) {
        self.title = title
        self.kind = kind
        self.labels = labels
        self.series = series
        self.showLegend = showLegend
        self.logarithmicX = logarithmicX
        self.logarithmicY = logarithmicY
        self.xAxisRange = xAxisRange
        self.yAxisRange = yAxisRange
        self.secondarySeriesIDs = secondarySeriesIDs
        self.errorBars = errorBars
        self.annotations = annotations
        self.trendLine = trendLine
        self.sourceTableID = sourceTableID
        self.liveSource = liveSource
        self.xAxisLabel = xAxisLabel
        self.yAxisLabel = yAxisLabel
    }

    public var usesLogarithmicX: Bool { logarithmicX == true }
    public var usesLogarithmicY: Bool { logarithmicY == true }

    public static let palette = [
        "#2F6B4F", "#3D6B8C", "#A3543F", "#7D5A6B",
        "#8A7A32", "#2C7A7B", "#6B5CA5", "#9A5B32",
    ]

    /// Numeric values after evaluating any per-row expressions.
    public func evaluatedSeries(parameters: [String: Double] = [:]) -> [ChartSeries] {
        series.map { item in
            var copy = item
            copy.values = item.evaluatedValues(parameters: parameters)
            return copy
        }
    }

    /// Removes one data row together with the expression, error-bar, and
    /// annotation entries that are indexed by the same row.
    public mutating func removeRow(at index: Int) {
        guard labels.count > 1, labels.indices.contains(index) else { return }
        labels.remove(at: index)
        for seriesIndex in series.indices {
            if series[seriesIndex].values.indices.contains(index) {
                series[seriesIndex].values.remove(at: index)
            }
            if var expressions = series[seriesIndex].expressions,
               expressions.indices.contains(index) {
                expressions.remove(at: index)
                series[seriesIndex].expressions = expressions
            }
        }
        if var bars = errorBars {
            for barIndex in bars.indices {
                if bars[barIndex].lower.indices.contains(index) {
                    bars[barIndex].lower.remove(at: index)
                }
                if bars[barIndex].upper.indices.contains(index) {
                    bars[barIndex].upper.remove(at: index)
                }
            }
            errorBars = bars
        }
        annotations = annotations?.compactMap { annotation in
            if annotation.pointIndex == index { return nil }
            var copy = annotation
            if copy.pointIndex > index { copy.pointIndex -= 1 }
            return copy
        }
        normalize()
    }

    /// Removes one series and every annotation, trend line, or error-bar entry
    /// that refers to it or to a later series index.
    public mutating func removeSeries(at index: Int) {
        guard series.count > 1, series.indices.contains(index) else { return }
        let removedID = series[index].id
        series.remove(at: index)
        errorBars = errorBars?.filter { $0.seriesID != removedID }
        annotations = annotations?.compactMap { annotation in
            if annotation.seriesIndex == index { return nil }
            var copy = annotation
            if copy.seriesIndex > index { copy.seriesIndex -= 1 }
            return copy
        }
        if var trend = trendLine {
            if trend.seriesIndex == index {
                trendLine = nil
            } else {
                if trend.seriesIndex > index { trend.seriesIndex -= 1 }
                trendLine = trend
            }
        }
        normalize()
    }

    /// Replaces labels and numeric values from an imported CSV while keeping
    /// the chart's styling and options. Expressions survive only when the row
    /// labels are unchanged; error bars and annotations are dropped when the
    /// row shape changes so they cannot point at the wrong category.
    public mutating func replaceData(with imported: ChartData) {
        let previousLabels = labels
        let previousSeries = series
        let labelsMatch = previousLabels == imported.labels

        labels = imported.labels
        series = imported.series.enumerated().map { index, importedSeries in
            guard previousSeries.indices.contains(index) else { return importedSeries }
            var replacement = importedSeries
            replacement.id = previousSeries[index].id
            replacement.name = previousSeries[index].name
            replacement.colorHex = previousSeries[index].colorHex
            if labelsMatch {
                replacement.expressions = previousSeries[index].expressions
            }
            return replacement
        }
        if !labelsMatch {
            errorBars = nil
            annotations = nil
        }
        normalize()
    }

    /// Keeps every series aligned with the label column and removes infinities.
    public mutating func normalize() {
        let count = labels.count
        for index in series.indices {
            if series[index].values.count < count {
                series[index].values.append(contentsOf: Array(repeating: 0, count: count - series[index].values.count))
            } else if series[index].values.count > count {
                series[index].values.removeLast(series[index].values.count - count)
            }
            series[index].values = series[index].values.map { $0.isFinite ? $0 : 0 }
            if var expressions = series[index].expressions {
                if expressions.count < count {
                    expressions.append(contentsOf: Array(repeating: "", count: count - expressions.count))
                } else if expressions.count > count {
                    expressions.removeLast(expressions.count - count)
                }
                series[index].expressions = expressions
            }
            if series[index].name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                series[index].name = "Series \(index + 1)"
            }
        }

        if let ranges = xAxisRange { xAxisRange = ranges.normalized }
        if let ranges = yAxisRange { yAxisRange = ranges.normalized }
        let seriesIDs = Set(series.map(\.id))
        errorBars = errorBars?.filter { seriesIDs.contains($0.seriesID) }
        if var bars = errorBars {
            for index in bars.indices {
                let seriesID = bars[index].seriesID
                let expected = series.first(where: { $0.id == seriesID })?.values.count ?? count
                if bars[index].lower.count < expected {
                    bars[index].lower.append(contentsOf: Array(repeating: 0, count: expected - bars[index].lower.count))
                }
                if bars[index].upper.count < expected {
                    bars[index].upper.append(contentsOf: Array(repeating: 0, count: expected - bars[index].upper.count))
                }
                if bars[index].lower.count > expected {
                    bars[index].lower.removeLast(bars[index].lower.count - expected)
                }
                if bars[index].upper.count > expected {
                    bars[index].upper.removeLast(bars[index].upper.count - expected)
                }
                // Bounds are coordinates (they may legitimately be negative),
                // not magnitudes. Keep finite negatives and order each pair.
                for pointIndex in 0..<min(bars[index].lower.count, bars[index].upper.count) {
                    let lower = bars[index].lower[pointIndex]
                    let upper = bars[index].upper[pointIndex]
                    if !lower.isFinite { bars[index].lower[pointIndex] = 0 }
                    if !upper.isFinite { bars[index].upper[pointIndex] = 0 }
                    if bars[index].lower[pointIndex] > bars[index].upper[pointIndex] {
                        let value = bars[index].lower[pointIndex]
                        bars[index].lower[pointIndex] = bars[index].upper[pointIndex]
                        bars[index].upper[pointIndex] = value
                    }
                }
            }
            errorBars = bars
        }
        secondarySeriesIDs = secondarySeriesIDs?.filter { id in series.contains(where: { $0.id == id }) }
        annotations = annotations?.filter { $0.seriesIndex < series.count && $0.pointIndex < count }
        if let trend = trendLine, (trend.seriesIndex < 0 || trend.seriesIndex >= series.count) {
            trendLine = nil
        }
    }

    /// Least-squares trend values for one series. Exponential fits use a
    /// logarithmic least-squares pass and are clamped to positive values.
    public func trendValues(for trend: ChartTrendLine) -> [Double] {
        guard trend.seriesIndex >= 0, trend.seriesIndex < series.count else { return [] }
        let values = series[trend.seriesIndex].values
        let n = Double(values.count)
        guard n > 1 else { return values }
        let xs = values.indices.map(Double.init)
        let meanX = xs.reduce(0, +) / n
        let meanY = values.reduce(0, +) / n

        switch trend.kind {
        case .linear:
            let numerator = zip(xs, values).reduce(0) { $0 + ($1.0 - meanX) * ($1.1 - meanY) }
            let denominator = xs.reduce(0) { $0 + pow($1 - meanX, 2) }
            let slope = denominator == 0 ? 0 : numerator / denominator
            let intercept = meanY - slope * meanX
            return xs.map { intercept + slope * $0 }
        case .quadratic:
            let sumX = xs.reduce(0, +)
            let sumX2 = xs.reduce(0) { $0 + $1 * $1 }
            let sumX3 = xs.reduce(0) { $0 + $1 * $1 * $1 }
            let sumX4 = xs.reduce(0) { $0 + pow($1, 4) }
            let sumY = values.reduce(0, +)
            let sumXY = zip(xs, values).reduce(0) { $0 + $1.0 * $1.1 }
            let sumX2Y = zip(xs, values).reduce(0) { $0 + $1.0 * $1.0 * $1.1 }
            let matrix = Matrix3x3(
                a: sumX4, b: sumX3, c: sumX2,
                d: sumX3, e: sumX2, f: sumX,
                g: sumX2, h: sumX, i: n
            )
            guard let solution = matrix.solve(values: [sumX2Y, sumXY, sumY]) else {
                return Array(repeating: meanY, count: values.count)
            }
            return xs.map { solution.0 * $0 * $0 + solution.1 * $0 + solution.2 }
        case .exponential:
            let positives = values.filter { $0 > 0 }
            guard positives.count == values.count else { return Array(repeating: meanY, count: values.count) }
            let logs = values.map { log($0) }
            let meanLog = logs.reduce(0, +) / n
            let numerator = zip(xs, logs).reduce(0) { $0 + ($1.0 - meanX) * ($1.1 - meanLog) }
            let denominator = xs.reduce(0) { $0 + pow($1 - meanX, 2) }
            let slope = denominator == 0 ? 0 : numerator / denominator
            let intercept = meanLog - slope * meanX
            return xs.map { exp(intercept + slope * $0) }
        }
    }

    private struct Matrix3x3 {
        let a, b, c, d, e, f, g, h, i: Double

        func solve(values: [Double]) -> (Double, Double, Double)? {
            let determinant = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
            guard abs(determinant) > 1e-12 else { return nil }
            let dx = values[0] * (e * i - f * h) - b * (values[1] * i - f * values[2]) + c * (values[1] * h - e * values[2])
            let dy = a * (values[1] * i - f * values[2]) - values[0] * (d * i - f * g) + c * (d * values[2] - values[1] * g)
            let dz = a * (e * values[2] - values[1] * h) - b * (d * values[2] - values[1] * g) + values[0] * (d * h - e * g)
            return (dx / determinant, dy / determinant, dz / determinant)
        }
    }

    public static func starter(kind: ChartKind = .line) -> ChartData {
        ChartData(
            title: "Weekly focus",
            kind: kind,
            labels: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"],
            series: [
                ChartSeries(name: "Deep work", values: [3.2, 4.1, 2.8, 5.2, 4.4, 2.1, 1.4], colorHex: "#2F6B4F"),
                ChartSeries(name: "Admin", values: [1.1, 1.6, 2.2, 0.8, 1.4, 0.6, 0.4], colorHex: "#6B9E78"),
            ]
        )
    }

    public static func compositionStarter() -> ChartData {
        ChartData(
            title: "Where the time went",
            kind: .donut,
            labels: ["Writing", "Drawing", "Reading", "Research"],
            series: [
                ChartSeries(name: "Hours", values: [9, 6, 4, 3], colorHex: "#2F6B4F"),
            ]
        )
    }
}

// MARK: - Items and documents

public enum ItemKind: Codable, Equatable, Sendable {
    case paragraph(ParagraphData)
    case drawing(DrawingData)
    case chart(ChartData)
    case graph(GraphData)
    case image(ImageData)
    case textBox(TextBoxData)
}

/// Ties a floating object to a paragraph. `offsetY` is the object's vertical
/// distance from the top of that paragraph; x remains an absolute page column.
public struct CanvasAnchor: Codable, Equatable, Hashable, Sendable {
    public var paragraphID: UUID
    public var offsetY: Double

    public init(paragraphID: UUID, offsetY: Double = 0) {
        self.paragraphID = paragraphID
        self.offsetY = offsetY
    }
}

public struct CanvasItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var kind: ItemKind
    /// Optional paragraph attachment for images, charts, and graphs. A nil
    /// anchor preserves the legacy absolute-placement behaviour.
    public var anchor: CanvasAnchor?
    /// Members of a group share selection and movement.
    public var groupID: UUID?
    /// Locked objects cannot be dragged, resized, or deleted accidentally.
    public var locked: Bool?
    /// Higher layers draw in front of lower layers.
    public var layer: Int?

    public init(
        id: UUID = UUID(),
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        kind: ItemKind,
        anchor: CanvasAnchor? = nil,
        groupID: UUID? = nil,
        locked: Bool? = nil,
        layer: Int? = nil
    ) {
        self.id = id
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.kind = kind
        self.anchor = anchor
        self.groupID = groupID
        self.locked = locked
        self.layer = layer
    }

    public var frame: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    public var paragraph: ParagraphData? {
        if case .paragraph(let data) = kind { return data }
        return nil
    }

    public var drawing: DrawingData? {
        if case .drawing(let data) = kind { return data }
        return nil
    }

    public var chart: ChartData? {
        if case .chart(let data) = kind { return data }
        return nil
    }

    public var graph: GraphData? {
        if case .graph(let data) = kind { return data }
        return nil
    }

    public var image: ImageData? {
        if case .image(let data) = kind { return data }
        return nil
    }

    public var textBox: TextBoxData? {
        if case .textBox(let data) = kind { return data }
        return nil
    }

    public var isDrawing: Bool { drawing != nil }

    /// Only image, chart, and graph objects participate in paragraph anchoring.
    public var canAnchor: Bool { image != nil || chart != nil || graph != nil }

    public var isLocked: Bool { locked == true }
    public var resolvedLayer: Int { layer ?? 0 }
    public var isFloating: Bool { canAnchor || drawing != nil || textBox != nil }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
}

public struct CanvasDocument: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var createdAt: Date
    public var updatedAt: Date
    public var items: [CanvasItem]
    /// Parsed YAML frontmatter, kept alongside the markdown body.
    public var frontmatter: [String: String]?
    public var isFavorite: Bool?
    public var isPinned: Bool?
    public var pageSize: CanvasPageSize?
    public var templateName: String?
    public var lastOpenedAt: Date?

    public init(
        id: UUID = UUID(),
        title: String = "Untitled",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        items: [CanvasItem] = [],
        frontmatter: [String: String]? = nil,
        isFavorite: Bool? = nil,
        isPinned: Bool? = nil,
        pageSize: CanvasPageSize? = nil,
        templateName: String? = nil,
        lastOpenedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.items = items
        self.frontmatter = frontmatter
        self.isFavorite = isFavorite
        self.isPinned = isPinned
        self.pageSize = pageSize
        self.templateName = templateName
        self.lastOpenedAt = lastOpenedAt
    }

    public var resolvedPageSize: CanvasPageSize { pageSize ?? .a4 }
    public var favorite: Bool { isFavorite == true }
    public var pinned: Bool { isPinned == true }

    public static func blank() -> CanvasDocument {
        let paragraph = CanvasItem(
            x: PageMetrics.margin,
            y: 96,
            width: PageMetrics.columnWidth,
            height: 52,
            kind: .paragraph(ParagraphData())
        )
        return CanvasDocument(items: [paragraph])
    }

    public var paragraphs: [CanvasItem] {
        items.filter { $0.paragraph != nil }
    }

    public var drawingItems: [CanvasItem] {
        items.filter { $0.drawing != nil }
    }

    public var imageItems: [CanvasItem] {
        items.filter { $0.image != nil }
    }

    public var textBoxItems: [CanvasItem] {
        items.filter { $0.textBox != nil }
    }

    public var graphItems: [CanvasItem] {
        items.filter { $0.graph != nil }
    }

    public var maxContentX: Double {
        items.map(\.maxX).max() ?? 0
    }

    /// Tags come from frontmatter and inline `#tag` syntax, de-duplicated and
    /// lowercased for consistent navigation.
    public var tags: [String] {
        var result = Set<String>()
        if let values = frontmatterValue("tags") ?? frontmatterValue("tag") {
            for tag in values.split(whereSeparator: { $0 == "," || $0.isWhitespace }) {
                let clean = tag.trimmingCharacters(in: CharacterSet(charactersIn: "#[]\"'"))
                if !clean.isEmpty { result.insert(clean.lowercased()) }
            }
        }
        for markdown in paragraphs.compactMap({ $0.paragraph?.markdown }) {
            result.formUnion(MarkdownParser.extractTags(from: markdown))
        }
        // Green text boxes are part of the file too, so a #group written in
        // one should colour the note in the graph.
        for text in textBoxItems.compactMap({ $0.textBox?.text }) {
            result.formUnion(MarkdownParser.extractTags(from: text))
        }
        return result.sorted()
    }

    public var maxContentY: Double {
        items.map(\.maxY).max() ?? 0
    }

    /// Frontmatter keys preserve their original case for display, while
    /// lookups for known metadata remain case-insensitive.
    public func frontmatterValue(_ key: String) -> String? {
        guard let frontmatter else { return nil }
        if let exact = frontmatter[key] { return exact }
        return frontmatter.first {
            $0.key.caseInsensitiveCompare(key) == .orderedSame
        }?.value
    }

    public func item(id: UUID) -> CanvasItem? {
        items.first { $0.id == id }
    }

    public mutating func updateItem(id: UUID, _ transform: (inout CanvasItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        transform(&items[index])
        updatedAt = Date()
    }

    public mutating func removeItem(id: UUID) {
        items.removeAll { $0.id == id }
        updatedAt = Date()
    }

    /// The first readable line, used for automatic note titles.
    public func suggestedTitle() -> String? {
        let ordered = paragraphs.sorted { lhs, rhs in
            if abs(lhs.y - rhs.y) > 12 { return lhs.y < rhs.y }
            return lhs.x < rhs.x
        }
        for item in ordered {
            guard let paragraph = item.paragraph else { continue }
            if let title = MarkdownParser.titleCandidate(from: paragraph.markdown) {
                return title
            }
        }
        if let chart = items.compactMap(\.chart).first, !chart.title.isEmpty {
            return chart.title
        }
        if let graph = items.compactMap(\.graph).first, !graph.title.isEmpty {
            return graph.title
        }
        return nil
    }

    /// A portable markdown rendition of the note's words and chart captions.
    public func markdownExport() -> String {
        let ordered = items.enumerated()
                            .filter {
                $0.element.paragraph != nil
                    || $0.element.chart != nil
                    || $0.element.graph != nil
                    || $0.element.image != nil
                    || $0.element.textBox != nil
            }
            .sorted { lhs, rhs in
                let l = lhs.element
                let r = rhs.element
                if abs(l.y - r.y) > 24 { return l.y < r.y }
                if abs(l.x - r.x) > 24 { return l.x < r.x }
                return lhs.offset < rhs.offset
            }
            .map(\.element)

        var pieces: [String] = []
        for item in ordered {
            if let paragraph = item.paragraph {
                let text = paragraph.markdown.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { pieces.append(text) }
            } else if let image = item.image {
                pieces.append("![[\(image.fileName)]]")
            } else if let textBox = item.textBox {
                let text = textBox.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { pieces.append(text) }
            } else if let chart = item.chart {
                var caption = "> Chart — **\(chart.title.isEmpty ? "Untitled chart" : chart.title)**"
                caption += " _\(chart.kind.displayName)_"
                pieces.append(caption)
            } else if let graph = item.graph {
                var caption = "> Graph — **\(graph.title.isEmpty ? "Function graph" : graph.title)**"
                let expressions = graph.functions
                    .filter(\.isVisible)
                    .map { "\($0.displayLabel)(x) = \($0.expression)" }
                if !expressions.isEmpty {
                    caption += " _\(expressions.joined(separator: "; "))_"
                }
                pieces.append(caption)
            }
        }
        var output = ""
        if let frontmatter, !frontmatter.isEmpty {
            output += "---\n"
            for key in frontmatter.keys.sorted() {
                output += "\(key): \(frontmatter[key] ?? "")\n"
            }
            output += "---\n\n"
        }
        return output + pieces.joined(separator: "\n\n") + "\n"
    }

    public var wordCount: Int {
        items.reduce(0) { partial, item in
            let text: String
            if let paragraph = item.paragraph {
                text = MarkdownParser.plainText(paragraph.markdown)
            } else if let box = item.textBox {
                text = box.text
            } else {
                return partial
            }
            return partial + text.split { $0.isWhitespace || $0.isNewline }.count
        }
    }
}

import Foundation

// MARK: - Viewport

/// The visible mathematical window. Values are in graph coordinates, not
/// points, so zooming never changes the document's layout.
public struct GraphViewport: Codable, Equatable, Sendable {
    public var xMin: Double
    public var xMax: Double
    public var yMin: Double
    public var yMax: Double

    public init(xMin: Double = -10, xMax: Double = 10, yMin: Double = -6, yMax: Double = 6) {
        self.xMin = xMin
        self.xMax = xMax
        self.yMin = yMin
        self.yMax = yMax
    }

    public static let standard = GraphViewport()
    public static let trigonometric = GraphViewport(
        xMin: -2 * .pi,
        xMax: 2 * .pi,
        yMin: -3,
        yMax: 3
    )
    public static let unitCircle = GraphViewport(xMin: -2, xMax: 2, yMin: -2, yMax: 2)
    public static let calculus = GraphViewport(xMin: -5, xMax: 5, yMin: -4, yMax: 6)

    public var xSpan: Double { xMax - xMin }
    public var ySpan: Double { yMax - yMin }

    /// A finite, positively oriented window with a minimum span, safe to feed
    /// into sampling loops.
    public func normalized() -> GraphViewport {
        var copy = self
        if !copy.xMin.isFinite || !copy.xMax.isFinite {
            copy.xMin = -10
            copy.xMax = 10
        }
        if !copy.yMin.isFinite || !copy.yMax.isFinite {
            copy.yMin = -6
            copy.yMax = 6
        }
        if copy.xMax <= copy.xMin { copy.xMax = copy.xMin + 1 }
        if copy.yMax <= copy.yMin { copy.yMax = copy.yMin + 1 }

        let minimumSpan = 1e-9
        if copy.xSpan < minimumSpan { copy.xMax = copy.xMin + minimumSpan }
        if copy.ySpan < minimumSpan { copy.yMax = copy.yMin + minimumSpan }

        let maximumSpan = 1e12
        if copy.xSpan > maximumSpan { copy.xMin = -maximumSpan / 2; copy.xMax = maximumSpan / 2 }
        if copy.ySpan > maximumSpan { copy.yMin = -maximumSpan / 2; copy.yMax = maximumSpan / 2 }
        return copy
    }

    /// `factor` below 1 zooms in; above 1 zooms out. The anchor defaults to
    /// the centre of the window.
    public func zoomed(
        by factor: Double,
        anchorX: Double? = nil,
        anchorY: Double? = nil
    ) -> GraphViewport {
        let view = normalized()
        let scale = min(max(factor, 0.02), 50)
        let ax = anchorX ?? (view.xMin + view.xMax) / 2
        let ay = anchorY ?? (view.yMin + view.yMax) / 2
        return GraphViewport(
            xMin: ax - (ax - view.xMin) * scale,
            xMax: ax + (view.xMax - ax) * scale,
            yMin: ay - (ay - view.yMin) * scale,
            yMax: ay + (view.yMax - ay) * scale
        ).normalized()
    }

    /// Translates the visible window. Positive `dx` looks further right.
    public func panned(dx: Double, dy: Double) -> GraphViewport {
        let view = normalized()
        return GraphViewport(
            xMin: view.xMin + dx,
            xMax: view.xMax + dx,
            yMin: view.yMin + dy,
            yMax: view.yMax + dy
        ).normalized()
    }
}

// MARK: - Functions

public struct GraphFunction: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    /// Short name used in the legend and analysis, such as `f` or `g`.
    public var label: String
    /// Right-hand side of `f(x) = …`.
    public var expression: String
    public var colorHex: String
    public var isVisible: Bool
    /// Draws a dashed numerical derivative beneath the function.
    public var showsDerivative: Bool

    public init(
        id: UUID = UUID(),
        label: String = "f",
        expression: String = "x^2",
        colorHex: String = GraphData.palette[0],
        isVisible: Bool = true,
        showsDerivative: Bool = false
    ) {
        self.id = id
        self.label = label
        self.expression = expression
        self.colorHex = colorHex
        self.isVisible = isVisible
        self.showsDerivative = showsDerivative
    }

    public var displayLabel: String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "f" : trimmed
    }

    public var hasValidExpression: Bool {
        if case .success = MathExpressionCache.compiled(expression) { return true }
        return false
    }
}

// MARK: - Parameters

public struct GraphParameter: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var value: Double
    public var minimum: Double
    public var maximum: Double
    public var step: Double

    public init(
        id: UUID = UUID(),
        name: String = "a",
        value: Double = 1,
        minimum: Double = -5,
        maximum: Double = 5,
        step: Double = 0.1
    ) {
        self.id = id
        self.name = name
        self.value = value
        self.minimum = minimum
        self.maximum = maximum
        self.step = step
        clamp()
    }

    public mutating func clamp() {
        if !minimum.isFinite { minimum = -5 }
        if !maximum.isFinite { maximum = 5 }
        if maximum < minimum { swap(&minimum, &maximum) }
        if maximum - minimum < 1e-9 { maximum = minimum + 1 }
        if !step.isFinite || step <= 0 { step = (maximum - minimum) / 100 }
        if !value.isFinite { value = minimum }
        value = min(max(value, minimum), maximum)
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "a" : trimmed
    }
}

// MARK: - Additional graph families

public struct ImplicitRelation: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    /// An equation such as `x^2 + y^2 = 25`.
    public var equation: String
    public var colorHex: String
    public var isVisible: Bool

    public init(
        id: UUID = UUID(),
        equation: String = "x^2 + y^2 = 25",
        colorHex: String = GraphData.palette[1],
        isVisible: Bool = true
    ) {
        self.id = id
        self.equation = equation
        self.colorHex = colorHex
        self.isVisible = isVisible
    }

    public var hasValidEquation: Bool {
        let sides = equation.split(separator: "=", maxSplits: 1).map(String.init)
        guard sides.count == 2 else { return false }
        return sides.allSatisfy { source in
            if case .success = MathExpressionCache.compiled(source) { return true }
            return false
        }
    }

    /// Signed implicit residual `left - right` at a point.
    public func residual(x: Double, y: Double, parameters: [String: Double] = [:]) -> Double {
        let parts = equation.split(separator: "=", maxSplits: 1).map(String.init)
        guard parts.count == 2,
              case .success(let left) = MathExpressionCache.compiled(parts[0]),
              case .success(let right) = MathExpressionCache.compiled(parts[1]) else {
            return .nan
        }
        var values = parameters
        values["x"] = x
        values["y"] = y
        return left.evaluate(values) - right.evaluate(values)
    }
}

public struct ParametricCurve: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var label: String
    public var xExpression: String
    public var yExpression: String
    public var tMin: Double
    public var tMax: Double
    public var colorHex: String
    public var isVisible: Bool

    public init(
        id: UUID = UUID(),
        label: String = "p",
        xExpression: String = "cos(t)",
        yExpression: String = "sin(t)",
        tMin: Double = 0,
        tMax: Double = 2 * .pi,
        colorHex: String = GraphData.palette[2],
        isVisible: Bool = true
    ) {
        self.id = id
        self.label = label
        self.xExpression = xExpression
        self.yExpression = yExpression
        self.tMin = tMin
        self.tMax = tMax
        self.colorHex = colorHex
        self.isVisible = isVisible
    }

    public var hasValidExpressions: Bool {
        if case .success = MathExpressionCache.compiled(xExpression), case .success = MathExpressionCache.compiled(yExpression) {
            return true
        }
        return false
    }
}

public struct PolarCurve: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var label: String
    public var expression: String
    public var thetaMin: Double
    public var thetaMax: Double
    public var colorHex: String
    public var isVisible: Bool

    public init(
        id: UUID = UUID(),
        label: String = "r",
        expression: String = "1 + cos(x)",
        thetaMin: Double = 0,
        thetaMax: Double = 2 * .pi,
        colorHex: String = GraphData.palette[3],
        isVisible: Bool = true
    ) {
        self.id = id
        self.label = label
        self.expression = expression
        self.thetaMin = thetaMin
        self.thetaMax = thetaMax
        self.colorHex = colorHex
        self.isVisible = isVisible
    }

    public var hasValidExpression: Bool {
        if case .success = MathExpressionCache.compiled(expression) { return true }
        return false
    }
}

public struct GraphAnnotation: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var text: String
    public var x: Double
    public var y: Double
    public var colorHex: String

    public init(
        id: UUID = UUID(),
        text: String = "Label",
        x: Double = 0,
        y: Double = 0,
        colorHex: String = GraphData.palette[4]
    ) {
        self.id = id
        self.text = text
        self.x = x
        self.y = y
        self.colorHex = colorHex
    }
}

public struct GeometryPoint: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var x: Double
    public var y: Double
    public var isMovable: Bool

    public init(
        id: UUID = UUID(),
        name: String = "A",
        x: Double,
        y: Double,
        isMovable: Bool = true
    ) {
        self.id = id
        self.name = name
        self.x = x
        self.y = y
        self.isMovable = isMovable
    }
}

public struct GeometrySegment: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var startID: UUID
    public var endID: UUID
    public var colorHex: String

    public init(id: UUID = UUID(), startID: UUID, endID: UUID, colorHex: String = GraphData.palette[0]) {
        self.id = id
        self.startID = startID
        self.endID = endID
        self.colorHex = colorHex
    }
}

public struct GeometryCircle: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var centerID: UUID
    public var throughID: UUID
    public var colorHex: String

    public init(id: UUID = UUID(), centerID: UUID, throughID: UUID, colorHex: String = GraphData.palette[1]) {
        self.id = id
        self.centerID = centerID
        self.throughID = throughID
        self.colorHex = colorHex
    }
}

public struct GeometryConstruction: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var points: [GeometryPoint]
    public var segments: [GeometrySegment]
    public var circles: [GeometryCircle]

    public init(
        id: UUID = UUID(),
        title: String = "Construction",
        points: [GeometryPoint] = [],
        segments: [GeometrySegment] = [],
        circles: [GeometryCircle] = []
    ) {
        self.id = id
        self.title = title
        self.points = points
        self.segments = segments
        self.circles = circles
    }

    public mutating func normalize() {
        var names = Set<String>()
        for index in points.indices {
            if points[index].name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                points[index].name = String(UnicodeScalar(65 + index % 26)!)
            }
            if !names.insert(points[index].name).inserted {
                points[index].name += "'\(index)"
                names.insert(points[index].name)
            }
            if !points[index].x.isFinite { points[index].x = 0 }
            if !points[index].y.isFinite { points[index].y = 0 }
        }
        let ids = Set(points.map(\.id))
        segments = segments.filter { ids.contains($0.startID) && ids.contains($0.endID) }
        circles = circles.filter { ids.contains($0.centerID) && ids.contains($0.throughID) }
    }
}

// MARK: - Graph

public struct GraphData: Codable, Equatable, Sendable {
    public var title: String
    public var functions: [GraphFunction]
    public var parameters: [GraphParameter]
    public var viewport: GraphViewport
    /// View restored by the reset button.
    public var homeViewport: GraphViewport
    public var showsGrid: Bool
    public var showsAxes: Bool
    public var showsKeyPoints: Bool
    public var implicitRelations: [ImplicitRelation]?
    public var parametricCurves: [ParametricCurve]?
    public var polarCurves: [PolarCurve]?
    public var annotations: [GraphAnnotation]?
    public var constructions: [GeometryConstruction]?

    public init(
        title: String = "Function graph",
        functions: [GraphFunction] = [GraphFunction()],
        parameters: [GraphParameter] = [],
        viewport: GraphViewport = .standard,
        homeViewport: GraphViewport? = nil,
        showsGrid: Bool = true,
        showsAxes: Bool = true,
        showsKeyPoints: Bool = true,
        implicitRelations: [ImplicitRelation]? = nil,
        parametricCurves: [ParametricCurve]? = nil,
        polarCurves: [PolarCurve]? = nil,
        annotations: [GraphAnnotation]? = nil,
        constructions: [GeometryConstruction]? = nil
    ) {
        self.title = title
        self.functions = functions
        self.parameters = parameters
        self.viewport = viewport
        self.homeViewport = homeViewport ?? viewport
        self.showsGrid = showsGrid
        self.showsAxes = showsAxes
        self.showsKeyPoints = showsKeyPoints
        self.implicitRelations = implicitRelations
        self.parametricCurves = parametricCurves
        self.polarCurves = polarCurves
        self.annotations = annotations
        self.constructions = constructions
    }

    public static let palette = ChartData.palette

    public static func starter() -> GraphData {
        GraphData(
            title: "Function graph",
            functions: [
                GraphFunction(label: "f", expression: "x^2", colorHex: palette[0]),
            ],
            viewport: GraphViewport(xMin: -6, xMax: 6, yMin: -2, yMax: 10)
        )
    }

    public static func calculusStarter() -> GraphData {
        GraphData(
            title: "Calculus",
            functions: [
                GraphFunction(label: "f", expression: "x^3 - 3x", colorHex: palette[0]),
            ],
            viewport: .calculus
        )
    }

    public static func trigonometricStarter() -> GraphData {
        GraphData(
            title: "Trigonometry",
            functions: [
                GraphFunction(label: "f", expression: "sin(x)", colorHex: palette[0]),
                GraphFunction(label: "g", expression: "cos(x)", colorHex: palette[1]),
            ],
            viewport: .trigonometric
        )
    }

    public var parameterValues: [String: Double] {
        parameters.reduce(into: [:]) { values, parameter in
            guard !parameter.name.isEmpty else { return }
            values[parameter.name] = parameter.value
        }
    }

    public var visibleFunctions: [GraphFunction] {
        functions.filter(\.isVisible)
    }

    /// Clamps parameters, gives empty labels and colors sensible defaults, and
    /// guarantees a usable viewport for older or hand-edited documents.
    public mutating func normalize() {
        if !viewport.xSpan.isFinite || viewport.xSpan <= 0 { viewport = .standard }
        viewport = viewport.normalized()
        homeViewport = homeViewport.normalized()

        var seenNames = Set<String>()
        for index in parameters.indices {
            parameters[index].clamp()
            let name = parameters[index].name.trimmingCharacters(in: .whitespacesAndNewlines)
            let reserved: Set<String> = ["x", "e", "pi", "π", "tau", "τ", "phi", "φ"]
            if name.isEmpty || reserved.contains(name) || !seenNames.insert(name).inserted {
                parameters[index].name = nextParameterName(excluding: seenNames)
                seenNames.insert(parameters[index].name)
            }
        }

        for index in functions.indices {
            if functions[index].label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                functions[index].label = "f"
            }
            if functions[index].colorHex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                functions[index].colorHex = Self.palette[index % Self.palette.count]
            }
            if functions[index].expression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                functions[index].expression = "x"
            }
        }
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            title = "Function graph"
        }

        if var relations = implicitRelations {
            for index in relations.indices {
                relations[index].equation = relations[index].equation
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                // Repair a missing colour, never overwrite a user's colour just
                // because the equation is still being typed.
                if relations[index].colorHex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    relations[index].colorHex = Self.palette[index % Self.palette.count]
                }
            }
            implicitRelations = relations
        }
        if var curves = parametricCurves {
            for index in curves.indices {
                if !curves[index].tMin.isFinite { curves[index].tMin = 0 }
                if !curves[index].tMax.isFinite { curves[index].tMax = 2 * .pi }
                if curves[index].tMax <= curves[index].tMin {
                    curves[index].tMax = curves[index].tMin + 1
                }
            }
            parametricCurves = curves
        }
        if var curves = polarCurves {
            for index in curves.indices {
                if !curves[index].thetaMin.isFinite { curves[index].thetaMin = 0 }
                if !curves[index].thetaMax.isFinite { curves[index].thetaMax = 2 * .pi }
                if curves[index].thetaMax <= curves[index].thetaMin {
                    curves[index].thetaMax = curves[index].thetaMin + 1
                }
            }
            polarCurves = curves
        }
        annotations = annotations?.filter { $0.x.isFinite && $0.y.isFinite }
        if var constructions {
            for index in constructions.indices {
                constructions[index].normalize()
            }
            self.constructions = constructions
        }
    }

    public func nextParameterName(excluding taken: Set<String>) -> String {
        let used = taken.union(parameters.map(\.name))
        for character in "abcdefghijklmnopqrstuvwxyz" {
            let name = String(character)
            if name != "x", !used.contains(name) { return name }
        }
        return "a"
    }

    public func nextFunctionLabel() -> String {
        let used = Set(functions.map(\.displayLabel))
        for candidate in ["f", "g", "h", "p", "q", "r", "s"] where !used.contains(candidate) {
            return candidate
        }
        return "f\(functions.count + 1)"
    }
}

// MARK: - Sampling

public struct GraphCurve: Equatable, Sendable, Identifiable {
    public let id: String
    public let functionID: UUID
    public let colorHex: String
    public let isDerivative: Bool
    /// Continuous runs in mathematical coordinates. Discontinuities start a
    /// new run instead of drawing a vertical asymptote.
    public let points: [Vec2]

    public init(id: String, functionID: UUID, colorHex: String, isDerivative: Bool, points: [Vec2]) {
        self.id = id
        self.functionID = functionID
        self.colorHex = colorHex
        self.isDerivative = isDerivative
        self.points = points
    }
}

public struct GraphKeyPoint: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable {
        case root
        case intersection
        case yIntercept
    }

    public let id: String
    public let point: Vec2
    public let kind: Kind
    public let functionIDs: [UUID]

    public init(id: String, point: Vec2, kind: Kind, functionIDs: [UUID]) {
        self.id = id
        self.point = point
        self.kind = kind
        self.functionIDs = functionIDs
    }
}

public enum GraphPlotter {
    public static func curves(for graph: GraphData, sampleCount: Int = 900) -> [GraphCurve] {
        let viewport = graph.viewport.normalized()
        let parameters = graph.parameterValues
        let count = max(64, sampleCount)
        var curves: [GraphCurve] = []

        for function in graph.functions where function.isVisible {
            guard case .success(let expression) = MathExpressionCache.compiled(function.expression) else {
                continue
            }
            let runs = segments(
                count: count,
                range: viewport.xMin...viewport.xMax,
                viewport: viewport,
                value: { x in expression.evaluate(x: x, parameters: parameters) }
            )
            for (index, run) in runs.enumerated() {
                curves.append(
                    GraphCurve(
                        id: "\(function.id.uuidString)-\(index)",
                        functionID: function.id,
                        colorHex: function.colorHex,
                        isDerivative: false,
                        points: run
                    )
                )
            }

            if function.showsDerivative {
                let derivativeRuns = segments(
                    count: count,
                    range: viewport.xMin...viewport.xMax,
                    viewport: viewport,
                    value: { x in
                        let step = max(1e-6, abs(x) * 1e-5)
                        let lower = expression.evaluate(x: x - step, parameters: parameters)
                        let upper = expression.evaluate(x: x + step, parameters: parameters)
                        return (upper - lower) / (2 * step)
                    }
                )
                for (index, run) in derivativeRuns.enumerated() {
                    curves.append(
                        GraphCurve(
                            id: "\(function.id.uuidString)-d\(index)",
                            functionID: function.id,
                            colorHex: function.colorHex,
                            isDerivative: true,
                            points: run
                        )
                    )
                }
            }
        }

        for relation in graph.implicitRelations ?? [] where relation.isVisible {
            for (index, segment) in implicitSegments(
                relation: relation,
                viewport: viewport,
                parameters: parameters,
                gridCount: 64
            ).enumerated() {
                curves.append(GraphCurve(
                    id: "\(relation.id.uuidString)-i\(index)",
                    functionID: relation.id,
                    colorHex: relation.colorHex,
                    isDerivative: false,
                    points: segment
                ))
            }
        }

        for curve in graph.parametricCurves ?? [] where curve.isVisible {
            guard case .success(let xExpression) = MathExpressionCache.compiled(curve.xExpression),
                  case .success(let yExpression) = MathExpressionCache.compiled(curve.yExpression) else {
                continue
            }
            let points = (0...count).map { step -> Vec2 in
                let fraction = Double(step) / Double(count)
                let t = curve.tMin + (curve.tMax - curve.tMin) * fraction
                var values = parameters
                values["t"] = t
                return Vec2(xExpression.evaluate(values), yExpression.evaluate(values))
            }
            for (index, run) in polylineRuns(points, viewport: viewport).enumerated() {
                curves.append(GraphCurve(
                    id: "\(curve.id.uuidString)-p\(index)",
                    functionID: curve.id,
                    colorHex: curve.colorHex,
                    isDerivative: false,
                    points: run
                ))
            }
        }

        for curve in graph.polarCurves ?? [] where curve.isVisible {
            guard case .success(let expression) = MathExpressionCache.compiled(curve.expression) else { continue }
            let points = (0...count).map { step -> Vec2 in
                let fraction = Double(step) / Double(count)
                let theta = curve.thetaMin + (curve.thetaMax - curve.thetaMin) * fraction
                var values = parameters
                values["x"] = theta
                values["theta"] = theta
                let radius = expression.evaluate(values)
                return Vec2(radius * cos(theta), radius * sin(theta))
            }
            for (index, run) in polylineRuns(points, viewport: viewport).enumerated() {
                curves.append(GraphCurve(
                    id: "\(curve.id.uuidString)-r\(index)",
                    functionID: curve.id,
                    colorHex: curve.colorHex,
                    isDerivative: false,
                    points: run
                ))
            }
        }
        return curves
    }

    /// Marching-squares extraction for equations such as `x^2 + y^2 = 25`.
    public static func implicitSegments(
        relation: ImplicitRelation,
        viewport: GraphViewport,
        parameters: [String: Double] = [:],
        gridCount: Int = 64
    ) -> [[Vec2]] {
        let view = viewport.normalized()
        let parts = relation.equation.split(separator: "=", maxSplits: 1).map(String.init)
        guard parts.count == 2,
              case .success(let left) = MathExpressionCache.compiled(parts[0]),
              case .success(let right) = MathExpressionCache.compiled(parts[1]) else {
            return []
        }
        var values = parameters
        let count = max(8, gridCount)
        let dx = view.xSpan / Double(count)
        let dy = view.ySpan / Double(count)

        func residual(_ x: Double, _ y: Double) -> Double {
            values["x"] = x
            values["y"] = y
            return left.evaluate(values) - right.evaluate(values)
        }

        func interpolate(_ a: Vec2, _ b: Vec2, _ fa: Double, _ fb: Double) -> Vec2? {
            guard fa.isFinite, fb.isFinite, fa * fb <= 0, abs(fa - fb) > 1e-12 else { return nil }
            let t = fa / (fa - fb)
            return Vec2(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
        }

        var segments: [[Vec2]] = []
        for row in 0..<count {
            let y0 = view.yMin + Double(row) * dy
            let y1 = y0 + dy
            for column in 0..<count {
                let x0 = view.xMin + Double(column) * dx
                let x1 = x0 + dx
                let bottomLeft = Vec2(x0, y0)
                let bottomRight = Vec2(x1, y0)
                let topLeft = Vec2(x0, y1)
                let topRight = Vec2(x1, y1)
                let fBottomLeft = residual(x0, y0)
                let fBottomRight = residual(x1, y0)
                let fTopLeft = residual(x0, y1)
                let fTopRight = residual(x1, y1)
                guard [fBottomLeft, fBottomRight, fTopLeft, fTopRight].allSatisfy(\.isFinite) else { continue }

                let crossings = [
                    interpolate(bottomLeft, bottomRight, fBottomLeft, fBottomRight),
                    interpolate(bottomRight, topRight, fBottomRight, fTopRight),
                    interpolate(topLeft, topRight, fTopLeft, fTopRight),
                    interpolate(bottomLeft, topLeft, fBottomLeft, fTopLeft),
                ].compactMap { $0 }
                if crossings.count == 2 {
                    segments.append(crossings)
                } else if crossings.count == 4 {
                    segments.append([crossings[0], crossings[1]])
                    segments.append([crossings[2], crossings[3]])
                }
            }
        }
        return segments
    }

    private static func polylineRuns(_ points: [Vec2], viewport: GraphViewport) -> [[Vec2]] {
        let margin = viewport.xSpan + viewport.ySpan
        var runs: [[Vec2]] = []
        var current: [Vec2] = []
        for point in points {
            guard point.x.isFinite, point.y.isFinite,
                  point.x > viewport.xMin - margin, point.x < viewport.xMax + margin,
                  point.y > viewport.yMin - margin, point.y < viewport.yMax + margin else {
                if current.count > 1 { runs.append(current) }
                current.removeAll(keepingCapacity: true)
                continue
            }
            if let last = current.last, last.distance(to: point) > margin * 0.75 {
                if current.count > 1 { runs.append(current) }
                current.removeAll(keepingCapacity: true)
            }
            current.append(point)
        }
        if current.count > 1 { runs.append(current) }
        return runs
    }

    /// Splits a sampled function at undefined values and asymptotes, keeping
    /// coordinates in graph space.
    private static func segments(
        count: Int,
        range: ClosedRange<Double>,
        viewport: GraphViewport,
        value: (Double) -> Double
    ) -> [[Vec2]] {
        let span = viewport.ySpan
        let softMinimum = viewport.yMin - span * 6
        let softMaximum = viewport.yMax + span * 6
        var result: [[Vec2]] = []
        var current: [Vec2] = []
        var previous: Vec2?

        func flush() {
            if current.count > 1 { result.append(current) }
            current.removeAll(keepingCapacity: true)
            previous = nil
        }

        for step in 0...count {
            let fraction = Double(step) / Double(count)
            let x = range.lowerBound + (range.upperBound - range.lowerBound) * fraction
            let y = value(x)

            guard y.isFinite, y <= softMaximum, y >= softMinimum else {
                flush()
                continue
            }

            if let last = previous,
               abs(y - last.y) > span * 4,
               (last.y - viewport.yMin) * (y - viewport.yMin) < 0 {
                flush()
            }

            current.append(Vec2(x, y))
            previous = Vec2(x, y)
        }
        flush()
        return result
    }

    public static func keyPoints(for graph: GraphData, sampleCount: Int = 640) -> [GraphKeyPoint] {
        let viewport = graph.viewport.normalized()
        let parameters = graph.parameterValues
        let expressions: [(function: GraphFunction, expression: MathExpression)] = graph.functions
            .filter(\.isVisible)
            .compactMap { function in
                guard case .success(let expression) = MathExpressionCache.compiled(function.expression) else {
                    return nil
                }
                return (function, expression)
            }

        var points: [GraphKeyPoint] = []
        let xTolerance = viewport.xSpan / 800
        let yTolerance = viewport.ySpan / 800

        func record(_ point: Vec2, kind: GraphKeyPoint.Kind, ids: [UUID]) {
            guard point.x.isFinite, point.y.isFinite else { return }
            guard point.x >= viewport.xMin - xTolerance,
                  point.x <= viewport.xMax + xTolerance,
                  point.y >= viewport.yMin - yTolerance,
                  point.y <= viewport.yMax + yTolerance else { return }
            guard !points.contains(where: {
                $0.kind == kind
                    && abs($0.point.x - point.x) < xTolerance
                    && abs($0.point.y - point.y) < yTolerance
            }) else { return }

            let key = "\(kind.rawValue)-\(point.x)-\(point.y)-\(ids.map(\.uuidString).joined(separator: "-"))"
            points.append(GraphKeyPoint(id: key, point: point, kind: kind, functionIDs: ids))
        }

        // Roots and y-intercepts.
        for item in expressions {
            var previous: Vec2?
            var lastTwo: (older: Vec2, previous: Vec2)?
            for step in 0...sampleCount {
                let fraction = Double(step) / Double(sampleCount)
                let x = viewport.xMin + viewport.xSpan * fraction
                let y = item.expression.evaluate(x: x, parameters: parameters)
                guard y.isFinite else {
                    previous = nil
                    lastTwo = nil
                    continue
                }
                let point = Vec2(x, y)

                if abs(y) <= viewport.ySpan * 1e-9 {
                    record(Vec2(x, 0), kind: .root, ids: [item.function.id])
                } else if let last = previous, last.y * y < 0,
                          let root = bisect(
                              { item.expression.evaluate(x: $0, parameters: parameters) },
                              from: last.x,
                              to: x
                          ) {
                    record(Vec2(root, 0), kind: .root, ids: [item.function.id])
                }

                // Even-multiplicity roots touch zero without changing sign.
                // Look for a sampled local minimum of |f| and refine it.
                if let lastTwo,
                   abs(lastTwo.previous.y) <= viewport.ySpan * 1e-3,
                   abs(lastTwo.previous.y) <= abs(lastTwo.older.y),
                   abs(lastTwo.previous.y) <= abs(y),
                   lastTwo.older.y * lastTwo.previous.y >= 0,
                   lastTwo.previous.y * y >= 0,
                   let root = minimizeAbsoluteValue(
                       { item.expression.evaluate(x: $0, parameters: parameters) },
                       from: lastTwo.older.x,
                       to: x,
                       tolerance: viewport.ySpan * 1e-6
                   ) {
                    record(Vec2(root, 0), kind: .root, ids: [item.function.id])
                }

                if let previous {
                    lastTwo = (previous, point)
                } else {
                    lastTwo = nil
                }
                previous = point
            }

            if viewport.xMin <= 0, viewport.xMax >= 0 {
                let intercept = item.expression.evaluate(x: 0, parameters: parameters)
                if intercept.isFinite {
                    record(Vec2(0, intercept), kind: .yIntercept, ids: [item.function.id])
                }
            }
        }

        // Intersections between every pair of visible functions.
        if expressions.count > 1 {
            for firstIndex in 0..<(expressions.count - 1) {
                for secondIndex in (firstIndex + 1)..<expressions.count {
                    let first = expressions[firstIndex]
                    let second = expressions[secondIndex]
                    var previous: (x: Double, delta: Double)?

                    for step in 0...sampleCount {
                        let fraction = Double(step) / Double(sampleCount)
                        let x = viewport.xMin + viewport.xSpan * fraction
                        let firstValue = first.expression.evaluate(x: x, parameters: parameters)
                        let secondValue = second.expression.evaluate(x: x, parameters: parameters)
                        guard firstValue.isFinite, secondValue.isFinite else {
                            previous = nil
                            continue
                        }
                        let delta = firstValue - secondValue
                        if let last = previous, last.delta * delta < 0,
                           let intersection = bisect(
                               { candidate in
                                   first.expression.evaluate(x: candidate, parameters: parameters)
                                       - second.expression.evaluate(x: candidate, parameters: parameters)
                               },
                               from: last.x,
                               to: x
                           ) {
                            let y = first.expression.evaluate(x: intersection, parameters: parameters)
                            record(
                                Vec2(intersection, y),
                                kind: .intersection,
                                ids: [first.function.id, second.function.id]
                            )
                        }
                        previous = (x, delta)
                    }
                }
            }
        }

        return points.sorted { $0.point.x < $1.point.x }
    }

    public static func value(
        of function: GraphFunction,
        at x: Double,
        parameters: [String: Double]
    ) -> Double? {
        guard case .success(let expression) = MathExpressionCache.compiled(function.expression) else {
            return nil
        }
        let value = expression.evaluate(x: x, parameters: parameters)
        return value.isFinite ? value : nil
    }

    /// Ternary search for the local minimum of |f| in a sample interval. This
    /// finds tangent roots such as `(x - 0.37)^2` without mistaking an ordinary
    /// crossing (already handled by bisection) for one.
    private static func minimizeAbsoluteValue(
        _ function: (Double) -> Double,
        from start: Double,
        to end: Double,
        tolerance: Double,
        iterations: Int = 48
    ) -> Double? {
        var lower = start
        var upper = end
        func value(_ x: Double) -> Double {
            let y = function(x)
            return y.isFinite ? abs(y) : .infinity
        }
        for _ in 0..<iterations {
            let first = lower + (upper - lower) / 3
            let second = upper - (upper - lower) / 3
            if value(first) < value(second) {
                upper = second
            } else {
                lower = first
            }
        }
        let candidate = (lower + upper) / 2
        return value(candidate) <= tolerance ? candidate : nil
    }

    private static func bisect(
        _ function: (Double) -> Double,
        from lower: Double,
        to upper: Double,
        iterations: Int = 64
    ) -> Double? {
        var low = lower
        var high = upper
        var lowValue = function(low)
        guard lowValue.isFinite else { return nil }

        for _ in 0..<iterations {
            let middle = (low + high) / 2
            let middleValue = function(middle)
            guard middleValue.isFinite else { return nil }
            if abs(middleValue) < 1e-12 { return middle }

            if (lowValue < 0 && middleValue > 0) || (lowValue > 0 && middleValue < 0) {
                high = middle
            } else {
                low = middle
                lowValue = middleValue
            }
        }
        return (low + high) / 2
    }
}

import InkdownCore
import SwiftUI

struct GraphEditorTarget: Identifiable {
    let id: UUID
    let graph: GraphData
}

/// The full graphing workspace: expression list, live parameters, viewport,
/// and a preview that is itself pannable and zoomable.
struct GraphEditorView: View {
    let itemID: UUID
    let onSave: (GraphData) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: GraphData

    init(itemID: UUID, initialGraph: GraphData, onSave: @escaping (GraphData) -> Void) {
        self.itemID = itemID
        self.onSave = onSave
        _draft = State(initialValue: initialGraph)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 16) {
                        functionSection
                        parameterSection
                        advancedSection
                    }
                    .frame(width: 440)

                    VStack(alignment: .leading, spacing: 14) {
                        preview
                        viewportSection
                        analysisSection
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(20)
            }
            Divider()
            footer
        }
        .frame(minWidth: 980, idealWidth: 1_080, minHeight: 660, idealHeight: 800)
        .background(Theme.chromeBackground)
    }

    // MARK: Header and footer

    private var header: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.accent.opacity(0.13))
                Image(systemName: "function")
                    .inkFont(15, weight: .medium)
                    .foregroundStyle(Theme.accent)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text("Graph Editor")
                    .inkFont(15, weight: .semibold)
                Text("Plot functions in x, slide parameters, and read the graph's behaviour.")
                    .inkFont(10.5)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if invalidCount > 0 {
                Label(
                    "\(invalidCount) expression\(invalidCount == 1 ? "" : "s") need attention",
                    systemImage: "exclamationmark.triangle"
                )
                .inkFont(10)
                .foregroundStyle(.orange)
            }

            TextField("Graph title", text: $draft.title)
                .textFieldStyle(.roundedBorder)
                .frame(width: 190)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .inkFont(11, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("Close")
            .accessibilityLabel("Close graph editor")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
        .background(.bar)
    }

    private var footer: some View {
        HStack {
            Label("Changes apply when you choose Apply", systemImage: "info.circle")
                .inkFont(10)
                .foregroundStyle(.secondary)

            Spacer()

            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)

            Button("Apply") { apply() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    // MARK: Functions

    private var functionSection: some View {
        let errors = expressionErrors
        return sectionCard(title: "Functions") {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(draft.functions.enumerated()), id: \.element.id) { index, function in
                    functionRow(index: index, function: function, error: errors[function.id])
                }

                HStack {
                    Button {
                        let label = draft.nextFunctionLabel()
                        draft.functions.append(
                            GraphFunction(
                                label: label,
                                expression: "sin(x)",
                                colorHex: GraphData.palette[draft.functions.count % GraphData.palette.count]
                            )
                        )
                    } label: {
                        Label("Add function", systemImage: "plus")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    Text("Use ×, ^, π, sqrt, sin, ln, abs, and x < 0 ? -x : x. Write a * x² or a x², not ax².")
                        .inkFont(9)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func functionRow(index: Int, function: GraphFunction, error: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                ColorPicker(
                    "",
                    selection: colorBinding(id: function.id),
                    supportsOpacity: false
                )
                .labelsHidden()
                .frame(width: 18, height: 20)
                .accessibilityLabel("Line color for \(function.displayLabel)")

                Text(function.displayLabel)
                    .inkFont(12, design: .serif)
                    .italic()
                    .foregroundStyle(Theme.ink)
                    .frame(width: 16, alignment: .leading)

                Text("(x) =")
                    .inkFont(10.5, design: .serif)
                    .foregroundStyle(Theme.secondaryInk)

                TextField(
                    "x^2",
                    text: expressionBinding(id: function.id)
                )
                .textFieldStyle(.roundedBorder)
                .inkFont(11.5, design: .monospaced)
                .frame(minWidth: 160)

                Toggle("f′", isOn: derivativeBinding(id: function.id))
                    .toggleStyle(.checkbox)
                    .inkFont(10)
                    .help("Draw the numerical derivative as a dashed line")

                Button {
                    setVisibility(id: function.id, visible: !function.isVisible)
                } label: {
                    Image(systemName: function.isVisible ? "eye" : "eye.slash")
                        .inkFont(10)
                        .foregroundStyle(function.isVisible ? Theme.accent : Color.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help(function.isVisible ? "Hide function" : "Show function")
                .accessibilityLabel(
                    function.isVisible ? "Hide \(function.displayLabel) function" : "Show \(function.displayLabel) function"
                )

                Button {
                    removeFunction(id: function.id)
                } label: {
                    Image(systemName: "minus.circle")
                        .inkFont(10)
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 20)
                }
                .buttonStyle(.plain)
                .disabled(draft.functions.count <= 1)
                .help("Remove function")
                .accessibilityLabel("Remove \(function.displayLabel) function")
            }

            if let error {
                Text(error)
                    .inkFont(9)
                    .foregroundStyle(.red)
                    .padding(.leading, 46)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Parameters

    private var parameterSection: some View {
        sectionCard(title: "Parameters") {
            VStack(alignment: .leading, spacing: 10) {
                if draft.parameters.isEmpty {
                    Text("Parameters are letters used in an expression. Add one to get a live slider — for example a in a * x² + b * x + c.")
                        .inkFont(10)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                ForEach(draft.parameters) { parameter in
                    parameterRow(parameter)
                }

                Button {
                    let name = draft.nextParameterName(excluding: [])
                    draft.parameters.append(GraphParameter(name: name, value: 1))
                } label: {
                    Label("Add parameter", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private func parameterRow(_ parameter: GraphParameter) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                TextField("a", text: parameterNameBinding(id: parameter.id))
                    .textFieldStyle(.roundedBorder)
                    .inkFont(11, design: .serif)
                    .multilineTextAlignment(.center)
                    .frame(width: 30)

                Slider(
                    value: parameterValueBinding(id: parameter.id),
                    in: safeRange(parameter),
                    step: safeStep(parameter)
                )
                .controlSize(.mini)

                Text(GraphFormat.number(parameter.value, decimals: 2))
                    .inkFont(9.5, design: .monospaced)
                    .foregroundStyle(.secondary)
                    .frame(width: 42, alignment: .trailing)

                Button {
                    draft.parameters.removeAll { $0.id == parameter.id }
                } label: {
                    Image(systemName: "minus.circle")
                        .inkFont(10)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove parameter")
                .accessibilityLabel("Remove parameter \(parameter.name)")
            }

            HStack(spacing: 5) {
                Text("Min")
                numberField(parameterNumberBinding(id: parameter.id, keyPath: \.minimum))
                    .frame(width: 64)
                Text("Max")
                numberField(parameterNumberBinding(id: parameter.id, keyPath: \.maximum))
                    .frame(width: 64)
                Text("Step")
                numberField(parameterNumberBinding(id: parameter.id, keyPath: \.step))
                    .frame(width: 54)
                Spacer()
            }
            .inkFont(9)
            .foregroundStyle(.secondary)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
    }

    // MARK: Advanced families

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 16) {
        sectionCard(title: "Implicit, parametric & polar") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array((draft.implicitRelations ?? []).enumerated()), id: \.element.id) { index, relation in
                    HStack(spacing: 5) {
                        Text("=")
                            .inkFont(11, design: .serif)
                            .foregroundStyle(.secondary)
                        TextField("x^2 + y^2 = 25", text: Binding(
                            get: { draft.implicitRelations?[safe: index]?.equation ?? "" },
                            set: { value in
                                guard draft.implicitRelations?.indices.contains(index) == true else { return }
                                draft.implicitRelations?[index].equation = value
                            }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .inkFont(10.5, design: .monospaced)
                        Button {
                            draft.implicitRelations?.remove(at: index)
                            if draft.implicitRelations?.isEmpty == true { draft.implicitRelations = nil }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove implicit equation \(index + 1)")
                    }
                }

                ForEach(Array((draft.parametricCurves ?? []).enumerated()), id: \.element.id) { index, curve in
                    HStack(spacing: 5) {
                        Text(curve.label)
                            .inkFont(10.5, design: .serif)
                            .italic()
                            .frame(width: 14)
                        TextField("cos(t)", text: Binding(
                            get: { draft.parametricCurves?[safe: index]?.xExpression ?? "" },
                            set: { value in
                                guard draft.parametricCurves?.indices.contains(index) == true else { return }
                                draft.parametricCurves?[index].xExpression = value
                            }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .inkFont(10.5, design: .monospaced)
                        TextField("sin(t)", text: Binding(
                            get: { draft.parametricCurves?[safe: index]?.yExpression ?? "" },
                            set: { value in
                                guard draft.parametricCurves?.indices.contains(index) == true else { return }
                                draft.parametricCurves?[index].yExpression = value
                            }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .inkFont(10.5, design: .monospaced)
                        Button {
                            draft.parametricCurves?.remove(at: index)
                            if draft.parametricCurves?.isEmpty == true { draft.parametricCurves = nil }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove parametric curve \(index + 1)")
                    }
                }

                ForEach(Array((draft.polarCurves ?? []).enumerated()), id: \.element.id) { index, curve in
                    HStack(spacing: 5) {
                        Text(curve.label)
                            .inkFont(10.5, design: .serif)
                            .italic()
                            .frame(width: 14)
                        Text("r =")
                            .inkFont(10.5, design: .serif)
                        TextField("1 + cos(x)", text: Binding(
                            get: { draft.polarCurves?[safe: index]?.expression ?? "" },
                            set: { value in
                                guard draft.polarCurves?.indices.contains(index) == true else { return }
                                draft.polarCurves?[index].expression = value
                            }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .inkFont(10.5, design: .monospaced)
                        Button {
                            draft.polarCurves?.remove(at: index)
                            if draft.polarCurves?.isEmpty == true { draft.polarCurves = nil }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove polar curve \(index + 1)")
                    }
                }

                HStack(spacing: 5) {
                    Button("Implicit") {
                        draft.implicitRelations = (draft.implicitRelations ?? []) + [ImplicitRelation()]
                    }
                    Button("Parametric") {
                        draft.parametricCurves = (draft.parametricCurves ?? []) + [ParametricCurve()]
                    }
                    Button("Polar") {
                        draft.polarCurves = (draft.polarCurves ?? []) + [PolarCurve()]
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }

        sectionCard(title: "Labels & constructions") {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array((draft.annotations ?? []).enumerated()), id: \.element.id) { index, annotation in
                    HStack(spacing: 5) {
                        TextField("Label", text: Binding(
                            get: { draft.annotations?[safe: index]?.text ?? "" },
                            set: { value in
                                guard draft.annotations?.indices.contains(index) == true else { return }
                                draft.annotations?[index].text = value
                            }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .inkFont(10.5)
                        numberField(Binding(
                            get: { draft.annotations?[safe: index]?.x ?? 0 },
                            set: { value in
                                guard draft.annotations?.indices.contains(index) == true else { return }
                                draft.annotations?[index].x = value
                            }
                        ))
                        .frame(width: 54)
                        numberField(Binding(
                            get: { draft.annotations?[safe: index]?.y ?? 0 },
                            set: { value in
                                guard draft.annotations?.indices.contains(index) == true else { return }
                                draft.annotations?[index].y = value
                            }
                        ))
                        .frame(width: 54)
                        Button {
                            draft.annotations?.remove(at: index)
                            if draft.annotations?.isEmpty == true { draft.annotations = nil }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove label \(index + 1)")
                    }
                }

                ForEach(Array((draft.constructions ?? []).enumerated()), id: \.element.id) { index, construction in
                    HStack(spacing: 6) {
                        Image(systemName: "triangle")
                            .inkFont(9)
                            .foregroundStyle(Theme.accent)
                            .accessibilityHidden(true)
                        Text(construction.title)
                            .inkFont(10.5)
                        Text("\(construction.points.count) points")
                            .inkFont(9)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            draft.constructions?.remove(at: index)
                            if draft.constructions?.isEmpty == true { draft.constructions = nil }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove construction \(index + 1)")
                    }
                }

                HStack(spacing: 5) {
                    Button("Add label") {
                        draft.annotations = (draft.annotations ?? []) + [GraphAnnotation()]
                    }
                    Button("Add triangle") {
                        let a = GeometryPoint(name: "A", x: -2, y: -1.5)
                        let b = GeometryPoint(name: "B", x: 2, y: -1.5)
                        let c = GeometryPoint(name: "C", x: 0, y: 2)
                        let construction = GeometryConstruction(
                            title: "Triangle \((draft.constructions?.count ?? 0) + 1)",
                            points: [a, b, c],
                            segments: [
                                GeometrySegment(startID: a.id, endID: b.id),
                                GeometrySegment(startID: b.id, endID: c.id),
                                GeometrySegment(startID: c.id, endID: a.id),
                            ]
                        )
                        draft.constructions = (draft.constructions ?? []) + [construction]
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        }
    }

    // MARK: Preview

    private var preview: some View {
        GraphPreviewCard(
            graph: draft,
            interactive: true,
            onInteractionBegin: {},
            onViewportChange: { draft.viewport = $0 },
            onParameterChange: { id, value in
                guard let index = draft.parameters.firstIndex(where: { $0.id == id }) else { return }
                draft.parameters[index].value = value
            },
            onConstructionPointChange: { constructionID, pointID, point in
                guard var constructions = draft.constructions,
                      let constructionIndex = constructions.firstIndex(where: { $0.id == constructionID }),
                      let pointIndex = constructions[constructionIndex].points.firstIndex(where: { $0.id == pointID }) else {
                    return
                }
                constructions[constructionIndex].points[pointIndex].x = point.x
                constructions[constructionIndex].points[pointIndex].y = point.y
                draft.constructions = constructions
            }
        )
        .frame(height: 330)
        .frame(maxWidth: .infinity)
    }

    // MARK: Viewport

    private var viewportSection: some View {
        sectionCard(title: "View") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    presetButton("Standard") { draft.viewport = .standard }
                    presetButton("Trig") { draft.viewport = .trigonometric }
                    presetButton("Calculus") { draft.viewport = .calculus }
                    presetButton("Unit circle") { draft.viewport = .unitCircle }
                    Spacer()
                    Button("Set Home") {
                        draft.homeViewport = draft.viewport.normalized()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Reset View will return to this window")
                }

                HStack(spacing: 8) {
                    viewportField("x min", binding: viewportBinding(\.xMin))
                    viewportField("x max", binding: viewportBinding(\.xMax))
                    viewportField("y min", binding: viewportBinding(\.yMin))
                    viewportField("y max", binding: viewportBinding(\.yMax))
                }

                HStack(spacing: 16) {
                    Toggle("Grid", isOn: $draft.showsGrid)
                    Toggle("Axes", isOn: $draft.showsAxes)
                    Toggle("Roots & intersections", isOn: $draft.showsKeyPoints)
                }
                .toggleStyle(.checkbox)
                .inkFont(11)

                Text("Drag the plot to pan, pinch to zoom, and hover to read values. The viewport is part of the note, so the graph reopens exactly as you left it.")
                    .inkFont(9)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func presetButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.bordered)
            .controlSize(.small)
    }

    private func viewportField(_ title: String, binding: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .inkFont(8, weight: .semibold)
                .tracking(0.5)
                .foregroundStyle(.secondary)
            numberField(binding)
                .frame(width: 76)
        }
    }

    // MARK: Analysis

    private var analysisSection: some View {
        let points = GraphPlotter.keyPoints(for: draft, sampleCount: 400)
        return sectionCard(title: "Analysis") {
            VStack(alignment: .leading, spacing: 8) {
                if points.isEmpty {
                    Text("Roots, y-intercepts, and intersections appear here as the view changes.")
                        .inkFont(10)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(points.prefix(10))) { key in
                        HStack(spacing: 7) {
                            Image(systemName: symbol(for: key.kind))
                                .inkFont(8.5)
                                .foregroundStyle(key.kind == .intersection ? Theme.accent : Color.secondary)
                                .frame(width: 12)
                            Text(describe(key))
                                .inkFont(10, design: .monospaced)
                                .foregroundStyle(Theme.ink)
                            Spacer()
                        }
                    }
                    if points.count > 10 {
                        Text("+ \(points.count - 10) more point\(points.count - 10 == 1 ? "" : "s") in view")
                            .inkFont(9)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }

    private func describe(_ key: GraphKeyPoint) -> String {
        let coordinates = "(\(GraphFormat.number(key.point.x, decimals: 3)), \(GraphFormat.number(key.point.y, decimals: 3)))"
        let labels = key.functionIDs.compactMap { id in
            draft.functions.first(where: { $0.id == id })?.displayLabel
        }
        switch key.kind {
        case .root:
            return "\(labels.first ?? "f") = 0  at  \(coordinates)"
        case .intersection:
            return "\(labels.joined(separator: " ∩ "))  at  \(coordinates)"
        case .yIntercept:
            return "\(labels.first ?? "f")(0) = \(GraphFormat.number(key.point.y, decimals: 3))"
        }
    }

    private func symbol(for kind: GraphKeyPoint.Kind) -> String {
        switch kind {
        case .root: "circle"
        case .intersection: "circle.circle"
        case .yIntercept: "arrow.up.to.line"
        }
    }

    // MARK: Bindings

    private var invalidCount: Int {
        expressionErrors.count
    }

    private var expressionErrors: [UUID: String] {
        var errors: [UUID: String] = [:]
        let declared = Set(draft.parameters.map(\.name))
        for function in draft.functions {
            switch MathExpressionCache.compiled(function.expression) {
            case .failure(let error):
                errors[function.id] = error.message
            case .success(let expression):
                let unknown = expression.freeVariables.subtracting(declared).sorted()
                if let name = unknown.first {
                    if name.count > 1 {
                        errors[function.id] = "Unknown variable “\(name)”. Use explicit multiplication, for example a * x^2."
                    } else {
                        errors[function.id] = "Unknown variable “\(name)”. Add it as a parameter first."
                    }
                }
            }
        }
        return errors
    }

    private func expressionBinding(id: UUID) -> Binding<String> {
        Binding(
            get: {
                draft.functions.first(where: { $0.id == id })?.expression ?? ""
            },
            set: { newValue in
                guard let index = draft.functions.firstIndex(where: { $0.id == id }) else { return }
                draft.functions[index].expression = newValue
            }
        )
    }

    private func colorBinding(id: UUID) -> Binding<Color> {
        Binding(
            get: {
                guard let function = draft.functions.first(where: { $0.id == id }) else {
                    return Color(hex: Theme.chartPalette[0])
                }
                return Theme.mappedColor(for: function.colorHex)
            },
            set: { newColor in
                guard let index = draft.functions.firstIndex(where: { $0.id == id }),
                      let hex = newColor.hexString else { return }
                draft.functions[index].colorHex = hex
            }
        )
    }

    private func derivativeBinding(id: UUID) -> Binding<Bool> {
        Binding(
            get: { draft.functions.first(where: { $0.id == id })?.showsDerivative ?? false },
            set: { newValue in
                guard let index = draft.functions.firstIndex(where: { $0.id == id }) else { return }
                draft.functions[index].showsDerivative = newValue
            }
        )
    }

    private func parameterNameBinding(id: UUID) -> Binding<String> {
        Binding(
            get: {
                draft.parameters.first(where: { $0.id == id })?.name ?? ""
            },
            set: { newValue in
                guard let index = draft.parameters.firstIndex(where: { $0.id == id }) else { return }
                let cleaned = String(newValue.lowercased().filter(\.isLetter).prefix(1))
                draft.parameters[index].name = cleaned
            }
        )
    }

    private func parameterValueBinding(id: UUID) -> Binding<Double> {
        Binding(
            get: {
                draft.parameters.first(where: { $0.id == id })?.value ?? 0
            },
            set: { newValue in
                guard let index = draft.parameters.firstIndex(where: { $0.id == id }) else { return }
                draft.parameters[index].value = newValue
            }
        )
    }

    private func parameterNumberBinding(
        id: UUID,
        keyPath: WritableKeyPath<GraphParameter, Double>
    ) -> Binding<Double> {
        Binding(
            get: {
                draft.parameters.first(where: { $0.id == id })?[keyPath: keyPath] ?? 0
            },
            set: { newValue in
                guard let index = draft.parameters.firstIndex(where: { $0.id == id }),
                      newValue.isFinite else { return }
                draft.parameters[index][keyPath: keyPath] = newValue
            }
        )
    }

    private func viewportBinding(_ keyPath: WritableKeyPath<GraphViewport, Double>) -> Binding<Double> {
        Binding(
            get: { draft.viewport[keyPath: keyPath] },
            set: { newValue in
                guard newValue.isFinite else { return }
                draft.viewport[keyPath: keyPath] = newValue
            }
        )
    }

    private func numberField(_ binding: Binding<Double>) -> some View {
        TextField(
            "",
            value: binding,
            format: .number.precision(.fractionLength(0...3))
        )
        .textFieldStyle(.roundedBorder)
        .inkFont(10, design: .monospaced)
        .multilineTextAlignment(.trailing)
    }

    private func safeRange(_ parameter: GraphParameter) -> ClosedRange<Double> {
        let lower = min(parameter.minimum, parameter.maximum)
        let upper = max(parameter.minimum, parameter.maximum)
        guard upper - lower > 1e-9 else { return lower...(lower + 1) }
        return lower...upper
    }

    private func safeStep(_ parameter: GraphParameter) -> Double {
        let range = safeRange(parameter)
        let step = parameter.step.isFinite && parameter.step > 0
            ? parameter.step
            : (range.upperBound - range.lowerBound) / 100
        return max(step, (range.upperBound - range.lowerBound) / 1_000)
    }

    // MARK: Mutation

    private func setVisibility(id: UUID, visible: Bool) {
        guard let index = draft.functions.firstIndex(where: { $0.id == id }) else { return }
        draft.functions[index].isVisible = visible
    }

    private func removeFunction(id: UUID) {
        guard draft.functions.count > 1 else { return }
        draft.functions.removeAll { $0.id == id }
    }

    private func apply() {
        if draft.functions.isEmpty {
            draft.functions = [GraphFunction()]
        }
        for index in draft.functions.indices {
            let trimmed = draft.functions[index].expression.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                draft.functions[index].expression = "x"
            } else {
                draft.functions[index].expression = trimmed
            }
        }
        draft.viewport = draft.viewport.normalized()
        draft.homeViewport = draft.homeViewport.normalized()
        draft.normalize()
        onSave(draft)
        dismiss()
    }

    // MARK: Styling

    private func sectionCard<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title.uppercased())
                .inkFont(8.5, weight: .semibold)
                .tracking(0.8)
                .foregroundStyle(.secondary)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.7)
        )
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

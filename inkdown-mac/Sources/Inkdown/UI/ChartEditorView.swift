import InkdownCore
import SwiftUI
import UniformTypeIdentifiers

struct ChartEditorTarget: Identifiable {
    let id: UUID
    let chart: ChartData
}

struct ChartEditorView: View {
    let itemID: UUID
    var tableOptions: [Workspace.TableReferenceOption] = []
    let onSave: (ChartData) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: ChartData
    @State private var isImportingCSV = false
    @State private var csvError: String?
    @State private var pendingCSV: ChartData?

    init(
        itemID: UUID,
        initialChart: ChartData,
        tableOptions: [Workspace.TableReferenceOption] = [],
        onSave: @escaping (ChartData) -> Void
    ) {
        self.itemID = itemID
        self.tableOptions = tableOptions
        self.onSave = onSave
        _draft = State(initialValue: initialChart)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    controls
                    advancedControls
                    preview
                    dataEditor
                }
                .padding(20)
            }
            Divider()
            footer
        }
        .frame(minWidth: 800, idealWidth: 900, minHeight: 620, idealHeight: 780)
        .background(Theme.chromeBackground)
        .onChange(of: draft.kind) { _, kind in
            if !kind.supportsLogarithmicX { draft.logarithmicX = nil }
            if !kind.supportsLogarithmicY { draft.logarithmicY = nil }
            if !kind.supportsTrendLine { draft.trendLine = nil }
            if !kind.supportsErrorBars { draft.errorBars = nil }
            if !kind.supportsSecondarySeries { draft.secondarySeriesIDs = nil }
            draft.normalize()
        }
    }

    private var header: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.accent.opacity(0.13))
                Image(systemName: "chart.xyaxis.line")
                    .inkFont(15, weight: .medium)
                    .foregroundStyle(Theme.accent)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text("Chart Editor")
                    .inkFont(15, weight: .semibold)
                Text("Edit the data and watch every chart type update live.")
                    .inkFont(10.5)
                    .foregroundStyle(.secondary)
            }

            Spacer()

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
            .accessibilityLabel("Close chart editor")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(.bar)
    }

    private var controls: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                fieldLabel("Chart title")
                TextField("Untitled chart", text: $draft.title)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 220)
            }

            VStack(alignment: .leading, spacing: 5) {
                fieldLabel("Chart type")
                Picker("Chart type", selection: $draft.kind) {
                    ForEach(ChartKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 160)
            }

            Toggle("Show legend", isOn: $draft.showLegend)
                .toggleStyle(.checkbox)
                .padding(.bottom, 5)

            Spacer()

            if !draft.kind.usesMultipleSeries {
                Label("Uses the first series", systemImage: "info.circle")
                    .inkFont(10)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 6)
            }
        }
    }

    private var advancedControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Axes, overlays & data sources".uppercased())
                .inkFont(9, weight: .semibold)
                .tracking(0.8)
                .foregroundStyle(.secondary)

            HStack(spacing: 16) {
                if draft.kind.supportsLogarithmicX {
                    Toggle("Log X", isOn: Binding(
                        get: { draft.logarithmicX == true },
                        set: { draft.logarithmicX = $0 ? true : nil }
                    ))
                    .toggleStyle(.checkbox)
                    .help("Logarithmic horizontal axis for the histogram's numeric values")
                }

                if draft.kind.supportsLogarithmicY {
                    Toggle("Log Y", isOn: Binding(
                        get: { draft.logarithmicY == true },
                        set: { draft.logarithmicY = $0 ? true : nil }
                    ))
                    .toggleStyle(.checkbox)
                }

                if draft.kind.supportsTrendLine {
                    Toggle("Trend line", isOn: Binding(
                        get: { draft.trendLine != nil },
                        set: { draft.trendLine = $0 ? ChartTrendLine() : nil }
                    ))
                    .toggleStyle(.checkbox)

                    if draft.trendLine != nil {
                        Picker("Trend", selection: Binding(
                            get: { draft.trendLine?.kind ?? .linear },
                            set: { draft.trendLine?.kind = $0 }
                        )) {
                            ForEach(ChartTrendKind.allCases, id: \.self) { kind in
                                Text(kind.displayName).tag(kind)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 110)
                    }
                }

                Toggle("Expressions as data", isOn: expressionsEnabledBinding)
                    .toggleStyle(.checkbox)

                Spacer()
            }

            HStack(spacing: 10) {
                TextField("X axis label", text: Binding(
                    get: { draft.xAxisLabel ?? "" },
                    set: { draft.xAxisLabel = $0.isEmpty ? nil : $0 }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(width: 170)
                TextField("Y axis label", text: Binding(
                    get: { draft.yAxisLabel ?? "" },
                    set: { draft.yAxisLabel = $0.isEmpty ? nil : $0 }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(width: 170)

                Toggle("Custom X range", isOn: rangeEnabledBinding(x: true))
                    .toggleStyle(.checkbox)
                if draft.xAxisRange != nil {
                    rangeFields(x: true)
                }
                Toggle("Custom Y range", isOn: rangeEnabledBinding(x: false))
                    .toggleStyle(.checkbox)
                if draft.yAxisRange != nil {
                    rangeFields(x: false)
                }
            }

            HStack(spacing: 9) {
                if draft.kind.supportsErrorBars {
                    Button(draft.errorBars == nil ? "Add 10% error bars" : "Remove error bars") {
                        if draft.errorBars == nil, let series = draft.series.first {
                            let lower = series.values.map { abs($0) * 0.1 }
                            draft.errorBars = [ChartErrorBar(seriesID: series.id, lower: lower, upper: lower)]
                        } else {
                            draft.errorBars = nil
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button("Add annotation") {
                    var annotations = draft.annotations ?? []
                    annotations.append(ChartAnnotation(
                        text: "Note",
                        seriesIndex: 0,
                        pointIndex: max(0, draft.labels.count - 1)
                    ))
                    draft.annotations = annotations
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if !tableOptions.isEmpty {
                    Picker("Source table", selection: Binding<UUID?>(
                        get: { draft.sourceTableID },
                        set: { id in
                            guard let id, let option = tableOptions.first(where: { $0.id == id }) else {
                                draft.sourceTableID = nil
                                draft.liveSource = nil
                                return
                            }
                            // Refresh the data, keeping the chart type,
                            // palette, trend, error bars and annotations.
                            draft = ChartTableBinding.updating(draft, from: option.table)
                            draft.sourceTableID = id
                            draft.liveSource = true
                            draft.normalize()
                        }
                    )) {
                        Text("None").tag(UUID?.none)
                        ForEach(tableOptions) { option in
                            Text(option.title).tag(Optional(option.id))
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 150)

                    Toggle("Live", isOn: Binding(
                        get: { draft.liveSource == true },
                        set: { draft.liveSource = $0 ? true : nil }
                    ))
                    .toggleStyle(.checkbox)
                    .disabled(draft.sourceTableID == nil)
                }

                Button("Import CSV…") { isImportingCSV = true }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            if let annotations = draft.annotations, !annotations.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(annotations.indices), id: \.self) { index in
                        HStack(spacing: 6) {
                            TextField("Annotation", text: annotationTextBinding(index))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 220)
                            Stepper("Point \((annotationPoint(index)) + 1)", value: annotationPointBinding(index), in: 0...max(0, draft.labels.count - 1))
                            .controlSize(.small)
                            Button {
                                if var values = draft.annotations, values.indices.contains(index) {
                                    values.remove(at: index)
                                    draft.annotations = values.isEmpty ? nil : values
                                }
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.plain)
                            .help("Remove annotation")
                            .accessibilityLabel("Remove annotation \(index + 1)")
                        }
                    }
                }
            }

            if draft.kind.supportsSecondarySeries, draft.series.count > 1 {
                HStack(spacing: 12) {
                    Text("Secondary axis:")
                        .inkFont(10)
                        .foregroundStyle(.secondary)
                    ForEach(Array(draft.series.enumerated()), id: \.element.id) { index, series in
                        Toggle(series.name.isEmpty ? "Series \(index + 1)" : series.name, isOn: Binding(
                            get: { draft.secondarySeriesIDs?.contains(series.id) == true },
                            set: { on in
                                var ids = draft.secondarySeriesIDs ?? []
                                if on { ids.append(series.id) } else { ids.removeAll { $0 == series.id } }
                                draft.secondarySeriesIDs = ids.isEmpty ? nil : ids
                            }
                        ))
                        .toggleStyle(.checkbox)
                    }
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.025))
        )
        .fileImporter(
            isPresented: $isImportingCSV,
            allowedContentTypes: [.commaSeparatedText, .plainText]
        ) { result in
            switch result {
            case .failure(let error):
                csvError = error.localizedDescription
            case .success(let url):
                do {
                    let data = try Data(contentsOf: url)
                    guard let text = ChartCSV.decodeText(data) else {
                        csvError = "The file isn’t valid UTF-8, UTF-16, or Latin-1 text."
                        return
                    }
                    guard let imported = ChartCSV.parseChart(text, title: draft.title) else {
                        csvError = "The file needs a header row and at least one column of numeric data."
                        return
                    }
                    // Never replace hand-entered data until the writer agrees.
                    pendingCSV = imported
                } catch {
                    csvError = error.localizedDescription
                }
            }
        }
        .alert("Couldn’t import CSV", isPresented: Binding(
            get: { csvError != nil },
            set: { if !$0 { csvError = nil } }
        )) {
            Button("OK", role: .cancel) { csvError = nil }
        } message: {
            Text(csvError ?? "")
        }
        .alert("Replace chart data?", isPresented: Binding(
            get: { pendingCSV != nil },
            set: { if !$0 { pendingCSV = nil } }
        ), presenting: pendingCSV) { imported in
            Button("Replace", role: .destructive) {
                let expressions = draft.series.compactMap(\.expressions)
                draft = imported
                if !expressions.isEmpty {
                    for index in draft.series.indices where expressions.indices.contains(index) {
                        draft.series[index].expressions = expressions[index]
                    }
                }
                pendingCSV = nil
            }
            Button("Cancel", role: .cancel) { pendingCSV = nil }
        } message: { imported in
            Text("\(imported.labels.count) rows × \(imported.series.count) series will replace the current data. Apply still commits the change.")
        }
    }

    private func annotationPoint(_ index: Int) -> Int {
        draft.annotations?[safe: index]?.pointIndex ?? 0
    }

    private func annotationTextBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: { draft.annotations?[safe: index]?.text ?? "" },
            set: { value in
                guard var annotations = draft.annotations, annotations.indices.contains(index) else { return }
                annotations[index].text = value
                draft.annotations = annotations
            }
        )
    }

    private func annotationPointBinding(_ index: Int) -> Binding<Int> {
        Binding(
            get: { draft.annotations?[safe: index]?.pointIndex ?? 0 },
            set: { value in
                guard var annotations = draft.annotations, annotations.indices.contains(index) else { return }
                annotations[index].pointIndex = max(0, value)
                draft.annotations = annotations
            }
        )
    }

    private func rangeFields(x: Bool) -> some View {
        HStack(spacing: 4) {
            TextField("Min", value: rangeValueBinding(x: x, min: true), format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 55)
            TextField("Max", value: rangeValueBinding(x: x, min: false), format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 55)
        }
    }

    private func rangeEnabledBinding(x: Bool) -> Binding<Bool> {
        Binding(
            get: { x ? draft.xAxisRange != nil : draft.yAxisRange != nil },
            set: { on in
                let range = on ? ChartAxisRange(min: 0, max: 10) : nil
                if x { draft.xAxisRange = range } else { draft.yAxisRange = range }
            }
        )
    }

    private func rangeValueBinding(x: Bool, min isMin: Bool) -> Binding<Double> {
        Binding(
            get: {
                let range = x ? draft.xAxisRange : draft.yAxisRange
                return isMin ? (range?.min ?? 0) : (range?.max ?? 10)
            },
            set: { value in
                var range = (x ? draft.xAxisRange : draft.yAxisRange) ?? ChartAxisRange(min: 0, max: 10)
                if isMin { range.min = value } else { range.max = value }
                if x { draft.xAxisRange = range.normalized } else { draft.yAxisRange = range.normalized }
            }
        )
    }

    private var expressionsEnabledBinding: Binding<Bool> {
        Binding(
            get: { draft.series.contains { $0.expressions != nil } },
            set: { on in
                for index in draft.series.indices {
                    if on {
                        draft.series[index].expressions = draft.series[index].expressions
                            ?? Array(repeating: "", count: draft.series[index].values.count)
                    } else {
                        draft.series[index].expressions = nil
                    }
                }
            }
        )
    }

    private var preview: some View {
        ChartPreviewCard(chart: draft)
            .frame(height: 255)
            .frame(maxWidth: .infinity)
    }

    private var dataEditor: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Data".uppercased())
                        .inkFont(9, weight: .semibold)
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                    Text("Rows become observations; each series becomes a line, bar, slice, box, or row of dots.")
                        .inkFont(10)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    addSeries()
                } label: {
                    Label("Add series", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button {
                    addRow()
                } label: {
                    Label("Add row", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            ScrollView(.horizontal, showsIndicators: true) {
                VStack(spacing: 5) {
                    tableHeader
                    ForEach(draft.labels.indices, id: \.self) { rowIndex in
                        tableRow(rowIndex)
                    }
                }
                .padding(.bottom, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text("Tip: empty cells count as 0. Pie, donut, and histogram charts use the first series. Box plots summarize each series; dot plots show every value.")
                .inkFont(9.5)
                .foregroundStyle(.tertiary)
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.7)
        )
    }

    private var tableHeader: some View {
        HStack(spacing: 7) {
            Text("Category")
                .inkFont(9.5, weight: .semibold)
                .foregroundStyle(.secondary)
                .frame(width: 150, alignment: .leading)

            ForEach(draft.series.indices, id: \.self) { index in
                HStack(spacing: 5) {
                    ColorPicker(
                        "",
                        selection: colorBinding(index),
                        supportsOpacity: false
                    )
                    .labelsHidden()
                    .frame(width: 18, height: 20)
                    .accessibilityLabel("Color for series \(index + 1)")

                    TextField("Series", text: seriesNameBinding(index))
                        .textFieldStyle(.plain)
                        .inkFont(10.5, weight: .medium)
                        .padding(.horizontal, 6)
                        .frame(width: 92, height: 24)
                        .background(fieldBackground)

                    Button {
                        removeSeries(index)
                    } label: {
                        Image(systemName: "minus.circle")
                            .inkFont(10)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .disabled(draft.series.count <= 1)
                    .help("Remove series")
                    .accessibilityLabel("Remove series \(index + 1)")
                }
                .frame(width: 145, alignment: .leading)
            }

            Spacer(minLength: 26)
        }
    }

    private func tableRow(_ rowIndex: Int) -> some View {
        HStack(spacing: 7) {
            TextField("Category", text: labelBinding(rowIndex))
                .textFieldStyle(.plain)
                .inkFont(11)
                .padding(.horizontal, 6)
                .frame(width: 150, height: 25)
                .background(fieldBackground)

            ForEach(draft.series.indices, id: \.self) { seriesIndex in
                VStack(spacing: 2) {
                    TextField(
                        "0",
                        value: valueBinding(seriesIndex: seriesIndex, rowIndex: rowIndex),
                        format: .number.precision(.fractionLength(0...3))
                    )
                    .textFieldStyle(.plain)
                    .inkFont(11, design: .monospaced)
                    .multilineTextAlignment(.trailing)
                    .padding(.horizontal, 6)
                    .frame(width: 145, height: 25)
                    .background(fieldBackground)

                    if draft.series.indices.contains(seriesIndex),
                       draft.series[seriesIndex].expressions != nil {
                        TextField("= expression", text: expressionBinding(
                            seriesIndex: seriesIndex,
                            rowIndex: rowIndex
                        ))
                        .textFieldStyle(.plain)
                        .inkFont(9.5, design: .monospaced)
                        .padding(.horizontal, 6)
                        .frame(width: 145, height: 20)
                        .background(fieldBackground)
                    }
                }
            }

            Button {
                removeRow(rowIndex)
            } label: {
                Image(systemName: "minus.circle")
                    .inkFont(10)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .disabled(draft.labels.count <= 1)
            .help("Remove row")
            .accessibilityLabel("Remove row \(rowIndex + 1)")
            .frame(width: 24)
        }
    }

    private var footer: some View {
        HStack {
            Label("Changes apply when you choose Apply", systemImage: "info.circle")
                .inkFont(10)
                .foregroundStyle(.secondary)

            Spacer()

            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)

            Button("Apply") {
                apply()
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private var fieldBackground: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(Color(nsColor: .textBackgroundColor).opacity(0.75))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(Color.primary.opacity(0.11), lineWidth: 0.7)
            )
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .inkFont(8.5, weight: .semibold)
            .tracking(0.7)
            .foregroundStyle(.secondary)
    }

    // MARK: Bindings

    private func labelBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: {
                guard draft.labels.indices.contains(index) else { return "" }
                return draft.labels[index]
            },
            set: { newValue in
                guard draft.labels.indices.contains(index) else { return }
                draft.labels[index] = newValue
            }
        )
    }

    private func seriesNameBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: {
                guard draft.series.indices.contains(index) else { return "" }
                return draft.series[index].name
            },
            set: { newValue in
                guard draft.series.indices.contains(index) else { return }
                draft.series[index].name = newValue
            }
        )
    }

    private func expressionBinding(seriesIndex: Int, rowIndex: Int) -> Binding<String> {
        Binding(
            get: {
                guard draft.series.indices.contains(seriesIndex),
                      let expressions = draft.series[seriesIndex].expressions,
                      expressions.indices.contains(rowIndex) else { return "" }
                return expressions[rowIndex]
            },
            set: { newValue in
                guard draft.series.indices.contains(seriesIndex) else { return }
                var expressions = draft.series[seriesIndex].expressions
                    ?? Array(repeating: "", count: draft.series[seriesIndex].values.count)
                while expressions.count < draft.series[seriesIndex].values.count {
                    expressions.append("")
                }
                if expressions.indices.contains(rowIndex) {
                    expressions[rowIndex] = newValue
                }
                draft.series[seriesIndex].expressions = expressions
            }
        )
    }

    private func valueBinding(seriesIndex: Int, rowIndex: Int) -> Binding<Double> {
        Binding(
            get: {
                guard draft.series.indices.contains(seriesIndex),
                      draft.series[seriesIndex].values.indices.contains(rowIndex) else { return 0 }
                return draft.series[seriesIndex].values[rowIndex]
            },
            set: { newValue in
                guard draft.series.indices.contains(seriesIndex),
                      draft.series[seriesIndex].values.indices.contains(rowIndex) else { return }
                draft.series[seriesIndex].values[rowIndex] = newValue.isFinite ? newValue : 0
            }
        )
    }

    private func colorBinding(_ index: Int) -> Binding<Color> {
        Binding(
            get: {
                guard draft.series.indices.contains(index) else {
                    return Color(hex: Theme.chartPalette[0])
                }
                return Theme.mappedColor(for: draft.series[index].colorHex)
            },
            set: { newColor in
                guard draft.series.indices.contains(index) else { return }
                if let hex = newColor.hexString {
                    draft.series[index].colorHex = hex
                }
            }
        )
    }

    // MARK: Mutation

    private func addRow() {
        if draft.labels.isEmpty {
            draft.labels = ["A", "B", "C", "D"]
            for index in draft.series.indices {
                draft.series[index].values = Array(repeating: 0, count: 4)
            }
            return
        }
        draft.labels.append("Category \(draft.labels.count + 1)")
        for index in draft.series.indices {
            draft.series[index].values.append(0)
        }
    }

    private func removeRow(_ index: Int) {
        guard draft.labels.count > 1, draft.labels.indices.contains(index) else { return }
        draft.labels.remove(at: index)
        for seriesIndex in draft.series.indices {
            if draft.series[seriesIndex].values.indices.contains(index) {
                draft.series[seriesIndex].values.remove(at: index)
            }
        }
    }

    private func addSeries() {
        if draft.labels.isEmpty {
            draft.labels = ["A", "B", "C", "D"]
        }
        let color = Theme.chartPalette[draft.series.count % Theme.chartPalette.count]
        draft.series.append(
            ChartSeries(
                name: "Series \(draft.series.count + 1)",
                values: Array(repeating: 0, count: draft.labels.count),
                colorHex: color
            )
        )
    }

    private func removeSeries(_ index: Int) {
        guard draft.series.count > 1, draft.series.indices.contains(index) else { return }
        draft.series.remove(at: index)
    }

    private func apply() {
        for index in draft.labels.indices {
            let trimmed = draft.labels[index].trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                draft.labels[index] = "Category \(index + 1)"
            } else {
                draft.labels[index] = trimmed
            }
        }
        for index in draft.series.indices {
            let trimmed = draft.series[index].name.trimmingCharacters(in: .whitespacesAndNewlines)
            draft.series[index].name = trimmed.isEmpty ? "Series \(index + 1)" : trimmed
            if draft.series[index].colorHex.trimmingCharacters(in: .whitespaces).isEmpty {
                draft.series[index].colorHex = Theme.chartPalette[index % Theme.chartPalette.count]
            }
        }
        draft.normalize()
        onSave(draft)
        dismiss()
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

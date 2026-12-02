import Charts
import InkdownCore
import SwiftUI

struct ChartPlotView: View {
    let chart: ChartData
    @State private var data: ChartData

    init(chart: ChartData) {
        self.chart = chart
        _data = State(initialValue: Self.prepared(chart))
    }

    private static func prepared(_ chart: ChartData) -> ChartData {
        var copy = chart
        copy.series = copy.evaluatedSeries()
        copy.normalize()
        return copy
    }

    private var hasContent: Bool {
        !data.labels.isEmpty && data.series.contains { !$0.values.isEmpty }
    }

    private var primarySeries: [ChartSeries] {
        let secondary = Set(data.secondarySeriesIDs ?? [])
        return data.series.filter { !secondary.contains($0.id) }
    }

    private var secondarySeries: [ChartSeries] {
        let secondary = Set(data.secondarySeriesIDs ?? [])
        return data.series.filter { secondary.contains($0.id) }
    }

    var body: some View {
        ZStack {
            if hasContent {
                if data.kind == .boxPlot {
                    BoxPlotView(chart: data)
                        .padding(.top, 4)
                } else {
                    ZStack {
                        chartView
                        if data.kind.supportsSecondarySeries, !secondarySeries.isEmpty {
                            secondaryChart
                        }
                    }
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.system(size: 19, weight: .light))
                    Text("Add some values to draw this chart")
                        .font(.system(size: 11))
                }
                .foregroundStyle(Theme.secondaryInk.opacity(0.7))
            }
        }
        .onChange(of: chart) { _, newValue in
            data = Self.prepared(newValue)
        }
    }

    private var chartView: some View {
        Group {
            if data.usesLogarithmicY, let domain = logarithmicYDomain {
                scaledX(baseChart.chartYScale(domain: domain, type: .log))
            } else if let range = data.yAxisRange {
                scaledX(baseChart.chartYScale(domain: range.min...range.max))
            } else {
                scaledX(baseChart)
            }
        }
    }

    /// A log axis cannot show zero or negative bounds. Use the positive data
    /// range when a custom range starts at or below zero instead of stretching
    /// the axis down to 1e-9, which made every point look flat.
    private var logarithmicYDomain: ClosedRange<Double>? {
        let positiveValues = data.series.flatMap(\.values).filter { $0.isFinite && $0 > 0 }
        let range = data.yAxisRange
        let upper = range?.max ?? positiveValues.max()
        guard let upper, upper.isFinite, upper > 0 else { return nil }

        var lower = range?.min ?? positiveValues.min() ?? upper / 1000
        if !lower.isFinite || lower <= 0 {
            lower = positiveValues.min() ?? upper / 1000
        }
        if !lower.isFinite || lower <= 0 { lower = upper / 1000 }
        guard lower < upper else { return nil }
        return lower...upper
    }

    @ViewBuilder
    private func scaledX<Content: View>(_ content: Content) -> some View {
        if data.kind == .histogram, let range = data.xAxisRange {
            content.chartXScale(domain: range.min...range.max)
        } else if data.usesLogarithmicX,
                  data.kind.supportsLogarithmicX,
                  data.kind == .histogram {
            content.chartXScale(type: .log)
        } else {
            content
        }
    }

    private var secondaryChart: some View {
        Chart {
            ForEach(Array(secondarySeries.enumerated()), id: \.element.id) { seriesIndex, series in
                ForEach(Array(zip(data.labels.indices, series.values)), id: \.0) { index, value in
                    LineMark(
                        x: .value("Category", data.labels[index]),
                        y: .value("Value", value),
                        series: .value("Series", series.id.uuidString)
                    )
                    .foregroundStyle(color(for: primarySeries.count + seriesIndex, override: series.colorHex))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                    PointMark(
                        x: .value("Category", data.labels[index]),
                        y: .value("Value", value)
                    )
                    .foregroundStyle(color(for: primarySeries.count + seriesIndex, override: series.colorHex))
                    .symbolSize(22)
                }
            }
        }
        .chartLegend(.hidden)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .trailing) {
                AxisGridLine().foregroundStyle(.clear)
                AxisTick(length: 3)
                    .foregroundStyle(Theme.hairline)
                AxisValueLabel()
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.secondaryInk)
            }
        }
        .chartYScale(domain: secondaryDomain)
        .chartPlotStyle { plotArea in
            plotArea.padding(.top, 4)
        }
        .allowsHitTesting(false)
    }

    private var secondaryDomain: ClosedRange<Double> {
        let values = secondarySeries.flatMap(\.values).filter(\.isFinite)
        guard let minimum = values.min(), let maximum = values.max() else { return 0...1 }
        if maximum - minimum < 1e-9 { return (minimum - 1)...(maximum + 1) }
        let padding = (maximum - minimum) * 0.08
        return (minimum - padding)...(maximum + padding)
    }

    private var baseChart: some View {
        Chart {
            marks
        }
        .chartLegend(.hidden)
        .chartXAxisLabel(data.xAxisLabel ?? "")
        .chartYAxisLabel(data.yAxisLabel ?? "")
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: min(8, max(2, data.labels.count)))) {
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                    .foregroundStyle(Theme.hairline)
                AxisTick(length: 3)
                    .foregroundStyle(Theme.hairline)
                AxisValueLabel()
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.secondaryInk)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) {
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                    .foregroundStyle(Theme.hairline)
                AxisTick(length: 3)
                    .foregroundStyle(Theme.hairline)
                AxisValueLabel()
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.secondaryInk)
            }
        }
        .chartPlotStyle { plotArea in
            plotArea.padding(.top, 4)
        }
    }

    @ChartContentBuilder
    private var marks: some ChartContent {
        switch data.kind {
        case .pie, .donut:
            pieMarks
        case .stackedBar:
            stackedBarMarks
        case .stackedArea:
            stackedAreaMarks
        case .area:
            areaMarks
        case .bar:
            groupedBarMarks
        case .horizontalBar:
            horizontalBarMarks
        case .scatter:
            scatterMarks
        case .histogram:
            histogramMarks
        case .dotPlot:
            dotPlotMarks
        case .boxPlot:
            // Drawn by BoxPlotView; this keeps the ChartContent switch exhaustive.
            PointMark(x: .value("Unused", 0), y: .value("Unused", 0))
                .opacity(0)
        case .line, .smoothLine, .stepLine:
            lineMarks
        }
        if data.kind.supportsTrendLine {
            trendMarks
        }
        if data.kind.supportsErrorBars {
            errorBarMarks
        }
        annotationMarks
    }

    @ChartContentBuilder
    private var trendMarks: some ChartContent {
        if let trend = data.trendLine {
            let values = data.trendValues(for: trend)
            ForEach(Array(zip(data.labels.indices, values)), id: \.0) { index, value in
                LineMark(
                    x: .value("Category", data.labels[index]),
                    y: .value("Trend", value),
                    series: .value("Series", "trend")
                )
                .foregroundStyle(Theme.secondaryInk.opacity(0.7))
                .lineStyle(StrokeStyle(lineWidth: 1.4, dash: [5, 4]))
                .interpolationMethod(.linear)
            }
        }
    }

    private struct ErrorBarMarkData: Identifiable {
        let id: String
        let label: String
        let value: Double
        let lower: Double
        let upper: Double
        let colorHex: String
        let horizontal: Bool
    }

    private var errorBarData: [ErrorBarMarkData] {
        var output: [ErrorBarMarkData] = []
        for bar in data.errorBars ?? [] {
            guard let series = primarySeries.first(where: { $0.id == bar.seriesID }) else { continue }
            for index in data.labels.indices where series.values.indices.contains(index) {
                let value = series.values[index]
                output.append(ErrorBarMarkData(
                    id: "\(bar.seriesID.uuidString)-\(index)",
                    label: data.labels[index],
                    value: value,
                    lower: value - bar.lowerValue(at: index),
                    upper: value + bar.upperValue(at: index),
                    colorHex: series.colorHex,
                    horizontal: data.kind == .horizontalBar
                ))
            }
        }
        return output
    }

    @ChartContentBuilder
    private var errorBarMarks: some ChartContent {
        ForEach(errorBarData) { bar in
            if bar.horizontal {
                RuleMark(
                    xStart: .value("Lower", bar.lower),
                    xEnd: .value("Upper", bar.upper),
                    y: .value("Category", bar.label)
                )
                .foregroundStyle(Theme.mappedColor(for: bar.colorHex))
                .lineStyle(StrokeStyle(lineWidth: 1.2))
            } else {
                RuleMark(
                    x: .value("Category", bar.label),
                    yStart: .value("Lower", bar.lower),
                    yEnd: .value("Upper", bar.upper)
                )
                .foregroundStyle(Theme.mappedColor(for: bar.colorHex))
                .lineStyle(StrokeStyle(lineWidth: 1.2))
            }
        }
    }

    @ChartContentBuilder
    private var annotationMarks: some ChartContent {
        ForEach(data.annotations ?? []) { annotation in
            if data.series.indices.contains(annotation.seriesIndex),
               data.labels.indices.contains(annotation.pointIndex) {
                let series = data.series[annotation.seriesIndex]
                if series.values.indices.contains(annotation.pointIndex) {
                    PointMark(
                        x: .value("Category", data.labels[annotation.pointIndex]),
                        y: .value("Value", series.values[annotation.pointIndex])
                    )
                    .opacity(0.001)
                    .annotation(position: .top, spacing: 1) {
                        Text(annotation.text)
                            .font(.system(size: 8.5))
                            .foregroundStyle(Theme.secondaryInk)
                    }
                }
            }
        }
    }

    @ChartContentBuilder
    private var lineMarks: some ChartContent {
        ForEach(Array(primarySeries.enumerated()), id: \.element.id) { seriesIndex, series in
            ForEach(Array(zip(data.labels.indices, series.values)), id: \.0) { index, value in
                LineMark(
                    x: .value("Category", data.labels[index]),
                    y: .value("Value", value),
                    series: .value("Series", series.id.uuidString)
                )
                .foregroundStyle(color(for: seriesIndex, override: series.colorHex))
                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                .interpolationMethod(interpolation)
            }

            if data.kind != .stepLine {
                ForEach(Array(zip(data.labels.indices, series.values)), id: \.0) { index, value in
                    PointMark(
                        x: .value("Category", data.labels[index]),
                        y: .value("Value", value)
                    )
                    .foregroundStyle(color(for: seriesIndex, override: series.colorHex))
                    .symbolSize(28)
                }
            }
        }
    }

    @ChartContentBuilder
    private var areaMarks: some ChartContent {
        ForEach(Array(primarySeries.enumerated()), id: \.element.id) { seriesIndex, series in
            let ink = color(for: seriesIndex, override: series.colorHex)
            ForEach(Array(zip(data.labels.indices, series.values)), id: \.0) { index, value in
                AreaMark(
                    x: .value("Category", data.labels[index]),
                    yStart: .value("Start", 0),
                    yEnd: .value("End", value),
                    series: .value("Series", series.id.uuidString)
                )
                .foregroundStyle(ink.opacity(0.14))
                LineMark(
                    x: .value("Category", data.labels[index]),
                    y: .value("Value", value),
                    series: .value("Series", series.id.uuidString)
                )
                .foregroundStyle(ink)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
    }

    @ChartContentBuilder
    private var stackedAreaMarks: some ChartContent {
        ForEach(stackedSegments) { segment in
            AreaMark(
                x: .value("Category", segment.label),
                yStart: .value("Start", segment.lower),
                yEnd: .value("End", segment.upper),
                series: .value("Series", segment.seriesKey)
            )
            .foregroundStyle(color(for: segment.seriesIndex, override: segment.colorHex).opacity(0.35))
        }
    }

    @ChartContentBuilder
    private var groupedBarMarks: some ChartContent {
        ForEach(Array(primarySeries.enumerated()), id: \.element.id) { seriesIndex, series in
            ForEach(Array(zip(data.labels.indices, series.values)), id: \.0) { index, value in
                BarMark(
                    x: .value("Category", data.labels[index]),
                    y: .value("Value", value)
                )
                .foregroundStyle(color(for: seriesIndex, override: series.colorHex))
                .position(by: .value("Series", series.id.uuidString))
            }
        }
    }

    @ChartContentBuilder
    private var horizontalBarMarks: some ChartContent {
        ForEach(Array(primarySeries.enumerated()), id: \.element.id) { seriesIndex, series in
            ForEach(Array(zip(data.labels.indices, series.values)), id: \.0) { index, value in
                BarMark(
                    x: .value("Value", value),
                    y: .value("Category", data.labels[index])
                )
                .foregroundStyle(color(for: seriesIndex, override: series.colorHex))
                .position(by: .value("Series", series.id.uuidString))
            }
        }
    }

    @ChartContentBuilder
    private var stackedBarMarks: some ChartContent {
        ForEach(stackedSegments) { segment in
            BarMark(
                x: .value("Category", segment.label),
                yStart: .value("Start", segment.lower),
                yEnd: .value("End", segment.upper)
            )
            .foregroundStyle(color(for: segment.seriesIndex, override: segment.colorHex))
        }
    }

    @ChartContentBuilder
    private var scatterMarks: some ChartContent {
        ForEach(Array(primarySeries.enumerated()), id: \.element.id) { seriesIndex, series in
            ForEach(Array(zip(data.labels.indices, series.values)), id: \.0) { index, value in
                PointMark(
                    x: .value("Category", data.labels[index]),
                    y: .value("Value", value)
                )
                .foregroundStyle(color(for: seriesIndex, override: series.colorHex))
                .symbolSize(46)
            }
        }
    }

    @ChartContentBuilder
    private var histogramMarks: some ChartContent {
        ForEach(histogramBins) { bin in
            BarMark(
                xStart: .value("Value", bin.lower),
                xEnd: .value("Value", bin.upper),
                y: .value("Count", bin.count)
            )
            .foregroundStyle(bin.color)
        }
    }

    @ChartContentBuilder
    private var dotPlotMarks: some ChartContent {
        ForEach(Array(primarySeries.enumerated()), id: \.element.id) { seriesIndex, series in
            ForEach(Array(series.values.enumerated()), id: \.offset) { _, value in
                PointMark(
                    x: .value("Value", value),
                    y: .value("Series", series.name)
                )
                .foregroundStyle(color(for: seriesIndex, override: series.colorHex))
                .symbolSize(42)
            }
        }
    }

    @ChartContentBuilder
    private var pieMarks: some ChartContent {
        let series = primarySeries.first
        let values = series?.values ?? []
        ForEach(Array(zip(data.labels.indices, values)), id: \.0) { index, value in
            SectorMark(
                angle: .value("Value", max(0, value)),
                innerRadius: .ratio(data.kind == .donut ? 0.6 : 0),
                angularInset: data.kind == .donut ? 1.4 : 0.8
            )
            .foregroundStyle(pieColor(index))
            .cornerRadius(2)
        }
    }

    // MARK: Histogram

    private struct HistogramBin: Identifiable {
        let id: Int
        let lower: Double
        let upper: Double
        let count: Int
        let color: Color
    }

    /// Bins the first series into roughly sqrt(n) buckets across its range.
    private var histogramBins: [HistogramBin] {
        let series = primarySeries.first
        let values = (series?.values ?? []).filter(\.isFinite)
        guard let minimum = values.min(), let maximum = values.max() else { return [] }
        let color = series.map { self.color(for: 0, override: $0.colorHex) }
            ?? Color(hex: Theme.chartPalette[0])
        let binCount = max(4, min(12, Int(ceil(sqrt(Double(values.count))))))
        var lower = minimum
        var upper = maximum
        if upper - lower < 0.0001 {
            lower -= 0.5
            upper += 0.5
        }
        let width = (upper - lower) / Double(binCount)
        var counts = Array(repeating: 0, count: binCount)
        for value in values {
            let index = min(binCount - 1, max(0, Int((value - lower) / width)))
            counts[index] += 1
        }
        return (0..<binCount).map { index in
            HistogramBin(
                id: index,
                lower: lower + Double(index) * width,
                upper: lower + Double(index + 1) * width,
                count: counts[index],
                color: color
            )
        }
    }

    // MARK: Helpers

    private var interpolation: InterpolationMethod {
        switch data.kind {
        case .smoothLine: .catmullRom
        case .stepLine: .stepEnd
        default: .linear
        }
    }

    private func color(for index: Int, override: String) -> Color {
        Theme.seriesColor(override, index: index)
    }

    private func pieColor(_ index: Int) -> Color {
        Color(hex: Theme.chartPalette[index % Theme.chartPalette.count])
    }

    private struct StackSegment: Identifiable {
        let id: String
        let label: String
        let seriesName: String
        let seriesKey: String
        let seriesIndex: Int
        let colorHex: String
        let lower: Double
        let upper: Double
    }

    private var stackedSegments: [StackSegment] {
        var segments: [StackSegment] = []
        for labelIndex in data.labels.indices {
            var positive = 0.0
            var negative = 0.0
            for (seriesIndex, series) in primarySeries.enumerated() {
                guard labelIndex < series.values.count else { continue }
                let value = series.values[labelIndex]
                let lower: Double
                let upper: Double
                if value >= 0 {
                    lower = positive
                    upper = positive + value
                    positive = upper
                } else {
                    lower = negative
                    upper = negative + value
                    negative = upper
                }
                segments.append(StackSegment(
                    id: "\(labelIndex)-\(seriesIndex)",
                    label: data.labels[labelIndex],
                    seriesName: series.name,
                    seriesKey: series.id.uuidString,
                    seriesIndex: seriesIndex,
                    colorHex: series.colorHex,
                    lower: lower,
                    upper: upper
                ))
            }
        }
        return segments
    }
}

/// A horizontally oriented five-number summary for each series.
private struct BoxPlotView: View {
    let chart: ChartData

    private struct Summary: Identifiable {
        let id: String
        let name: String
        let minimum: Double
        let lowerQuartile: Double
        let median: Double
        let upperQuartile: Double
        let maximum: Double
        let color: Color
    }

    private var summaries: [Summary] {
        chart.series.enumerated().compactMap { index, series in
            let values = series.values.filter { $0.isFinite }.sorted()
            guard !values.isEmpty else { return nil }
            let trimmed = series.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return Summary(
                id: series.id.uuidString,
                name: trimmed.isEmpty ? "Series \(index + 1)" : trimmed,
                minimum: values[0],
                lowerQuartile: quantile(values, 0.25),
                median: quantile(values, 0.5),
                upperQuartile: quantile(values, 0.75),
                maximum: values[values.count - 1],
                color: Theme.seriesColor(series.colorHex, index: index)
            )
        }
    }

    var body: some View {
        Canvas { context, size in
            draw(in: &context, size: size)
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        guard !summaries.isEmpty, size.width > 80, size.height > 60 else { return }
        let leftInset: CGFloat = 74
        let rightInset: CGFloat = 14
        let topInset: CGFloat = 10
        let bottomInset: CGFloat = 26

        var lower = summaries.map(\.minimum).min() ?? 0
        var upper = summaries.map(\.maximum).max() ?? 1
        if upper - lower < 0.0001 {
            lower -= 0.5
            upper += 0.5
        }
        let rangePadding = (upper - lower) * 0.06
        lower -= rangePadding
        upper += rangePadding

        func x(_ value: Double) -> CGFloat {
            let fraction = (value - lower) / (upper - lower)
            return leftInset + CGFloat(fraction) * (size.width - leftInset - rightInset)
        }

        let plotBottom = size.height - bottomInset
        let rowHeight = max(24, (plotBottom - topInset) / CGFloat(summaries.count))

        for step in 0...4 {
            let value = lower + (upper - lower) * Double(step) / 4
            let position = x(value)
            var line = Path()
            line.move(to: CGPoint(x: position, y: topInset))
            line.addLine(to: CGPoint(x: position, y: plotBottom))
            context.stroke(
                line,
                with: .color(Theme.hairline),
                style: StrokeStyle(lineWidth: 0.5, dash: [2, 3])
            )
            context.draw(
                Text(format(value)).font(.system(size: 9)),
                at: CGPoint(x: position, y: plotBottom + 13)
            )
        }

        for (index, summary) in summaries.enumerated() {
            let centerY = topInset + rowHeight * (CGFloat(index) + 0.5)
            let boxHeight = min(22, rowHeight * 0.55)
            let box = CGRect(
                x: x(summary.lowerQuartile),
                y: centerY - boxHeight / 2,
                width: max(2, x(summary.upperQuartile) - x(summary.lowerQuartile)),
                height: boxHeight
            )

            var whisker = Path()
            whisker.move(to: CGPoint(x: x(summary.minimum), y: centerY))
            whisker.addLine(to: CGPoint(x: x(summary.maximum), y: centerY))
            context.stroke(whisker, with: .color(summary.color.opacity(0.85)), lineWidth: 1.4)

            for value in [summary.minimum, summary.maximum] {
                var cap = Path()
                cap.move(to: CGPoint(x: x(value), y: centerY - 5))
                cap.addLine(to: CGPoint(x: x(value), y: centerY + 5))
                context.stroke(cap, with: .color(summary.color.opacity(0.85)), lineWidth: 1.4)
            }

            let boxPath = Path(roundedRect: box, cornerRadius: 2)
            context.fill(boxPath, with: .color(summary.color.opacity(0.16)))
            context.stroke(boxPath, with: .color(summary.color), lineWidth: 1.3)

            var median = Path()
            median.move(to: CGPoint(x: x(summary.median), y: box.minY))
            median.addLine(to: CGPoint(x: x(summary.median), y: box.maxY))
            context.stroke(median, with: .color(summary.color), lineWidth: 2.2)

            let label = summary.name.count > 13
                ? String(summary.name.prefix(12)) + "…"
                : summary.name
            context.draw(
                Text(label).font(.system(size: 9)),
                at: CGPoint(x: leftInset - 8, y: centerY),
                anchor: .trailing
            )
        }
    }

    private func quantile(_ sorted: [Double], _ percentile: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        guard sorted.count > 1 else { return sorted[0] }
        let position = percentile * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = Int(position.rounded(.up))
        if lower == upper {
            return sorted[min(max(lower, 0), sorted.count - 1)]
        }
        let fraction = position - Double(lower)
        return sorted[lower] * (1 - fraction) + sorted[upper] * fraction
    }

    private func format(_ value: Double) -> String {
        if abs(value) >= 100 || value.rounded() == value {
            return String(format: "%.0f", value)
        }
        return String(format: "%.1f", value)
    }
}

struct ChartLegendView: View {
    let chart: ChartData

    private var entries: [(id: String, title: String, color: Color)] {
        var normalized = chart
        normalized.normalize()
        if normalized.kind == .pie || normalized.kind == .donut {
            return normalized.labels.enumerated().map { index, label in
                (
                    "label-\(index)",
                    label.isEmpty ? "Item \(index + 1)" : label,
                    Color(hex: Theme.chartPalette[index % Theme.chartPalette.count])
                )
            }
        }
        return normalized.series.enumerated().map { index, series in
            (
                series.id.uuidString,
                series.name,
                Theme.seriesColor(series.colorHex, index: index)
            )
        }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(entries, id: \.id) { entry in
                    HStack(spacing: 5) {
                        Circle()
                            .fill(entry.color)
                            .frame(width: 6, height: 6)
                        Text(entry.title)
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.secondaryInk)
                            .lineLimit(1)
                    }
                }
            }
        }
        .frame(height: 14)
    }
}

struct ChartPreviewCard: View {
    let chart: ChartData
    var compact = false
    var onEdit: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 9) {
            HStack(spacing: 7) {
                Image(systemName: "chart.xyaxis.line")
                    .font(.system(size: compact ? 9 : 10, weight: .medium))
                    .foregroundStyle(Theme.secondaryInk.opacity(0.7))
                Text(chart.title.isEmpty ? "Untitled chart" : chart.title)
                    .font(.system(size: compact ? 11 : 13, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(chart.kind.displayName.uppercased())
                    .font(.system(size: 8, weight: .semibold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(Theme.secondaryInk.opacity(0.62))
                if let onEdit {
                    Button(action: onEdit) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(Theme.accent.opacity(0.09)))
                    }
                    .buttonStyle(.plain)
                    .help("Edit chart data")
                }
            }
            ChartPlotView(chart: chart)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if chart.showLegend {
                ChartLegendView(chart: chart)
            }
        }
        .padding(compact ? 10 : 14)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Theme.chartSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Theme.hairline.opacity(0.85), lineWidth: 0.8)
        )
    }
}

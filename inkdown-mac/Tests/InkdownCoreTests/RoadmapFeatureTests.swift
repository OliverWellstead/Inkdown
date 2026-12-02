import Foundation
import Testing
@testable import InkdownCore

@Suite("Roadmap markdown compatibility")
struct RoadmapMarkdownTests {
    @Test func parsesNestedListsCalloutsFootnotesAndFrontmatter() {
        let blocks = MarkdownParser.parse("""
        ---
        tags: [maths, notes]
        status: draft
        ---

        - parent
            - child
                - grandchild

        > [!note] Remember
        > A callout body.

        [^1]: A footnote body.
        """)

        guard case .frontmatter(let values) = blocks.first else {
            Issue.record("Expected frontmatter")
            return
        }
        #expect(values["status"] == "draft")

        guard case .bulletList(let items)? = blocks.dropFirst().first else {
            Issue.record("Expected nested list")
            return
        }
        #expect(items.map(\.level) == [0, 2, 4])

        #expect(blocks.contains { if case .callout = $0 { true } else { false } })
        #expect(blocks.contains { if case .footnote = $0 { true } else { false } })
    }

    @Test func extractsTagsAndWikiLinks() {
        let source = "A #maths note linking [[Pythagoras|the theorem]] and [[Vectors]]."
        #expect(MarkdownParser.extractTags(from: source) == ["maths"])
        #expect(MarkdownParser.wikiLinks(in: source) == ["Pythagoras", "Vectors"])
    }

    @Test func exportEmbedsRenderedCanvasVisualsOffline() {
        var document = CanvasDocument.blank()
        let drawing = CanvasItem(
            x: 24,
            y: 240,
            width: 120,
            height: 60,
            kind: .drawing(DrawingData(
                tool: .line,
                start: Vec2(24, 240),
                end: Vec2(144, 300)
            ))
        )
        document.items.append(drawing)
        let html = DocumentExport.html(
            document,
            visuals: [drawing.id: Data([0x01, 0x02, 0x03])]
        )
        #expect(html.contains("data:image/png;base64,AQID"))
        #expect(!html.contains("cdn.jsdelivr"))
        #expect(!html.contains("MathJax"))
    }

    @Test func exportAnchorsLocalImagesToTheNotesFolder() {
        let document = CanvasDocument(title: "Images")
        let base = URL(fileURLWithPath: "/tmp/InkdownNotes", isDirectory: true)
        let html = DocumentExport.html(document, imageBaseURL: base)
        #expect(html.contains("<base href=\"file:///tmp/InkdownNotes/\">"))
        #expect(!DocumentExport.html(document).contains("<base href="))
    }

    @Test func ignoresHashtagsInsideCodeAndDisplayMath() {
        let source = """
        A real #actual here.
        `#inline-code`
        ```swift
        let colour = "#fenced-code"
        ```
        $$
        #display-math
        $$
        A real #reference here.
        """
        let tags = MarkdownParser.extractTags(from: source)
        #expect(tags.contains("actual"))
        #expect(tags.contains("reference"))
        #expect(!tags.contains("inline-code"))
        #expect(!tags.contains("fenced-code"))
        #expect(!tags.contains("display-math"))
    }

    @Test func allPlainInlineCallersShareOneGrammar() {
        let cases: [(String, String)] = [
            ("**Bold** and *italic*", "Bold and italic"),
            ("[[Pythagoras|the theorem]]", "the theorem"),
            ("[[Vectors#Dot product]]", "Vectors › Dot product"),
            ("A [link](https://example.com) and ![alt](pic.png)", "A link and alt"),
            ("`code` and $x^2$", "code and x^2"),
            ("$$a^2 + b^2$$", "a^2 + b^2"),
            ("<span>Hello</span> &amp; goodbye", "Hello & goodbye"),
            ("\\*literal\\*", "*literal*"),
            ("~~old~~ ==mark==", "old mark"),
        ]
        for (source, expected) in cases {
            #expect(MarkdownSyntax.plainInline(source) == expected, "shared: \(source)")
            #expect(MarkdownParser.plainInline(source) == expected, "parser: \(source)")
        }
    }

    @Test func togglesTheRequestedTaskOnly() {
        let source = "- [ ] one\n- [x] two\n- [ ] three"
        #expect(MarkdownParser.togglingTask(in: source, taskIndex: 0)?.contains("- [x] one") == true)
        let toggled = MarkdownParser.togglingTask(in: source, taskIndex: 1)
        #expect(toggled?.contains("- [ ] two") == true)
        #expect(MarkdownParser.togglingTask(in: source, taskIndex: 9) == nil)

        let withCode = "```\n- [ ] example\n```\n- [ ] real"
        let toggledCode = MarkdownParser.togglingTask(in: withCode, taskIndex: 0)
        #expect(toggledCode?.contains("- [ ] example") == true)
        #expect(toggledCode?.contains("- [x] real") == true)
    }

    @Test func htmlExportContainsStructureAndEscapesHTML() {
        var document = CanvasDocument.blank()
        document.title = "Fields & Forms"
        document.items[0].kind = .paragraph(ParagraphData(markdown: """
        # Heading

        Text with **bold** and [[Another Note]].

        | A | B |
        | --- | --- |
        | <script> | 2 |
        """))
        let html = DocumentExport.html(document)
        #expect(html.contains("<h1 id=\"heading\">Heading</h1>"))
        #expect(html.contains("<strong>bold</strong>"))
        #expect(html.contains("&lt;script&gt;"))
        #expect(html.contains("<table>"))
        #expect(html.contains("Fields &amp; Forms"))
    }
}

@Suite("Standalone text boxes")
struct StandaloneTextBoxTests {
    @Test func roundTripsExportAndStayOutsideTheProseFlow() throws {
        var document = CanvasDocument.blank()
        document.title = "Annotations"
        let box = CanvasItem(
            x: 140,
            y: 260,
            width: 220,
            height: 82,
            kind: .textBox(TextBoxData(text: "Green side note", fontSize: 18))
        )
        document.items.append(box)

        let decoded = try JSONDecoder().decode(
            CanvasDocument.self,
            from: JSONEncoder().encode(document)
        )
        let restored = try #require(decoded.item(id: box.id))
        #expect(restored.textBox?.text == "Green side note")
        #expect(restored.textBox?.fontSize == 18)
        #expect(restored.paragraph == nil)
        #expect(decoded.paragraphs.contains { $0.id == box.id } == false)
        #expect(decoded.textBoxItems.count == 1)
        #expect(decoded.wordCount == 3)
        #expect(decoded.markdownExport().contains("Green side note"))
        #expect(DocumentExport.html(decoded).contains("class=\"textbox\""))
    }
}

@Suite("Roadmap note linking")
struct RoadmapNoteGraphTests {
    @Test func buildsNodesAndWikiEdges() {
        let first = CanvasDocument(title: "Vectors", items: [
            CanvasItem(x: 0, y: 0, width: 100, height: 40, kind: .paragraph(ParagraphData(markdown: "See [[Matrices]].")))
        ])
        let second = CanvasDocument(title: "Matrices", items: [
            CanvasItem(x: 0, y: 0, width: 100, height: 40, kind: .paragraph(ParagraphData(markdown: "Back to [[Vectors]].")))
        ])
        let graph = NoteGraph.build(from: [first, second])
        #expect(graph.nodes.count == 2)
        #expect(graph.edges.count == 2)
        #expect(graph.edges.allSatisfy { $0.kind == "wiki" })
    }

    @Test func groupsByTagsAndLinksFromTextBoxes() throws {
        let first = CanvasDocument(title: "Vectors", items: [
            CanvasItem(
                x: 0, y: 0, width: 220, height: 80,
                kind: .textBox(TextBoxData(text: "A #geometry note linking [[Matrices]]."))
            )
        ])
        let second = CanvasDocument(title: "Matrices", items: [
            CanvasItem(
                x: 0, y: 0, width: 220, height: 80,
                kind: .textBox(TextBoxData(text: "Back to [[Vectors]]."))
            )
        ])
        let graph = NoteGraph.build(from: [first, second])
        let vectors = try #require(graph.nodes.first { $0.title == "Vectors" })
        #expect(first.tags == ["geometry"])
        #expect(vectors.group == "geometry")
        #expect(graph.edges.count == 2)
    }

    @Test func indexesLabelledEquationsAcrossNotes() {
        let first = CanvasDocument(title: "Calculus", items: [
            CanvasItem(x: 0, y: 0, width: 100, height: 40, kind: .paragraph(ParagraphData(markdown: """
            $$
            \\int x^2 dx = \\frac{x^3}{3} \\label{eq:power}
            $$
            """)))
        ])
        let references = MathReferenceIndex.collect(from: [first])
        #expect(references.count == 1)
        #expect(references.first?.label == "eq:power")
        #expect(references.first?.noteTitle == "Calculus")

        let resolved = MathReferenceIndex.resolvingReferences(
            in: "Use \\ref{eq:power} here.",
            references: references
        )
        #expect(resolved.contains("Calculus"))
        #expect(resolved.contains("eq:power"))
    }
}

@Suite("Roadmap charts")
struct RoadmapChartTests {
    @Test func evaluatesExpressionRowsAndFitsTrends() {
        var chart = ChartData(
            labels: ["1", "2", "3"],
            series: [ChartSeries(
                name: "y",
                values: [0, 0, 0],
                colorHex: "#000000",
                expressions: ["x^2", "x^2 + 1", "x^2 + 2"]
            )]
        )
        chart.series = chart.evaluatedSeries(parameters: ["x": 2])
        #expect(chart.series[0].values == [4, 5, 6])

        var trendChart = ChartData(
            labels: ["1", "2", "3", "4"],
            series: [ChartSeries(name: "Data", values: [2, 4, 6, 8], colorHex: "#000000")]
        )
        let trend = ChartTrendLine(kind: .linear)
        let values = trendChart.trendValues(for: trend)
        #expect(values.count == 4)
        #expect(abs(values[0] - 2) < 0.0001)
        #expect(abs(values[3] - 8) < 0.0001)
        trendChart.trendLine = trend
        trendChart.normalize()
        #expect(trendChart.trendLine?.kind == .linear)
    }

    @Test func importsCSVAndBindsTables() throws {
        let csv = "Name,Alpha,Beta\nOne,1,2\nTwo,3,4\n"
        let table = try #require(ChartCSV.parse(csv))
        #expect(table.header == ["Name", "Alpha", "Beta"])
        let chart = try #require(ChartCSV.parseChart(csv))
        #expect(chart.labels == ["One", "Two"])
        #expect(chart.series.map(\.name) == ["Alpha", "Beta"])
        #expect(chart.series[1].values == [2, 4])

        let updated = ChartTableBinding.updating(chart, from: MarkdownTable(
            header: ["Name", "Alpha", "Beta"],
            rows: [["One", "5", "6"], ["Two", "7", "8"]]
        ))
        #expect(updated.series[0].values == [5, 7])
        #expect(updated.series[1].values == [6, 8])
    }

    @Test func importsBOMUTF16AndLatin1CSV() throws {
        let csv = "Label,Value\nA,1\nB,2\n"
        let utf8BOM = Data([0xEF, 0xBB, 0xBF]) + Data(csv.utf8)
        #expect(ChartCSV.decodeText(utf8BOM) == csv)

        let utf16 = try #require(csv.data(using: .utf16))
        #expect(ChartCSV.decodeText(utf16) == csv)

        let latin1 = try #require("Café,1\n".data(using: .isoLatin1))
        #expect(ChartCSV.decodeText(latin1)?.contains("Café") == true)

        let parsed = ChartCSV.parseChart("Label,Value\r\nA,1\r\nB,2")
        #expect(parsed?.labels == ["A", "B"])
        #expect(parsed?.series.first?.values == [1, 2])
    }

    @Test func metadataRoundTrips() throws {
        let id = UUID()
        var chart = ChartData(
            title: "Log",
            labels: ["A", "B"],
            series: [ChartSeries(name: "One", values: [1, 100], colorHex: "#000000")]
        )
        chart.logarithmicY = true
        chart.yAxisRange = ChartAxisRange(min: 1, max: 100)
        chart.xAxisLabel = "Category"
        chart.yAxisLabel = "Value"
        chart.errorBars = [ChartErrorBar(seriesID: chart.series[0].id, lower: [0.5, 1], upper: [1, 2])]
        chart.annotations = [ChartAnnotation(text: "Peak", seriesIndex: 0, pointIndex: 1)]
        chart.secondarySeriesIDs = [id]
        chart.trendLine = ChartTrendLine(kind: .exponential)

        let decoded = try JSONDecoder().decode(
            ChartData.self,
            from: JSONEncoder().encode(chart)
        )
        #expect(decoded.usesLogarithmicY)
        #expect(decoded.yAxisRange?.max == 100)
        #expect(decoded.errorBars?.first?.upperValue(at: 1) == 2)
        #expect(decoded.annotations?.first?.text == "Peak")
        #expect(decoded.trendLine?.kind == .exponential)
    }
}

@Suite("Roadmap mathematics")
struct RoadmapMathematicsTests {
    @Test func differentiatesAndIntegratesCommonFunctions() throws {
        let derivative = try SymbolicMath.differentiate("x^2").replacingOccurrences(of: " ", with: "")
        #expect(derivative == "2*x")
        #expect(try SymbolicMath.differentiate("sin(x)") == "cos(x)")
        let integral = try SymbolicMath.integrate("x^2").replacingOccurrences(of: " ", with: "")
        #expect(integral.contains("x^3"))
        #expect(try SymbolicMath.integrate("sin(x)").contains("cos(x)"))
    }

    @Test func refusesNonlinearIntegralsAndUnsupportedDerivatives() {
        #expect(throws: SymbolicMathError.self) {
            try SymbolicMath.integrate("sin(x^2)")
        }
        #expect(throws: SymbolicMathError.self) {
            try SymbolicMath.differentiate("tanh(x)")
        }
        #expect(throws: SymbolicMathError.self) {
            try SymbolicMath.differentiate("x > 0 ? x : -x")
        }
    }

    @Test func preservesNegativeErrorBarBounds() {
        var chart = ChartData(
            title: "Negative",
            labels: ["A", "B"],
            series: [ChartSeries(name: "S", values: [-5, -1], colorHex: "#000000")]
        )
        chart.errorBars = [ChartErrorBar(
            seriesID: chart.series[0].id,
            lower: [-6, -3],
            upper: [-1, 3]
        )]
        chart.normalize()
        #expect(chart.errorBars?.first?.lowerValue(at: 0) == -6)
        #expect(chart.errorBars?.first?.upperValue(at: 1) == 3)
    }

    @Test func solvesLinearSystemsAndRearrangesEquations() throws {
        let solution = LinearSystemSolver.solve(["2x + 3y = 8", "x - y = 1"])
        #expect(solution != nil)
        #expect(abs((solution?["x"] ?? 0) - 2.2) < 1e-8)
        #expect(abs((solution?["y"] ?? 0) - 1.2) < 1e-8)
        #expect(try SymbolicMath.rearrange("2x + 4 = 10", for: "x") == "x = 3")
    }

    @Test func findsRootsNumericallyAndConvertsUnits() {
        let roots = NumericalSolver.roots(of: "x^2 - 4", in: -5...5)
        #expect(roots.contains { abs($0 + 2) < 1e-5 })
        #expect(roots.contains { abs($0 - 2) < 1e-5 })
        let newton = NumericalSolver.newton(of: "x^2 - 2", startingAt: 1)
        #expect(newton.map { abs($0 - 2.0.squareRoot()) < 1e-8 } == true)

        let speed = UnitCatalog.parse("60 km/h")
        #expect(speed != nil)
        #expect(speed?.dimension == UnitDimension(length: 1, time: -1))
        let distance = UnitCatalog.parse("5 km")
        #expect(abs((distance?.converted(to: "m")?.value ?? 0) - 5000) < 1e-8)
        #expect(abs((distance?.converted(to: "km")?.value ?? 0) - 5) < 1e-8)
        let metres = UnitCatalog.parse("500 m")
        #expect(abs((metres?.converted(to: "km")?.value ?? 0) - 0.5) < 1e-8)
    }

    @Test func matrixAndGeometryOperationsWork() {
        let matrix = MathMatrix(rows: [[1, 2], [3, 4]])
        #expect(abs((matrix.determinant ?? 0) + 2) < 1e-8)
        #expect(matrix.inverse != nil)
        #expect(matrix * MathMatrix.identity(2) == matrix)

        let intersections = GeometrySolver.lineCircleIntersections(
            lineStart: Vec2(-5, 0),
            lineEnd: Vec2(5, 0),
            center: Vec2(0, 0),
            radius: 2
        )
        #expect(intersections.contains { abs($0.x + 2) < 1e-8 && abs($0.y) < 1e-8 })
        #expect(intersections.contains { abs($0.x - 2) < 1e-8 && abs($0.y) < 1e-8 })
    }
}

@Suite("Roadmap graph families")
struct RoadmapGraphTests {
    @Test func plotsImplicitParametricAndPolarCurves() {
        var graph = GraphData(
            functions: [],
            viewport: GraphViewport(xMin: -4, xMax: 4, yMin: -4, yMax: 4),
            implicitRelations: [ImplicitRelation(equation: "x^2 + y^2 = 4")],
            parametricCurves: [ParametricCurve(xExpression: "cos(t)", yExpression: "sin(t)")],
            polarCurves: [PolarCurve(expression: "1 + cos(x)")]
        )
        graph.normalize()
        let curves = GraphPlotter.curves(for: graph, sampleCount: 500)
        #expect(curves.count >= 3)
        #expect(curves.allSatisfy { !$0.points.isEmpty })
        if let relation = graph.implicitRelations?.first {
            #expect(GraphPlotter.implicitSegments(
                relation: relation,
                viewport: graph.viewport
            ).count > 0)
        }
    }

    @Test func persistsAnnotationsAndConstructions() throws {
        let a = GeometryPoint(name: "A", x: -1, y: 0)
        let b = GeometryPoint(name: "B", x: 1, y: 0)
        let construction = GeometryConstruction(
            title: "Base",
            points: [a, b],
            segments: [GeometrySegment(startID: a.id, endID: b.id)]
        )
        var graph = GraphData.starter()
        graph.annotations = [GraphAnnotation(text: "Origin", x: 0, y: 0)]
        graph.constructions = [construction]
        let decoded = try JSONDecoder().decode(GraphData.self, from: JSONEncoder().encode(graph))
        #expect(decoded.annotations?.first?.text == "Origin")
        #expect(decoded.constructions?.first?.segments.count == 1)
    }
}

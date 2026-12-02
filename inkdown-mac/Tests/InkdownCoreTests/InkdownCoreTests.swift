import Foundation
import Testing
@testable import InkdownCore

@Suite("Markdown")
struct MarkdownParserTests {
    @Test func parsesHeadingsParagraphsAndRules() {
        let blocks = MarkdownParser.parse("""
        # Title

        A paragraph with **bold** text.
        A second line.

        ---
        """)
        #expect(blocks.count == 3)
        #expect(blocks[0] == .heading(level: 1, text: "Title"))
        if case .paragraph(let text) = blocks[1] {
            #expect(text.contains("**bold**"))
            #expect(text.contains("second line"))
        } else {
            Issue.record("Expected paragraph")
        }
        #expect(blocks[2] == .rule)
    }

    @Test func parsesListsAndTasks() {
        let blocks = MarkdownParser.parse("""
        - [ ] first task
        - [x] second task
        - plain bullet

        1. one
        2. two
        """)
        #expect(blocks.count == 2)
        guard case .bulletList(let bullets) = blocks[0] else {
            Issue.record("Expected bullet list")
            return
        }
        #expect(bullets.count == 3)
        #expect(bullets[0].checked == false)
        #expect(bullets[1].checked == true)
        #expect(bullets[2].checked == nil)

        guard case .orderedList(let numbered) = blocks[1] else {
            Issue.record("Expected ordered list")
            return
        }
        #expect(numbered.map(\.text) == ["one", "two"])
    }

    @Test func parsesCodeMathTablesAndQuotes() {
        let blocks = MarkdownParser.parse("""
        ```swift
        let answer = 42
        ```

        $$
        e^{i\\pi} + 1 = 0
        $$

        | Name | Value |
        | --- | ---: |
        | alpha | 1 |
        | beta | 2 |

        > A quiet thought.
        """)
        #expect(blocks.count == 4)
        if case .code(let language, let content) = blocks[0] {
            #expect(language == "swift")
            #expect(content == "let answer = 42")
        } else {
            Issue.record("Expected code")
        }
        if case .math(let latex) = blocks[1] {
            #expect(latex.contains("e^{i\\pi} + 1 = 0"))
        } else {
            Issue.record("Expected math")
        }
        if case .table(let headers, _, let rows) = blocks[2] {
            #expect(headers == ["Name", "Value"])
            #expect(rows.count == 2)
            #expect(rows[1] == ["beta", "2"])
        } else {
            Issue.record("Expected table")
        }
        #expect(blocks[3] == .quote("A quiet thought."))
    }

    @Test func buildsTitlesWithoutMarkup() {
        #expect(MarkdownParser.titleCandidate(from: "# **Hello** `world`") == "Hello world")
        #expect(MarkdownParser.plainText("A [link](https://example.com) and $x^2$").contains("link"))
    }

    @Test func parsesInkdownImageReferences() {
        let blocks = MarkdownParser.parse("""
        Before the picture.
        [[diagram-1]]
        ![[diagram-2]]
        After the picture.
        """)
        #expect(blocks.count == 4)
        #expect(blocks[1] == .paragraph("[[diagram-1]]"))
        if case .embed(let embed) = blocks[2] {
            #expect(embed.target == "diagram-2")
            // Extensionless embeds are ambiguous; the renderer resolves them
            // to an image when a matching file exists and to a note card
            // otherwise.
            #expect(embed.kind == .note)
        } else {
            Issue.record("Expected embed")
        }
    }
}

@Suite("Canvas models")
struct CanvasModelTests {
    @Test func drawingHitTestingRespectsStroke() {
        let line = DrawingData(tool: .line, start: Vec2(10, 10), end: Vec2(110, 10), lineWidth: 4)
        #expect(line.hitTest(Vec2(60, 12), tolerance: 4))
        #expect(!line.hitTest(Vec2(60, 40), tolerance: 4))

        let pen = DrawingData(tool: .pen, points: [Vec2(0, 0), Vec2(30, 0)], lineWidth: 3)
        #expect(pen.hitTest(Vec2(15, 2), tolerance: 3))
        #expect(!pen.hitTest(Vec2(15, 30), tolerance: 3))
    }

    @Test func translationMovesEveryDrawingCoordinate() {
        let drawing = DrawingData(
            tool: .pen,
            points: [Vec2(1, 2), Vec2(3, 4)],
            start: Vec2(1, 2),
            end: Vec2(3, 4)
        )
        let moved = drawing.translated(by: Vec2(10, -5))
        #expect(moved.points == [Vec2(11, -3), Vec2(13, -1)])
        #expect(moved.start == Vec2(11, -3))
    }

    @Test func blankPageUsesTheA4Column() {
        #expect(PageMetrics.width == 794)
        #expect(PageMetrics.height > PageMetrics.width)
        let item = CanvasDocument.blank().items[0]
        #expect(item.x == PageMetrics.margin)
        #expect(item.width == PageMetrics.columnWidth)
        #expect(item.y >= PageMetrics.contentTop)
        #expect(item.paragraph?.markdown == "")
    }

    @Test func decodesParagraphsWithLegacyWidthKeys() throws {
        let json = """
        {"markdown":"kept","fontSize":18,"defaultX":96,"defaultWidth":602}
        """
        let paragraph = try JSONDecoder().decode(ParagraphData.self, from: Data(json.utf8))
        #expect(paragraph.markdown == "kept")
        #expect(paragraph.fontSize == 18)
    }

    @Test func supportsStatisticalChartKinds() {
        #expect(ChartKind.allCases.contains(.histogram))
        #expect(ChartKind.allCases.contains(.boxPlot))
        #expect(ChartKind.allCases.contains(.dotPlot))
        #expect(!ChartKind.histogram.usesMultipleSeries)
        #expect(ChartKind.boxPlot.usesMultipleSeries)
    }

    @Test func normalizesChartSeries() {
        var chart = ChartData(
            title: "Test",
            labels: ["A", "B"],
            series: [
                ChartSeries(name: "One", values: [1], colorHex: "#000000"),
                ChartSeries(name: "", values: [3, 4, 5], colorHex: "#FFFFFF"),
            ]
        )
        chart.normalize()
        #expect(chart.series[0].values == [1, 0])
        #expect(chart.series[1].values == [3, 4])
        #expect(chart.series[1].name == "Series 2")
    }

    @Test func imageItemsContributeToContentAndExport() {
        var document = CanvasDocument.blank()
        document.items.append(CanvasItem(
            x: 120,
            y: 300,
            width: 210,
            height: 140,
            kind: .image(ImageData(fileName: "diagram"))
        ))
        #expect(document.imageItems.count == 1)
        #expect(document.maxContentY >= 440)
        #expect(document.markdownExport().contains("![[diagram]]"))
    }

    @Test func derivesTitleAndExportsMarkdown() {
        var document = CanvasDocument.blank()
        document.items[0].kind = .paragraph(ParagraphData(markdown: "# Field Notes\n\nSome **words**."))
        #expect(document.suggestedTitle() == "Field Notes")
        #expect(document.wordCount == 4)
        #expect(document.markdownExport().contains("# Field Notes"))
    }
}

@Suite("Notes repository")
struct NotesRepositoryTests {
    @Test func savesLoadsAndRenamesDocuments() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let repository = NotesRepository(folderURL: folder)
        var document = CanvasDocument(title: "First Light", items: [
            CanvasItem(x: 10, y: 10, width: 200, height: 40, kind: .paragraph(ParagraphData(markdown: "hello"))),
        ])
        let firstURL = try repository.save(document, at: nil)
        #expect(FileManager.default.fileExists(atPath: firstURL.path))

        document.title = "Second Light"
        let renamedURL = try repository.save(document, at: firstURL)
        #expect(renamedURL != firstURL)
        #expect(!FileManager.default.fileExists(atPath: firstURL.path))

        let report = repository.loadAll()
        #expect(report.errors.isEmpty)
        #expect(report.documents.count == 1)
        #expect(report.documents[0].document.title == "Second Light")
        #expect(report.documents[0].document.items.count == 1)
    }

    @Test func storesImagesWithGeneratedNames() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-images-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let repository = NotesRepository(folderURL: folder)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let first = try repository.storeImage(Data([0x89, 0x50, 0x4E, 0x47]), date: date)
        let second = try repository.storeImage(Data([0x01]), date: date)

        #expect(first.hasPrefix("image-"))
        #expect(first != second)
        let url = repository.imagesURL
            .appendingPathComponent(first)
            .appendingPathExtension("png")
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(FileManager.default.fileExists(atPath: repository.imagesURL.path))
    }

    @Test func resolvesImageNamesWithAnExtension() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-images-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let repository = NotesRepository(folderURL: folder)
        try FileManager.default.createDirectory(at: repository.imagesURL, withIntermediateDirectories: true)
        let url = repository.imagesURL.appendingPathComponent("diagram.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: url)

        #expect(repository.imageURL(named: "diagram")?.lastPathComponent == "diagram.png")
        #expect(repository.imageURL(named: "diagram.png")?.lastPathComponent == "diagram.png")
    }

    @Test func uniqueFilenamesForDuplicateTitles() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let repository = NotesRepository(folderURL: folder)
        let first = CanvasDocument(title: "Same name")
        let second = CanvasDocument(title: "Same name")
        let firstURL = try repository.save(first, at: nil)
        let secondURL = try repository.save(second, at: nil)
        #expect(firstURL != secondURL)
        #expect(repository.loadAll().documents.count == 2)
    }

    @Test func savesLoadsAndMovesNotesBetweenFolders() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let repository = NotesRepository(folderURL: folder)
        let document = CanvasDocument(title: "Field Note")
        let originalURL = try repository.save(document, at: nil, folder: "Work/Projects")
        #expect(FileManager.default.fileExists(atPath: originalURL.path))
        #expect(repository.folderPath(for: originalURL) == "Work/Projects")
        #expect(repository.listFolders().contains("Work"))
        #expect(repository.listFolders().contains("Work/Projects"))

        let report = repository.loadAll()
        #expect(report.documents.count == 1)
        #expect(report.documents[0].folder == "Work/Projects")

        let movedURL = try repository.save(document, at: originalURL, folder: "Archive")
        #expect(!FileManager.default.fileExists(atPath: originalURL.path))
        #expect(repository.folderPath(for: movedURL) == "Archive")
        #expect(repository.loadAll().documents.first?.folder == "Archive")
    }

    @Test func movesFoldersAndPreservesTheirContents() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let repository = NotesRepository(folderURL: folder)
        let projects = try repository.createFolder(named: "Projects")
        let year = try repository.createFolder(named: "2026", in: projects)
        let archive = try repository.createFolder(named: "Archive")
        let document = CanvasDocument(title: "Nested note")
        let originalURL = try repository.save(document, at: nil, folder: year)

        let movedPath = try repository.moveFolder(projects, into: archive)
        #expect(movedPath == "Archive/Projects")
        #expect(!FileManager.default.fileExists(atPath: originalURL.path))
        #expect(repository.listFolders().contains("Archive/Projects/2026"))
        #expect(repository.loadAll().documents.first?.folder == "Archive/Projects/2026")

        var rejectedCycle = false
        do {
            _ = try repository.moveFolder(archive, into: "Archive/Projects/2026")
        } catch {
            rejectedCycle = true
        }
        #expect(rejectedCycle)
        #expect(repository.listFolders().contains("Archive/Projects/2026"))

        let secondProjects = try repository.createFolder(named: "Projects")
        let renamedPath = try repository.moveFolder(secondProjects, into: archive)
        #expect(renamedPath == "Archive/Projects 2")
        #expect(repository.listFolders().contains("Archive/Projects"))
        #expect(repository.listFolders().contains("Archive/Projects 2"))
    }

    @Test func createsFoldersAndSkipsTheImagesDirectory() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let repository = NotesRepository(folderURL: folder)
        let ideas = try repository.createFolder(named: "Ideas")
        let nested = try repository.createFolder(named: "2026", in: ideas)
        #expect(ideas == "Ideas")
        #expect(nested == "Ideas/2026")
        #expect(FileManager.default.fileExists(atPath: repository.folderURL(for: nested).path))
        #expect(repository.listFolders().contains("Ideas/2026"))
        #expect(!repository.listFolders().contains(NotesRepository.imagesFolderName))
    }
}

@Suite("Editable table")
struct MarkdownTableTests {
    @Test func parsesAndRoundTripsStandaloneTables() throws {
        let table = try #require(MarkdownTable.parse("""
        | A | B |
        | --- | --- |
        | 1 | 2 |
        | three | four |
        """))
        #expect(table.header == ["A", "B"])
        #expect(table.rows == [["1", "2"], ["three", "four"]])
        #expect(MarkdownTable.parse(table.markdown) == table)
    }

    @Test func escapesPipesAndSupportsStructuralEdits() throws {
        var table = MarkdownTable(header: ["Name", "Note"], rows: [["Ada", "x | y"]])
        let markdown = table.markdown
        #expect(markdown.contains("x \\| y"))
        #expect(MarkdownTable.parse(markdown)?.rows[0][1] == "x | y")

        table.addRow(after: 0)
        table.addColumn(after: 1)
        #expect(table.rows.count == 2)
        #expect(table.columnCount == 3)
        table.insertRow(at: 0)
        #expect(table.rows.count == 3)
        #expect(table.rows[0] == ["", "", ""])
        table.removeColumn(at: 2)
        #expect(table.columnCount == 2)
    }

    @Test func rejectsParagraphsThatMixProseAndTables() {
        #expect(MarkdownTable.parse("Before\n\n| A | B |\n| --- | --- |\n| 1 | 2 |") == nil)
        #expect(MarkdownTable.parse("| A | B |\n| --- | --- |\n| 1 | 2 |\n\nAfter") == nil)
    }

    @Test func pastesSpreadsheetBlocksAndGrowsTheTable() throws {
        var table = MarkdownTable(header: ["A", "B"], rows: [["1", "2"]])
        let grid = try #require(MarkdownTable.parseTSV("x\ty\nz\tw\n"))
        #expect(grid == [["x", "y"], ["z", "w"]])

        let didPaste = table.paste(grid, atRow: 0, column: 1)
        #expect(didPaste)
        #expect(table.header == ["A", "B", ""])
        #expect(table.rows == [["1", "x", "y"], ["", "z", "w"]])
        #expect(table.tsv == "A\tB\t\n1\tx\ty\n\tz\tw")
        #expect(MarkdownTable.parse(table.markdown) == table)

        let pastedNothing = table.paste([], atRow: 0, column: 0)
        #expect(!pastedNothing)
    }

    @Test func parsesClipboardTSVConservatively() {
        #expect(MarkdownTable.parseTSV("one\ttwo\t\nthree\tfour\t") == [["one", "two"], ["three", "four"]])
        #expect(MarkdownTable.parseTSV("one\ttwo\t\nthree\tfour") == [["one", "two"], ["three", "four"]])
        #expect(MarkdownTable.parseTSV("just prose\nsecond line") == nil)
        #expect(MarkdownTable.parseTSV("single value") == nil)
    }

    @Test func comparesTableShapeWithoutReallocatingCells() {
        let original = "| A | B |\n| --- | --- |\n| 1 | 2 |"
        let editedCell = "| A | B |\n| --- | --- |\n| one | 2 |"
        let addedRow = original + "\n| 3 | 4 |"

        #expect(MarkdownTable.hasSameTableShape(original, editedCell))
        #expect(!MarkdownTable.hasSameTableShape(original, addedRow))
        #expect(!MarkdownTable.hasSameTableShape("Some prose", "Some prose"))
        #expect(!MarkdownTable.hasSameTableShape("| A |\nprose", "| A |\nprose"))
    }
}

// MARK: - Mathematics

@Suite("Mathematics")
struct MathExpressionTests {
    private func value(_ expression: String, x: Double = 0) throws -> Double {
        try MathExpression(expression).evaluate(x: x)
    }

    @Test func respectsPrecedenceAndAssociativity() throws {
        #expect(try value("2 + 3 * 4") == 14)
        #expect(try value("2 * 3 + 4") == 10)
        #expect(try value("-2^2") == -4)
        #expect(try value("(-2)^2") == 4)
        #expect(try value("2^3^2") == 512)
        #expect(try value("8 / 2 / 2") == 2)
        #expect(try value("10 % 4") == 2)
    }

    @Test func supportsImplicitMultiplicationAndFunctions() throws {
        #expect(try value("2x", x: 3) == 6)
        #expect(try value("3(x + 1)", x: 2) == 9)
        #expect(try value("x sin(x)", x: .pi / 2) == .pi / 2)
        #expect(try value("sqrt(16) + abs(-3)") == 7)
        #expect(try value("sin(pi / 2)") == 1)
        #expect(abs(try value("log(2, 8)") - 3) < 1e-9)
        #expect(try value("log(100)") == 2)
        #expect(try value("ln(e)") == 1)
        #expect(abs(try value("root(3, -8)") + 2) < 1e-9)
        #expect(try value("5!") == 120)
        #expect(try value("ncr(5, 2)") == 10)
        #expect(try value("2pi") == 2 * .pi)
    }

    @Test func evaluatesPiecewiseExpressions() throws {
        #expect(try value("x < 0 ? -x : x", x: -4) == 4)
        #expect(try value("x < 0 ? -x : x", x: 3) == 3)
        #expect(try value("if(x >= 0, x, -x)", x: -7) == 7)
        #expect(try value("x % 2 == 0 ? 1 : 0", x: 4) == 1)
    }

    @Test func readsParametersAndRejectsBadSyntax() throws {
        let expression = try MathExpression("a x^2 + b")
        #expect(expression.freeVariables == ["a", "b"])
        #expect(expression.evaluate(x: 2, parameters: ["a": 3, "b": 1]) == 13)

        let invalid = ["", "2 +", "sin(", "nope(2)", "sin", "2 = 3", "1 2 )"]
        for source in invalid {
            do {
                _ = try MathExpression(source)
                Issue.record("Expected \(source.debugDescription) to fail")
            } catch is MathExpressionError {
                // Expected.
            }
        }
    }

    @Test func cachesCompiledExpressions() {
        let first = MathExpressionCache.compiled("x^3 + 1")
        let second = MathExpressionCache.compiled("x^3 + 1")
        if case .success(let a) = first, case .success(let b) = second {
            #expect(a.evaluate(x: 2) == b.evaluate(x: 2))
        } else {
            Issue.record("Expected both parses to succeed")
        }

        if case .success = MathExpressionCache.compiled(")") {
            Issue.record("Expected the bad expression to fail")
        }
    }
}

@Suite("Graphing")
struct GraphModelTests {
    @Test func viewportZoomsAroundAnAnchorAndPans() {
        let standard = GraphViewport.standard
        let zoomed = standard.zoomed(by: 0.5, anchorX: 0, anchorY: 0)
        #expect(zoomed.xMin == -5)
        #expect(zoomed.xMax == 5)
        #expect(zoomed.yMin == -3)
        #expect(zoomed.yMax == 3)

        let panned = standard.panned(dx: 2, dy: -1)
        #expect(panned.xMin == -8)
        #expect(panned.yMax == 5)

        let inverted = GraphViewport(xMin: 5, xMax: -5, yMin: 2, yMax: -2).normalized()
        #expect(inverted.xSpan > 0)
        #expect(inverted.ySpan > 0)
    }

    @Test func clampsParametersAndRepairsNames() {
        var parameter = GraphParameter(name: "a", value: 100, minimum: -1, maximum: 1)
        #expect(parameter.value == 1)

        parameter.value = -100
        parameter.clamp()
        #expect(parameter.value == -1)

        var graph = GraphData.starter()
        graph.parameters = [
            GraphParameter(name: "a"),
            GraphParameter(name: "a"),
            GraphParameter(name: "x"),
        ]
        graph.normalize()
        #expect(Set(graph.parameters.map(\.name)).count == graph.parameters.count)
        #expect(graph.parameters.allSatisfy { $0.name != "x" })
    }

    @Test func samplesFunctionsAndBreaksAtAsymptotes() throws {
        var graph = GraphData(
            functions: [GraphFunction(expression: "1 / x")],
            viewport: GraphViewport(xMin: -10, xMax: 10, yMin: -10, yMax: 10)
        )
        graph.normalize()

        let curves = GraphPlotter.curves(for: graph, sampleCount: 800)
        #expect(curves.count >= 2)
        #expect(curves.allSatisfy { $0.points.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
        #expect(curves.contains { $0.points.contains { $0.x < 0 } })
        #expect(curves.contains { $0.points.contains { $0.x > 0 } })
    }

    @Test func findsRootsInterceptsAndIntersections() {
        var graph = GraphData(
            functions: [
                GraphFunction(label: "f", expression: "x^2 - 4"),
                GraphFunction(label: "g", expression: "2x"),
            ],
            viewport: GraphViewport(xMin: -6, xMax: 6, yMin: -6, yMax: 10)
        )
        graph.normalize()

        let points = GraphPlotter.keyPoints(for: graph, sampleCount: 700)
        let roots = points.filter { $0.kind == .root && $0.functionIDs.first == graph.functions[0].id }
        #expect(roots.contains { abs($0.point.x + 2) < 0.02 })
        #expect(roots.contains { abs($0.point.x - 2) < 0.02 })

        let intercept = points.first {
            $0.kind == .yIntercept && $0.functionIDs.first == graph.functions[0].id
        }
        #expect(intercept.map { abs($0.point.y + 4) < 0.02 } == true)

        // x² − 4 = 2x has roots 1 ± √5.
        let intersections = points.filter { $0.kind == .intersection }
        #expect(intersections.contains { abs($0.point.x - (1 - 5.0.squareRoot())) < 0.02 })
        #expect(intersections.contains { abs($0.point.x - (1 + 5.0.squareRoot())) < 0.02 })
    }

    @Test func findsEvenMultiplicityTangentRoots() {
        var graph = GraphData(
            functions: [GraphFunction(label: "f", expression: "(x - 0.37)^2")],
            viewport: GraphViewport(xMin: -2, xMax: 3, yMin: -1, yMax: 4)
        )
        graph.normalize()
        let points = GraphPlotter.keyPoints(for: graph, sampleCount: 900)
        #expect(points.contains {
            $0.kind == .root && abs($0.point.x - 0.37) < 0.01
        })
    }

    @Test func computesDerivativeOverlay() {
        var graph = GraphData(
            functions: [GraphFunction(expression: "x^2", showsDerivative: true)],
            viewport: GraphViewport(xMin: -3, xMax: 3, yMin: -2, yMax: 9)
        )
        graph.normalize()

        let curves = GraphPlotter.curves(for: graph, sampleCount: 400)
        #expect(curves.contains { $0.isDerivative })
        guard let derivative = curves.first(where: { $0.isDerivative }) else { return }
        let nearTwo = derivative.points.min { abs($0.x - 2) < abs($1.x - 2) }
        #expect(nearTwo.map { abs($0.y - 4) < 0.05 } == true)
    }

    @Test func persistsGraphsInsideDocuments() throws {
        var graph = GraphData.starter()
        graph.parameters = [GraphParameter(name: "a", value: 2)]
        graph.functions[0].expression = "a x^2"

        let item = CanvasItem(x: 96, y: 200, width: 540, height: 370, kind: .graph(graph))
        let document = CanvasDocument(title: "Quadratics", items: [item])

        let encoded = try JSONEncoder().encode(document)
        let decoded = try JSONDecoder().decode(CanvasDocument.self, from: encoded)
        #expect(decoded.items.first?.graph == graph)
        #expect(decoded.markdownExport().contains("a x^2"))
    }
}

@Suite("Notes repository hardening")
struct NotesRepositoryHardeningTests {
    @Test func neverOverwritesAnExistingPrefixedFilename() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-collision-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let repository = NotesRepository(folderURL: folder)
        try repository.prepare()
        _ = try repository.save(CanvasDocument(title: "Collision"), at: nil)

        let id = try #require(UUID(uuidString: "ABCD1234-0000-0000-0000-000000000000"))
        let occupied = repository.folderURL
            .appendingPathComponent("Collision (ABCD)")
            .appendingPathExtension(NotesRepository.fileExtension)
        try Data("keep this file".utf8).write(to: occupied)

        let saved = try repository.save(CanvasDocument(id: id, title: "Collision"), at: nil)
        #expect(saved != occupied)
        #expect(saved.lastPathComponent == "Collision (ABCD) 2.inkdown")
        #expect(try String(contentsOf: occupied, encoding: .utf8) == "keep this file")
    }

    @Test func throttlesRapidBackups() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-backups-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let repository = NotesRepository(folderURL: folder)
        var document = CanvasDocument(title: "Backup me")
        let url = try repository.save(document, at: nil)
        #expect(repository.backupFiles(for: document.title).isEmpty)

        document.items = [CanvasItem(x: 0, y: 0, width: 100, height: 40, kind: .paragraph(ParagraphData(markdown: "v2")))]
        _ = try repository.save(document, at: url)
        #expect(repository.backupFiles(for: document.title).count == 1)

        document.items[0].kind = .paragraph(ParagraphData(markdown: "v3"))
        _ = try repository.save(document, at: url)
        #expect(repository.backupFiles(for: document.title).count == 1)
    }

    @Test func backupLookupDoesNotCrossTitlePrefixes() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-backup-prefix-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let repository = NotesRepository(folderURL: folder)
        try repository.prepare()
        try FileManager.default.createDirectory(
            at: repository.backupsURL,
            withIntermediateDirectories: true
        )
        let other = repository.backupsURL
            .appendingPathComponent("Note-2-20260101-120000-000")
            .appendingPathExtension(NotesRepository.fileExtension)
        try Data().write(to: other)
        #expect(repository.backupFiles(for: "Note").isEmpty)

        let matching = repository.backupsURL
            .appendingPathComponent("Note-20260101-120000-000")
            .appendingPathExtension(NotesRepository.fileExtension)
        try Data().write(to: matching)
        #expect(repository.backupFiles(for: "Note").map(\.lastPathComponent) == [matching.lastPathComponent])
        #expect(repository.backupFiles(for: "Note-2").map(\.lastPathComponent) == [other.lastPathComponent])
    }

    @Test func renamesFoldersAndRemovesOnlyEmptyOnes() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-folder-rename-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let repository = NotesRepository(folderURL: folder)
        let notes = try repository.createFolder(named: "Notes")
        let nested = try repository.createFolder(named: "2026", in: notes)
        let empty = try repository.createFolder(named: "Archive")
        _ = try repository.save(CanvasDocument(title: "Inside"), at: nil, folder: nested)

        let renamed = try repository.renameFolder(notes, to: "Journal")
        #expect(renamed == "Journal")
        #expect(repository.listFolders().contains("Journal/2026"))
        #expect(repository.loadAll().documents.first?.folder == "Journal/2026")
        #expect(!FileManager.default.fileExists(atPath: repository.folderURL(for: notes).path))

        var rejected = false
        do {
            try repository.removeEmptyFolder("Journal")
        } catch {
            rejected = true
        }
        #expect(rejected)
        #expect(repository.loadAll().documents.count == 1)

        try repository.removeEmptyFolder(empty)
        #expect(!repository.listFolders().contains("Archive"))
    }

    @Test func repeatedFolderNamesGetDistinctPaths() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-folder-names-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let repository = NotesRepository(folderURL: folder)
        let first = try repository.createFolder(named: "Archive")
        let second = try repository.createFolder(named: "Archive")
        #expect(first == "Archive")
        #expect(second == "Archive 2")
        #expect(repository.listFolders().contains("Archive 2"))
    }

    @Test func neverCreatesANoteFolderNamedLikeTheImageStore() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-reserved-folder-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let repository = NotesRepository(folderURL: folder)
        let created = try repository.createFolder(named: NotesRepository.imagesFolderName)
        #expect(created == "\(NotesRepository.imagesFolderName) 2")
        #expect(repository.listFolders().contains(created))
    }

    @Test func emptyingTrashAlsoRemovesRecoveryCopies() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-trash-backups-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let repository = NotesRepository(folderURL: folder)
        var document = CanvasDocument.blank()
        document.title = "Sensitive"
        let url = try repository.save(document, at: nil)
        try repository.delete(at: url)
        try FileManager.default.createDirectory(
            at: repository.backupsURL,
            withIntermediateDirectories: true
        )
        let backup = repository.backupsURL
            .appendingPathComponent("Sensitive-20260101-120000-000.inkdown")
        try FileManager.default.copyItem(
            at: repository.trashURL.appendingPathComponent(url.lastPathComponent),
            to: backup
        )
        #expect(FileManager.default.fileExists(atPath: backup.path))

        try repository.emptyTrash()
        #expect(!FileManager.default.fileExists(atPath: backup.path))
        #expect(repository.trashedDocuments().isEmpty)
    }
}

@Suite("Reference expansion and comments")
struct ReferenceExpansionTests {
    private let definitions = [
        "label": MarkdownReferenceDefinition(destination: "https://example.com"),
    ]

    @Test func doesNotExpandReferencesInsideCodeOrAfterABackslash() {
        let source = "Use `[label]` literally, \\[label] too, but [label] links."
        let expanded = MarkdownSyntax.expandingReferenceLinks(in: source, definitions: definitions)
        #expect(expanded.contains("`[label]`"))
        #expect(expanded.contains("\\[label]"))
        #expect(expanded.contains("[label](https://example.com)"))
    }

    @Test func leavesFencedCodeReferencesAlone() {
        let source = """
        ```
        [label]
        ```
        [label]
        """
        let expanded = MarkdownSyntax.expandingReferenceLinks(in: source, definitions: definitions)
        #expect(expanded.contains("```\n[label]\n```"))
        #expect(expanded.hasSuffix("[label](https://example.com)"))
    }

    @Test func unclosedCommentMarkerStaysLiteral() {
        let source = "Before\n%% this never closes\nafter"
        let cleaned = MarkdownSyntax.removingComments(from: source)
        #expect(cleaned.contains("%% this never closes"))
        #expect(cleaned.contains("after"))
    }

    @Test func closedMultilineCommentStillHidesItsContents() {
        let source = "Before\n%%\nhidden\n\nstill hidden\n%%\nafter"
        let cleaned = MarkdownSyntax.removingComments(from: source)
        #expect(!cleaned.contains("hidden"))
        #expect(cleaned.contains("Before"))
        #expect(cleaned.contains("after"))
        // Newlines inside the comment are preserved for source offsets.
        #expect(cleaned.components(separatedBy: "\n").count == 7)
    }

    @Test func commentMarkersInsideCodeStayLiteral() {
        let source = "Text `%% not a comment %%` and `code`"
        #expect(MarkdownSyntax.removingComments(from: source) == source)
    }
}

import Foundation

public enum WelcomeNote {
    public static func make() -> CanvasDocument {
        var items: [CanvasItem] = []

        func paragraph(_ markdown: String, y: Double, height: Double = 52) -> CanvasItem {
            CanvasItem(
                x: PageMetrics.margin,
                y: y,
                width: PageMetrics.columnWidth,
                height: height,
                kind: .paragraph(ParagraphData(markdown: markdown))
            )
        }

        // Title and introduction
        items.append(paragraph("# Inkdown", y: 74, height: 48))

        items.append(paragraph("""
        A native canvas for **markdown**, LaTeX math, hand-drawn ink, and charts. Click the text to edit it as it will look on the page—headings, emphasis, and math render in place while you type. **Return** starts a new line, and a blank line starts the next paragraph; the whole note reads as one continuous flow. Paste an image or add a chart, then drag it anywhere: the text wraps around it. Ink lives on a layer above the writing, so you can draw directly over the words.
        """, y: 142, height: 130))

        // Display math
        items.append(paragraph("""
        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$
        """, y: 300, height: 92))

        items.append(paragraph("""
        ## Draw through your notes

        Choose a pen, highlighter, arrow, or shape from the dock. Draw anywhere on the paper — over a formula, around a paragraph, or across a chart. Select ink to move it, or press Delete to pull it back out.
        """, y: 420, height: 150))

        items.append(paragraph("""
        ## Charts that live on the page

        Double-click a chart to edit its type and data. Use the chart tool in the dock to place a new graph exactly where you want it, then drag or resize it and watch the text wrap around it.
        """, y: 600, height: 120))

        items.append(paragraph("""
        ## Your folder

        Everything saves automatically to **~/Documents/Inkdown** as a `.inkdown` document. Click the note title at the top of the page to rename the note; its file name follows. Pasted images land in its **images** folder and appear as **![[image-name]]** embeds. Use **File ▸ Reveal Notes Folder** to open it in Finder, and the sidebar to start another note.
        """, y: 750, height: 190))

        // A live graph with a parameter, showing that mathematics is an
        // object on the page rather than a picture of one.
        items.append(paragraph("""
        ## Functions you can touch

        Double-click the graph to edit its functions. Drag inside the plot to pan, pinch to zoom, and move the **a** slider to change the parabola while you watch. Roots and intersections are marked as you go. The graph saves with the note as functions and a view window — never as an image.
        """, y: 1260, height: 118))

        var welcomeGraph = GraphData(
            title: "A family of parabolas",
            functions: [
                GraphFunction(label: "f", expression: "a x^2", colorHex: GraphData.palette[0]),
            ],
            parameters: [
                GraphParameter(name: "a", value: 1, minimum: -2, maximum: 2, step: 0.1),
            ],
            viewport: GraphViewport(xMin: -4, xMax: 4, yMin: -6, yMax: 8)
        )
        welcomeGraph.normalize()
        items.append(CanvasItem(
            x: PageMetrics.margin, y: 1390, width: 560, height: 390,
            kind: .graph(welcomeGraph)
        ))

        // Charts
        items.append(CanvasItem(
            x: PageMetrics.margin, y: 900, width: 290, height: 330,
            kind: .chart(ChartData(
                title: "A week",
                kind: .line,
                labels: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"],
                series: [
                    ChartSeries(name: "Deep work", values: [2.4, 3.8, 3.1, 5.4, 4.2, 2.7, 1.6], colorHex: "#2F6B4F"),
                    ChartSeries(name: "Exploring", values: [0.8, 1.4, 2.2, 1.3, 2.8, 1.9, 1.1], colorHex: "#6B9E78"),
                ]
            ))
        ))

        items.append(CanvasItem(
            x: 408, y: 900, width: 290, height: 330,
            kind: .chart(ChartData(
                title: "Time spent",
                kind: .donut,
                labels: ["Writing", "Drawing", "Reading", "Research"],
                series: [
                    ChartSeries(name: "Hours", values: [9, 6, 4, 3], colorHex: "#2F6B4F"),
                ]
            ))
        ))

        // A highlighter sweep under the title.
        var highlightPoints: [Vec2] = []
        for step in 0...36 {
            let t = Double(step) / 36
            let x = 100 + t * 248
            let y = 132 + sin(t * .pi * 2) * 2.4
            highlightPoints.append(Vec2(x, y))
        }
        items.append(CanvasItem(
            x: 90, y: 122, width: 280, height: 24,
            kind: .drawing(DrawingData(
                tool: .highlighter,
                points: highlightPoints,
                colorHex: "#C7B36A",
                lineWidth: 18
            ))
        ))

        // A hand-drawn arrow pointing from the chart notes to the charts.
        items.append(CanvasItem(
            x: 680, y: 840, width: 50, height: 70,
            kind: .drawing(DrawingData(
                tool: .arrow,
                start: Vec2(710, 840),
                end: Vec2(700, 890),
                colorHex: "#2F6B4F",
                lineWidth: 2.2
            ))
        ))

        // A loose loop drawn over the integral.
        items.append(CanvasItem(
            x: 72, y: 292, width: 556, height: 100,
            kind: .drawing(DrawingData(
                tool: .ellipse,
                start: Vec2(84, 302),
                end: Vec2(616, 382),
                colorHex: "#4E8C6A",
                lineWidth: 1.6
            ))
        ))

        return CanvasDocument(title: "Welcome to Inkdown", items: items)
    }
}

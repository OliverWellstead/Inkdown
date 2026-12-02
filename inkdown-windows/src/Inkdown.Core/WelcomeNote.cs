namespace Inkdown.Core;

public static class WelcomeNote
{
    public static CanvasDocument Create()
    {
        var document = new CanvasDocument { Title = "Welcome to Inkdown" };
        var margin = PageMetrics.Margin;
        var width = PageMetrics.ColumnWidth;
        var y = 96.0;

        CanvasItem Paragraph(string markdown, double fontSize = 16, double height = 40)
        {
            var item = CanvasItem.NewParagraph(margin, y, width, markdown);
            item.Height = height;
            item.Paragraph!.FontSize = fontSize;
            document.Items.Add(item);
            y += height + 12;
            return item;
        }

        Paragraph("# Welcome to Inkdown", 34, 54);
        Paragraph("Inkdown is a continuous writing surface for **Markdown**, mathematics, charts, graphs, and ink. This note is a live tour: everything below is ordinary note content you can edit.");
        Paragraph("## Text that stays out of your way", 24, 40);
        Paragraph("Write with *emphasis*, **strong text**, ==highlights==, ~~strikethrough~~, `inline code`, and [links](https://example.com). Lists and tasks work the way you expect:");
        Paragraph("- [x] Capture an idea\n- [ ] Sketch a diagram\n- [ ] Share the note", 16, 96);
        Paragraph("> Quotes hold a thought apart from the flow. Callouts make it louder:");
        Paragraph("> [!tip] Try the toolbar\n> Add a chart, graph, image, text box, or ink stroke from the dock above the page.", 16, 74);
        Paragraph("## Mathematics", 24, 40);
        Paragraph("Inline mathematics is typeset on the page: $E = mc^2$, $\\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}$, and $\\sum_{i=1}^{n} i = \\frac{n(n+1)}{2}$. Display maths gets its own line:");
        Paragraph("$$\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}$$", 17, 52);
        Paragraph("## Tables and code", 24, 40);
        Paragraph("| Surface | What it holds |\n| --- | --- |\n| Prose | Markdown, maths, tables |\n| Canvas | Charts, graphs, images, ink |\n| Vault | Search, backlinks, versions |", 15, 92);
        Paragraph("```csharp\nvar expression = MathExpression.Compile(\"sin(x) + x^2\");\nConsole.WriteLine(expression.Evaluate(2.0));\n```", 14, 84);
        Paragraph("## Charts and graphs", 24, 40);
        Paragraph("Charts are bound to your data and stay editable. Graphs sample expressions live, with parameters, roots, and intersections. Double-click either object to edit it; drag it to move it.");

        var chart = new CanvasItem
        {
            X = margin,
            Y = Math.Max(y + 10, 980),
            Width = width,
            Height = 330,
            Kind = new ChartPayload { Value = ChartData.Starter() },
        };
        document.Items.Add(chart);

        var graph = new CanvasItem
        {
            X = margin,
            Y = chart.Y + chart.Height + 32,
            Width = width,
            Height = 360,
            Kind = new GraphPayload
            {
                Value = new GraphData
                {
                    Title = "A parabola and its roots",
                    Functions = new List<GraphFunction>
                    {
                        new() { Label = "f", Expression = "x^2 - 2x - 3", ColorHex = ChartData.Palette[0] },
                    },
                    Viewport = new GraphViewport(-5, 7, -6, 8),
                    ShowsKeyPoints = true,
                },
            },
        };
        document.Items.Add(graph);

        var note = new CanvasItem
        {
            X = margin,
            Y = graph.Y + graph.Height + 32,
            Width = 300,
            Height = 90,
            Kind = new TextBoxPayload
            {
                Value = new TextBoxData("A text box floats above the page — useful for margin notes and labels.", 14),
            },
        };
        document.Items.Add(note);

        document.CreatedAt = DateTime.UtcNow;
        document.UpdatedAt = document.CreatedAt;
        return document;
    }
}

using Inkdown.Core;
using Xunit;

namespace Inkdown.Core.Tests;

public class FormatContractTests
{
    private const string ProbeJson = """
    {
      "createdAt" : "2025-12-01T06:20:00Z",
      "frontmatter" : { "tags" : "a, b" },
      "id" : "11111111-2222-3333-4444-555555555555",
      "isFavorite" : true,
      "items" : [
        {
          "id" : "B2A684D8-1BC3-40B3-ADBA-EF750CF9FB56",
          "kind" : { "paragraph" : { "_0" : { "fontSize" : 16, "markdown" : "Hello $x^2$" } } },
          "x" : 96,
          "y" : 96,
          "width" : 602,
          "height" : 52
        },
        {
          "id" : "70BA9420-D444-439B-AB37-80263A24FAAD",
          "kind" : { "drawing" : { "_0" : { "points" : [ { "x" : 1, "y" : 2 } ], "tool" : "pen" } } },
          "layer" : 2,
          "locked" : true,
          "x" : 0,
          "y" : 0,
          "width" : 10,
          "height" : 10
        }
      ],
      "title" : "Probe"
    }
    """;

    [Fact]
    public void ReadsSwiftCodableDocument()
    {
        var document = InkdownJson.Deserialize<CanvasDocument>(ProbeJson);
        Assert.NotNull(document);
        Assert.Equal("Probe", document!.Title);
        Assert.Equal(new DateTime(2025, 12, 1, 6, 20, 0, DateTimeKind.Utc), document.CreatedAt);
        Assert.Equal(Guid.Parse("11111111-2222-3333-4444-555555555555"), document.Id);
        Assert.Equal(2, document.Items.Count);
        Assert.Equal("Hello $x^2$", document.Items[0].Paragraph!.Markdown);
        Assert.Equal(16, document.Items[0].Paragraph!.FontSize);
        Assert.Equal(DrawingTool.Pen, document.Items[1].Drawing!.Tool);
        Assert.True(document.Items[1].IsLocked);
        Assert.Equal(2, document.Items[1].ResolvedLayer);
        Assert.Equal("a, b", document.Frontmatter!["tags"]);
    }

    [Fact]
    public void WritesSwiftCompatibleShape()
    {
        var document = InkdownJson.Deserialize<CanvasDocument>(ProbeJson)!;
        var json = InkdownJson.Serialize(document);
        Assert.Contains("\"kind\"", json);
        Assert.Contains("\"paragraph\"", json);
        Assert.Contains("\"_0\"", json);
        Assert.Contains("\"createdAt\": \"2025-12-01T06:20:00Z\"", json);
        Assert.Contains("\"11111111-2222-3333-4444-555555555555\"", json);
        var roundTrip = InkdownJson.Deserialize<CanvasDocument>(json)!;
        Assert.Equal(document.Title, roundTrip.Title);
        Assert.Equal(document.Items[0].Paragraph!.Markdown, roundTrip.Items[0].Paragraph!.Markdown);
    }

    [Fact]
    public void RoundTripsEveryItemKindAndGraphFeature()
    {
        var document = CanvasDocument.Blank();
        document.Items.Add(new CanvasItem
        {
            X = 10, Y = 20, Width = 300, Height = 200,
            Kind = new ChartPayload
            {
                Value = new ChartData
                {
                    Title = "Trend",
                    Kind = ChartKind.BoxPlot,
                    Labels = new List<string> { "A", "B" },
                    Series = new List<ChartSeries> { new("S", new double[] { 1, 2 }, "#2F6B4F") },
                    TrendLine = new ChartTrendLine { Kind = ChartTrendKind.Quadratic, SeriesIndex = 0 },
                    ErrorBars = new List<ChartErrorBar> { new() { Lower = new() { 0.5, 1 }, Upper = new() { 1.5, 3 } } },
                },
            },
        });
        document.Items.Add(new CanvasItem
        {
            X = 10, Y = 300, Width = 300, Height = 200,
            Kind = new GraphPayload
            {
                Value = new GraphData
                {
                    ImplicitRelations = new List<ImplicitRelation> { new() { Equation = "x^2 + y^2 = 9" } },
                    ParametricCurves = new List<ParametricCurve>(),
                    PolarCurves = new List<PolarCurve>(),
                },
            },
        });
        document.Items.Add(new CanvasItem
        {
            X = 10, Y = 600, Width = 300, Height = 80,
            Kind = new TextBoxPayload { Value = new TextBoxData("Floating", 18) },
            Anchor = new CanvasAnchor(document.Items[0].Id, 12),
        });
        document.Items.Add(new CanvasItem
        {
            X = 10, Y = 700, Width = 200, Height = 100,
            Kind = new ImagePayload { Value = new ImageData("photo.png", "Photo") },
            GroupID = Guid.NewGuid(),
        });

        var json = InkdownJson.Serialize(document);
        var copy = InkdownJson.Deserialize<CanvasDocument>(json)!;
        Assert.Equal(5, copy.Items.Count);
        Assert.Equal(ChartKind.BoxPlot, copy.Items[1].Chart!.Kind);
        Assert.Equal("x^2 + y^2 = 9", copy.Items[2].Graph!.ImplicitRelations![0].Equation);
        Assert.Equal(18, copy.Items[3].TextBox!.FontSize);
        Assert.Equal("photo.png", copy.Items[4].Image!.FileName);
        Assert.Equal(document.Items[0].Id, copy.Items[3].Anchor!.ParagraphID);
    }
}

public class MarkdownTests
{
    [Fact]
    public void ParsesBlocksInReadingOrder()
    {
        var blocks = MarkdownParser.Parse("""
        ---
        tags: [a, b]
        ---
        # Title

        A paragraph with **bold**.

        - [x] done
        - [ ] todo

        | A | B |
        | --- | ---: |
        | 1 | 2 |

        ```csharp
        var x = 1;
        ```
        """);
        Assert.IsType<FrontmatterBlock>(blocks[0]);
        Assert.Equal("Title", Assert.IsType<HeadingBlock>(blocks[1]).Text);
        Assert.IsType<ParagraphBlock>(blocks[2]);
        var list = Assert.IsType<ListBlock>(blocks[3]);
        Assert.True(list.Items[0].Checked);
        Assert.False(list.Items[1].Checked);
        var table = Assert.IsType<TableBlock>(blocks[4]);
        Assert.Equal(MarkdownTableAlignment.Right, table.Alignments[1]);
        Assert.Equal("csharp", Assert.IsType<CodeBlock>(blocks[5]).Language);
    }

    [Fact]
    public void HeadingKeepsMeaningfulTrailingHash()
    {
        var blocks = MarkdownParser.Parse("### C#\n\n## Use F#");
        Assert.Equal("C#", Assert.IsType<HeadingBlock>(blocks[0]).Text);
        Assert.Equal("Use F#", Assert.IsType<HeadingBlock>(blocks[1]).Text);
    }

    [Fact]
    public void TagsIgnoreLinksAnchorsAndColours()
    {
        var tags = MarkdownSyntax.ExtractTags("[[#Introduction]] [[Note#Details]] [x](#anchor) #real-tag C# #fff");
        Assert.Contains("real-tag", tags);
        Assert.DoesNotContain("introduction", tags);
        Assert.DoesNotContain("details", tags);
        Assert.DoesNotContain("anchor", tags);
        Assert.DoesNotContain("fff", tags);
        Assert.Single(tags);
    }

    [Fact]
    public void CommentsOnlyPairWhenClosed()
    {
        Assert.Equal("a  b", MarkdownSyntax.RemoveComments("a %%hidden%% b"));
        Assert.Equal("a %%still visible", MarkdownSyntax.RemoveComments("a %%still visible"));
        Assert.Equal("`%%code%%`", MarkdownSyntax.RemoveComments("`%%code%%`"));
    }

    [Fact]
    public void ReferenceLinksDoNotRewriteCode()
    {
        var (source, definitions) = MarkdownSyntax.ExtractReferenceDefinitions(
            "[label]: https://example.com\nUse `[label]` and [label]");
        var expanded = MarkdownSyntax.ExpandReferenceLinks(source, definitions);
        Assert.Contains("`[label]`", expanded);
        Assert.Contains("[label](https://example.com)", expanded);
    }

    [Fact]
    public void InlineParserProducesStyles()
    {
        var spans = InlineParser.Parse("**bold** *italic* `code` $x^2$ ==mark== [link](https://example.com)");
        Assert.Contains(spans, s => s.Style == InlineStyle.Bold && s.Text == "bold");
        Assert.Contains(spans, s => s.Style == InlineStyle.Italic && s.Text == "italic");
        Assert.Contains(spans, s => s.Style == InlineStyle.Code && s.Text == "code");
        Assert.Contains(spans, s => s.Style == InlineStyle.Math && s.Text.Contains('²'));
        Assert.Contains(spans, s => s.Style == InlineStyle.Highlight && s.Text == "mark");
        Assert.Contains(spans, s => s.Style == InlineStyle.Link && s.Url == "https://example.com");
    }

    [Fact]
    public void WikiLinksAndEmbedsParse()
    {
        var embed = MarkdownEmbed.Parse("Photo.png|320x200");
        Assert.NotNull(embed);
        Assert.Equal(MarkdownEmbedKind.Image, embed!.Kind);
        Assert.Equal(320, embed.Width);
        Assert.Equal(200, embed.Height);
        var note = MarkdownEmbed.Parse("A note#Heading");
        Assert.Equal(MarkdownEmbedKind.Note, note!.Kind);
        Assert.Equal("Heading", note.Heading);
        var spans = InlineParser.Parse("See [[Other note#Part|alias]].");
        Assert.Contains(spans, s => s.Url == "wiki:Other note#Part" && s.Text == "alias");
    }

    [Fact]
    public void HeadingsGetStableUniqueAnchors()
    {
        var headings = MarkdownSyntax.Headings("# One\n\n## One\n\n## One");
        Assert.Equal(new[] { "one", "one-1", "one-2" }, headings.Select(h => h.Id));
    }

    [Fact]
    public void SuggestedTitleUsesFirstReadableLine()
    {
        var document = CanvasDocument.Blank();
        document.Items[0].Paragraph!.Markdown = "## A **useful** heading";
        Assert.Equal("A useful heading", document.SuggestedTitle());
    }
}

public class MathTests
{
    [Theory]
    [InlineData("2x + 3(x + 1)", 2, 13)]
    [InlineData("sin(pi / 2)", 0, 1)]
    [InlineData("-x^2", 3, -9)]
    [InlineData("2^3^2", 0, 512)]
    [InlineData("sqrt(16) + abs(-2)", 0, 6)]
    [InlineData("log(e)", 0, 1)]
    [InlineData("max(2, 7) + min(2, 7)", 0, 9)]
    public void EvaluatesExpressions(string source, double x, double expected)
    {
        Assert.True(MathExpression.TryCompile(source, out var expression), source);
        Assert.Equal(expected, expression.Evaluate(x), 9);
    }

    [Fact]
    public void ParametersFlowThrough()
    {
        Assert.True(MathExpression.TryCompile("a x + b", out var expression));
        Assert.Equal(7, expression.Evaluate(2, new Dictionary<string, double> { ["a"] = 2, ["b"] = 3 }), 9);
    }

    [Fact]
    public void InvalidExpressionsFailCleanly()
    {
        Assert.False(MathExpression.TryCompile("sin(", out _));
        Assert.False(MathExpression.TryCompile("2 +", out _));
        Assert.False(MathExpression.TryCompile("", out _));
    }

    [Fact]
    public void LatexBecomesReadableUnicode()
    {
        Assert.Equal("a/b", MathText.ToDisplay("\\frac{a}{b}"));
        Assert.Equal("x² + y²", MathText.ToDisplay("x^2 + y^2").Replace(" y²", " y²"));
        Assert.Contains("√", MathText.ToDisplay("\\sqrt{x}"));
        Assert.Contains("π", MathText.ToDisplay("\\pi"));
    }
}

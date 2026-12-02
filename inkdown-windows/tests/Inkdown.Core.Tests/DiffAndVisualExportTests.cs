using Inkdown.Core;

namespace Inkdown.Core.Tests;

public class DiffAndVisualExportTests
{
    [Fact]
    public void DiffFindsAddedAndRemovedLines()
    {
        var diff = TextDiff.Lines("one\ntwo\nthree", "one\ntwo changed\nthree\nfour");
        Assert.Contains(diff, line => line.Kind == DiffLineKind.Removed && line.Text == "two");
        Assert.Contains(diff, line => line.Kind == DiffLineKind.Added && line.Text == "two changed");
        Assert.Contains(diff, line => line.Kind == DiffLineKind.Added && line.Text == "four");
        Assert.Equal(1, diff.First(line => line.Text == "one").OldLine);
        Assert.Equal(1, diff.First(line => line.Text == "one").NewLine);
    }

    [Fact]
    public void DiffKeepsCommonPrefixAndSuffixLineNumbers()
    {
        var diff = TextDiff.Lines("a\nb\nc\nd", "a\nb\nX\nc\nd");
        Assert.Equal(DiffLineKind.Same, diff[0].Kind);
        Assert.Equal(DiffLineKind.Added, diff[2].Kind);
        Assert.Equal("X", diff[2].Text);
        Assert.Null(diff[2].OldLine);
        Assert.Equal(3, diff[2].NewLine);
        Assert.Equal(4, diff[^1].OldLine);
        Assert.Equal(5, diff[^1].NewLine);
    }

    [Fact]
    public void DiffOfEqualDocumentsIsAllSame()
    {
        var diff = TextDiff.Lines("same\nlines", "same\nlines");
        Assert.All(diff, line => Assert.Equal(DiffLineKind.Same, line.Kind));
    }

    [Fact]
    public void HtmlEmbedsCanvasChartVisualAndImage()
    {
        var document = new CanvasDocument { Title = "Export test" };
        var chart = new CanvasItem
        {
            Y = 200,
            Width = 400,
            Height = 260,
            Kind = new ChartPayload { Value = ChartData.Starter() },
        };
        var image = new CanvasItem
        {
            Y = 500,
            Width = 300,
            Height = 200,
            Kind = new ImagePayload { Value = new ImageData("plot.png", "Plot") },
        };
        document.Items.Add(chart);
        document.Items.Add(image);

        var visual = new byte[] { 1, 2, 3, 4, 5 };
        var imageBytes = new byte[] { 9, 8, 7 };
        var html = DocumentExport.Html(document,
            images: new Dictionary<string, byte[]> { ["plot.png"] = imageBytes },
            visuals: new Dictionary<Guid, byte[]> { [chart.Id] = visual });

        Assert.Contains(Convert.ToBase64String(visual), html);
        Assert.Contains(Convert.ToBase64String(imageBytes), html);
        Assert.Contains("data:image/png;base64,", html);
        Assert.Contains("Chart", html);
    }

    [Fact]
    public void InfiniteCanvasHtmlUsesReadableWidth()
    {
        var document = new CanvasDocument { PageSize = CanvasPageSize.Infinite };
        document.Items.Add(CanvasItem.NewParagraph(96, 96, 602, "Hello"));
        var html = DocumentExport.Html(document);
        Assert.Contains("max-width: 900px", html);
    }
}

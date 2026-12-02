using Inkdown.Core;
using Xunit;

namespace Inkdown.Core.Tests;

public class GraphTests
{
    [Fact]
    public void SamplesFunctionIntoViewport()
    {
        var graph = new GraphData
        {
            Functions = new List<GraphFunction> { new() { Expression = "x^2", ColorHex = "#2F6B4F" } },
            Viewport = new GraphViewport(-2, 2, -1, 5),
        };
        var curves = GraphPlotter.Curves(graph, 200);
        Assert.NotEmpty(curves);
        Assert.All(curves, curve => Assert.True(curve.Points.Count > 1));
        Assert.All(curves.SelectMany(c => c.Points), p =>
        {
            Assert.InRange(p.X, -2.0001, 2.0001);
            Assert.InRange(p.Y, -1.0001, 5.0001);
        });
    }

    [Fact]
    public void FindsRootsInterceptsAndIntersections()
    {
        var graph = new GraphData
        {
            Functions = new List<GraphFunction>
            {
                new() { Label = "f", Expression = "x^2", ColorHex = "#2F6B4F" },
                new() { Label = "g", Expression = "x", ColorHex = "#3D6B8C" },
            },
            Viewport = new GraphViewport(-2, 2, -1, 4),
        };
        var points = GraphPlotter.KeyPoints(graph, 400);
        Assert.Contains(points, p => p.Kind == GraphKeyPointKind.YIntercept && Math.Abs(p.Point.X) < 1e-6);
        Assert.Contains(points, p => p.Kind == GraphKeyPointKind.Intersection
            && Math.Abs(p.Point.X - 1) < 0.01 && Math.Abs(p.Point.Y - 1) < 0.01);
    }

    [Fact]
    public void TangentRootIsFound()
    {
        var graph = new GraphData
        {
            Functions = new List<GraphFunction> { new() { Expression = "(x - 0.37)^2" } },
            Viewport = new GraphViewport(-1, 1, -1, 1),
        };
        var points = GraphPlotter.KeyPoints(graph, 400);
        Assert.Contains(points, p => p.Kind == GraphKeyPointKind.Root && Math.Abs(p.Point.X - 0.37) < 0.01);
    }

    [Fact]
    public void ImplicitCircleProducesSegments()
    {
        var relation = new ImplicitRelation { Equation = "x^2 + y^2 = 4" };
        var segments = GraphPlotter.ImplicitSegments(relation,
            new GraphViewport(-3, 3, -3, 3), null, 64);
        Assert.NotEmpty(segments);
        Assert.All(segments.SelectMany(s => s), point =>
        {
            Assert.InRange(point.X, -2.1, 2.1);
            Assert.InRange(point.Y, -2.1, 2.1);
        });
    }

    [Fact]
    public void ParametricAndPolarCurvesArePlotted()
    {
        var graph = new GraphData
        {
            Functions = new List<GraphFunction>(),
            ParametricCurves = new List<ParametricCurve> { new() },
            PolarCurves = new List<PolarCurve> { new() },
            Viewport = new GraphViewport(-3, 3, -3, 3),
        };
        var curves = GraphPlotter.Curves(graph, 300);
        Assert.Contains(curves, c => c.Id.Contains("-p0"));
        Assert.Contains(curves, c => c.Id.Contains("-r0"));
    }
}

public class ChartTests
{
    [Fact]
    public void NormaliseAlignsSeriesAndRepairsBounds()
    {
        var chart = new ChartData
        {
            Labels = new List<string> { "A", "B", "C" },
            Series = new List<ChartSeries> { new("", new double[] { 1, double.PositiveInfinity }, "#2F6B4F") },
            YAxisRange = new ChartAxisRange(10, 5),
            ErrorBars = new List<ChartErrorBar> { new() { Lower = new() { 2, 0 }, Upper = new() { 1, 3 } } },
        };
        chart.Normalize();
        Assert.Equal(3, chart.Series[0].Values.Count);
        Assert.Equal(0, chart.Series[0].Values[1]);
        Assert.Equal("Series 1", chart.Series[0].Name);
        Assert.True(chart.YAxisRange!.Max > chart.YAxisRange.Min);
        Assert.True(chart.ErrorBars![0].Lower[0] <= chart.ErrorBars[0].Upper[0]);
    }

    [Fact]
    public void TrendLineFitsValues()
    {
        var chart = new ChartData
        {
            Labels = new List<string> { "1", "2", "3", "4" },
            Series = new List<ChartSeries> { new("S", new double[] { 1, 2, 3, 4 }, "#2F6B4F") },
        };
        var trend = chart.TrendValues(new ChartTrendLine { Kind = ChartTrendKind.Linear, SeriesIndex = 0 });
        Assert.Equal(new[] { 1.0, 2, 3, 4 }, trend.Select(v => Math.Round(v, 6)));
    }

    [Fact]
    public void CsvImportBuildsSeries()
    {
        var chart = ChartCsv.ParseChart("Label,Work,Rest\nMon,3,1\nTue,4,2", "Week");
        Assert.NotNull(chart);
        Assert.Equal(2, chart!.Series.Count);
        Assert.Equal(new[] { "Mon", "Tue" }, chart.Labels);
        Assert.Equal(4, chart.Series[0].Values[1]);
    }

    [Fact]
    public void LogarithmicDomainNeverGoesNonPositive()
    {
        var (min, max) = ChartGeometry.LogDomain(0, 100, 0.1, 100);
        Assert.True(min > 0);
        Assert.True(max > min);
    }

    [Fact]
    public void TableBindingPreservesSeriesIdentity()
    {
        var table = new MarkdownTable(new[] { "Label", "A" }, new[]
        {
            new[] { "x", "1" },
            new[] { "y", "2" },
        });
        var chart = ChartTableBinding.Chart(table, "T");
        var id = chart.Series[0].Id;
        var updated = ChartTableBinding.Updating(chart,
            new MarkdownTable(new[] { "Label", "A" }, new[] { new[] { "x", "5" } }));
        Assert.Equal(id, updated.Series[0].Id);
        Assert.Equal(5, updated.Series[0].Values[0]);
    }
}

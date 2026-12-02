using System.Text.Json.Serialization;

namespace Inkdown.Core;

// MARK: - Geometry

public readonly record struct Vec2(double X, double Y)
{
    public double DistanceTo(Vec2 other) => Math.Sqrt(Math.Pow(other.X - X, 2) + Math.Pow(other.Y - Y, 2));

    public Vec2 Translated(Vec2 delta) => new(X + delta.X, Y + delta.Y);
}

public static class PageMetrics
{
    public const double Width = 794;
    public const double Height = 1123;
    public const double Margin = 96;
    public const double ColumnWidth = Width - Margin * 2;
    public const double ContentTop = 74;
}

public enum CanvasPageSize
{
    A4,
    Letter,
    A3,
    Infinite,
}

public static class CanvasPageSizeExtensions
{
    public static string DisplayName(this CanvasPageSize size) => size switch
    {
        CanvasPageSize.A4 => "A4",
        CanvasPageSize.Letter => "US Letter",
        CanvasPageSize.A3 => "A3",
        _ => "Infinite canvas",
    };

    public static double Width(this CanvasPageSize size) => size switch
    {
        CanvasPageSize.A4 => 794,
        CanvasPageSize.Letter => 816,
        CanvasPageSize.A3 => 1123,
        _ => 1600,
    };

    public static double Height(this CanvasPageSize size) => size switch
    {
        CanvasPageSize.A4 => 1123,
        CanvasPageSize.Letter => 1056,
        CanvasPageSize.A3 => 1587,
        _ => 2400,
    };

    public static bool IsInfinite(this CanvasPageSize size) => size == CanvasPageSize.Infinite;
}

// MARK: - Paragraph, image, text box

public sealed class ParagraphData
{
    public string Markdown { get; set; } = "";
    public double FontSize { get; set; } = 16;

    public ParagraphData() { }

    public ParagraphData(string markdown, double fontSize = 16)
    {
        Markdown = markdown;
        FontSize = fontSize;
    }
}

public sealed class ImageData
{
    public string FileName { get; set; } = "";
    public string AltText { get; set; } = "";

    public ImageData() { }
    public ImageData(string fileName, string altText = "")
    {
        FileName = fileName;
        AltText = altText;
    }
}

public sealed class TextBoxData
{
    public string Text { get; set; } = "";
    public double FontSize { get; set; } = 16;

    public TextBoxData() { }
    public TextBoxData(string text, double fontSize = 16)
    {
        Text = text;
        FontSize = fontSize;
    }
}

// MARK: - Ink

public enum DrawingTool
{
    Pen,
    Highlighter,
    Line,
    Arrow,
    Rectangle,
    Ellipse,
    Diamond,
}

public static class DrawingToolExtensions
{
    public static bool IsFreehand(this DrawingTool tool) =>
        tool is DrawingTool.Pen or DrawingTool.Highlighter;

    public static string DisplayName(this DrawingTool tool) => tool switch
    {
        DrawingTool.Pen => "Pen",
        DrawingTool.Highlighter => "Highlighter",
        DrawingTool.Line => "Line",
        DrawingTool.Arrow => "Arrow",
        DrawingTool.Rectangle => "Rectangle",
        DrawingTool.Ellipse => "Ellipse",
        _ => "Diamond",
    };
}

public sealed class DrawingData
{
    public DrawingTool Tool { get; set; } = DrawingTool.Pen;
    public List<Vec2> Points { get; set; } = new();
    public Vec2 Start { get; set; } = new(0, 0);
    public Vec2 End { get; set; } = new(0, 0);
    public string ColorHex { get; set; } = "#25221C";
    public double LineWidth { get; set; } = 2;
    public bool Filled { get; set; }

    public (double X, double Y, double Width, double Height) Bounds
    {
        get
        {
            double minX, minY, maxX, maxY;
            if (Tool.IsFreehand())
            {
                if (Points.Count == 0) return (Start.X, Start.Y, 0, 0);
                minX = maxX = Points[0].X;
                minY = maxY = Points[0].Y;
                foreach (var p in Points)
                {
                    minX = Math.Min(minX, p.X);
                    minY = Math.Min(minY, p.Y);
                    maxX = Math.Max(maxX, p.X);
                    maxY = Math.Max(maxY, p.Y);
                }
            }
            else
            {
                minX = Math.Min(Start.X, End.X);
                minY = Math.Min(Start.Y, End.Y);
                maxX = Math.Max(Start.X, End.X);
                maxY = Math.Max(Start.Y, End.Y);
            }
            var padding = Math.Max(LineWidth, 2) / 2 + 2;
            return (minX - padding, minY - padding,
                Math.Max(maxX - minX + padding * 2, 4),
                Math.Max(maxY - minY + padding * 2, 4));
        }
    }

    public DrawingData Translated(Vec2 delta) => new()
    {
        Tool = Tool,
        Points = Points.Select(p => p.Translated(delta)).ToList(),
        Start = Start.Translated(delta),
        End = End.Translated(delta),
        ColorHex = ColorHex,
        LineWidth = LineWidth,
        Filled = Filled,
    };

    public bool HitTest(Vec2 point, double tolerance = 6)
    {
        var reach = Math.Max(LineWidth / 2, 1) + tolerance;
        switch (Tool)
        {
            case DrawingTool.Pen:
            case DrawingTool.Highlighter:
                if (Points.Count == 0) return false;
                if (Points.Count == 1) return Points[0].DistanceTo(point) <= reach;
                for (var i = 1; i < Points.Count; i++)
                {
                    if (DistanceToSegment(point, Points[i - 1], Points[i]) <= reach) return true;
                }
                return false;
            case DrawingTool.Line:
            case DrawingTool.Arrow:
                return DistanceToSegment(point, Start, End) <= reach;
            case DrawingTool.Rectangle:
            {
                var b = Bounds;
                var inset = Math.Max(LineWidth, 2) / 2 + 2;
                var x0 = b.X + inset;
                var y0 = b.Y + inset;
                var x1 = b.X + b.Width - inset;
                var y1 = b.Y + b.Height - inset;
                if (Filled && point.X >= x0 && point.X <= x1 && point.Y >= y0 && point.Y <= y1) return true;
                return DistanceToSegment(point, new Vec2(x0, y0), new Vec2(x1, y0)) <= reach
                    || DistanceToSegment(point, new Vec2(x1, y0), new Vec2(x1, y1)) <= reach
                    || DistanceToSegment(point, new Vec2(x1, y1), new Vec2(x0, y1)) <= reach
                    || DistanceToSegment(point, new Vec2(x0, y1), new Vec2(x0, y0)) <= reach;
            }
            case DrawingTool.Ellipse:
            {
                var cx = (Start.X + End.X) / 2;
                var cy = (Start.Y + End.Y) / 2;
                var rx = Math.Abs(End.X - Start.X) / 2;
                var ry = Math.Abs(End.Y - Start.Y) / 2;
                if (rx <= 0 || ry <= 0) return false;
                if (Filled)
                {
                    var norm = Math.Pow((point.X - cx) / rx, 2) + Math.Pow((point.Y - cy) / ry, 2);
                    return norm <= 1.15;
                }
                Vec2? previous = null;
                for (var step = 0; step <= 48; step++)
                {
                    var angle = step / 48.0 * 2 * Math.PI;
                    var candidate = new Vec2(cx + Math.Cos(angle) * rx, cy + Math.Sin(angle) * ry);
                    if (previous is { } prev && DistanceToSegment(point, prev, candidate) <= reach) return true;
                    previous = candidate;
                }
                return false;
            }
            case DrawingTool.Diamond:
            {
                var cx = (Start.X + End.X) / 2;
                var cy = (Start.Y + End.Y) / 2;
                var hw = Math.Abs(End.X - Start.X) / 2;
                var hh = Math.Abs(End.Y - Start.Y) / 2;
                var corners = new[]
                {
                    new Vec2(cx, cy - hh), new Vec2(cx + hw, cy),
                    new Vec2(cx, cy + hh), new Vec2(cx - hw, cy),
                };
                if (Filled && PointInPolygon(point, corners)) return true;
                for (var i = 0; i < 4; i++)
                {
                    if (DistanceToSegment(point, corners[i], corners[(i + 1) % 4]) <= reach) return true;
                }
                return false;
            }
        }
        return false;
    }

    private static bool PointInPolygon(Vec2 p, Vec2[] polygon)
    {
        var inside = false;
        for (int i = 0, j = polygon.Length - 1; i < polygon.Length; j = i++)
        {
            if ((polygon[i].Y > p.Y) != (polygon[j].Y > p.Y)
                && p.X < (polygon[j].X - polygon[i].X) * (p.Y - polygon[i].Y)
                    / (polygon[j].Y - polygon[i].Y) + polygon[i].X)
            {
                inside = !inside;
            }
        }
        return inside;
    }

    public static double DistanceToSegment(Vec2 point, Vec2 a, Vec2 b)
    {
        var dx = b.X - a.X;
        var dy = b.Y - a.Y;
        var lengthSquared = dx * dx + dy * dy;
        if (lengthSquared <= 0) return point.DistanceTo(a);
        var t = ((point.X - a.X) * dx + (point.Y - a.Y) * dy) / lengthSquared;
        t = Math.Max(0, Math.Min(1, t));
        return point.DistanceTo(new Vec2(a.X + t * dx, a.Y + t * dy));
    }
}

// MARK: - Charts

public enum ChartKind
{
    Line,
    SmoothLine,
    StepLine,
    Area,
    StackedArea,
    Bar,
    StackedBar,
    HorizontalBar,
    Scatter,
    Pie,
    Donut,
    Histogram,
    BoxPlot,
    DotPlot,
}

public static class ChartKindExtensions
{
    public static string DisplayName(this ChartKind kind) => kind switch
    {
        ChartKind.Line => "Line",
        ChartKind.SmoothLine => "Smooth line",
        ChartKind.StepLine => "Step line",
        ChartKind.Area => "Area",
        ChartKind.StackedArea => "Stacked area",
        ChartKind.Bar => "Bar",
        ChartKind.StackedBar => "Stacked bar",
        ChartKind.HorizontalBar => "Horizontal bar",
        ChartKind.Scatter => "Scatter",
        ChartKind.Pie => "Pie",
        ChartKind.Donut => "Donut",
        ChartKind.Histogram => "Histogram",
        ChartKind.BoxPlot => "Box plot",
        _ => "Dot plot",
    };

    public static bool UsesMultipleSeries(this ChartKind kind) =>
        kind is not (ChartKind.Pie or ChartKind.Donut or ChartKind.Histogram);

    public static bool SupportsLogarithmicX(this ChartKind kind) => kind == ChartKind.Histogram;

    public static bool SupportsLogarithmicY(this ChartKind kind) =>
        kind is not (ChartKind.Pie or ChartKind.Donut);

    public static bool SupportsTrendLine(this ChartKind kind) => kind is
        ChartKind.Line or ChartKind.SmoothLine or ChartKind.StepLine or ChartKind.Area
        or ChartKind.Scatter or ChartKind.Bar or ChartKind.HorizontalBar or ChartKind.DotPlot;

    public static bool SupportsErrorBars(this ChartKind kind) => kind is
        ChartKind.Line or ChartKind.SmoothLine or ChartKind.StepLine or ChartKind.Area
        or ChartKind.Scatter or ChartKind.Bar or ChartKind.HorizontalBar;

    public static bool SupportsSecondarySeries(this ChartKind kind) => kind is
        ChartKind.Line or ChartKind.SmoothLine or ChartKind.StepLine or ChartKind.Area or ChartKind.Scatter;
}

public sealed class ChartSeries
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Name { get; set; } = "";
    public List<double> Values { get; set; } = new();
    public string ColorHex { get; set; } = "#2F6B4F";
    public List<string>? Expressions { get; set; }

    public ChartSeries() { }

    public ChartSeries(string name, IEnumerable<double> values, string colorHex)
    {
        Name = name;
        Values = values.ToList();
        ColorHex = colorHex;
    }

    public List<double> EvaluatedValues(IReadOnlyDictionary<string, double>? parameters = null)
    {
        if (Expressions is null) return Values.ToList();
        var result = new List<double>(Values.Count);
        for (var i = 0; i < Values.Count; i++)
        {
            var value = Values[i];
            if (i < Expressions.Count && !string.IsNullOrWhiteSpace(Expressions[i])
                && MathExpression.TryCompile(Expressions[i], out var expression))
            {
                var context = new Dictionary<string, double>(parameters ?? new Dictionary<string, double>())
                {
                    ["x"] = i + 1,
                    ["i"] = i,
                    ["n"] = Values.Count,
                };
                if (parameters is not null)
                {
                    foreach (var pair in parameters) context[pair.Key] = pair.Value;
                }
                var evaluated = expression.Evaluate(context);
                if (double.IsFinite(evaluated)) value = evaluated;
            }
            result.Add(value);
        }
        return result;
    }
}

public sealed class ChartAxisRange
{
    public double Min { get; set; }
    public double Max { get; set; } = 1;

    public ChartAxisRange() { }
    public ChartAxisRange(double min, double max)
    {
        Min = min;
        Max = max;
    }

    public ChartAxisRange Normalized()
    {
        var min = double.IsFinite(Min) ? Min : 0;
        var max = double.IsFinite(Max) ? Max : 1;
        if (max <= min) max = min + 1;
        return new ChartAxisRange(min, max);
    }
}

public sealed class ChartErrorBar
{
    public Guid SeriesID { get; set; }
    public List<double> Lower { get; set; } = new();
    public List<double> Upper { get; set; } = new();

    public double LowerValueAt(int index) => index < Lower.Count && double.IsFinite(Lower[index]) ? Lower[index] : 0;

    public double UpperValueAt(int index) =>
        index < Upper.Count && double.IsFinite(Upper[index]) ? Upper[index] : LowerValueAt(index);
}

public sealed class ChartAnnotation
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Text { get; set; } = "";
    public int SeriesIndex { get; set; }
    public int PointIndex { get; set; }
}

public enum ChartTrendKind
{
    Linear,
    Quadratic,
    Exponential,
}

public sealed class ChartTrendLine
{
    public ChartTrendKind Kind { get; set; } = ChartTrendKind.Linear;
    public int SeriesIndex { get; set; }
}

public sealed class ChartData
{
    public string Title { get; set; } = "Untitled chart";
    public ChartKind Kind { get; set; } = ChartKind.Line;
    public List<string> Labels { get; set; } = new();
    public List<ChartSeries> Series { get; set; } = new();
    public bool ShowLegend { get; set; } = true;
    public bool? LogarithmicX { get; set; }
    public bool? LogarithmicY { get; set; }
    public ChartAxisRange? XAxisRange { get; set; }
    public ChartAxisRange? YAxisRange { get; set; }
    public List<Guid>? SecondarySeriesIDs { get; set; }
    public List<ChartErrorBar>? ErrorBars { get; set; }
    public List<ChartAnnotation>? Annotations { get; set; }
    public ChartTrendLine? TrendLine { get; set; }
    public Guid? SourceTableID { get; set; }
    public bool? LiveSource { get; set; }
    public string? XAxisLabel { get; set; }
    public string? YAxisLabel { get; set; }

    public static readonly string[] Palette =
    {
        "#2F6B4F", "#3D6B8C", "#A3543F", "#7D5A6B",
        "#8A7A32", "#2C7A7B", "#6B5CA5", "#9A5B32",
    };

    public bool UsesLogarithmicX => LogarithmicX == true;
    public bool UsesLogarithmicY => LogarithmicY == true;

    public List<ChartSeries> EvaluatedSeries(IReadOnlyDictionary<string, double>? parameters = null) =>
        Series.Select(series => new ChartSeries
        {
            Id = series.Id,
            Name = series.Name,
            ColorHex = series.ColorHex,
            Values = series.EvaluatedValues(parameters),
            Expressions = series.Expressions,
        }).ToList();

    public void Normalize()
    {
        var count = Labels.Count;
        for (var index = 0; index < Series.Count; index++)
        {
            var series = Series[index];
            while (series.Values.Count < count) series.Values.Add(0);
            if (series.Values.Count > count) series.Values.RemoveRange(count, series.Values.Count - count);
            for (var i = 0; i < series.Values.Count; i++)
            {
                if (!double.IsFinite(series.Values[i])) series.Values[i] = 0;
            }
            if (series.Expressions is not null)
            {
                while (series.Expressions.Count < count) series.Expressions.Add("");
                if (series.Expressions.Count > count)
                    series.Expressions.RemoveRange(count, series.Expressions.Count - count);
            }
            if (string.IsNullOrWhiteSpace(series.Name)) series.Name = $"Series {index + 1}";
        }
        if (XAxisRange is not null) XAxisRange = XAxisRange.Normalized();
        if (YAxisRange is not null) YAxisRange = YAxisRange.Normalized();
        if (ErrorBars is not null)
        {
            foreach (var bar in ErrorBars)
            {
                var expected = Series.FirstOrDefault(s => s.Id == bar.SeriesID)?.Values.Count ?? count;
                while (bar.Lower.Count < expected) bar.Lower.Add(0);
                while (bar.Upper.Count < expected) bar.Upper.Add(0);
                if (bar.Lower.Count > expected) bar.Lower.RemoveRange(expected, bar.Lower.Count - expected);
                if (bar.Upper.Count > expected) bar.Upper.RemoveRange(expected, bar.Upper.Count - expected);
                for (var i = 0; i < Math.Min(bar.Lower.Count, bar.Upper.Count); i++)
                {
                    if (!double.IsFinite(bar.Lower[i])) bar.Lower[i] = 0;
                    if (!double.IsFinite(bar.Upper[i])) bar.Upper[i] = 0;
                    if (bar.Lower[i] > bar.Upper[i]) (bar.Lower[i], bar.Upper[i]) = (bar.Upper[i], bar.Lower[i]);
                }
            }
        }
        SecondarySeriesIDs = SecondarySeriesIDs?.Where(id => Series.Any(s => s.Id == id)).ToList();
        Annotations = Annotations?.Where(a => a.SeriesIndex < Series.Count && a.PointIndex < count).ToList();
        if (TrendLine is not null && (TrendLine.SeriesIndex < 0 || TrendLine.SeriesIndex >= Series.Count))
            TrendLine = null;
    }

    public List<double> TrendValues(ChartTrendLine trend)
    {
        if (trend.SeriesIndex < 0 || trend.SeriesIndex >= Series.Count) return new List<double>();
        var values = Series[trend.SeriesIndex].Values;
        var n = values.Count;
        if (n <= 1) return values.ToList();
        var meanX = (n - 1) / 2.0;
        var meanY = values.Average();

        switch (trend.Kind)
        {
            case ChartTrendKind.Linear:
            {
                double numerator = 0, denominator = 0;
                for (var i = 0; i < n; i++)
                {
                    numerator += (i - meanX) * (values[i] - meanY);
                    denominator += Math.Pow(i - meanX, 2);
                }
                var slope = denominator == 0 ? 0 : numerator / denominator;
                var intercept = meanY - slope * meanX;
                return Enumerable.Range(0, n).Select(i => intercept + slope * i).ToList();
            }
            case ChartTrendKind.Quadratic:
            {
                double sx = 0, sx2 = 0, sx3 = 0, sx4 = 0, sy = 0, sxy = 0, sx2y = 0;
                for (var i = 0; i < n; i++)
                {
                    var x = (double)i;
                    sx += x; sx2 += x * x; sx3 += x * x * x; sx4 += x * x * x * x;
                    sy += values[i]; sxy += x * values[i]; sx2y += x * x * values[i];
                }
                var solution = Solve3x3(sx4, sx3, sx2, sx3, sx2, sx, sx2, sx, n, sx2y, sxy, sy);
                if (solution is null) return Enumerable.Repeat(meanY, n).ToList();
                var (a, b, c) = solution.Value;
                return Enumerable.Range(0, n).Select(i => a * i * i + b * i + c).ToList();
            }
            default:
            {
                if (values.Any(v => v <= 0)) return Enumerable.Repeat(meanY, n).ToList();
                var logs = values.Select(v => Math.Log(v)).ToList();
                var meanLog = logs.Average();
                double numerator = 0, denominator = 0;
                for (var i = 0; i < n; i++)
                {
                    numerator += (i - meanX) * (logs[i] - meanLog);
                    denominator += Math.Pow(i - meanX, 2);
                }
                var slope = denominator == 0 ? 0 : numerator / denominator;
                var intercept = meanLog - slope * meanX;
                return Enumerable.Range(0, n).Select(i => Math.Exp(intercept + slope * i)).ToList();
            }
        }
    }

    private static (double, double, double)? Solve3x3(
        double a, double b, double c, double d, double e, double f,
        double g, double h, double i, double v1, double v2, double v3)
    {
        var determinant = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g);
        if (Math.Abs(determinant) <= 1e-12) return null;
        var dx = v1 * (e * i - f * h) - b * (v2 * i - f * v3) + c * (v2 * h - e * v3);
        var dy = a * (v2 * i - f * v3) - v1 * (d * i - f * g) + c * (d * v3 - v2 * g);
        var dz = a * (e * v3 - v2 * h) - b * (d * v3 - v2 * g) + v1 * (d * h - e * g);
        return (dx / determinant, dy / determinant, dz / determinant);
    }

    public static ChartData Starter(ChartKind kind = ChartKind.Line) => new()
    {
        Title = "Weekly focus",
        Kind = kind,
        Labels = new List<string> { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" },
        Series = new List<ChartSeries>
        {
            new("Deep work", new[] { 3.2, 4.1, 2.8, 5.2, 4.4, 2.1, 1.4 }, "#2F6B4F"),
            new("Admin", new[] { 1.1, 1.6, 2.2, 0.8, 1.4, 0.6, 0.4 }, "#6B9E78"),
        },
    };

    public static ChartData CompositionStarter() => new()
    {
        Title = "Where the time went",
        Kind = ChartKind.Donut,
        Labels = new List<string> { "Writing", "Drawing", "Reading", "Research" },
        Series = new List<ChartSeries> { new("Hours", new double[] { 9, 6, 4, 3 }, "#2F6B4F") },
    };
}

// MARK: - Graphs

public sealed class GraphViewport
{
    public double XMin { get; set; } = -10;
    public double XMax { get; set; } = 10;
    public double YMin { get; set; } = -6;
    public double YMax { get; set; } = 6;

    public GraphViewport() { }
    public GraphViewport(double xMin, double xMax, double yMin, double yMax)
    {
        XMin = xMin; XMax = xMax; YMin = yMin; YMax = yMax;
    }

    public double XSpan => XMax - XMin;
    public double YSpan => YMax - YMin;

    public static GraphViewport Standard => new();
    public static GraphViewport Trigonometric => new(-2 * Math.PI, 2 * Math.PI, -3, 3);
    public static GraphViewport UnitCircle => new(-2, 2, -2, 2);
    public static GraphViewport Calculus => new(-5, 5, -4, 6);

    public GraphViewport Normalized()
    {
        var copy = new GraphViewport(XMin, XMax, YMin, YMax);
        if (!double.IsFinite(copy.XMin) || !double.IsFinite(copy.XMax)) { copy.XMin = -10; copy.XMax = 10; }
        if (!double.IsFinite(copy.YMin) || !double.IsFinite(copy.YMax)) { copy.YMin = -6; copy.YMax = 6; }
        if (copy.XMax <= copy.XMin) copy.XMax = copy.XMin + 1;
        if (copy.YMax <= copy.YMin) copy.YMax = copy.YMin + 1;
        const double minimumSpan = 1e-9;
        if (copy.XSpan < minimumSpan) copy.XMax = copy.XMin + minimumSpan;
        if (copy.YSpan < minimumSpan) copy.YMax = copy.YMin + minimumSpan;
        const double maximumSpan = 1e12;
        if (copy.XSpan > maximumSpan) { copy.XMin = -maximumSpan / 2; copy.XMax = maximumSpan / 2; }
        if (copy.YSpan > maximumSpan) { copy.YMin = -maximumSpan / 2; copy.YMax = maximumSpan / 2; }
        return copy;
    }

    public GraphViewport Zoomed(double factor, double? anchorX = null, double? anchorY = null)
    {
        var view = Normalized();
        var scale = Math.Clamp(factor, 0.02, 50);
        var ax = anchorX ?? (view.XMin + view.XMax) / 2;
        var ay = anchorY ?? (view.YMin + view.YMax) / 2;
        return new GraphViewport(
            ax - (ax - view.XMin) * scale,
            ax + (view.XMax - ax) * scale,
            ay - (ay - view.YMin) * scale,
            ay + (view.YMax - ay) * scale).Normalized();
    }

    public GraphViewport Panned(double dx, double dy) =>
        new GraphViewport(XMin + dx, XMax + dx, YMin + dy, YMax + dy).Normalized();
}

public sealed class GraphFunction
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Label { get; set; } = "f";
    public string Expression { get; set; } = "x^2";
    public string ColorHex { get; set; } = ChartData.Palette[0];
    public bool IsVisible { get; set; } = true;
    public bool ShowsDerivative { get; set; }

    public string DisplayLabel => string.IsNullOrWhiteSpace(Label) ? "f" : Label.Trim();
    public bool HasValidExpression => MathExpression.TryCompile(Expression, out _);
}

public sealed class GraphParameter
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Name { get; set; } = "a";
    public double Value { get; set; } = 1;
    public double Minimum { get; set; } = -5;
    public double Maximum { get; set; } = 5;
    public double Step { get; set; } = 0.1;

    public void Clamp()
    {
        if (!double.IsFinite(Minimum)) Minimum = -5;
        if (!double.IsFinite(Maximum)) Maximum = 5;
        if (Maximum < Minimum) (Minimum, Maximum) = (Maximum, Minimum);
        if (Maximum - Minimum < 1e-9) Maximum = Minimum + 1;
        if (!double.IsFinite(Step) || Step <= 0) Step = (Maximum - Minimum) / 100;
        if (!double.IsFinite(Value)) Value = Minimum;
        Value = Math.Clamp(Value, Minimum, Maximum);
    }

    public string DisplayName => string.IsNullOrWhiteSpace(Name) ? "a" : Name.Trim();
}

public sealed class ImplicitRelation
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Equation { get; set; } = "x^2 + y^2 = 25";
    public string ColorHex { get; set; } = ChartData.Palette[1];
    public bool IsVisible { get; set; } = true;

    public bool HasValidEquation
    {
        get
        {
            var sides = Equation.Split('=', 2);
            return sides.Length == 2 && sides.All(s => MathExpression.TryCompile(s, out _));
        }
    }

    public double Residual(double x, double y, IReadOnlyDictionary<string, double>? parameters = null)
    {
        var sides = Equation.Split('=', 2);
        if (sides.Length != 2
            || !MathExpression.TryCompile(sides[0], out var left)
            || !MathExpression.TryCompile(sides[1], out var right))
            return double.NaN;
        var values = new Dictionary<string, double>(parameters ?? new Dictionary<string, double>())
        {
            ["x"] = x,
            ["y"] = y,
        };
        return left.Evaluate(values) - right.Evaluate(values);
    }
}

public sealed class ParametricCurve
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Label { get; set; } = "p";
    public string XExpression { get; set; } = "cos(t)";
    public string YExpression { get; set; } = "sin(t)";
    public double TMin { get; set; }
    public double TMax { get; set; } = 2 * Math.PI;
    public string ColorHex { get; set; } = ChartData.Palette[2];
    public bool IsVisible { get; set; } = true;

    public bool HasValidExpressions =>
        MathExpression.TryCompile(XExpression, out _) && MathExpression.TryCompile(YExpression, out _);
}

public sealed class PolarCurve
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Label { get; set; } = "r";
    public string Expression { get; set; } = "1 + cos(x)";
    public double ThetaMin { get; set; }
    public double ThetaMax { get; set; } = 2 * Math.PI;
    public string ColorHex { get; set; } = ChartData.Palette[3];
    public bool IsVisible { get; set; } = true;

    public bool HasValidExpression => MathExpression.TryCompile(Expression, out _);
}

public sealed class GraphAnnotation
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Text { get; set; } = "Label";
    public double X { get; set; }
    public double Y { get; set; }
    public string ColorHex { get; set; } = ChartData.Palette[4];
}

public sealed class GeometryPoint
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Name { get; set; } = "A";
    public double X { get; set; }
    public double Y { get; set; }
    public bool IsMovable { get; set; } = true;
}

public sealed class GeometrySegment
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid StartID { get; set; }
    public Guid EndID { get; set; }
    public string ColorHex { get; set; } = ChartData.Palette[0];
}

public sealed class GeometryCircle
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid CenterID { get; set; }
    public Guid ThroughID { get; set; }
    public string ColorHex { get; set; } = ChartData.Palette[1];
}

public sealed class GeometryConstruction
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Title { get; set; } = "Construction";
    public List<GeometryPoint> Points { get; set; } = new();
    public List<GeometrySegment> Segments { get; set; } = new();
    public List<GeometryCircle> Circles { get; set; } = new();

    public void Normalize()
    {
        var names = new HashSet<string>();
        for (var i = 0; i < Points.Count; i++)
        {
            if (string.IsNullOrWhiteSpace(Points[i].Name))
                Points[i].Name = ((char)('A' + i % 26)).ToString();
            if (!names.Add(Points[i].Name))
            {
                Points[i].Name += $"'{i}";
                names.Add(Points[i].Name);
            }
            if (!double.IsFinite(Points[i].X)) Points[i].X = 0;
            if (!double.IsFinite(Points[i].Y)) Points[i].Y = 0;
        }
        var ids = Points.Select(p => p.Id).ToHashSet();
        Segments = Segments.Where(s => ids.Contains(s.StartID) && ids.Contains(s.EndID)).ToList();
        Circles = Circles.Where(c => ids.Contains(c.CenterID) && ids.Contains(c.ThroughID)).ToList();
    }
}

public sealed class GraphData
{
    public string Title { get; set; } = "Function graph";
    public List<GraphFunction> Functions { get; set; } = new() { new GraphFunction() };
    public List<GraphParameter> Parameters { get; set; } = new();
    public GraphViewport Viewport { get; set; } = GraphViewport.Standard;
    public GraphViewport HomeViewport { get; set; } = GraphViewport.Standard;
    public bool ShowsGrid { get; set; } = true;
    public bool ShowsAxes { get; set; } = true;
    public bool ShowsKeyPoints { get; set; } = true;
    public List<ImplicitRelation>? ImplicitRelations { get; set; }
    public List<ParametricCurve>? ParametricCurves { get; set; }
    public List<PolarCurve>? PolarCurves { get; set; }
    public List<GraphAnnotation>? Annotations { get; set; }
    public List<GeometryConstruction>? Constructions { get; set; }

    public static readonly string[] Palette = ChartData.Palette;

    public static GraphData Starter() => new()
    {
        Title = "Function graph",
        Functions = new List<GraphFunction> { new() { Label = "f", Expression = "x^2", ColorHex = Palette[0] } },
        Viewport = new GraphViewport(-6, 6, -2, 10),
    };

    public static GraphData CalculusStarter() => new()
    {
        Title = "Calculus",
        Functions = new List<GraphFunction> { new() { Label = "f", Expression = "x^3 - 3x", ColorHex = Palette[0] } },
        Viewport = GraphViewport.Calculus,
    };

    public static GraphData TrigonometricStarter() => new()
    {
        Title = "Trigonometry",
        Functions = new List<GraphFunction>
        {
            new() { Label = "f", Expression = "sin(x)", ColorHex = Palette[0] },
            new() { Label = "g", Expression = "cos(x)", ColorHex = Palette[1] },
        },
        Viewport = GraphViewport.Trigonometric,
    };

    public Dictionary<string, double> ParameterValues =>
        Parameters.Where(p => !string.IsNullOrWhiteSpace(p.Name))
            .GroupBy(p => p.Name)
            .ToDictionary(g => g.Key, g => g.First().Value);

    public List<GraphFunction> VisibleFunctions => Functions.Where(f => f.IsVisible).ToList();

    public void Normalize()
    {
        if (!double.IsFinite(Viewport.XSpan) || Viewport.XSpan <= 0) Viewport = GraphViewport.Standard;
        Viewport = Viewport.Normalized();
        HomeViewport = HomeViewport.Normalized();

        var seen = new HashSet<string>();
        var reserved = new HashSet<string> { "x", "e", "pi", "π", "tau", "τ", "phi", "φ" };
        foreach (var parameter in Parameters)
        {
            parameter.Clamp();
            var name = parameter.Name.Trim();
            if (string.IsNullOrEmpty(name) || reserved.Contains(name) || !seen.Add(name))
            {
                parameter.Name = NextParameterName(seen);
                seen.Add(parameter.Name);
            }
        }
        for (var i = 0; i < Functions.Count; i++)
        {
            if (string.IsNullOrWhiteSpace(Functions[i].Label)) Functions[i].Label = "f";
            if (string.IsNullOrWhiteSpace(Functions[i].ColorHex))
                Functions[i].ColorHex = Palette[i % Palette.Length];
            if (string.IsNullOrWhiteSpace(Functions[i].Expression)) Functions[i].Expression = "x";
        }
        if (string.IsNullOrWhiteSpace(Title)) Title = "Function graph";
        if (ImplicitRelations is not null)
        {
            for (var i = 0; i < ImplicitRelations.Count; i++)
            {
                ImplicitRelations[i].Equation = ImplicitRelations[i].Equation.Trim();
                if (string.IsNullOrWhiteSpace(ImplicitRelations[i].ColorHex))
                    ImplicitRelations[i].ColorHex = Palette[i % Palette.Length];
            }
        }
        if (ParametricCurves is not null)
        {
            foreach (var curve in ParametricCurves)
            {
                if (!double.IsFinite(curve.TMin)) curve.TMin = 0;
                if (!double.IsFinite(curve.TMax)) curve.TMax = 2 * Math.PI;
                if (curve.TMax <= curve.TMin) curve.TMax = curve.TMin + 1;
            }
        }
        if (PolarCurves is not null)
        {
            foreach (var curve in PolarCurves)
            {
                if (!double.IsFinite(curve.ThetaMin)) curve.ThetaMin = 0;
                if (!double.IsFinite(curve.ThetaMax)) curve.ThetaMax = 2 * Math.PI;
                if (curve.ThetaMax <= curve.ThetaMin) curve.ThetaMax = curve.ThetaMin + 1;
            }
        }
        Annotations = Annotations?.Where(a => double.IsFinite(a.X) && double.IsFinite(a.Y)).ToList();
        if (Constructions is not null)
        {
            foreach (var construction in Constructions) construction.Normalize();
        }
    }

    private string NextParameterName(HashSet<string> taken)
    {
        var used = new HashSet<string>(taken);
        foreach (var name in Parameters.Select(p => p.Name)) used.Add(name);
        foreach (var character in "abcdefghijklmnopqrstuvwxyz")
        {
            var name = character.ToString();
            if (name != "x" && !used.Contains(name)) return name;
        }
        return "a";
    }

    public string NextFunctionLabel()
    {
        var used = Functions.Select(f => f.DisplayLabel).ToHashSet();
        foreach (var candidate in new[] { "f", "g", "h", "p", "q", "r", "s" })
        {
            if (!used.Contains(candidate)) return candidate;
        }
        return $"f{Functions.Count + 1}";
    }
}

// MARK: - Canvas items

public abstract class ItemPayload
{
    public abstract string Tag { get; }
}

public sealed class ParagraphPayload : ItemPayload
{
    public override string Tag => "paragraph";
    public ParagraphData Value { get; set; } = new();
}

public sealed class DrawingPayload : ItemPayload
{
    public override string Tag => "drawing";
    public DrawingData Value { get; set; } = new();
}

public sealed class ChartPayload : ItemPayload
{
    public override string Tag => "chart";
    public ChartData Value { get; set; } = new();
}

public sealed class GraphPayload : ItemPayload
{
    public override string Tag => "graph";
    public GraphData Value { get; set; } = new();
}

public sealed class ImagePayload : ItemPayload
{
    public override string Tag => "image";
    public ImageData Value { get; set; } = new();
}

public sealed class TextBoxPayload : ItemPayload
{
    public override string Tag => "textBox";
    public TextBoxData Value { get; set; } = new();
}

public sealed class CanvasAnchor
{
    public Guid ParagraphID { get; set; }
    public double OffsetY { get; set; }

    public CanvasAnchor() { }
    public CanvasAnchor(Guid paragraphId, double offsetY = 0)
    {
        ParagraphID = paragraphId;
        OffsetY = offsetY;
    }
}

public sealed class CanvasItem
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public double X { get; set; }
    public double Y { get; set; }
    public double Width { get; set; }
    public double Height { get; set; }
    public ItemPayload Kind { get; set; } = new ParagraphPayload();
    public CanvasAnchor? Anchor { get; set; }
    public Guid? GroupID { get; set; }
    public bool? Locked { get; set; }
    public int? Layer { get; set; }

    public ParagraphData? Paragraph => (Kind as ParagraphPayload)?.Value;
    public DrawingData? Drawing => (Kind as DrawingPayload)?.Value;
    public ChartData? Chart => (Kind as ChartPayload)?.Value;
    public GraphData? Graph => (Kind as GraphPayload)?.Value;
    public ImageData? Image => (Kind as ImagePayload)?.Value;
    public TextBoxData? TextBox => (Kind as TextBoxPayload)?.Value;

    public bool IsDrawing => Drawing is not null;
    public bool CanAnchor => Image is not null || Chart is not null || Graph is not null;
    public bool IsLocked => Locked == true;
    public int ResolvedLayer => Layer ?? 0;
    public bool IsFloating => CanAnchor || IsDrawing || TextBox is not null;
    public double MaxX => X + Width;
    public double MaxY => Y + Height;

    public static CanvasItem NewParagraph(double x, double y, double width, string markdown = "") => new()
    {
        X = x, Y = y, Width = width, Height = 48,
        Kind = new ParagraphPayload { Value = new ParagraphData(markdown) },
    };
}

public sealed class CanvasDocument
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Title { get; set; } = "Untitled";
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;
    public List<CanvasItem> Items { get; set; } = new();
    public Dictionary<string, string>? Frontmatter { get; set; }
    public bool? IsFavorite { get; set; }
    public bool? IsPinned { get; set; }
    public CanvasPageSize? PageSize { get; set; }
    public string? TemplateName { get; set; }
    public DateTime? LastOpenedAt { get; set; }

    public CanvasPageSize ResolvedPageSize => PageSize ?? CanvasPageSize.A4;
    public bool Favorite => IsFavorite == true;
    public bool Pinned => IsPinned == true;

    public static CanvasDocument Blank()
    {
        var document = new CanvasDocument();
        document.Items.Add(CanvasItem.NewParagraph(PageMetrics.Margin, 96, PageMetrics.ColumnWidth));
        return document;
    }

    public List<CanvasItem> Paragraphs => Items.Where(i => i.Paragraph is not null).ToList();
    public List<CanvasItem> DrawingItems => Items.Where(i => i.Drawing is not null).ToList();
    public List<CanvasItem> ImageItems => Items.Where(i => i.Image is not null).ToList();
    public List<CanvasItem> TextBoxItems => Items.Where(i => i.TextBox is not null).ToList();
    public List<CanvasItem> GraphItems => Items.Where(i => i.Graph is not null).ToList();

    public double MaxContentX => Items.Count == 0 ? 0 : Items.Max(i => i.MaxX);
    public double MaxContentY => Items.Count == 0 ? 0 : Items.Max(i => i.MaxY);

    public List<string> Tags
    {
        get
        {
            var result = new SortedSet<string>(StringComparer.Ordinal);
            var front = FrontmatterValue("tags") ?? FrontmatterValue("tag");
            if (front is not null)
            {
                foreach (var tag in front.Split(new[] { ',', ' ', '\n', '\t' }, StringSplitOptions.RemoveEmptyEntries))
                {
                    var clean = tag.Trim('#', '[', ']', '"', '\'').Trim();
                    if (!string.IsNullOrEmpty(clean)) result.Add(clean.ToLowerInvariant());
                }
            }
            foreach (var paragraph in Paragraphs)
                foreach (var tag in MarkdownParser.ExtractTags(paragraph.Paragraph!.Markdown)) result.Add(tag);
            foreach (var box in TextBoxItems)
                foreach (var tag in MarkdownParser.ExtractTags(box.TextBox!.Text)) result.Add(tag);
            return result.ToList();
        }
    }

    public string? FrontmatterValue(string key)
    {
        if (Frontmatter is null) return null;
        if (Frontmatter.TryGetValue(key, out var exact)) return exact;
        return Frontmatter.FirstOrDefault(pair => string.Equals(pair.Key, key, StringComparison.OrdinalIgnoreCase)).Value;
    }

    public CanvasItem? ItemById(Guid id) => Items.FirstOrDefault(i => i.Id == id);

    public void UpdateItem(Guid id, Action<CanvasItem> transform)
    {
        var item = ItemById(id);
        if (item is null) return;
        transform(item);
        UpdatedAt = DateTime.UtcNow;
    }

    public void RemoveItem(Guid id)
    {
        Items.RemoveAll(i => i.Id == id);
        UpdatedAt = DateTime.UtcNow;
    }

    public string? SuggestedTitle()
    {
        var ordered = Paragraphs.OrderBy(p => Math.Abs(p.Y - Paragraphs.Min(x => x.Y)) > 12 ? p.Y : p.Y)
            .ThenBy(p => p.X)
            .ToList();
        ordered = Paragraphs
            .OrderBy(p => p.Y)
            .ThenBy(p => p.X)
            .ToList();
        foreach (var item in ordered)
        {
            if (item.Paragraph is null) continue;
            var title = MarkdownParser.TitleCandidate(item.Paragraph.Markdown);
            if (!string.IsNullOrWhiteSpace(title)) return title;
        }
        var chart = Items.Select(i => i.Chart).FirstOrDefault(c => c is not null && !string.IsNullOrWhiteSpace(c.Title));
        if (chart is not null) return chart.Title;
        var graph = Items.Select(i => i.Graph).FirstOrDefault(g => g is not null && !string.IsNullOrWhiteSpace(g.Title));
        return graph?.Title;
    }

    public string MarkdownExport()
    {
        var ordered = Items.Where(i => i.Paragraph is not null || i.Chart is not null || i.Graph is not null
                || i.Image is not null || i.TextBox is not null)
            .Select((item, index) => (item, index))
            .OrderBy(tuple => tuple.item.Y)
            .ThenBy(tuple => tuple.item.X)
            .ThenBy(tuple => tuple.index)
            .Select(tuple => tuple.item)
            .ToList();
        var pieces = new List<string>();
        foreach (var item in ordered)
        {
            if (item.Paragraph is { } paragraph)
            {
                var text = paragraph.Markdown.Trim();
                if (!string.IsNullOrEmpty(text)) pieces.Add(text);
            }
            else if (item.Image is { } image)
            {
                pieces.Add($"![[{image.FileName}]]");
            }
            else if (item.TextBox is { } box)
            {
                var text = box.Text.Trim();
                if (!string.IsNullOrEmpty(text)) pieces.Add(text);
            }
            else if (item.Chart is { } chart)
            {
                var caption = $"> Chart — **{(string.IsNullOrWhiteSpace(chart.Title) ? "Untitled chart" : chart.Title)}**";
                caption += $" _{chart.Kind.DisplayName()}_";
                pieces.Add(caption);
            }
            else if (item.Graph is { } graph)
            {
                var caption = $"> Graph — **{(string.IsNullOrWhiteSpace(graph.Title) ? "Function graph" : graph.Title)}**";
                var expressions = graph.Functions.Where(f => f.IsVisible)
                    .Select(f => $"{f.DisplayLabel}(x) = {f.Expression}").ToList();
                if (expressions.Count > 0) caption += $" _{string.Join("; ", expressions)}_";
                pieces.Add(caption);
            }
        }
        var output = "";
        if (Frontmatter is { Count: > 0 })
        {
            output += "---\n";
            foreach (var key in Frontmatter.Keys.OrderBy(k => k, StringComparer.Ordinal))
                output += $"{key}: {Frontmatter[key]}\n";
            output += "---\n\n";
        }
        return output + string.Join("\n\n", pieces) + "\n";
    }

    public int WordCount => Items.Sum(item =>
    {
        if (item.Paragraph is { } paragraph)
            return MarkdownParser.PlainText(paragraph.Markdown).Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Length;
        if (item.TextBox is { } box)
            return box.Text.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Length;
        return 0;
    });

    public CanvasDocument Clone()
    {
        var data = InkdownJson.Serialize(this);
        return InkdownJson.Deserialize<CanvasDocument>(data)
            ?? throw new InvalidOperationException("Could not clone document.");
    }
}

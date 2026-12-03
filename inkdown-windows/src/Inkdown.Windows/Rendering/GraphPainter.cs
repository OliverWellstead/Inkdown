using System.Globalization;
using Avalonia;
using Avalonia.Media;
using Inkdown.Core;

namespace Inkdown.Windows.Rendering;

public static class GraphPainter
{
    private static readonly FontFamily Family = new("Segoe UI");
    private static readonly FontFamily MathFamily = new("Cambria Math");

    public static void Draw(DrawingContext context, GraphData graph, Rect bounds, bool dark,
        ColorVisionMode mode, IReadOnlyList<GraphCurve>? curves = null,
        IReadOnlyList<GraphKeyPoint>? keyPoints = null)
    {
        if (bounds.Width < 30 || bounds.Height < 30) return;
        var viewport = graph.Viewport.Normalized();
        var text = new SolidColorBrush(Color.Parse(dark ? "#EEEAE2" : "#26241F"));
        var muted = new SolidColorBrush(Color.Parse(dark ? "#9C978C" : "#6B675E"));
        var rule = new SolidColorBrush(Color.Parse(dark ? "#3A3730" : "#DED9CF"));
        var axis = new SolidColorBrush(Color.Parse(dark ? "#827D72" : "#8E887B"));
        var accent = new SolidColorBrush(Color.Parse(dark ? "#7DCE9F" : "#2F6B4F"));

        using var clip = context.PushClip(new Rect(bounds.X, bounds.Y, bounds.Width, bounds.Height));
        Point Map(double x, double y) => new(
            bounds.X + (x - viewport.XMin) / viewport.XSpan * bounds.Width,
            bounds.Y + (viewport.YMax - y) / viewport.YSpan * bounds.Height);

        var xStep = NiceStep(viewport.XSpan, Math.Max(2, (int)(bounds.Width / 70)));
        var yStep = NiceStep(viewport.YSpan, Math.Max(2, (int)(bounds.Height / 55)));

        if (graph.ShowsGrid)
        {
            var gridPen = new Pen(rule, 0.7);
            var firstX = Math.Ceiling(viewport.XMin / xStep) * xStep;
            for (var x = firstX; x <= viewport.XMax; x += xStep)
            {
                var point = Map(x, viewport.YMin);
                context.DrawLine(gridPen, new Point(point.X, bounds.Y), new Point(point.X, bounds.Bottom));
            }
            var firstY = Math.Ceiling(viewport.YMin / yStep) * yStep;
            for (var y = firstY; y <= viewport.YMax; y += yStep)
            {
                var point = Map(viewport.XMin, y);
                context.DrawLine(gridPen, new Point(bounds.X, point.Y), new Point(bounds.Right, point.Y));
            }
        }

        if (graph.ShowsAxes)
        {
            var axisPen = new Pen(axis, 1.1);
            if (viewport.YMin <= 0 && viewport.YMax >= 0)
            {
                var origin = Map(0, 0);
                context.DrawLine(axisPen, new Point(bounds.X, origin.Y), new Point(bounds.Right, origin.Y));
            }
            if (viewport.XMin <= 0 && viewport.XMax >= 0)
            {
                var origin = Map(0, 0);
                context.DrawLine(axisPen, new Point(origin.X, bounds.Y), new Point(origin.X, bounds.Bottom));
            }
            var labelSize = Math.Clamp(bounds.Height * 0.028, 8.5, 11);
            var firstX = Math.Ceiling(viewport.XMin / xStep) * xStep;
            for (var x = firstX; x <= viewport.XMax; x += xStep)
            {
                if (Math.Abs(x) < xStep * 1e-6) continue;
                var point = Map(x, 0);
                if (point.Y < bounds.Y || point.Y > bounds.Bottom) continue;
                var label = Text(Format(x), labelSize, muted);
                // A label centred on the first or last tick would hang outside the
                // clipped plot area and lose its outer digits.
                var labelX = Math.Clamp(point.X - label.Width / 2, bounds.X + 1,
                    Math.Max(bounds.X + 1, bounds.Right - label.Width - 1));
                context.DrawText(label, new Point(labelX,
                    Math.Min(bounds.Bottom - label.Height - 2, point.Y + 4)));
            }
            var firstY = Math.Ceiling(viewport.YMin / yStep) * yStep;
            for (var y = firstY; y <= viewport.YMax; y += yStep)
            {
                if (Math.Abs(y) < yStep * 1e-6) continue;
                var point = Map(0, y);
                if (point.X < bounds.X || point.X > bounds.Right) continue;
                var label = Text(Format(y), labelSize, muted);
                var labelY = Math.Clamp(point.Y - label.Height / 2, bounds.Y + 1,
                    Math.Max(bounds.Y + 1, bounds.Bottom - label.Height - 1));
                context.DrawText(label, new Point(Math.Max(bounds.X + 2, point.X + 5), labelY));
            }
        }

        curves ??= GraphPlotter.Curves(graph);
        foreach (var curve in curves)
        {
            if (curve.Points.Count < 2) continue;
            var color = Color.Parse(mode.Mapped(curve.ColorHex, dark));
            var brush = new SolidColorBrush(color);
            var pen = curve.IsDerivative
                ? new Pen(brush, 1.2, new DashStyle(new[] { 4.0, 3.0 }, 0))
                : new Pen(brush, curve.FunctionID == Guid.Empty ? 1 : 1.8);
            var geometry = new StreamGeometry();
            using (var geometryContext = geometry.Open())
            {
                geometryContext.BeginFigure(Map(curve.Points[0].X, curve.Points[0].Y), false);
                foreach (var point in curve.Points.Skip(1))
                    geometryContext.LineTo(Map(point.X, point.Y));
                geometryContext.EndFigure(false);
            }
            context.DrawGeometry(null, pen, geometry);
        }

        if (graph.ShowsKeyPoints)
        {
            keyPoints ??= GraphPlotter.KeyPoints(graph);
            var labelSize = Math.Clamp(bounds.Height * 0.03, 8.5, 11);
            foreach (var point in keyPoints)
            {
                var mapped = Map(point.Point.X, point.Point.Y);
                if (!new Rect(bounds.X, bounds.Y, bounds.Width, bounds.Height).Contains(mapped)) continue;
                var fill = point.Kind == GraphKeyPointKind.Intersection
                    ? new SolidColorBrush(Color.Parse(dark ? "#E0B083" : "#A3543F"))
                    : accent;
                context.DrawEllipse(fill, new Pen(new SolidColorBrush(Color.Parse(dark ? "#101010" : "#FFFFFF")), 1),
                    mapped, 3, 3);
                if (point.Kind != GraphKeyPointKind.YIntercept)
                {
                    var label = Text($"({Format(point.Point.X)}, {Format(point.Point.Y)})", labelSize,
                        new SolidColorBrush(Color.Parse(dark ? "#D8D2C4" : "#5C564B")));
                    context.DrawText(label, new Point(
                        Math.Min(mapped.X + 5, Math.Max(bounds.X + 1, bounds.Right - label.Width - 1)),
                        Math.Max(bounds.Y + 1, mapped.Y - label.Height - 2)));
                }
            }
        }

        foreach (var annotation in graph.Annotations ?? new List<GraphAnnotation>())
        {
            var mapped = Map(annotation.X, annotation.Y);
            var label = Text(annotation.Text, 10.5, new SolidColorBrush(
                Color.Parse(mode.Mapped(annotation.ColorHex, dark))), FontWeight.SemiBold);
            context.DrawText(label, new Point(mapped.X + 4, mapped.Y - label.Height - 2));
            context.DrawEllipse(new SolidColorBrush(Color.Parse(mode.Mapped(annotation.ColorHex, dark))),
                null, mapped, 2.4, 2.4);
        }

        foreach (var construction in graph.Constructions ?? new List<GeometryConstruction>())
        {
            var points = construction.Points.ToDictionary(point => point.Id, point => Map(point.X, point.Y));
            foreach (var circle in construction.Circles)
            {
                if (!points.TryGetValue(circle.CenterID, out var center)
                    || !points.TryGetValue(circle.ThroughID, out var through)) continue;
                var radius = Math.Sqrt(Math.Pow(center.X - through.X, 2) + Math.Pow(center.Y - through.Y, 2));
                context.DrawEllipse(null,
                    new Pen(new SolidColorBrush(Color.Parse(mode.Mapped(circle.ColorHex, dark))), 1.2),
                    center, radius, radius);
            }
            foreach (var segment in construction.Segments)
            {
                if (!points.TryGetValue(segment.StartID, out var start)
                    || !points.TryGetValue(segment.EndID, out var end)) continue;
                context.DrawLine(new Pen(new SolidColorBrush(Color.Parse(mode.Mapped(segment.ColorHex, dark))), 1.4),
                    start, end);
            }
            foreach (var point in construction.Points)
            {
                if (!points.TryGetValue(point.Id, out var mapped)) continue;
                context.DrawEllipse(accent, null, mapped, 3, 3);
                var label = Text(point.Name, 10, text, FontWeight.SemiBold);
                context.DrawText(label, new Point(mapped.X + 4, mapped.Y - label.Height - 2));
            }
        }

        var invalid = graph.Functions.Where(function => !function.IsVisible || function.HasValidExpression).Count();
        var hasVisibleFunctions = graph.Functions.Any(function => function.IsVisible && function.HasValidExpression);
        var hasOtherCurves = (graph.ImplicitRelations?.Any(relation => relation.IsVisible && relation.HasValidEquation) ?? false)
            || (graph.ParametricCurves?.Any(curve => curve.IsVisible && curve.HasValidExpressions) ?? false)
            || (graph.PolarCurves?.Any(curve => curve.IsVisible && curve.HasValidExpression) ?? false);
        if (!hasVisibleFunctions && !hasOtherCurves)
        {
            var message = Text("No valid expressions", 12, muted);
            context.DrawText(message, new Point(bounds.Center.X - message.Width / 2, bounds.Center.Y - message.Height / 2));
        }
    }

    public static string Format(double value)
    {
        var absolute = Math.Abs(value);
        if (absolute >= 1_000_000 || (absolute > 0 && absolute < 0.001))
            return value.ToString("0.##E+0", CultureInfo.InvariantCulture);
        return value.ToString("0.###", CultureInfo.InvariantCulture);
    }

    private static double NiceStep(double span, int targetTicks)
    {
        if (span <= 0 || !double.IsFinite(span)) return 1;
        var raw = span / Math.Max(1, targetTicks);
        var power = Math.Pow(10, Math.Floor(Math.Log10(raw)));
        var normalized = raw / power;
        var step = normalized switch
        {
            <= 1 => 1,
            <= 2 => 2,
            <= 5 => 5,
            _ => 10,
        };
        return step * power;
    }

    private static FormattedText Text(string value, double size, IBrush brush,
        FontWeight weight = FontWeight.Normal)
    {
        return new FormattedText(value, CultureInfo.CurrentCulture, FlowDirection.LeftToRight,
            new Typeface(Family, FontStyle.Normal, weight), size, brush);
    }
}

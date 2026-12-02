using System.Globalization;
using Avalonia;
using Avalonia.Media;
using Inkdown.Core;

namespace Inkdown.Windows.Rendering;

/// <summary>Draws all fourteen chart kinds with native vector graphics.</summary>
public static class ChartPainter
{
    private static readonly FontFamily Family = new("Segoe UI");

    public static void Draw(DrawingContext context, ChartData source, Rect bounds,
        bool dark, ColorVisionMode mode)
    {
        if (bounds.Width < 40 || bounds.Height < 40) return;
        var chart = InkdownJson.Deserialize<ChartData>(InkdownJson.Serialize(source)) ?? new ChartData();
        chart.Normalize();
        var text = new SolidColorBrush(Color.Parse(dark ? "#EEEAE2" : "#26241F"));
        var muted = new SolidColorBrush(Color.Parse(dark ? "#9C978C" : "#6B675E"));
        var rule = new SolidColorBrush(Color.Parse(dark ? "#3A3730" : "#DED9CF"));
        var accent = new SolidColorBrush(Color.Parse(dark
            ? (mode == ColorVisionMode.Standard ? "#7DCE9F" : mode.PageAccentDarkHex())
            : (mode == ColorVisionMode.Standard ? "#2F6B4F" : mode.PageAccentHex())));

        using var clip = context.PushClip(new Rect(bounds.X, bounds.Y, bounds.Width, bounds.Height));
        var titleSize = Math.Clamp(bounds.Height * 0.045, 12, 18);
        var top = bounds.Y;
        if (!string.IsNullOrWhiteSpace(chart.Title))
        {
            var title = Text(chart.Title, titleSize, text, FontWeight.SemiBold, bounds.Width - 8);
            context.DrawText(title, new Point(bounds.X + 2, top));
            top += title.Height + 4;
        }

        var dataSeries = chart.EvaluatedSeries();
        if (dataSeries.Count == 0 || chart.Labels.Count == 0)
        {
            var empty = Text("No data yet — double-click to edit", 12, muted);
            context.DrawText(empty, new Point(bounds.X + 12, bounds.Y + bounds.Height / 2));
            return;
        }

        var isPie = chart.Kind is ChartKind.Pie or ChartKind.Donut;
        var legendHeight = 0.0;
        if (chart.ShowLegend && !isPie)
        {
            legendHeight = DrawLegend(context, dataSeries, bounds, top, text, muted, mode, dark);
            top += legendHeight + 4;
        }

        var labelSize = Math.Clamp(bounds.Height * 0.033, 9, 11);
        if (isPie)
        {
            DrawPie(context, chart, dataSeries, bounds, top, text, muted, accent, mode, dark, labelSize);
            return;
        }

        var left = bounds.X + 46;
        var bottom = bounds.Y + bounds.Height - 26;
        var plot = new Rect(left, top + 4, Math.Max(20, bounds.Right - left - 12),
            Math.Max(20, bottom - top - 4));

        if (chart.Kind is ChartKind.Histogram)
        {
            DrawHistogram(context, chart, dataSeries, plot, text, muted, rule, mode, dark, labelSize);
            return;
        }

        var values = chart.Kind is ChartKind.StackedArea or ChartKind.StackedBar
            ? StackedTotals(chart, dataSeries)
            : dataSeries.SelectMany(series => series.Values).ToList();
        if (chart.ErrorBars is not null)
            values.AddRange(chart.ErrorBars.SelectMany(bar => bar.Lower.Concat(bar.Upper)));
        var includeZero = chart.Kind is ChartKind.Bar or ChartKind.StackedBar or ChartKind.HorizontalBar
            or ChartKind.Area or ChartKind.StackedArea;
        var min = values.Count == 0 ? 0 : values.Min();
        var max = values.Count == 0 ? 1 : values.Max();
        if (includeZero) { min = Math.Min(0, min); max = Math.Max(0, max); }
        if (chart.YAxisRange is not null)
        {
            var range = chart.YAxisRange.Normalized();
            min = range.Min;
            max = range.Max;
        }
        if (min == max) { min -= 1; max += 1; }
        var padding = (max - min) * 0.08;
        if (chart.YAxisRange is null && !chart.UsesLogarithmicY) { min -= padding; max += padding; }
        if (chart.UsesLogarithmicY)
        {
            var dataMin = values.Where(value => value > 0).DefaultIfEmpty(0.1).Min();
            var dataMax = values.Where(value => value > 0).DefaultIfEmpty(1).Max();
            (min, max) = ChartGeometry.LogDomain(min, max, dataMin, dataMax);
        }

        DrawYAxis(context, plot, min, max, chart.UsesLogarithmicY, text, muted, rule, labelSize);
        DrawXAxis(context, chart, plot, text, muted, rule, labelSize);

        var xMin = 0.0;
        var xMax = Math.Max(1, chart.Labels.Count - 1);
        Point Project(int index, double value)
        {
            var (x, y) = ChartGeometry.Project(index, value, xMin, xMax, min, max,
                plot.X, plot.Y, plot.Width, plot.Height, chart.UsesLogarithmicY);
            return new Point(x, y);
        }

        var band = plot.Width / Math.Max(1, chart.Labels.Count);
        var primarySeries = chart.SecondarySeriesIDs is null
            ? dataSeries
            : dataSeries.Where(series => !chart.SecondarySeriesIDs.Contains(series.Id)).ToList();
        if (primarySeries.Count == 0) primarySeries = dataSeries;
        var secondary = chart.SecondarySeriesIDs is null
            ? new List<ChartSeries>()
            : dataSeries.Where(series => chart.SecondarySeriesIDs.Contains(series.Id)).ToList();

        switch (chart.Kind)
        {
            case ChartKind.Line:
            case ChartKind.SmoothLine:
            case ChartKind.StepLine:
            case ChartKind.Area:
            case ChartKind.StackedArea:
            case ChartKind.Scatter:
            case ChartKind.DotPlot:
            {
                if (chart.Kind == ChartKind.StackedArea)
                {
                    DrawStackedArea(context, chart, primarySeries, plot, Project, mode, dark, min);
                }
                else
                {
                    foreach (var series in primarySeries)
                        DrawSeries(context, chart, series, plot, Project, mode, dark,
                            chart.Kind == ChartKind.Area);
                }
                foreach (var series in secondary)
                    DrawSeries(context, chart, series, plot, Project, mode, dark, false, secondary: true);
                break;
            }
            case ChartKind.Bar:
            case ChartKind.StackedBar:
            case ChartKind.HorizontalBar:
            {
                DrawBars(context, chart, primarySeries, plot, band, Project, mode, dark);
                break;
            }
            case ChartKind.BoxPlot:
            {
                DrawBoxPlot(context, chart, dataSeries, plot, text, muted, rule, mode, dark);
                break;
            }
            case ChartKind.Pie:
            case ChartKind.Donut:
                break;
        }

        if (chart.TrendLine is not null && chart.Kind.SupportsTrendLine())
        {
            var trend = chart.TrendValues(chart.TrendLine);
            if (trend.Count > 1)
            {
                var color = new SolidColorBrush(Color.Parse(dark ? "#D8D2C4" : "#5C564B"));
                var geometry = new StreamGeometry();
                using (var geometryContext = geometry.Open())
                {
                    geometryContext.BeginFigure(Project(0, trend[0]), false);
                    for (var index = 1; index < trend.Count; index++)
                        geometryContext.LineTo(Project(index, trend[index]));
                    geometryContext.EndFigure(false);
                }
                context.DrawGeometry(null, Dashed(color, 1.5), geometry);
            }
        }

        if (chart.ErrorBars is not null && chart.Kind.SupportsErrorBars())
        {
            foreach (var bar in chart.ErrorBars)
            {
                var series = dataSeries.FirstOrDefault(item => item.Id == bar.SeriesID);
                if (series is null) continue;
                var brush = new SolidColorBrush(Color.Parse(mode.Mapped(series.ColorHex, dark)));
                var pen = new Pen(brush, 1);
                for (var index = 0; index < series.Values.Count; index++)
                {
                    var center = Project(index, series.Values[index]);
                    var lower = Project(index, bar.LowerValueAt(index));
                    var upper = Project(index, bar.UpperValueAt(index));
                    context.DrawLine(pen, new Point(center.X, lower.Y), new Point(center.X, upper.Y));
                    context.DrawLine(pen, new Point(center.X - 4, lower.Y), new Point(center.X + 4, lower.Y));
                    context.DrawLine(pen, new Point(center.X - 4, upper.Y), new Point(center.X + 4, upper.Y));
                }
            }
        }

        if (chart.Annotations is not null)
        {
            foreach (var annotation in chart.Annotations)
            {
                if (annotation.SeriesIndex >= dataSeries.Count) continue;
                var series = dataSeries[annotation.SeriesIndex];
                if (annotation.PointIndex >= series.Values.Count) continue;
                var point = Project(annotation.PointIndex, series.Values[annotation.PointIndex]);
                var label = Text(annotation.Text, labelSize, text);
                context.DrawText(label, new Point(point.X + 4, point.Y - label.Height - 3));
            }
        }

        DrawAxisTitles(context, chart, bounds, plot, text, muted, labelSize);
    }

    private static void DrawSeries(DrawingContext context, ChartData chart, ChartSeries series,
        Rect plot, Func<int, double, Point> project, ColorVisionMode mode, bool dark,
        bool area, bool secondary = false)
    {
        var color = Color.Parse(mode.Mapped(series.ColorHex, dark));
        var brush = new SolidColorBrush(color);
        var pen = new Pen(brush, secondary ? 1.4 : 1.8, secondary ? new DashStyle(new[] { 4.0, 3.0 }, 0) : null);
        var points = series.Values.Select((value, index) => project(index, value)).ToList();
        if (points.Count == 0) return;

        var kind = chart.Kind;
        if (kind == ChartKind.Scatter)
        {
            foreach (var point in points)
                context.DrawEllipse(brush, null, point, secondary ? 2.5 : 3.5, secondary ? 2.5 : 3.5);
            return;
        }
        if (kind == ChartKind.DotPlot)
        {
            foreach (var point in points)
                context.DrawEllipse(brush, null, point, 3.2, 3.2);
            return;
        }

        var geometry = new StreamGeometry();
        using (var geometryContext = geometry.Open())
        {
            if (area && kind is ChartKind.Area or ChartKind.StackedArea)
            {
                var baseline = project(0, Math.Min(0, series.Values.DefaultIfEmpty(0).Min()));
                geometryContext.BeginFigure(new Point(points[0].X, baseline.Y), true);
                geometryContext.LineTo(points[0]);
                for (var index = 1; index < points.Count; index++)
                    geometryContext.LineTo(points[index]);
                geometryContext.LineTo(new Point(points[^1].X, baseline.Y));
                geometryContext.EndFigure(true);
            }
            else
            {
                geometryContext.BeginFigure(points[0], false);
                for (var index = 1; index < points.Count; index++)
                {
                    if (kind == ChartKind.SmoothLine && index >= 2)
                    {
                        var previous = points[index - 1];
                        var control1 = new Point((points[index - 2].X + previous.X) / 2,
                            (points[index - 2].Y + previous.Y) / 2);
                        var control2 = new Point((previous.X + points[index].X) / 2,
                            (previous.Y + points[index].Y) / 2);
                        geometryContext.CubicBezierTo(control1, control2, points[index]);
                    }
                    else if (kind == ChartKind.StepLine)
                    {
                        geometryContext.LineTo(new Point(points[index].X, points[index - 1].Y));
                        geometryContext.LineTo(points[index]);
                    }
                    else geometryContext.LineTo(points[index]);
                }
                geometryContext.EndFigure(false);
            }
        }
        if (area && kind is ChartKind.Area or ChartKind.StackedArea)
        {
            var fill = new SolidColorBrush(color, 0.22);
            context.DrawGeometry(fill, pen, geometry);
        }
        else
        {
            using (context.PushClip(new Rect(plot.X - 2, plot.Y - 6, plot.Width + 4, plot.Height + 12)))
                context.DrawGeometry(null, pen, geometry);
        }
        if (chart.Kind is ChartKind.Line or ChartKind.SmoothLine or ChartKind.StepLine || secondary)
        {
            if (points.Count <= 40)
                foreach (var point in points) context.DrawEllipse(brush, null, point, 2.2, 2.2);
        }
    }

    private static void DrawStackedArea(DrawingContext context, ChartData chart, List<ChartSeries> series,
        Rect plot, Func<int, double, Point> project, ColorVisionMode mode, bool dark, double min)
    {
        var cumulative = new double[chart.Labels.Count];
        foreach (var item in series)
        {
            var color = Color.Parse(mode.Mapped(item.ColorHex, dark));
            var brush = new SolidColorBrush(color);
            var upper = new List<Point>();
            var lower = new List<Point>();
            for (var index = 0; index < chart.Labels.Count; index++)
            {
                var value = index < item.Values.Count ? item.Values[index] : 0;
                var baseValue = cumulative[index];
                upper.Add(project(index, baseValue + value));
                lower.Add(project(index, baseValue));
                cumulative[index] += value;
            }
            var geometry = new StreamGeometry();
            using (var geometryContext = geometry.Open())
            {
                geometryContext.BeginFigure(lower[0], true);
                foreach (var point in lower) geometryContext.LineTo(point);
                for (var index = upper.Count - 1; index >= 0; index--)
                    geometryContext.LineTo(upper[index]);
                geometryContext.EndFigure(true);
            }
            context.DrawGeometry(new SolidColorBrush(color, 0.45), new Pen(brush, 1.2), geometry);
        }
    }

    private static void DrawBars(DrawingContext context, ChartData chart, List<ChartSeries> series,
        Rect plot, double band, Func<int, double, Point> project, ColorVisionMode mode, bool dark)
    {
        var groups = chart.Labels.Count;
        var stacked = chart.Kind == ChartKind.StackedBar;
        var horizontal = chart.Kind == ChartKind.HorizontalBar;
        var groupWidth = horizontal ? plot.Height / Math.Max(1, groups) : band;
        var barWidth = stacked ? groupWidth * 0.62 : Math.Max(2, groupWidth * 0.72 / Math.Max(1, series.Count));
        var positives = new double[groups];
        var negatives = new double[groups];
        for (var seriesIndex = 0; seriesIndex < series.Count; seriesIndex++)
        {
            var item = series[seriesIndex];
            var color = Color.Parse(mode.Mapped(item.ColorHex, dark));
            var brush = new SolidColorBrush(color);
            for (var index = 0; index < groups; index++)
            {
                var value = index < item.Values.Count ? item.Values[index] : 0;
                var offset = stacked
                    ? value >= 0 ? positives[index] : negatives[index]
                    : 0;
                var start = project(index, offset);
                var end = project(index, offset + value);
                if (horizontal)
                {
                    var top = plot.Y + index * groupWidth + (groupWidth - barWidth * series.Count) / 2
                        + (stacked ? 0 : seriesIndex * barWidth);
                    var x0 = start.X;
                    var x1 = end.X;
                    var rect = new Rect(Math.Min(x0, x1), top, Math.Max(2, Math.Abs(x1 - x0)), barWidth);
                    context.DrawRectangle(brush, null, rect, 2, 2);
                }
                else
                {
                    var center = plot.X + (index + 0.5) * band;
                    var left = stacked
                        ? center - barWidth / 2
                        : center - barWidth * series.Count / 2 + seriesIndex * barWidth;
                    var y0 = start.Y;
                    var y1 = end.Y;
                    var rect = new Rect(left, Math.Min(y0, y1), Math.Max(2, barWidth - 1), Math.Abs(y0 - y1));
                    context.DrawRectangle(brush, null, rect, 2, 2);
                }
                if (stacked)
                {
                    if (value >= 0) positives[index] += value;
                    else negatives[index] += value;
                }
            }
        }
    }

    private static void DrawBoxPlot(DrawingContext context, ChartData chart, List<ChartSeries> series,
        Rect plot, IBrush text, IBrush muted, IBrush rule, ColorVisionMode mode, bool dark)
    {
        var groups = chart.Labels.Count;
        var band = plot.Width / Math.Max(1, groups);
        foreach (var item in series)
        {
            var color = Color.Parse(mode.Mapped(item.ColorHex, dark));
            var brush = new SolidColorBrush(color);
            var pen = new Pen(brush, 1.4);
            for (var index = 0; index < groups; index++)
            {
                if (index >= item.Values.Count) break;
                var value = item.Values[index];
                var spread = Math.Max(0.1, Math.Abs(value) * 0.18 + 0.2);
                var q1 = value - spread;
                var q3 = value + spread;
                var minimum = value - spread * 2;
                var maximum = value + spread * 2;
                var centerX = plot.X + (index + 0.5) * band;
                var width = Math.Max(6, band * 0.34);
                var top = ValueY(plot, q3, minimum, maximum);
                var bottom = ValueY(plot, q1, minimum, maximum);
                context.DrawRectangle(new SolidColorBrush(color, 0.14), pen,
                    new Rect(centerX - width / 2, Math.Min(top, bottom), width, Math.Abs(bottom - top)));
                var medianY = ValueY(plot, value, minimum, maximum);
                context.DrawLine(pen, new Point(centerX - width / 2, medianY),
                    new Point(centerX + width / 2, medianY));
                context.DrawLine(new Pen(brush, 1), new Point(centerX, ValueY(plot, maximum, minimum, maximum)),
                    new Point(centerX, Math.Min(top, bottom)));
                context.DrawLine(new Pen(brush, 1), new Point(centerX, Math.Max(top, bottom)),
                    new Point(centerX, ValueY(plot, minimum, minimum, maximum)));
                context.DrawLine(new Pen(brush, 1), new Point(centerX - 4, ValueY(plot, minimum, minimum, maximum)),
                    new Point(centerX + 4, ValueY(plot, minimum, minimum, maximum)));
                context.DrawLine(new Pen(brush, 1), new Point(centerX - 4, ValueY(plot, maximum, minimum, maximum)),
                    new Point(centerX + 4, ValueY(plot, maximum, minimum, maximum)));
            }
        }

        double ValueY(Rect area, double value, double low, double high)
        {
            if (high == low) return area.Center.Y;
            return area.Bottom - (value - low) / (high - low) * area.Height;
        }
    }

    private static void DrawPie(DrawingContext context, ChartData chart, List<ChartSeries> series,
        Rect bounds, double top, IBrush text, IBrush muted, IBrush accent,
        ColorVisionMode mode, bool dark, double labelSize)
    {
        var values = series[0].Values.Select(value => Math.Max(0, value)).ToList();
        var total = values.Sum();
        if (total <= 0)
        {
            context.DrawText(Text("No positive values to chart", 12, muted),
                new Point(bounds.X + 12, top + 20));
            return;
        }
        var legendWidth = chart.ShowLegend ? Math.Min(190, bounds.Width * 0.36) : 0;
        var available = bounds.Width - legendWidth - 16;
        var diameter = Math.Min(available, bounds.Height - (top - bounds.Y) - 20);
        var radius = Math.Max(20, diameter / 2);
        var center = new Point(bounds.X + 12 + available / 2, top + (bounds.Height - (top - bounds.Y)) / 2);
        var start = -Math.PI / 2;
        for (var index = 0; index < values.Count; index++)
        {
            if (values[index] <= 0) continue;
            var sweep = values[index] / total * Math.PI * 2;
            var color = Color.Parse(mode.Mapped(series[0].ColorHex, dark));
            var palette = mode.Palette(dark);
            if (series[0].Values.Count > 1 || true)
                color = Color.Parse(palette[index % palette.Length]);
            var brush = new SolidColorBrush(color);
            var geometry = new StreamGeometry();
            using (var geometryContext = geometry.Open())
            {
                geometryContext.BeginFigure(center, true);
                const int steps = 64;
                for (var step = 0; step <= steps; step++)
                {
                    var angle = start + sweep * step / steps;
                    geometryContext.LineTo(new Point(center.X + Math.Cos(angle) * radius,
                        center.Y + Math.Sin(angle) * radius));
                }
                geometryContext.EndFigure(true);
            }
            context.DrawGeometry(brush, new Pen(new SolidColorBrush(Color.Parse(dark ? "#101010" : "#FFFFFF")), 1.2), geometry);
            if (chart.Kind == ChartKind.Donut)
            {
                var hole = new StreamGeometry();
                using (var geometryContext = hole.Open())
                {
                    geometryContext.BeginFigure(center, true);
                    const int steps = 64;
                    for (var step = 0; step <= steps; step++)
                    {
                        var angle = start + sweep * step / steps;
                        geometryContext.LineTo(new Point(center.X + Math.Cos(angle) * radius * 0.58,
                            center.Y + Math.Sin(angle) * radius * 0.58));
                    }
                    geometryContext.EndFigure(true);
                }
                context.DrawGeometry(new SolidColorBrush(Color.Parse(dark ? "#101010" : "#FFFFFF")), null, hole);
            }
            if (sweep > 0.22)
            {
                var mid = start + sweep / 2;
                var label = Text($"{values[index] / total:P0}", labelSize, new SolidColorBrush(Colors.White),
                    FontWeight.SemiBold);
                context.DrawText(label, new Point(center.X + Math.Cos(mid) * radius * 0.67 - label.Width / 2,
                    center.Y + Math.Sin(mid) * radius * 0.67 - label.Height / 2));
            }
            start += sweep;
        }
        if (chart.Kind == ChartKind.Donut)
        {
            var totalText = Text(total.ToString("0.##", CultureInfo.InvariantCulture), 16,
                new SolidColorBrush(Color.Parse(dark ? "#EEEAE2" : "#26241F")), FontWeight.SemiBold);
            context.DrawText(totalText, new Point(center.X - totalText.Width / 2,
                center.Y - totalText.Height / 2));
        }
        if (chart.ShowLegend)
        {
            var legendX = bounds.Right - legendWidth;
            var y = top + 8;
            for (var index = 0; index < chart.Labels.Count && index < 12; index++)
            {
                var color = Color.Parse(mode.Palette(dark)[index % mode.Palette().Length]);
                context.DrawRectangle(new SolidColorBrush(color), null, new Rect(legendX, y + 3, 8, 8), 2, 2);
                var label = Text(chart.Labels[index], labelSize, text, maxWidth: legendWidth - 16);
                context.DrawText(label, new Point(legendX + 12, y));
                y += label.Height + 5;
            }
        }
    }

    private static double DrawLegend(DrawingContext context, List<ChartSeries> series, Rect bounds,
        double y, IBrush text, IBrush muted, ColorVisionMode mode, bool dark)
    {
        var x = bounds.X + 2;
        var lineHeight = 15.0;
        foreach (var item in series)
        {
            var label = Text(item.Name, 10.5, text, maxWidth: 110);
            if (x + label.Width + 22 > bounds.Right && x > bounds.X + 2)
            {
                x = bounds.X + 2;
                y += lineHeight;
            }
            context.DrawRectangle(new SolidColorBrush(Color.Parse(mode.Mapped(item.ColorHex, dark))),
                null, new Rect(x, y + 4, 8, 8), 2, 2);
            context.DrawText(label, new Point(x + 12, y));
            x += label.Width + 24;
        }
        return y - bounds.Y + lineHeight;
    }

    private static void DrawYAxis(DrawingContext context, Rect plot, double min, double max,
        bool log, IBrush text, IBrush muted, IBrush rule, double size)
    {
        const int ticks = 4;
        for (var step = 0; step <= ticks; step++)
        {
            var fraction = step / (double)ticks;
            var value = log && min > 0
                ? Math.Exp(Math.Log(min) + (Math.Log(max) - Math.Log(min)) * fraction)
                : min + (max - min) * fraction;
            var y = plot.Bottom - plot.Height * fraction;
            context.DrawLine(new Pen(rule, 0.7), new Point(plot.X, y), new Point(plot.Right, y));
            var label = Text(FormatValue(value), size, muted);
            context.DrawText(label, new Point(plot.X - label.Width - 6, y - label.Height / 2));
        }
    }

    private static void DrawXAxis(DrawingContext context, ChartData chart, Rect plot,
        IBrush text, IBrush muted, IBrush rule, double size)
    {
        context.DrawLine(new Pen(rule, 1), new Point(plot.X, plot.Bottom), new Point(plot.Right, plot.Bottom));
        var count = chart.Labels.Count;
        var band = plot.Width / Math.Max(1, count);
        var every = Math.Max(1, (int)Math.Ceiling((double)count / Math.Max(2, (int)(plot.Width / 55))));
        for (var index = 0; index < count; index += every)
        {
            var label = Text(chart.Labels[index], size, muted, maxWidth: Math.Max(24, band * every - 4));
            var x = plot.X + (index + 0.5) * band - label.Width / 2;
            context.DrawText(label, new Point(x, plot.Bottom + 5));
        }
    }

    private static void DrawAxisTitles(DrawingContext context, ChartData chart, Rect bounds, Rect plot,
        IBrush text, IBrush muted, double size)
    {
        if (!string.IsNullOrWhiteSpace(chart.YAxisLabel))
        {
            var label = Text(chart.YAxisLabel, size, muted, maxWidth: 120);
            context.DrawText(label, new Point(plot.X - 2, plot.Y - label.Height - 2));
        }
        if (!string.IsNullOrWhiteSpace(chart.XAxisLabel))
        {
            var label = Text(chart.XAxisLabel, size, muted, maxWidth: bounds.Width - 20);
            context.DrawText(label, new Point(plot.Center.X - label.Width / 2, bounds.Bottom - label.Height - 1));
        }
    }

    private static void DrawHistogram(DrawingContext context, ChartData chart, List<ChartSeries> series,
        Rect plot, IBrush text, IBrush muted, IBrush rule, ColorVisionMode mode, bool dark,
        double labelSize)
    {
        var values = series.SelectMany(item => item.Values).Where(double.IsFinite).ToList();
        if (values.Count == 0) return;
        var minimum = chart.XAxisRange?.Normalized().Min ?? values.Min();
        var maximum = chart.XAxisRange?.Normalized().Max ?? values.Max();
        if (minimum == maximum) maximum = minimum + 1;
        var bins = new int[10];
        foreach (var value in values)
        {
            var index = (int)Math.Floor((value - minimum) / (maximum - minimum) * bins.Length);
            bins[Math.Clamp(index, 0, bins.Length - 1)]++;
        }
        var maxCount = bins.Max();
        var color = Color.Parse(mode.Mapped(series[0].ColorHex, dark));
        var band = plot.Width / bins.Length;
        for (var index = 0; index < bins.Length; index++)
        {
            var height = maxCount == 0 ? 0 : bins[index] / (double)maxCount * plot.Height;
            context.DrawRectangle(new SolidColorBrush(color, 0.72),
                new Pen(new SolidColorBrush(color), 1),
                new Rect(plot.X + index * band + 1, plot.Bottom - height, band - 2, height));
            if (index % 2 == 0)
            {
                var edge = minimum + (maximum - minimum) * index / bins.Length;
                var label = Text(FormatValue(edge), labelSize, muted);
                context.DrawText(label, new Point(plot.X + index * band, plot.Bottom + 5));
            }
        }
        context.DrawLine(new Pen(rule, 1), new Point(plot.X, plot.Bottom), new Point(plot.Right, plot.Bottom));
        for (var step = 0; step <= 4; step++)
        {
            var y = plot.Bottom - plot.Height * step / 4;
            var label = Text((maxCount * step / 4.0).ToString("0"), labelSize, muted);
            context.DrawText(label, new Point(plot.X - label.Width - 6, y - label.Height / 2));
        }
    }

    private static List<double> StackedTotals(ChartData chart, List<ChartSeries> series)
    {
        var totals = new List<double>();
        for (var index = 0; index < chart.Labels.Count; index++)
        {
            var positive = 0.0;
            var negative = 0.0;
            foreach (var item in series)
            {
                var value = index < item.Values.Count ? item.Values[index] : 0;
                if (value >= 0) positive += value; else negative += value;
            }
            totals.Add(positive);
            totals.Add(negative);
        }
        return totals;
    }

    private static FormattedText Text(string value, double size, IBrush brush,
        FontWeight weight = FontWeight.Normal, double maxWidth = double.MaxValue)
    {
        var text = new FormattedText(value, CultureInfo.CurrentCulture, FlowDirection.LeftToRight,
            new Typeface(Family, FontStyle.Normal, weight), size, brush);
        if (double.IsFinite(maxWidth) && maxWidth > 0) text.MaxTextWidth = maxWidth;
        return text;
    }

    private static string FormatValue(double value)
    {
        var absolute = Math.Abs(value);
        if (absolute >= 1_000_000 || (absolute > 0 && absolute < 0.001))
            return value.ToString("0.##E+0", CultureInfo.InvariantCulture);
        if (absolute >= 1000) return value.ToString("0,0", CultureInfo.InvariantCulture);
        return value.ToString("0.##", CultureInfo.InvariantCulture);
    }

    private static Pen Dashed(IBrush brush, double width) =>
        new(brush, width, new DashStyle(new[] { 4.0, 3.0 }, 0));
}

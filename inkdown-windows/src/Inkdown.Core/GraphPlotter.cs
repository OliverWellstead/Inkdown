namespace Inkdown.Core;

public sealed class GraphCurve
{
    public string Id { get; init; } = "";
    public Guid FunctionID { get; init; }
    public string ColorHex { get; init; } = "#2F6B4F";
    public bool IsDerivative { get; init; }
    public List<Vec2> Points { get; init; } = new();
}

public enum GraphKeyPointKind
{
    Root,
    Intersection,
    YIntercept,
}

public sealed class GraphKeyPoint
{
    public string Id { get; init; } = "";
    public Vec2 Point { get; init; }
    public GraphKeyPointKind Kind { get; init; }
    public List<Guid> FunctionIDs { get; init; } = new();
}

public static class GraphPlotter
{
    public static List<GraphCurve> Curves(GraphData graph, int sampleCount = 900)
    {
        var viewport = graph.Viewport.Normalized();
        var parameters = graph.ParameterValues;
        var count = Math.Max(64, sampleCount);
        var curves = new List<GraphCurve>();

        foreach (var function in graph.Functions.Where(f => f.IsVisible))
        {
            if (!MathExpression.TryCompile(function.Expression, out var expression)) continue;
            var runs = Segments(count, viewport.XMin, viewport.XMax, viewport,
                x => expression.Evaluate(x, parameters));
            for (var index = 0; index < runs.Count; index++)
            {
                curves.Add(new GraphCurve
                {
                    Id = $"{function.Id}-{index}",
                    FunctionID = function.Id,
                    ColorHex = function.ColorHex,
                    Points = runs[index],
                });
            }

            if (function.ShowsDerivative)
            {
                var derivativeRuns = Segments(count, viewport.XMin, viewport.XMax, viewport, x =>
                {
                    var step = Math.Max(1e-6, Math.Abs(x) * 1e-5);
                    var lower = expression.Evaluate(x - step, parameters);
                    var upper = expression.Evaluate(x + step, parameters);
                    return (upper - lower) / (2 * step);
                });
                for (var index = 0; index < derivativeRuns.Count; index++)
                {
                    curves.Add(new GraphCurve
                    {
                        Id = $"{function.Id}-d{index}",
                        FunctionID = function.Id,
                        ColorHex = function.ColorHex,
                        IsDerivative = true,
                        Points = derivativeRuns[index],
                    });
                }
            }
        }

        foreach (var relation in graph.ImplicitRelations ?? new List<ImplicitRelation>())
        {
            if (!relation.IsVisible) continue;
            var segments = ImplicitSegments(relation, viewport, parameters, 64);
            for (var index = 0; index < segments.Count; index++)
            {
                curves.Add(new GraphCurve
                {
                    Id = $"{relation.Id}-i{index}",
                    FunctionID = relation.Id,
                    ColorHex = relation.ColorHex,
                    Points = segments[index],
                });
            }
        }

        foreach (var curve in graph.ParametricCurves ?? new List<ParametricCurve>())
        {
            if (!curve.IsVisible
                || !MathExpression.TryCompile(curve.XExpression, out var xExpression)
                || !MathExpression.TryCompile(curve.YExpression, out var yExpression)) continue;
            var points = new List<Vec2>(count + 1);
            for (var step = 0; step <= count; step++)
            {
                var t = curve.TMin + (curve.TMax - curve.TMin) * step / count;
                var values = new Dictionary<string, double>(parameters) { ["t"] = t };
                points.Add(new Vec2(xExpression.Evaluate(values), yExpression.Evaluate(values)));
            }
            var runs = PolylineRuns(points, viewport);
            for (var index = 0; index < runs.Count; index++)
            {
                curves.Add(new GraphCurve
                {
                    Id = $"{curve.Id}-p{index}",
                    FunctionID = curve.Id,
                    ColorHex = curve.ColorHex,
                    Points = runs[index],
                });
            }
        }

        foreach (var curve in graph.PolarCurves ?? new List<PolarCurve>())
        {
            if (!curve.IsVisible || !MathExpression.TryCompile(curve.Expression, out var expression)) continue;
            var points = new List<Vec2>(count + 1);
            for (var step = 0; step <= count; step++)
            {
                var theta = curve.ThetaMin + (curve.ThetaMax - curve.ThetaMin) * step / count;
                var values = new Dictionary<string, double>(parameters)
                {
                    ["x"] = theta,
                    ["theta"] = theta,
                };
                var radius = expression.Evaluate(values);
                points.Add(new Vec2(radius * Math.Cos(theta), radius * Math.Sin(theta)));
            }
            var runs = PolylineRuns(points, viewport);
            for (var index = 0; index < runs.Count; index++)
            {
                curves.Add(new GraphCurve
                {
                    Id = $"{curve.Id}-r{index}",
                    FunctionID = curve.Id,
                    ColorHex = curve.ColorHex,
                    Points = runs[index],
                });
            }
        }
        return curves;
    }

    public static List<List<Vec2>> ImplicitSegments(ImplicitRelation relation, GraphViewport viewport,
        IReadOnlyDictionary<string, double>? parameters = null, int gridCount = 64)
    {
        var view = viewport.Normalized();
        var sides = relation.Equation.Split('=', 2);
        if (sides.Length != 2
            || !MathExpression.TryCompile(sides[0], out var left)
            || !MathExpression.TryCompile(sides[1], out var right)) return new List<List<Vec2>>();

        var values = new Dictionary<string, double>(parameters ?? new Dictionary<string, double>());
        var count = Math.Max(8, gridCount);
        var dx = view.XSpan / count;
        var dy = view.YSpan / count;

        double Residual(double x, double y)
        {
            values["x"] = x;
            values["y"] = y;
            return left.Evaluate(values) - right.Evaluate(values);
        }

        Vec2? Interpolate(Vec2 a, Vec2 b, double fa, double fb)
        {
            if (!double.IsFinite(fa) || !double.IsFinite(fb) || fa * fb > 0 || Math.Abs(fa - fb) <= 1e-12)
                return null;
            var t = fa / (fa - fb);
            return new Vec2(a.X + (b.X - a.X) * t, a.Y + (b.Y - a.Y) * t);
        }

        var segments = new List<List<Vec2>>();
        for (var row = 0; row < count; row++)
        {
            var y0 = view.YMin + row * dy;
            var y1 = y0 + dy;
            for (var column = 0; column < count; column++)
            {
                var x0 = view.XMin + column * dx;
                var x1 = x0 + dx;
                var bottomLeft = new Vec2(x0, y0);
                var bottomRight = new Vec2(x1, y0);
                var topLeft = new Vec2(x0, y1);
                var topRight = new Vec2(x1, y1);
                var fbl = Residual(x0, y0);
                var fbr = Residual(x1, y0);
                var ftl = Residual(x0, y1);
                var ftr = Residual(x1, y1);
                if (!new[] { fbl, fbr, ftl, ftr }.All(double.IsFinite)) continue;
                var crossings = new[]
                {
                    Interpolate(bottomLeft, bottomRight, fbl, fbr),
                    Interpolate(bottomRight, topRight, fbr, ftr),
                    Interpolate(topLeft, topRight, ftl, ftr),
                    Interpolate(bottomLeft, topLeft, fbl, ftl),
                }.Where(point => point is not null).Select(point => point!.Value).ToList();
                if (crossings.Count == 2) segments.Add(crossings);
                else if (crossings.Count == 4)
                {
                    segments.Add(new List<Vec2> { crossings[0], crossings[1] });
                    segments.Add(new List<Vec2> { crossings[2], crossings[3] });
                }
            }
        }
        return segments;
    }

    private static List<List<Vec2>> PolylineRuns(List<Vec2> points, GraphViewport viewport)
    {
        var margin = viewport.XSpan + viewport.YSpan;
        var runs = new List<List<Vec2>>();
        var current = new List<Vec2>();
        void Flush()
        {
            if (current.Count > 1) runs.Add(current);
            current = new List<Vec2>();
        }
        foreach (var point in points)
        {
            if (!double.IsFinite(point.X) || !double.IsFinite(point.Y)
                || point.X <= viewport.XMin - margin || point.X >= viewport.XMax + margin
                || point.Y <= viewport.YMin - margin || point.Y >= viewport.YMax + margin)
            {
                Flush();
                continue;
            }
            if (current.Count > 0 && current[^1].DistanceTo(point) > margin * 0.75) Flush();
            current.Add(point);
        }
        Flush();
        return runs;
    }

    private static List<List<Vec2>> Segments(int count, double start, double end,
        GraphViewport viewport, Func<double, double> value)
    {
        var span = viewport.YSpan;
        var softMinimum = viewport.YMin - span * 6;
        var softMaximum = viewport.YMax + span * 6;
        var result = new List<List<Vec2>>();
        var current = new List<Vec2>();
        Vec2? previous = null;
        void Flush()
        {
            if (current.Count > 1) result.Add(current);
            current = new List<Vec2>();
            previous = null;
        }
        for (var step = 0; step <= count; step++)
        {
            var x = start + (end - start) * step / count;
            var y = value(x);
            if (!double.IsFinite(y) || y > softMaximum || y < softMinimum)
            {
                Flush();
                continue;
            }
            if (previous is { } last && Math.Abs(y - last.Y) > span * 4
                && (last.Y - viewport.YMin) * (y - viewport.YMin) < 0)
            {
                Flush();
            }
            current.Add(new Vec2(x, y));
            previous = new Vec2(x, y);
        }
        Flush();
        return result;
    }

    public static List<GraphKeyPoint> KeyPoints(GraphData graph, int sampleCount = 640)
    {
        var viewport = graph.Viewport.Normalized();
        var parameters = graph.ParameterValues;
        var expressions = graph.Functions.Where(f => f.IsVisible)
            .Select(function => MathExpression.TryCompile(function.Expression, out var expression)
                ? (Function: function, Expression: expression) : (Function: function, Expression: (MathExpression?)null))
            .Where(item => item.Expression is not null)
            .Select(item => (item.Function, Expression: item.Expression!))
            .ToList();

        var points = new List<GraphKeyPoint>();
        var xTolerance = viewport.XSpan / 800;
        var yTolerance = viewport.YSpan / 800;

        void Record(Vec2 point, GraphKeyPointKind kind, List<Guid> ids)
        {
            if (!double.IsFinite(point.X) || !double.IsFinite(point.Y)) return;
            if (point.X < viewport.XMin - xTolerance || point.X > viewport.XMax + xTolerance
                || point.Y < viewport.YMin - yTolerance || point.Y > viewport.YMax + yTolerance) return;
            if (points.Any(existing => existing.Kind == kind
                && Math.Abs(existing.Point.X - point.X) < xTolerance
                && Math.Abs(existing.Point.Y - point.Y) < yTolerance)) return;
            points.Add(new GraphKeyPoint
            {
                Id = $"{kind}-{point.X}-{point.Y}-{string.Join("-", ids)}",
                Point = point,
                Kind = kind,
                FunctionIDs = ids,
            });
        }

        foreach (var item in expressions)
        {
            Vec2? previous = null;
            Vec2? older = null;
            for (var step = 0; step <= sampleCount; step++)
            {
                var x = viewport.XMin + viewport.XSpan * step / sampleCount;
                var y = item.Expression.Evaluate(x, parameters);
                if (!double.IsFinite(y))
                {
                    previous = null;
                    older = null;
                    continue;
                }
                var point = new Vec2(x, y);
                if (Math.Abs(y) <= viewport.YSpan * 1e-9)
                {
                    Record(new Vec2(x, 0), GraphKeyPointKind.Root, new List<Guid> { item.Function.Id });
                }
                else if (previous is { } last && last.Y * y < 0
                    && Bisect(candidate => item.Expression.Evaluate(candidate, parameters), last.X, x) is { } root)
                {
                    Record(new Vec2(root, 0), GraphKeyPointKind.Root, new List<Guid> { item.Function.Id });
                }

                if (older is { } before && previous is { } middle
                    && Math.Abs(before.Y) <= viewport.YSpan * 1e-3
                    && Math.Abs(before.Y) <= Math.Abs(middle.Y)
                    && Math.Abs(middle.Y) <= Math.Abs(y)
                    && before.Y * middle.Y >= 0 && middle.Y * y >= 0
                    && MinimizeAbsolute(candidate => item.Expression.Evaluate(candidate, parameters),
                        before.X, x, viewport.YSpan * 1e-6) is { } tangent)
                {
                    Record(new Vec2(tangent, 0), GraphKeyPointKind.Root, new List<Guid> { item.Function.Id });
                }

                older = previous;
                previous = point;
            }

            if (viewport.XMin <= 0 && viewport.XMax >= 0)
            {
                var intercept = item.Expression.Evaluate(0, parameters);
                if (double.IsFinite(intercept))
                    Record(new Vec2(0, intercept), GraphKeyPointKind.YIntercept, new List<Guid> { item.Function.Id });
            }
        }

        if (expressions.Count > 1)
        {
            for (var firstIndex = 0; firstIndex < expressions.Count - 1; firstIndex++)
            {
                for (var secondIndex = firstIndex + 1; secondIndex < expressions.Count; secondIndex++)
                {
                    var first = expressions[firstIndex];
                    var second = expressions[secondIndex];
                    (double X, double Delta)? previous = null;
                    for (var step = 0; step <= sampleCount; step++)
                    {
                        var x = viewport.XMin + viewport.XSpan * step / sampleCount;
                        var firstValue = first.Expression.Evaluate(x, parameters);
                        var secondValue = second.Expression.Evaluate(x, parameters);
                        if (!double.IsFinite(firstValue) || !double.IsFinite(secondValue))
                        {
                            previous = null;
                            continue;
                        }
                        var delta = firstValue - secondValue;
                        // Intersections can land exactly on a sample (both x=0
                        // and x=1 for x² and x), where a strict sign change
                        // never occurs. Treat a near-zero delta as a crossing.
                        if (Math.Abs(delta) <= viewport.YSpan * 1e-7)
                        {
                            Record(new Vec2(x, firstValue), GraphKeyPointKind.Intersection,
                                new List<Guid> { first.Function.Id, second.Function.Id });
                        }
                        else if (previous is { } last && last.Delta * delta < 0
                            && Bisect(candidate => first.Expression.Evaluate(candidate, parameters)
                                - second.Expression.Evaluate(candidate, parameters), last.X, x) is { } intersection)
                        {
                            var y = first.Expression.Evaluate(intersection, parameters);
                            Record(new Vec2(intersection, y), GraphKeyPointKind.Intersection,
                                new List<Guid> { first.Function.Id, second.Function.Id });
                        }
                        previous = (x, delta);
                    }
                }
            }
        }

        return points.OrderBy(point => point.Point.X).ToList();
    }

    private static double? MinimizeAbsolute(Func<double, double> function, double start, double end,
        double tolerance, int iterations = 48)
    {
        var lower = start;
        var upper = end;
        double Value(double x)
        {
            var y = function(x);
            return double.IsFinite(y) ? Math.Abs(y) : double.PositiveInfinity;
        }
        for (var i = 0; i < iterations; i++)
        {
            var first = lower + (upper - lower) / 3;
            var second = upper - (upper - lower) / 3;
            if (Value(first) < Value(second)) upper = second;
            else lower = first;
        }
        var candidate = (lower + upper) / 2;
        return Value(candidate) <= tolerance ? candidate : null;
    }

    private static double? Bisect(Func<double, double> function, double lower, double upper, int iterations = 64)
    {
        var low = lower;
        var high = upper;
        var lowValue = function(low);
        if (!double.IsFinite(lowValue)) return null;
        for (var i = 0; i < iterations; i++)
        {
            var middle = (low + high) / 2;
            var middleValue = function(middle);
            if (!double.IsFinite(middleValue)) return null;
            if (Math.Abs(middleValue) < 1e-12) return middle;
            if ((lowValue < 0 && middleValue > 0) || (lowValue > 0 && middleValue < 0)) high = middle;
            else { low = middle; lowValue = middleValue; }
        }
        return (low + high) / 2;
    }
}

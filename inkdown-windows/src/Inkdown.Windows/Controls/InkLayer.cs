using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Media;
using Inkdown.Core;
using Inkdown.Windows.Views;

namespace Inkdown.Windows.Controls;

/// <summary>An interactive ink surface above the page. Strokes become document items.</summary>
public sealed class InkLayer : Control
{
    private readonly Workspace _workspace;
    private readonly PageView _page;
    private DrawingData? _active;
    private bool _erasing;
    private bool _eraserPushed;
    private readonly List<Vec2> _lasso = new();
    private bool _lassoing;
    private bool _draggingSelection;
    private Vec2 _dragStart;
    private bool _dragPushed;
    private readonly Dictionary<Guid, (double X, double Y, DrawingData Drawing)> _dragOrigins = new();
    private readonly HashSet<Guid> _selected = new();

    public event EventHandler? SelectionChanged;
    public IReadOnlyCollection<Guid> SelectedIds => _selected;

    public InkLayer(Workspace workspace, PageView page)
    {
        _workspace = workspace;
        _page = page;
        ClipToBounds = true;
        IsHitTestVisible = false;
    }

    public DrawingTool? Tool { get; set; }
    public string InkColor { get; set; } = "#25221C";
    public double InkWidth { get; set; } = 2;
    public bool Filled { get; set; }
    public double Zoom { get; set; } = 1;
    public bool Dark { get; set; }
    public ColorVisionMode ColorVision { get; set; } = ColorVisionMode.Standard;

    public void Updated() => InvalidateVisual();

    private CanvasDocument? Document => _workspace.ActiveTab?.Document;

    private static IBrush Brush(string hex) => new SolidColorBrush(Color.Parse(hex));

    public override void Render(DrawingContext context)
    {
        base.Render(context);
        var document = Document;
        if (document is null) return;
        foreach (var item in document.DrawingItems)
        {
            if (item.Drawing is { } drawing) DrawDrawing(context, drawing);
        }
        if (_active is not null) DrawDrawing(context, _active);
        DrawSelection(context);
        if (_lasso.Count > 1)
        {
            var lasso = new StreamGeometry();
            using (var ctx = lasso.Open())
            {
                ctx.BeginFigure(Map(_lasso[0]), false);
                for (var index = 1; index < _lasso.Count; index++) ctx.LineTo(Map(_lasso[index]));
                ctx.EndFigure(false);
            }
            context.DrawGeometry(null, new Pen(
                new SolidColorBrush(Color.Parse("#3B7F5B")), 1.2,
                new DashStyle(new double[] { 4, 3 }, 0)), lasso);
        }
    }

    private void DrawSelection(DrawingContext context)
    {
        var document = Document;
        if (document is null || _selected.Count == 0) return;
        var pen = new Pen(new SolidColorBrush(Color.Parse("#3B7F5B")), 1.4,
            new DashStyle(new double[] { 4, 3 }, 0));
        foreach (var item in document.DrawingItems)
        {
            if (!_selected.Contains(item.Id) || item.Drawing is null) continue;
            var bounds = item.Drawing.Bounds;
            context.DrawRectangle(null, pen, new Rect(
                bounds.X * Zoom - 3, bounds.Y * Zoom - 3,
                Math.Max(4, bounds.Width * Zoom + 6), Math.Max(4, bounds.Height * Zoom + 6)));
        }
    }

    private void DrawDrawing(DrawingContext context, DrawingData drawing)
    {
        var color = Color.Parse(IsValidHex(drawing.ColorHex) ? drawing.ColorHex : "#25221C");
        if (Tool == DrawingTool.Highlighter || drawing.Tool == DrawingTool.Highlighter)
            color = Color.FromArgb(90, color.R, color.G, color.B);
        var brush = new SolidColorBrush(color);
        var depth = Math.Max(0.7, drawing.LineWidth * Zoom);
        var pen = new Pen(brush, depth, lineCap: PenLineCap.Round, lineJoin: PenLineJoin.Round);
        switch (drawing.Tool)
        {
            case DrawingTool.Pen:
            case DrawingTool.Highlighter:
            {
                if (drawing.Points.Count == 0) return;
                if (drawing.Points.Count == 1)
                {
                    context.DrawEllipse(brush, null, Map(drawing.Points[0]), depth / 2, depth / 2);
                    return;
                }
                var geometry = new StreamGeometry();
                using (var ctx = geometry.Open())
                {
                    ctx.BeginFigure(Map(drawing.Points[0]), false);
                    for (var index = 1; index < drawing.Points.Count; index++)
                        ctx.LineTo(Map(drawing.Points[index]));
                    ctx.EndFigure(false);
                }
                context.DrawGeometry(null, pen, geometry);
                break;
            }
            case DrawingTool.Line:
            case DrawingTool.Arrow:
            {
                var start = Map(drawing.Start);
                var end = Map(drawing.End);
                context.DrawLine(pen, start, end);
                if (drawing.Tool == DrawingTool.Arrow)
                {
                    var angle = Math.Atan2(end.Y - start.Y, end.X - start.X);
                    const double head = 11;
                    context.DrawLine(pen, end, new Point(end.X - Math.Cos(angle - 0.45) * head,
                        end.Y - Math.Sin(angle - 0.45) * head));
                    context.DrawLine(pen, end, new Point(end.X - Math.Cos(angle + 0.45) * head,
                        end.Y - Math.Sin(angle + 0.45) * head));
                }
                break;
            }
            case DrawingTool.Rectangle:
            {
                var rect = RectBetween(Map(drawing.Start), Map(drawing.End));
                context.DrawRectangle(drawing.Filled ? brush : null, pen, rect, 1, 1);
                break;
            }
            case DrawingTool.Ellipse:
            {
                var rect = RectBetween(Map(drawing.Start), Map(drawing.End));
                context.DrawEllipse(drawing.Filled ? brush : null, pen, rect.Center, rect.Width / 2, rect.Height / 2);
                break;
            }
            case DrawingTool.Diamond:
            {
                var rect = RectBetween(Map(drawing.Start), Map(drawing.End));
                var geometry = new StreamGeometry();
                using (var ctx = geometry.Open())
                {
                    ctx.BeginFigure(new Point(rect.Center.X, rect.Top), drawing.Filled);
                    ctx.LineTo(new Point(rect.Right, rect.Center.Y));
                    ctx.LineTo(new Point(rect.Center.X, rect.Bottom));
                    ctx.LineTo(new Point(rect.Left, rect.Center.Y));
                    ctx.EndFigure(true);
                }
                context.DrawGeometry(drawing.Filled ? brush : null, pen, geometry);
                break;
            }
        }
    }

    private Point Map(Vec2 point) => new(point.X * Zoom, point.Y * Zoom);

    private static Rect RectBetween(Point a, Point b) =>
        new(Math.Min(a.X, b.X), Math.Min(a.Y, b.Y), Math.Abs(a.X - b.X), Math.Abs(a.Y - b.Y));

    protected override void OnPointerPressed(PointerPressedEventArgs e)
    {
        base.OnPointerPressed(e);
        var document = Document;
        if (document is null || Tool is null) return;
        var point = e.GetCurrentPoint(this);
        if (!point.Properties.IsLeftButtonPressed) return;
        var pagePoint = new Vec2(point.Position.X / Zoom, point.Position.Y / Zoom);
        if (Tool == InkToolExtensions.EraserCompat)
        {
            _erasing = true;
            _eraserPushed = false;
            EraseAt(pagePoint);
            e.Pointer.Capture(this);
            e.Handled = true;
            return;
        }
        if (Tool == InkToolExtensions.LassoTool)
        {
            var additive = e.KeyModifiers.HasFlag(KeyModifiers.Shift);
            if (!additive && _selected.Count > 0
                && SelectionBounds().Contains(new Point(pagePoint.X, pagePoint.Y)))
            {
                BeginSelectionDrag(pagePoint);
            }
            else
            {
                if (!additive) ClearSelection();
                _lassoing = true;
                _lasso.Clear();
                _lasso.Add(pagePoint);
                InvalidateVisual();
            }
            e.Pointer.Capture(this);
            e.Handled = true;
            return;
        }
        _active = new DrawingData
        {
            Tool = Tool.Value,
            ColorHex = InkColor,
            LineWidth = InkWidth / Zoom,
            Filled = Filled,
            Start = pagePoint,
            End = pagePoint,
            Points = new List<Vec2> { pagePoint },
        };
        InvalidateVisual();
        e.Pointer.Capture(this);
        e.Handled = true;
    }

    protected override void OnPointerMoved(PointerEventArgs e)
    {
        base.OnPointerMoved(e);
        var document = Document;
        if (document is null) return;
        var position = e.GetPosition(this);
        var pagePoint = new Vec2(position.X / Zoom, position.Y / Zoom);
        if (_erasing)
        {
            EraseAt(pagePoint);
            e.Handled = true;
            return;
        }
        if (_lassoing)
        {
            if (_lasso.Count == 0 || _lasso[^1].DistanceTo(pagePoint) > 1)
            {
                _lasso.Add(pagePoint);
                InvalidateVisual();
            }
            e.Handled = true;
            return;
        }
        if (_draggingSelection)
        {
            DragSelection(pagePoint);
            e.Handled = true;
            return;
        }
        if (_active is null) return;
        if (_active.Tool.IsFreehand())
        {
            if (_active.Points.Count == 0 || _active.Points[^1].DistanceTo(pagePoint) > 0.8)
                _active.Points.Add(pagePoint);
        }
        else
        {
            _active.End = pagePoint;
        }
        InvalidateVisual();
        e.Handled = true;
    }

    protected override void OnPointerReleased(PointerReleasedEventArgs e)
    {
        base.OnPointerReleased(e);
        if (_erasing)
        {
            _erasing = false;
            if (_eraserPushed)
            {
                _workspace.MarkDirty();
                _workspace.SaveActive();
            }
            e.Pointer.Capture(null);
            return;
        }
        if (_lassoing)
        {
            _lassoing = false;
            FinishLasso(e.KeyModifiers.HasFlag(KeyModifiers.Shift));
            _lasso.Clear();
            e.Pointer.Capture(null);
            InvalidateVisual();
            e.Handled = true;
            return;
        }
        if (_draggingSelection)
        {
            _draggingSelection = false;
            _dragOrigins.Clear();
            e.Pointer.Capture(null);
            if (_dragPushed)
            {
                _workspace.MarkDirty();
                _workspace.SaveActive();
            }
            InvalidateVisual();
            e.Handled = true;
            return;
        }
        if (_active is null) return;
        var drawing = _active;
        _active = null;
        e.Pointer.Capture(null);
        InvalidateVisual();
        if (drawing.Tool.IsFreehand() && drawing.Points.Count < 2)
        {
            drawing.Points.Add(new Vec2(drawing.Points[0].X + 0.5, drawing.Points[0].Y + 0.5));
        }
        _workspace.PushUndo();
        _page.AddInkItem(drawing);
        _workspace.SaveActive();
    }

    private void EraseAt(Vec2 point)
    {
        var document = Document;
        if (document is null) return;
        var hits = document.DrawingItems
            .Where(item => item.Drawing is not null && item.Drawing.HitTest(point, 8))
            .ToList();
        if (hits.Count == 0) return;
        if (!_eraserPushed)
        {
            _workspace.PushUndo();
            _eraserPushed = true;
        }
        var added = new List<CanvasItem>();
        foreach (var item in hits)
        {
            var drawing = item.Drawing!;
            var runs = drawing.Tool.IsFreehand() ? SplitStroke(drawing, point, 9) : new List<DrawingData>();
            document.Items.Remove(item);
            _selected.Remove(item.Id);
            foreach (var run in runs)
            {
                var bounds = run.Bounds;
                added.Add(new CanvasItem
                {
                    X = bounds.X,
                    Y = bounds.Y,
                    Width = Math.Max(2, bounds.Width),
                    Height = Math.Max(2, bounds.Height),
                    Kind = new DrawingPayload { Value = run },
                    GroupID = null,
                });
            }
        }
        document.Items.AddRange(added);
        InvalidateVisual();
    }

    /// <summary>Removes the part of a freehand stroke under the eraser and
    /// returns the surviving runs as independent strokes.</summary>
    private static List<DrawingData> SplitStroke(DrawingData source, Vec2 point, double radius)
    {
        var runs = new List<DrawingData>();
        var current = new List<Vec2>();
        if (source.Points.Count == 0) return runs;
        current.Add(source.Points[0]);
        for (var index = 1; index < source.Points.Count; index++)
        {
            var previous = source.Points[index - 1];
            var next = source.Points[index];
            if (DrawingData.DistanceToSegment(point, previous, next) <= radius)
            {
                if (current.Count > 1) runs.Add(CopyRun(source, current));
                current = new List<Vec2>();
            }
            else
            {
                if (current.Count == 0) current.Add(previous);
                current.Add(next);
            }
        }
        if (current.Count > 1) runs.Add(CopyRun(source, current));
        return runs;
    }

    private static DrawingData CopyRun(DrawingData source, List<Vec2> points) => new()
    {
        Tool = source.Tool,
        Points = points,
        Start = source.Start,
        End = source.End,
        ColorHex = source.ColorHex,
        LineWidth = source.LineWidth,
        Filled = source.Filled,
    };

    private Rect SelectionBounds()
    {
        var document = Document;
        if (document is null) return new Rect();
        var selected = document.DrawingItems.Where(item => _selected.Contains(item.Id)).ToList();
        if (selected.Count == 0) return new Rect();
        var left = selected.Min(item => item.Drawing!.Bounds.X);
        var top = selected.Min(item => item.Drawing!.Bounds.Y);
        var right = selected.Max(item => item.Drawing!.Bounds.X + item.Drawing.Bounds.Width);
        var bottom = selected.Max(item => item.Drawing!.Bounds.Y + item.Drawing.Bounds.Height);
        return new Rect(left, top, Math.Max(1, right - left), Math.Max(1, bottom - top));
    }

    private void BeginSelectionDrag(Vec2 point)
    {
        var document = Document;
        if (document is null) return;
        _draggingSelection = true;
        _dragPushed = false;
        _dragStart = point;
        _dragOrigins.Clear();
        foreach (var item in document.DrawingItems)
        {
            if (!_selected.Contains(item.Id) || item.Drawing is null) continue;
            _dragOrigins[item.Id] = (item.X, item.Y,
                InkdownJson.Deserialize<DrawingData>(InkdownJson.Serialize(item.Drawing))!);
        }
    }

    private void DragSelection(Vec2 point)
    {
        var document = Document;
        if (document is null) return;
        var delta = new Vec2(point.X - _dragStart.X, point.Y - _dragStart.Y);
        if (_dragOrigins.Count > 0)
        {
            var origin = new Vec2(_dragOrigins.Values.Min(value => value.Drawing.Bounds.X),
                _dragOrigins.Values.Min(value => value.Drawing.Bounds.Y));
            const double grid = 8;
            var snappedX = Math.Round((origin.X + delta.X) / grid) * grid - origin.X;
            var snappedY = Math.Round((origin.Y + delta.Y) / grid) * grid - origin.Y;
            if (Math.Abs(snappedX - delta.X) <= 5) delta = new Vec2(snappedX, delta.Y);
            if (Math.Abs(snappedY - delta.Y) <= 5) delta = new Vec2(delta.X, snappedY);
        }
        foreach (var item in document.DrawingItems)
        {
            if (!_dragOrigins.TryGetValue(item.Id, out var origin)) continue;
            var moved = origin.Drawing.Translated(delta);
            item.Kind = new DrawingPayload { Value = moved };
            item.X = origin.X + delta.X;
            item.Y = origin.Y + delta.Y;
        }
        if (!_dragPushed)
        {
            _workspace.PushUndo();
            _dragPushed = true;
        }
        InvalidateVisual();
    }

    private void FinishLasso(bool additive)
    {
        var document = Document;
        if (document is null || _lasso.Count < 3)
        {
            if (!additive) ClearSelection();
            return;
        }
        var polygon = _lasso;
        var found = new HashSet<Guid>();
        foreach (var item in document.DrawingItems)
        {
            if (item.Drawing is null) continue;
            if (DrawingInLasso(item.Drawing, polygon))
            {
                found.Add(item.Id);
                if (item.GroupID is { } group)
                {
                    foreach (var member in document.DrawingItems.Where(candidate => candidate.GroupID == group))
                        found.Add(member.Id);
                }
            }
        }
        if (!additive) _selected.Clear();
        foreach (var id in found) _selected.Add(id);
        SelectionChanged?.Invoke(this, EventArgs.Empty);
    }

    private static bool DrawingInLasso(DrawingData drawing, List<Vec2> polygon)
    {
        if (drawing.Tool.IsFreehand())
            return drawing.Points.Any(point => PointInPolygon(point, polygon));
        var bounds = drawing.Bounds;
        return PointInPolygon(new Vec2(bounds.X + bounds.Width / 2, bounds.Y + bounds.Height / 2), polygon)
            || new[]
            {
                new Vec2(bounds.X, bounds.Y),
                new Vec2(bounds.X + bounds.Width, bounds.Y),
                new Vec2(bounds.X + bounds.Width, bounds.Y + bounds.Height),
                new Vec2(bounds.X, bounds.Y + bounds.Height),
            }.All(point => PointInPolygon(point, polygon));
    }

    private static bool PointInPolygon(Vec2 p, List<Vec2> polygon)
    {
        var inside = false;
        for (int i = 0, j = polygon.Count - 1; i < polygon.Count; j = i++)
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

    public void ClearSelection()
    {
        if (_selected.Count == 0) return;
        _selected.Clear();
        SelectionChanged?.Invoke(this, EventArgs.Empty);
        InvalidateVisual();
    }

    public void SelectAllInk()
    {
        _selected.Clear();
        foreach (var item in Document?.DrawingItems ?? new List<CanvasItem>()) _selected.Add(item.Id);
        SelectionChanged?.Invoke(this, EventArgs.Empty);
        InvalidateVisual();
    }

    public void DeleteSelected()
    {
        var document = Document;
        if (document is null || _selected.Count == 0) return;
        _workspace.PushUndo();
        var set = new HashSet<Guid>(_selected);
        document.Items.RemoveAll(item => set.Contains(item.Id));
        _selected.Clear();
        SelectionChanged?.Invoke(this, EventArgs.Empty);
        _workspace.MarkDirty();
        _workspace.SaveActive();
        InvalidateVisual();
    }

    public void NudgeSelected(double dx, double dy)
    {
        var document = Document;
        if (document is null || _selected.Count == 0) return;
        _workspace.PushUndo();
        foreach (var item in document.DrawingItems)
        {
            if (!_selected.Contains(item.Id) || item.Drawing is null) continue;
            item.Kind = new DrawingPayload { Value = item.Drawing.Translated(new Vec2(dx, dy)) };
            item.X += dx;
            item.Y += dy;
        }
        _workspace.MarkDirty();
        InvalidateVisual();
    }

    public void GroupSelected()
    {
        var document = Document;
        if (document is null || _selected.Count < 2) return;
        _workspace.PushUndo();
        var group = Guid.NewGuid();
        foreach (var item in document.DrawingItems)
            if (_selected.Contains(item.Id)) item.GroupID = group;
        _workspace.MarkDirty();
        _workspace.SaveActive();
    }

    public void UngroupSelected()
    {
        var document = Document;
        if (document is null || _selected.Count == 0) return;
        _workspace.PushUndo();
        foreach (var item in document.DrawingItems)
            if (_selected.Contains(item.Id)) item.GroupID = null;
        _workspace.MarkDirty();
        _workspace.SaveActive();
    }

    private static bool IsValidHex(string value)
    {
        if (string.IsNullOrWhiteSpace(value)) return false;
        var text = value.TrimStart('#');
        return (text.Length is 3 or 6 or 8) && int.TryParse(text,
            System.Globalization.NumberStyles.HexNumber, null, out _);
    }

    public new void InvalidateVisual() => base.InvalidateVisual();
}

public static class InkToolExtensions
{
    public static readonly DrawingTool EraserCompat = (DrawingTool)99;
    public static readonly DrawingTool LassoTool = (DrawingTool)100;

    public static bool IsEraser(this DrawingTool tool) => tool == EraserCompat;
    public static bool IsLasso(this DrawingTool tool) => tool == LassoTool;
}

using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Media;
using Inkdown.Core;
using Inkdown.Windows.Rendering;

namespace Inkdown.Windows.Controls;

public sealed class GraphView : Control
{
    private GraphData? _graph;
    private bool _dark;
    private ColorVisionMode _mode = ColorVisionMode.Standard;
    private List<GraphCurve>? _curves;
    private List<GraphKeyPoint>? _keyPoints;
    private string _cacheKey = "";
    private Point? _hover;
    private Point _dragStart;
    private GraphViewport? _dragViewport;
    private bool _panning;

    public GraphView()
    {
        ClipToBounds = true;
        Focusable = true;
    }

    public GraphData? Graph
    {
        get => _graph;
        set
        {
            _graph = value;
            InvalidateCache();
        }
    }

    public bool Dark
    {
        get => _dark;
        set { _dark = value; InvalidateVisual(); }
    }

    public ColorVisionMode ColorVision
    {
        get => _mode;
        set { _mode = value; InvalidateVisual(); }
    }

    public event EventHandler? ViewportChanged;
    public event EventHandler? InteractionCompleted;
    public event EventHandler? EditRequested;

    private void InvalidateCache()
    {
        _cacheKey = "";
        _curves = null;
        _keyPoints = null;
        InvalidateVisual();
    }

    protected override void OnSizeChanged(SizeChangedEventArgs e)
    {
        base.OnSizeChanged(e);
        InvalidateCache();
    }

    public override void Render(DrawingContext context)
    {
        base.Render(context);
        if (_graph is null) return;
        var graph = _graph;
        var key = string.Join("|", InkdownJson.Serialize(graph), Bounds.Width, Bounds.Height);
        if (key != _cacheKey)
        {
            _cacheKey = key;
            _curves = GraphPlotter.Curves(graph);
            _keyPoints = graph.ShowsKeyPoints ? GraphPlotter.KeyPoints(graph) : new List<GraphKeyPoint>();
        }
        GraphPainter.Draw(context, graph, new Rect(0, 0, Bounds.Width, Bounds.Height),
            _dark, _mode, _curves, _keyPoints);
        if (_hover is { } hover && _graph is not null)
        {
            var viewport = _graph.Viewport.Normalized();
            var x = viewport.XMin + hover.X / Bounds.Width * viewport.XSpan;
            var y = viewport.YMax - hover.Y / Bounds.Height * viewport.YSpan;
            var label = new FormattedText($"({GraphPainter.Format(x)}, {GraphPainter.Format(y)})",
                System.Globalization.CultureInfo.CurrentCulture, FlowDirection.LeftToRight,
                new Typeface("Segoe UI"), 10,
                new SolidColorBrush(Color.Parse(_dark ? "#C9C3B7" : "#4A463E")));
            var rect = new Rect(Math.Min(Bounds.Width - label.Width - 12, hover.X + 10),
                Math.Min(Bounds.Height - label.Height - 8, hover.Y + 10),
                label.Width + 8, label.Height + 4);
            context.DrawRectangle(new SolidColorBrush(Color.Parse(_dark ? "#2A2823" : "#FFFFFF"), 0.92),
                new Pen(new SolidColorBrush(Color.Parse(_dark ? "#4A463E" : "#DED9CF")), 1), rect, 3, 3);
            context.DrawText(label, new Point(rect.X + 4, rect.Y + 2));
        }
    }

    protected override void OnPointerWheelChanged(PointerWheelEventArgs e)
    {
        base.OnPointerWheelChanged(e);
        if (_graph is null) return;
        var point = e.GetPosition(this);
        var viewport = _graph.Viewport.Normalized();
        var anchorX = viewport.XMin + point.X / Bounds.Width * viewport.XSpan;
        var anchorY = viewport.YMax - point.Y / Bounds.Height * viewport.YSpan;
        var factor = e.Delta.Y > 0 ? 0.86 : 1.16;
        _graph.Viewport = viewport.Zoomed(factor, anchorX, anchorY);
        InvalidateCache();
        ViewportChanged?.Invoke(this, EventArgs.Empty);
        e.Handled = true;
    }

    protected override void OnPointerPressed(PointerPressedEventArgs e)
    {
        base.OnPointerPressed(e);
        if (_graph is null) return;
        if (e.ClickCount >= 2)
        {
            EditRequested?.Invoke(this, EventArgs.Empty);
            e.Handled = true;
            return;
        }
        var point = e.GetCurrentPoint(this);
        if (!point.Properties.IsLeftButtonPressed && !point.Properties.IsMiddleButtonPressed) return;
        _panning = true;
        _dragStart = point.Position;
        _dragViewport = _graph.Viewport.Normalized();
        e.Pointer.Capture(this);
        Cursor = new Cursor(StandardCursorType.SizeAll);
        e.Handled = true;
    }

    protected override void OnPointerMoved(PointerEventArgs e)
    {
        base.OnPointerMoved(e);
        var position = e.GetPosition(this);
        _hover = position;
        if (_panning && _graph is not null && _dragViewport is not null)
        {
            var viewport = _dragViewport;
            var dx = -(position.X - _dragStart.X) / Math.Max(1, Bounds.Width) * viewport.XSpan;
            var dy = (position.Y - _dragStart.Y) / Math.Max(1, Bounds.Height) * viewport.YSpan;
            _graph.Viewport = viewport.Panned(dx, dy);
            InvalidateCache();
            ViewportChanged?.Invoke(this, EventArgs.Empty);
        }
        InvalidateVisual();
    }

    protected override void OnPointerReleased(PointerReleasedEventArgs e)
    {
        base.OnPointerReleased(e);
        if (!_panning) return;
        _panning = false;
        _dragViewport = null;
        Cursor = new Cursor(StandardCursorType.Arrow);
        e.Pointer.Capture(null);
        InteractionCompleted?.Invoke(this, EventArgs.Empty);
    }

    protected override void OnPointerExited(PointerEventArgs e)
    {
        base.OnPointerExited(e);
        _hover = null;
        InvalidateVisual();
    }
}

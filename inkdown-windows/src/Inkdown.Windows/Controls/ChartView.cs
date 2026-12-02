using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Media;
using Inkdown.Core;
using Inkdown.Windows.Rendering;

namespace Inkdown.Windows.Controls;

public sealed class ChartView : Control
{
    private ChartData _chart = new();
    private bool _dark;
    private ColorVisionMode _mode = ColorVisionMode.Standard;

    public ChartView()
    {
        ClipToBounds = true;
        Cursor = new Cursor(StandardCursorType.Hand);
        DoubleTapped += (_, e) =>
        {
            EditRequested?.Invoke(this, EventArgs.Empty);
            e.Handled = true;
        };
    }

    public ChartData Chart
    {
        get => _chart;
        set
        {
            _chart = value;
            InvalidateVisual();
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

    public event EventHandler? EditRequested;

    public override void Render(DrawingContext context)
    {
        base.Render(context);
        ChartPainter.Draw(context, _chart, new Rect(0, 0, Bounds.Width, Bounds.Height), _dark, _mode);
    }
}

using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.VisualTree;

namespace Inkdown.Windows.Views;

internal static class Ui
{
    private static readonly Dictionary<Control, double> BaseFontSizes = new();

    /// <summary>Names a control for Windows UI Automation.</summary>
    public static void Name(Control control, string name, string? help = null)
    {
        AutomationProperties.SetName(control, name);
        if (!string.IsNullOrWhiteSpace(help)) AutomationProperties.SetHelpText(control, help);
    }

    /// <summary>
    /// Scales interface text only. Document prose is laid out by PageView and
    /// is deliberately excluded. Base sizes are cached so repeated settings
    /// changes do not compound.
    /// </summary>
    public static void ScaleFonts(Visual root, double scale)
    {
        if (Math.Abs(scale - 1.0) < 0.001) scale = 1.0;
        foreach (var control in root.GetVisualDescendants().OfType<Control>())
        {
            var fontSize = control switch
            {
                TextBlock text => text.FontSize,
                TemplatedControl templated => templated.FontSize,
                _ => double.NaN,
            };
            if (double.IsNaN(fontSize)) continue;
            if (!BaseFontSizes.TryGetValue(control, out var baseSize))
            {
                baseSize = fontSize;
                BaseFontSizes[control] = baseSize;
            }
            if (control is TextBlock block) block.FontSize = baseSize * scale;
            else if (control is TemplatedControl templated) templated.FontSize = baseSize * scale;
        }
    }

    public static TextBlock Label(string text, bool muted = false, double size = 11.5) => new()
    {
        Text = text,
        FontSize = size,
        FontWeight = muted ? FontWeight.Normal : FontWeight.SemiBold,
        Foreground = muted
            ? new SolidColorBrush(Color.Parse("#8A857A"))
            : new SolidColorBrush(Color.Parse("#4A463E")),
        VerticalAlignment = VerticalAlignment.Center,
    };

    public static TextBox Field(string? value, bool multiline = false, double height = 0) => new()
    {
        Text = value ?? "",
        AcceptsReturn = multiline,
        TextWrapping = multiline ? TextWrapping.Wrap : TextWrapping.NoWrap,
        Height = height > 0 ? height : double.NaN,
        MinHeight = multiline ? Math.Max(80, height) : 30,
        FontSize = multiline ? 12 : 12.5,
        FontFamily = multiline ? new FontFamily("Cascadia Mono, Consolas") : new FontFamily("Segoe UI"),
        Padding = new Thickness(8, 5),
        VerticalContentAlignment = VerticalAlignment.Center,
    };

    public static StackPanel Panel(double spacing = 8, params Control[] children)
    {
        var panel = new StackPanel { Spacing = spacing, Margin = new Thickness(0) };
        foreach (var child in children) panel.Children.Add(child);
        return panel;
    }

    public static Grid FormRow(string label, Control input, double labelWidth = 110)
    {
        var grid = new Grid
        {
            ColumnDefinitions = new ColumnDefinitions($"{labelWidth},*"),
            Margin = new Thickness(0, 2, 0, 2),
        };
        var text = Label(label);
        text.VerticalAlignment = VerticalAlignment.Center;
        grid.Children.Add(text);
        Grid.SetColumn(input, 1);
        grid.Children.Add(input);
        AutomationProperties.SetName(input, label);
        AutomationProperties.SetLabeledBy(input, text);
        return grid;
    }

    public static Border Section(string title, params Control[] children)
    {
        var panel = new StackPanel { Spacing = 7 };
        panel.Children.Add(new TextBlock
        {
            Text = title,
            FontSize = 11,
            FontWeight = FontWeight.SemiBold,
            Foreground = new SolidColorBrush(Color.Parse("#6B675E")),
            Margin = new Thickness(0, 0, 0, 3),
        });
        foreach (var child in children) panel.Children.Add(child);
        return new Border
        {
            Background = new SolidColorBrush(Color.Parse("#F7F5EF")),
            BorderBrush = new SolidColorBrush(Color.Parse("#E7E3DA")),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(8),
            Padding = new Thickness(12, 10),
            Margin = new Thickness(0, 0, 0, 10),
            Child = panel,
        };
    }

    public static Button Button(string text, Action onClick, bool primary = false)
    {
        var button = new Button
        {
            Content = text,
            Padding = new Thickness(primary ? 16 : 11, primary ? 8 : 5),
            MinHeight = primary ? 34 : 28,
            FontSize = 12.5,
            CornerRadius = new CornerRadius(6),
        };
        if (primary)
        {
            button.Background = new SolidColorBrush(Color.Parse("#2F6B4F"));
            button.Foreground = Brushes.White;
            button.FontWeight = FontWeight.SemiBold;
        }
        button.Click += (_, _) => onClick();
        return button;
    }

    public static StackPanel DialogFooter(Action cancel, Action save, string saveText = "Save")
    {
        var panel = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            HorizontalAlignment = HorizontalAlignment.Right,
            Spacing = 8,
        };
        panel.Children.Add(Button("Cancel", cancel));
        panel.Children.Add(Button(saveText, save, primary: true));
        return panel;
    }

    public static void ShowMessage(Window owner, string title, string message)
    {
        var window = new Window
        {
            Title = title,
            Width = 480,
            Height = 220,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            CanResize = false,
        };
        var text = new TextBlock
        {
            Text = message,
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(20),
            FontSize = 13,
        };
        var ok = Button("OK", () => window.Close());
        ok.HorizontalAlignment = HorizontalAlignment.Right;
        ok.Margin = new Thickness(20, 0, 20, 20);
        window.Content = new DockPanel
        {
            Children =
            {
                new Border { [DockPanel.DockProperty] = Dock.Bottom, Child = ok },
                new ScrollViewer { Content = text },
            },
        };
        window.ShowDialog(owner);
    }
}

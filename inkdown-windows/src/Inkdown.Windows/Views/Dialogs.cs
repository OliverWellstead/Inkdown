using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;

namespace Inkdown.Windows.Views;

internal static class Dialogs
{
    public static async Task<string?> Prompt(Window owner, string title, string label, string initial)
    {
        var window = new Window
        {
            Title = title,
            Width = 440,
            Height = 184,
            CanResize = false,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            Background = new SolidColorBrush(Color.Parse("#F4F2EC")),
        };
        var field = Ui.Field(initial);
        var root = new StackPanel { Margin = new Thickness(20), Spacing = 10 };
        root.Children.Add(Ui.Label(label));
        root.Children.Add(field);
        var buttons = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Spacing = 8,
            HorizontalAlignment = HorizontalAlignment.Right,
        };
        string? result = null;
        buttons.Children.Add(Ui.Button("Cancel", () => window.Close()));
        buttons.Children.Add(Ui.Button("OK", () => { result = field.Text; window.Close(); }, primary: true));
        root.Children.Add(buttons);
        window.Content = root;
        // macOS sends Command-W to the key window; a dialog is the key window
        // while it is open, so the chord closes it instead of the note behind.
        window.KeyDown += (_, e) =>
        {
            if (e.Key == Key.W && e.KeyModifiers == KeyModifiers.Control)
            {
                window.Close();
                e.Handled = true;
            }
        };
        field.KeyDown += (_, e) =>
        {
            if (e.Key == Key.Enter) { result = field.Text; window.Close(); e.Handled = true; }
            else if (e.Key == Key.Escape) window.Close();
        };
        window.Opened += (_, _) => field.Focus();
        await window.ShowDialog(owner);
        return string.IsNullOrWhiteSpace(result) ? null : result!.Trim();
    }

    public static async Task<bool> Confirm(Window owner, string title, string message, string accept = "OK")
    {
        var window = new Window
        {
            Title = title,
            Width = 450,
            Height = 195,
            CanResize = false,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            Background = new SolidColorBrush(Color.Parse("#F4F2EC")),
        };
        var result = false;
        var text = new TextBlock { Text = message, TextWrapping = TextWrapping.Wrap, FontSize = 13 };
        var buttons = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            HorizontalAlignment = HorizontalAlignment.Right,
            Spacing = 8,
        };
        buttons.Children.Add(Ui.Button("Cancel", () => window.Close()));
        buttons.Children.Add(Ui.Button(accept, () => { result = true; window.Close(); }, primary: true));
        window.Content = new StackPanel
        {
            Margin = new Thickness(22),
            Spacing = 18,
            Children = { text, buttons },
        };
        // macOS sends Command-W to the key window; a dialog is the key window
        // while it is open, so the chord closes it instead of the note behind.
        window.KeyDown += (_, e) =>
        {
            if (e.Key == Key.W && e.KeyModifiers == KeyModifiers.Control)
            {
                window.Close();
                e.Handled = true;
            }
        };
        await window.ShowDialog(owner);
        return result;
    }
}

using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Templates;
using Avalonia.Layout;
using Avalonia.Media;
using Inkdown.Core;

namespace Inkdown.Windows.Views;

public sealed class TrashWindow : Window
{
    private readonly Workspace _workspace;
    private readonly ListBox _list;
    private readonly TextBlock _summary;

    public TrashWindow(Workspace workspace)
    {
        _workspace = workspace;
        Title = "Trash";
        Width = 720;
        Height = 560;
        MinWidth = 520;
        MinHeight = 380;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Background = new SolidColorBrush(Color.Parse("#F4F2EC"));
        _list = new ListBox
        {
            ItemTemplate = new FuncDataTemplate<StoredDocument>((stored, _) =>
            {
                if (stored is null) return new Control();
                var panel = new StackPanel { Spacing = 2, Margin = new Thickness(4, 2) };
                panel.Children.Add(new TextBlock
                {
                    Text = stored.Document.Title,
                    FontSize = 13,
                    FontWeight = FontWeight.SemiBold,
                });
                panel.Children.Add(new TextBlock
                {
                    Text = $"{stored.Document.UpdatedAt.ToLocalTime():d MMM yyyy, HH:mm} · {stored.Folder}",
                    FontSize = 10.5,
                    Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
                });
                panel.Children.Add(new TextBlock
                {
                    Text = Snippet(stored.Document),
                    FontSize = 11,
                    TextWrapping = TextWrapping.Wrap,
                    MaxLines = 2,
                    Foreground = new SolidColorBrush(Color.Parse("#6B675E")),
                });
                return panel;
            }),
        };
        _summary = Ui.Label("", muted: true);
        BuildLayout();
        Refresh();
    }

    private void BuildLayout()
    {
        var root = new Grid
        {
            RowDefinitions = new RowDefinitions("Auto,*,Auto"),
            Margin = new Thickness(18),
        };
        var header = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto") };
        var title = new StackPanel { Spacing = 2 };
        title.Children.Add(new TextBlock { Text = "Trash", FontSize = 21, FontWeight = FontWeight.SemiBold });
        title.Children.Add(_summary);
        header.Children.Add(title);
        var close = Ui.Button("Close", () => Close());
        Grid.SetColumn(close, 1);
        header.Children.Add(close);
        root.Children.Add(header);

        var card = new Border
        {
            Background = Brushes.White,
            BorderBrush = new SolidColorBrush(Color.Parse("#E2DDD2")),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(8),
            Margin = new Thickness(0, 12, 0, 10),
            Child = _list,
        };
        Grid.SetRow(card, 1);
        root.Children.Add(card);

        var buttons = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Spacing = 8,
        };
        buttons.Children.Add(Ui.Button("Restore selected", RestoreSelected, primary: true));
        buttons.Children.Add(Ui.Button("Delete permanently", DeleteSelected));
        buttons.Children.Add(Ui.Button("Empty trash", EmptyTrash));
        Grid.SetRow(buttons, 2);
        root.Children.Add(buttons);
        Content = root;
    }

    private static string Snippet(CanvasDocument document)
    {
        var text = MarkdownSyntax.PlainText(DocumentExport.Markdown(document)).Replace('\n', ' ').Trim();
        return text.Length > 180 ? text[..180] + "…" : text;
    }

    private void Refresh()
    {
        _list.ItemsSource = null;
        _list.ItemsSource = _workspace.Trash.ToList();
        _summary.Text = _workspace.Trash.Count == 0
            ? "The trash is empty."
            : $"{_workspace.Trash.Count} note{(_workspace.Trash.Count == 1 ? "" : "s")} · deletion is reversible until the trash is emptied";
        if (_workspace.Trash.Count > 0) _list.SelectedIndex = 0;
    }

    private void RestoreSelected()
    {
        if (_list.SelectedItem is not StoredDocument stored) return;
        _workspace.RestoreTrashed(stored);
        Refresh();
    }

    private async void DeleteSelected()
    {
        if (_list.SelectedItem is not StoredDocument stored) return;
        if (!await Dialogs.Confirm(this, "Delete permanently",
                $"Permanently delete “{stored.Document.Title}”? This cannot be undone.", "Delete"))
            return;
        _workspace.DeleteTrashedPermanently(stored);
        Refresh();
    }

    private async void EmptyTrash()
    {
        if (_workspace.Trash.Count == 0) return;
        if (!await Dialogs.Confirm(this, "Empty trash",
                $"Permanently delete all {_workspace.Trash.Count} notes in the trash? This cannot be undone.", "Empty trash"))
            return;
        _workspace.EmptyTrash();
        Refresh();
    }
}

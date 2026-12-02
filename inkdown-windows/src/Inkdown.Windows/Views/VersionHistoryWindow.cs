using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Templates;
using Avalonia.Layout;
using Avalonia.Media;
using Inkdown.Core;

namespace Inkdown.Windows.Views;

public sealed class VersionHistoryWindow : Window
{
    private readonly Workspace _workspace;
    private readonly ListBox _history;
    private readonly StackPanel _diffPanel;
    private readonly TextBlock _heading;
    private readonly TextBlock _stats;
    private readonly TextBox _label;
    private readonly List<VersionSnapshot> _snapshots = new();

    public VersionHistoryWindow(Workspace workspace)
    {
        _workspace = workspace;
        Title = "Version history";
        Width = 1080;
        Height = 720;
        MinWidth = 760;
        MinHeight = 480;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Background = new SolidColorBrush(Color.Parse("#F4F2EC"));

        _history = new ListBox
        {
            ItemTemplate = new FuncDataTemplate<VersionSnapshot>((snapshot, _) =>
            {
                if (snapshot is null) return new Control();
                var panel = new StackPanel { Spacing = 1, Margin = new Thickness(3, 1) };
                panel.Children.Add(new TextBlock
                {
                    Text = snapshot.DisplayName,
                    FontSize = 12,
                    FontWeight = FontWeight.SemiBold,
                    TextWrapping = TextWrapping.Wrap,
                });
                panel.Children.Add(new TextBlock
                {
                    Text = $"{snapshot.CapturedAt.ToLocalTime():d MMM yyyy, HH:mm} · {FormatBytes(snapshot.ByteCount)}",
                    FontSize = 10,
                    Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
                });
                return panel;
            }),
        };
        _history.SelectionChanged += (_, _) => ShowDiff();
        _diffPanel = new StackPanel { Spacing = 0 };
        _heading = new TextBlock
        {
            Text = "Version history",
            FontSize = 20,
            FontWeight = FontWeight.SemiBold,
        };
        _stats = Ui.Label("", muted: true);
        _label = Ui.Field("", height: 30);
        _label.Watermark = "Milestone label (optional)";

        BuildLayout();
        RefreshSnapshots();
    }

    private void BuildLayout()
    {
        var header = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto") };
        var titles = new StackPanel { Spacing = 2 };
        titles.Children.Add(_heading);
        titles.Children.Add(_stats);
        header.Children.Add(titles);
        var close = Ui.Button("Close", () => Close());
        Grid.SetColumn(close, 1);
        header.Children.Add(close);

        var left = new Grid { RowDefinitions = new RowDefinitions("*,Auto") };
        left.Children.Add(new Border
        {
            Background = Brushes.White,
            BorderBrush = new SolidColorBrush(Color.Parse("#E2DDD2")),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(8),
            Child = _history,
        });
        var milestone = new StackPanel { Spacing = 6, Margin = new Thickness(0, 8, 0, 0) };
        milestone.Children.Add(_label);
        var milestoneButtons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        milestoneButtons.Children.Add(Ui.Button("Save milestone", SaveMilestone, primary: true));
        milestoneButtons.Children.Add(Ui.Button("Restore selected", RestoreSelected));
        milestone.Children.Add(milestoneButtons);
        Grid.SetRow(milestone, 1);
        left.Children.Add(milestone);

        var diffScroll = new ScrollViewer
        {
            Content = _diffPanel,
            Background = Brushes.White,
            Padding = new Thickness(14, 10),
            HorizontalScrollBarVisibility = Avalonia.Controls.Primitives.ScrollBarVisibility.Auto,
        };
        var diffCard = new Border
        {
            BorderBrush = new SolidColorBrush(Color.Parse("#E2DDD2")),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(8),
            Child = diffScroll,
            Margin = new Thickness(12, 0, 0, 0),
        };

        var main = new Grid { ColumnDefinitions = new ColumnDefinitions("310,*") };
        main.Children.Add(left);
        Grid.SetColumn(diffCard, 1);
        main.Children.Add(diffCard);

        var root = new Grid
        {
            RowDefinitions = new RowDefinitions("Auto,*"),
            Margin = new Thickness(18),
        };
        root.Children.Add(header);
        Grid.SetRow(main, 1);
        main.Margin = new Thickness(0, 12, 0, 0);
        root.Children.Add(main);
        Content = root;
    }

    private void RefreshSnapshots()
    {
        _snapshots.Clear();
        _snapshots.AddRange(_workspace.SnapshotsForActive());
        _history.ItemsSource = null;
        _history.ItemsSource = _snapshots;
        _stats.Text = _snapshots.Count == 0
            ? "No snapshots yet. Milestones you save appear here."
            : $"{_snapshots.Count} snapshot{(_snapshots.Count == 1 ? "" : "s")} · newest first";
        if (_snapshots.Count > 0) _history.SelectedIndex = 0;
        else ShowDiff();
    }

    private void ShowDiff()
    {
        _diffPanel.Children.Clear();
        if (_history.SelectedItem is not VersionSnapshot snapshot)
        {
            _diffPanel.Children.Add(Ui.Label("Select a snapshot to compare it with the current note.", muted: true));
            return;
        }
        if (_workspace.ActiveTab is not { } tab) return;
        CanvasDocument restored;
        try { restored = _workspace.Versions.Load(snapshot); }
        catch (Exception error)
        {
            _diffPanel.Children.Add(Ui.Label("Could not read that snapshot: " + error.Message, muted: true));
            return;
        }
        var oldText = DocumentExport.Markdown(restored);
        var newText = DocumentExport.Markdown(tab.Document);
        var lines = TextDiff.Lines(oldText, newText);
        var added = lines.Count(line => line.Kind == DiffLineKind.Added);
        var removed = lines.Count(line => line.Kind == DiffLineKind.Removed);
        _heading.Text = snapshot.DisplayName;
        _stats.Text = $"Compared with the current note · +{added} −{removed} lines";
        if (added == 0 && removed == 0)
        {
            _diffPanel.Children.Add(Ui.Label("This snapshot matches the current note.", muted: true));
            return;
        }
        var dark = App.IsDark;
        foreach (var line in lines)
        {
            var prefix = line.Kind switch
            {
                DiffLineKind.Added => "+ ",
                DiffLineKind.Removed => "− ",
                _ => "  ",
            };
            var number = line.Kind == DiffLineKind.Added
                ? line.NewLine?.ToString().PadLeft(4) ?? "    "
                : line.OldLine?.ToString().PadLeft(4) ?? "    ";
            var text = new TextBlock
            {
                Text = $"{number} {prefix}{line.Text.Replace("\t", "    ")}",
                FontFamily = new FontFamily("Cascadia Mono, Consolas"),
                FontSize = 11.5,
                TextWrapping = TextWrapping.NoWrap,
                Padding = new Thickness(5, 0),
                Background = line.Kind switch
                {
                    DiffLineKind.Added => new SolidColorBrush(Color.Parse(dark ? "#1C3A27" : "#E8F4EC")),
                    DiffLineKind.Removed => new SolidColorBrush(Color.Parse(dark ? "#402520" : "#F8E9E5")),
                    _ => Brushes.Transparent,
                },
                Foreground = line.Kind switch
                {
                    DiffLineKind.Added => new SolidColorBrush(Color.Parse(dark ? "#A7E0BD" : "#256B44")),
                    DiffLineKind.Removed => new SolidColorBrush(Color.Parse(dark ? "#E7A99B" : "#8E3A2B")),
                    _ => new SolidColorBrush(Color.Parse(dark ? "#D8D3C8" : "#4A463E")),
                },
            };
            _diffPanel.Children.Add(text);
        }
    }

    private void SaveMilestone()
    {
        try
        {
            var label = string.IsNullOrWhiteSpace(_label.Text)
                ? $"Milestone {DateTime.Now:d MMM, HH:mm}"
                : _label.Text!.Trim();
            _workspace.CreateMilestone(label);
            _label.Text = "";
            RefreshSnapshots();
        }
        catch (Exception error)
        {
            Ui.ShowMessage(this, "Version history", error.Message);
        }
    }

    private async void RestoreSelected()
    {
        if (_history.SelectedItem is not VersionSnapshot snapshot) return;
        if (!await Dialogs.Confirm(this, "Restore snapshot",
                $"Restore “{snapshot.DisplayName}”? The current note is saved as a “Before restore” snapshot first.",
                "Restore")) return;
        try
        {
            _workspace.RestoreSnapshot(snapshot);
            Close();
        }
        catch (Exception error)
        {
            Ui.ShowMessage(this, "Restore", error.Message);
        }
    }

    private static string FormatBytes(long bytes) => bytes < 1024
        ? $"{bytes} B"
        : bytes < 1024 * 1024 ? $"{bytes / 1024.0:0.#} KB" : $"{bytes / (1024.0 * 1024):0.#} MB";
}

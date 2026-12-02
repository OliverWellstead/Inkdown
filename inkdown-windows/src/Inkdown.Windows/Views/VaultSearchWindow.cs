using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Templates;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using Inkdown.Core;

namespace Inkdown.Windows.Views;

public sealed class VaultSearchWindow : Window
{
    private readonly Workspace _workspace;
    private readonly TextBox _query;
    private readonly TextBox _replacement;
    private readonly ListBox _results;
    private readonly TextBlock _summary;
    private readonly DispatcherTimer _timer;
    private readonly List<SearchHit> _hits = new();

    public VaultSearchWindow(Workspace workspace)
    {
        _workspace = workspace;
        Title = "Vault search";
        Width = 820;
        Height = 660;
        MinWidth = 620;
        MinHeight = 420;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Background = new SolidColorBrush(Color.Parse("#F4F2EC"));

        _query = Ui.Field("", height: 34);
        _query.Watermark = "Search every note — text, headings, and links";
        _replacement = Ui.Field("", height: 34);
        _replacement.Watermark = "Replace with… (optional)";
        _results = new ListBox { ItemTemplate = ResultTemplate(), SelectionMode = SelectionMode.Single };
        _summary = Ui.Label("Type to search the vault.", muted: true);
        _timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(180) };
        _timer.Tick += (_, _) => { _timer.Stop(); RunSearch(); };
        _query.TextChanged += (_, _) => { _timer.Stop(); _timer.Start(); };
        _query.KeyDown += (_, e) =>
        {
            if (e.Key == Key.Enter) { _timer.Stop(); RunSearch(); }
            else if (e.Key == Key.Down && _results.ItemCount > 0) { _results.SelectedIndex = 0; _results.Focus(); }
            else if (e.Key == Key.Escape) Close();
        };
        _results.DoubleTapped += (_, _) => OpenSelected();
        _results.KeyDown += (_, e) =>
        {
            if (e.Key == Key.Enter) OpenSelected();
        };

        var searchRow = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto") };
        searchRow.Children.Add(_query);
        var search = Ui.Button("Search", RunSearch, primary: true);
        Grid.SetColumn(search, 1);
        searchRow.Children.Add(search);

        var replaceRow = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto,Auto") };
        replaceRow.Children.Add(_replacement);
        var replace = Ui.Button("Replace everywhere", ReplaceEverywhere);
        Grid.SetColumn(replace, 1);
        replaceRow.Children.Add(replace);
        var open = Ui.Button("Open", OpenSelected);
        Grid.SetColumn(open, 2);
        replaceRow.Children.Add(open);

        var bottom = new StackPanel { Spacing = 8 };
        bottom.Children.Add(Ui.Label("Replace", muted: true));
        bottom.Children.Add(replaceRow);
        bottom.Children.Add(new TextBlock
        {
            Text = "Replacement rewrites matching text in every note in this vault. Save a backup first if the change is large.",
            FontSize = 10.5,
            TextWrapping = TextWrapping.Wrap,
            Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
        });

        var root = new Grid
        {
            RowDefinitions = new RowDefinitions("Auto,Auto,*,Auto"),
            Margin = new Thickness(18),
        };
        root.Children.Add(new TextBlock
        {
            Text = "Vault search",
            FontSize = 21,
            FontWeight = FontWeight.SemiBold,
            Margin = new Thickness(0, 0, 0, 10),
        });
        Grid.SetRow(searchRow, 1);
        searchRow.Margin = new Thickness(0, 0, 0, 8);
        root.Children.Add(searchRow);
        var resultsCard = new Border
        {
            Background = Brushes.White,
            BorderBrush = new SolidColorBrush(Color.Parse("#E2DDD2")),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(8),
            Child = _results,
        };
        Grid.SetRow(resultsCard, 2);
        root.Children.Add(resultsCard);
        var foot = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto"), Margin = new Thickness(0, 8, 0, 0) };
        foot.Children.Add(_summary);
        var openButton = Ui.Button("Open result", OpenSelected, primary: true);
        Grid.SetColumn(openButton, 1);
        foot.Children.Add(openButton);
        Grid.SetRow(foot, 3);
        root.Children.Add(foot);

        var replacePanel = new Expander { Header = "Replace in vault", Content = bottom, IsExpanded = false };
        // Place the replace panel above the results footer.
        root.RowDefinitions = new RowDefinitions("Auto,Auto,*,Auto,Auto");
        Grid.SetRow(replacePanel, 3);
        root.Children.Add(replacePanel);
        Grid.SetRow(foot, 4);
        Content = root;
        Opened += (_, _) => _query.Focus();
    }

    private static IDataTemplate ResultTemplate() => new FuncDataTemplate<SearchHit>((hit, _) =>
    {
        if (hit is null) return new Control();
        var panel = new StackPanel { Spacing = 2, Margin = new Thickness(4, 2) };
        panel.Children.Add(new TextBlock
        {
            Text = hit.Title,
            FontSize = 13,
            FontWeight = FontWeight.SemiBold,
        });
        panel.Children.Add(new TextBlock
        {
            Text = hit.Snippet,
            FontSize = 11.5,
            TextWrapping = TextWrapping.Wrap,
            MaxLines = 2,
            Foreground = new SolidColorBrush(Color.Parse("#6B675E")),
        });
        panel.Children.Add(new TextBlock
        {
            Text = hit.Path,
            FontSize = 10,
            TextTrimming = TextTrimming.CharacterEllipsis,
            Foreground = new SolidColorBrush(Color.Parse("#9A9488")),
        });
        return panel;
    });

    private void RunSearch()
    {
        var query = _query.Text?.Trim() ?? "";
        _hits.Clear();
        if (query.Length == 0)
        {
            _results.ItemsSource = null;
            _summary.Text = "Type to search the vault.";
            return;
        }
        _hits.AddRange(_workspace.SearchVault(query));
        _results.ItemsSource = _hits;
        _summary.Text = _hits.Count == 0
            ? $"No matches for “{query}”."
            : $"{_hits.Count} match{(_hits.Count == 1 ? "" : "es")} for “{query}”.";
    }

    private void OpenSelected()
    {
        if (_results.SelectedItem is not SearchHit hit) return;
        _workspace.OpenNote(hit.NoteId, hit.ItemId);
        Close();
    }

    private async void ReplaceEverywhere()
    {
        var find = _query.Text?.Trim() ?? "";
        if (find.Length == 0)
        {
            _summary.Text = "Enter something to find first.";
            return;
        }
        if (_hits.Count == 0) RunSearch();
        if (_hits.Count == 0)
        {
            _summary.Text = "No notes contain that text.";
            return;
        }
        if (!await Dialogs.Confirm(this, "Replace everywhere",
                $"Replace every occurrence of “{find}” across {_hits.Select(hit => hit.NoteId).Distinct().Count()} note(s)? This cannot be undone as one step.",
                "Replace")) return;
        var count = _workspace.ReplaceEverywhere(find, _replacement.Text ?? "");
        _summary.Text = count == 0
            ? "Nothing was replaced."
            : $"Replaced {count} occurrence{(count == 1 ? "" : "s")} across the vault.";
        RunSearch();
    }
}

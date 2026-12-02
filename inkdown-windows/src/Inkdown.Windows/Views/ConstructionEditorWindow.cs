using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Inkdown.Core;

namespace Inkdown.Windows.Views;

/// <summary>
/// Edits named points, segments, and circles for a graph. The graph painter
/// already draws these constructions; this window is the missing authoring UI.
/// </summary>
public sealed class ConstructionEditorWindow : Window
{
    private readonly List<GeometryConstruction> _items;
    private readonly ListBox _list = new();
    private readonly TextBox _title;
    private readonly StackPanel _pointsPanel = new() { Spacing = 3 };
    private readonly StackPanel _segmentsPanel = new() { Spacing = 3 };
    private readonly StackPanel _circlesPanel = new() { Spacing = 3 };
    private readonly List<PointRow> _pointRows = new();
    private readonly List<SegmentRow> _segmentRows = new();
    private readonly List<CircleRow> _circleRows = new();
    private int _currentIndex = -1;
    private bool _syncing;

    public List<GeometryConstruction> Constructions { get; private set; } = new();

    public ConstructionEditorWindow(IEnumerable<GeometryConstruction> source)
    {
        _items = InkdownJson.Deserialize<List<GeometryConstruction>>(
            InkdownJson.Serialize(source)) ?? new List<GeometryConstruction>();
        Title = "Geometry constructions";
        Width = 980;
        Height = 740;
        MinWidth = 780;
        MinHeight = 560;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Background = new SolidColorBrush(Color.Parse("#F4F2EC"));

        _title = Ui.Field("");
        BuildLayout();
        WireSelection();
        RefreshList(_items.Count > 0 ? 0 : -1);
        Opened += (_, _) => Ui.ScaleFonts(this, App.InterfaceScale);
    }

    private void BuildLayout()
    {
        var left = new StackPanel { Spacing = 8, Width = 210 };
        left.Children.Add(Ui.Label("CONSTRUCTIONS"));
        left.Children.Add(new ScrollViewer
        {
            Height = 540,
            Content = _list,
            HorizontalScrollBarVisibility = Avalonia.Controls.Primitives.ScrollBarVisibility.Disabled,
        });
        var leftButtons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        leftButtons.Children.Add(Ui.Button("Add", AddConstruction));
        leftButtons.Children.Add(Ui.Button("Remove", RemoveConstruction));
        left.Children.Add(leftButtons);

        var right = new StackPanel { Spacing = 0 };
        right.Children.Add(Ui.FormRow("Title", _title));
        right.Children.Add(Ui.Section("Points",
            PointHeader(),
            _pointsPanel,
            Ui.Button("Add point", AddPointRow)));
        right.Children.Add(Ui.Section("Segments",
            SegmentHeader(),
            _segmentsPanel,
            Ui.Button("Add segment", AddSegmentRow)));
        right.Children.Add(Ui.Section("Circles",
            SegmentHeader(),
            _circlesPanel,
            Ui.Button("Add circle", AddCircleRow)));

        var body = new Grid { ColumnDefinitions = new ColumnDefinitions("220,*") };
        body.Children.Add(left);
        var scroll = new ScrollViewer
        {
            Content = right,
            Padding = new Thickness(14, 0, 12, 0),
            HorizontalScrollBarVisibility = Avalonia.Controls.Primitives.ScrollBarVisibility.Disabled,
        };
        Grid.SetColumn(scroll, 1);
        body.Children.Add(scroll);

        var footer = Ui.DialogFooter(() => Close(), Save, "Save constructions");
        footer.Margin = new Thickness(0, 10, 0, 0);
        var root = new Grid { RowDefinitions = new RowDefinitions("*,Auto"), Margin = new Thickness(18) };
        root.Children.Add(body);
        Grid.SetRow(footer, 1);
        root.Children.Add(footer);
        Content = root;
    }

    private static Grid PointHeader() => HeaderRow("Name", "X", "Y", "Move", "");

    private static Grid SegmentHeader() => HeaderRow("From", "To", "Colour", "");

    private static Grid HeaderRow(params string[] labels)
    {
        var grid = new Grid
        {
            ColumnDefinitions = labels.Length == 5
                ? new ColumnDefinitions("82,66,66,42,24")
                : new ColumnDefinitions("*,*,66,24"),
            Margin = new Thickness(0, 0, 0, 1),
        };
        for (var index = 0; index < labels.Length; index++)
        {
            var label = Ui.Label(labels[index], muted: true, size: 10);
            grid.Children.Add(label);
            Grid.SetColumn(label, index);
        }
        return grid;
    }

    private void WireSelection()
    {
        _list.SelectionChanged += (_, _) =>
        {
            if (_syncing) return;
            CommitCurrent();
            RefreshList(_list.SelectedIndex);
        };
        _title.TextChanged += (_, _) =>
        {
            if (_syncing || _currentIndex < 0 || _currentIndex >= _items.Count) return;
            _items[_currentIndex].Title = string.IsNullOrWhiteSpace(_title.Text)
                ? "Construction" : _title.Text!.Trim();
            RefreshListNames();
        };
    }

    private void RefreshList(int index)
    {
        _syncing = true;
        _list.ItemsSource = null;
        _list.ItemsSource = _items.Select(item =>
            string.IsNullOrWhiteSpace(item.Title) ? "Construction" : item.Title).ToList();
        _currentIndex = _items.Count == 0 ? -1 : Math.Clamp(index, 0, _items.Count - 1);
        _list.SelectedIndex = _currentIndex;
        _syncing = false;
        LoadCurrent(_currentIndex);
    }

    private void RefreshListNames()
    {
        if (_currentIndex < 0) return;
        _syncing = true;
        _list.ItemsSource = null;
        _list.ItemsSource = _items.Select(item =>
            string.IsNullOrWhiteSpace(item.Title) ? "Construction" : item.Title).ToList();
        _list.SelectedIndex = _currentIndex;
        _syncing = false;
    }

    private void LoadCurrent(int index)
    {
        _pointRows.Clear();
        _segmentRows.Clear();
        _circleRows.Clear();
        _pointsPanel.Children.Clear();
        _segmentsPanel.Children.Clear();
        _circlesPanel.Children.Clear();
        if (index < 0 || index >= _items.Count)
        {
            _title.Text = "";
            return;
        }
        _syncing = true;
        var construction = _items[index];
        _title.Text = construction.Title;
        foreach (var point in construction.Points) AddPointRow(point);
        foreach (var segment in construction.Segments) AddSegmentRow(segment);
        foreach (var circle in construction.Circles) AddCircleRow(circle);
        _syncing = false;
        RefreshPointChoices();
    }

    private void CommitCurrent()
    {
        if (_currentIndex < 0 || _currentIndex >= _items.Count) return;
        _items[_currentIndex] = ReadCurrent();
    }

    private GeometryConstruction ReadCurrent()
    {
        var construction = new GeometryConstruction
        {
            Id = _items[_currentIndex].Id,
            Title = string.IsNullOrWhiteSpace(_title.Text) ? "Construction" : _title.Text!.Trim(),
        };
        foreach (var row in _pointRows)
        {
            construction.Points.Add(new GeometryPoint
            {
                Id = row.Source?.Id ?? Guid.NewGuid(),
                Name = string.IsNullOrWhiteSpace(row.Name.Text) ? "A" : row.Name.Text!.Trim(),
                X = Number(row.X.Text),
                Y = Number(row.Y.Text),
                IsMovable = row.Movable.IsChecked == true,
            });
        }
        var byName = construction.Points
            .GroupBy(point => point.Name, StringComparer.OrdinalIgnoreCase)
            .ToDictionary(group => group.Key, group => group.First(),
                StringComparer.OrdinalIgnoreCase);
        foreach (var row in _segmentRows)
        {
            var start = row.Start.SelectedItem as string;
            var end = row.End.SelectedItem as string;
            if (start is null || end is null || !byName.TryGetValue(start, out var a)
                || !byName.TryGetValue(end, out var b)) continue;
            construction.Segments.Add(new GeometrySegment
            {
                Id = row.Source?.Id ?? Guid.NewGuid(),
                StartID = a.Id,
                EndID = b.Id,
                ColorHex = string.IsNullOrWhiteSpace(row.Color.Text) ? ChartData.Palette[0] : row.Color.Text!.Trim(),
            });
        }
        foreach (var row in _circleRows)
        {
            var center = row.Start.SelectedItem as string;
            var through = row.End.SelectedItem as string;
            if (center is null || through is null || !byName.TryGetValue(center, out var a)
                || !byName.TryGetValue(through, out var b)) continue;
            construction.Circles.Add(new GeometryCircle
            {
                Id = row.Source?.Id ?? Guid.NewGuid(),
                CenterID = a.Id,
                ThroughID = b.Id,
                ColorHex = string.IsNullOrWhiteSpace(row.Color.Text) ? ChartData.Palette[1] : row.Color.Text!.Trim(),
            });
        }
        construction.Normalize();
        return construction;
    }

    private void AddConstruction()
    {
        CommitCurrent();
        var construction = new GeometryConstruction { Title = $"Construction {_items.Count + 1}" };
        construction.Points.Add(new GeometryPoint { Name = "A", X = 0, Y = 0 });
        construction.Points.Add(new GeometryPoint { Name = "B", X = 4, Y = 0 });
        construction.Points.Add(new GeometryPoint { Name = "C", X = 0, Y = 3 });
        construction.Segments.Add(new GeometrySegment
        {
            StartID = construction.Points[0].Id,
            EndID = construction.Points[1].Id,
        });
        _items.Add(construction);
        RefreshList(_items.Count - 1);
    }

    private void RemoveConstruction()
    {
        if (_currentIndex < 0 || _currentIndex >= _items.Count) return;
        _items.RemoveAt(_currentIndex);
        RefreshList(Math.Min(_currentIndex, _items.Count - 1));
    }

    private void AddPointRow() => AddPointRow(null);

    private void AddPointRow(GeometryPoint? source)
    {
        var name = Ui.Field(source?.Name ?? NextPointName(), height: 28);
        name.FontSize = 11.5;
        var x = Ui.Field((source?.X ?? 0).ToString("0.###"), height: 28);
        var y = Ui.Field((source?.Y ?? 0).ToString("0.###"), height: 28);
        foreach (var input in new[] { x, y }) input.FontSize = 11;
        var movable = new CheckBox
        {
            IsChecked = source?.IsMovable ?? true,
            VerticalAlignment = VerticalAlignment.Center,
        };
        var grid = new Grid
        {
            ColumnDefinitions = new ColumnDefinitions("82,66,66,42,24"),
        };
        var remove = Ui.Button("×", () => { });
        remove.Padding = new Thickness(4);
        remove.MinHeight = 24;
        var row = new PointRow(source, grid, name, x, y, movable);
        var controls = new Control[] { name, x, y, movable, remove };
        for (var index = 0; index < controls.Length; index++)
        {
            grid.Children.Add(controls[index]);
            Grid.SetColumn(controls[index], index);
        }
        remove.Click += (_, _) =>
        {
            _pointsPanel.Children.Remove(grid);
            _pointRows.Remove(row);
            RefreshPointChoices();
        };
        name.TextChanged += (_, _) => RefreshPointChoices();
        _pointsPanel.Children.Add(grid);
        _pointRows.Add(row);
    }

    private void AddSegmentRow() => AddSegmentRow(null);

    private void AddSegmentRow(GeometrySegment? source)
    {
        var start = PointCombo(source is null ? null : PointName(source.StartID));
        var end = PointCombo(source is null ? null : PointName(source.EndID));
        var color = Ui.Field(source?.ColorHex ?? ChartData.Palette[0], height: 28);
        color.FontSize = 11;
        var grid = new Grid
        {
            ColumnDefinitions = new ColumnDefinitions("*,*,66,24"),
        };
        var remove = Ui.Button("×", () => { });
        remove.Padding = new Thickness(4);
        remove.MinHeight = 24;
        var row = new SegmentRow(source, grid, start, end, color);
        var controls = new Control[] { start, end, color, remove };
        for (var index = 0; index < controls.Length; index++)
        {
            grid.Children.Add(controls[index]);
            Grid.SetColumn(controls[index], index);
        }
        remove.Click += (_, _) =>
        {
            _segmentsPanel.Children.Remove(grid);
            _segmentRows.Remove(row);
        };
        _segmentsPanel.Children.Add(grid);
        _segmentRows.Add(row);
        RefreshPointChoices();
    }

    private void AddCircleRow() => AddCircleRow(null);

    private void AddCircleRow(GeometryCircle? source)
    {
        var center = PointCombo(source is null ? null : PointName(source.CenterID));
        var through = PointCombo(source is null ? null : PointName(source.ThroughID));
        var color = Ui.Field(source?.ColorHex ?? ChartData.Palette[1], height: 28);
        color.FontSize = 11;
        var grid = new Grid
        {
            ColumnDefinitions = new ColumnDefinitions("*,*,66,24"),
        };
        var remove = Ui.Button("×", () => { });
        remove.Padding = new Thickness(4);
        remove.MinHeight = 24;
        var row = new CircleRow(source, grid, center, through, color);
        var controls = new Control[] { center, through, color, remove };
        for (var index = 0; index < controls.Length; index++)
        {
            grid.Children.Add(controls[index]);
            Grid.SetColumn(controls[index], index);
        }
        remove.Click += (_, _) =>
        {
            _circlesPanel.Children.Remove(grid);
            _circleRows.Remove(row);
        };
        _circlesPanel.Children.Add(grid);
        _circleRows.Add(row);
        RefreshPointChoices();
    }

    private ComboBox PointCombo(string? selected) => new()
    {
        ItemsSource = new List<string>(),
        SelectedItem = selected,
        FontSize = 11,
        MinHeight = 28,
    };

    private void RefreshPointChoices()
    {
        var names = _pointRows.Select(row => row.Name.Text?.Trim() ?? "")
            .Where(name => name.Length > 0).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
        foreach (var row in _segmentRows) RefreshCombo(row.Start, names);
        foreach (var row in _segmentRows) RefreshCombo(row.End, names);
        foreach (var row in _circleRows) RefreshCombo(row.Start, names);
        foreach (var row in _circleRows) RefreshCombo(row.End, names);
    }

    private static void RefreshCombo(ComboBox combo, List<string> names)
    {
        var selected = combo.SelectedItem as string;
        combo.ItemsSource = names;
        combo.SelectedItem = selected is not null && names.Contains(selected, StringComparer.OrdinalIgnoreCase)
            ? names.First(name => string.Equals(name, selected, StringComparison.OrdinalIgnoreCase))
            : names.FirstOrDefault();
    }

    private string? PointName(Guid id) =>
        _pointRows.FirstOrDefault(row => row.Source?.Id == id)?.Name.Text?.Trim()
        ?? _items.ElementAtOrDefault(_currentIndex)?.Points.FirstOrDefault(point => point.Id == id)?.Name;

    private string NextPointName()
    {
        var used = _pointRows.Select(row => row.Name.Text?.Trim() ?? "")
            .ToHashSet(StringComparer.OrdinalIgnoreCase);
        for (var letter = 'A'; letter <= 'Z'; letter++)
        {
            var candidate = letter.ToString();
            if (!used.Contains(candidate)) return candidate;
        }
        return "P" + (_pointRows.Count + 1);
    }

    private static double Number(string? text)
    {
        if (double.TryParse(text, System.Globalization.NumberStyles.Float,
                System.Globalization.CultureInfo.CurrentCulture, out var value)
            || double.TryParse(text, System.Globalization.NumberStyles.Float,
                System.Globalization.CultureInfo.InvariantCulture, out value))
            return double.IsFinite(value) ? value : 0;
        return 0;
    }

    private void Save()
    {
        CommitCurrent();
        Constructions = InkdownJson.Deserialize<List<GeometryConstruction>>(
            InkdownJson.Serialize(_items)) ?? new List<GeometryConstruction>();
        Close(true);
    }

    private sealed record PointRow(GeometryPoint? Source, Grid Root, TextBox Name, TextBox X, TextBox Y,
        CheckBox Movable);

    private sealed record SegmentRow(GeometrySegment? Source, Grid Root, ComboBox Start, ComboBox End,
        TextBox Color);

    private sealed record CircleRow(GeometryCircle? Source, Grid Root, ComboBox Start, ComboBox End,
        TextBox Color);
}

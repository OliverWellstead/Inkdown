using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform.Storage;
using Inkdown.Core;
using Inkdown.Windows.Controls;

namespace Inkdown.Windows.Views;

public sealed class ChartEditorWindow : Window
{
    private readonly ChartData _original;
    private readonly ChartView _preview;
    private readonly TextBox _title;
    private readonly ComboBox _kind;
    private readonly TextBox _data;
    private readonly TextBox _colors;
    private readonly TextBox _xLabel;
    private readonly TextBox _yLabel;
    private readonly TextBox _xMin;
    private readonly TextBox _xMax;
    private readonly TextBox _yMin;
    private readonly TextBox _yMax;
    private readonly CheckBox _legend;
    private readonly CheckBox _logX;
    private readonly CheckBox _logY;
    private readonly ComboBox _trend;
    private readonly ComboBox _trendSeries;
    private readonly StackPanel _seriesOptionsPanel = new() { Spacing = 3 };
    private readonly StackPanel _annotationsPanel = new() { Spacing = 3 };
    private readonly List<SeriesOptionRow> _seriesOptionRows = new();
    private readonly List<AnnotationRow> _annotationRows = new();

    public ChartData Chart { get; private set; }

    public ChartEditorWindow(ChartData source)
    {
        _original = InkdownJson.Deserialize<ChartData>(InkdownJson.Serialize(source)) ?? new ChartData();
        Chart = source;
        Title = "Chart editor";
        Width = 1010;
        Height = 720;
        MinWidth = 820;
        MinHeight = 560;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Background = new SolidColorBrush(Color.Parse("#F4F2EC"));

        _title = Ui.Field(_original.Title);
        _kind = new ComboBox
        {
            ItemsSource = Enum.GetValues<ChartKind>().Select(kind => kind.DisplayName()).ToList(),
            SelectedIndex = (int)_original.Kind,
            FontSize = 12.5,
            MinHeight = 32,
        };
        _data = Ui.Field(BuildDataText(_original), multiline: true, height: 210);
        _colors = Ui.Field(string.Join(", ", _original.Series.Select(series => series.ColorHex)), height: 30);
        _xLabel = Ui.Field(_original.XAxisLabel ?? "");
        _yLabel = Ui.Field(_original.YAxisLabel ?? "");
        _xMin = Ui.Field(_original.XAxisRange?.Min.ToString("0.###") ?? "");
        _xMax = Ui.Field(_original.XAxisRange?.Max.ToString("0.###") ?? "");
        _yMin = Ui.Field(_original.YAxisRange?.Min.ToString("0.###") ?? "");
        _yMax = Ui.Field(_original.YAxisRange?.Max.ToString("0.###") ?? "");
        _legend = new CheckBox { Content = "Show legend", IsChecked = _original.ShowLegend, FontSize = 12 };
        _logX = new CheckBox { Content = "Logarithmic X", IsChecked = _original.UsesLogarithmicX, FontSize = 12 };
        _logY = new CheckBox { Content = "Logarithmic Y", IsChecked = _original.UsesLogarithmicY, FontSize = 12 };
        _trend = new ComboBox
        {
            ItemsSource = new List<string> { "None", "Linear", "Quadratic", "Exponential" },
            SelectedIndex = _original.TrendLine is null ? 0 : (int)_original.TrendLine.Kind + 1,
            FontSize = 12.5,
            MinHeight = 32,
        };
        _trendSeries = new ComboBox
        {
            ItemsSource = _original.Series.Select(series => series.Name).ToList(),
            SelectedIndex = _original.Series.Count == 0 ? -1
                : Math.Clamp(_original.TrendLine?.SeriesIndex ?? 0, 0, _original.Series.Count - 1),
            FontSize = 12.5,
            MinHeight = 32,
        };
        _preview = new ChartView
        {
            Chart = _original,
            HorizontalAlignment = HorizontalAlignment.Stretch,
            VerticalAlignment = VerticalAlignment.Stretch,
        };
        BuildLayout();
        LoadSeriesOptions(_original.Series.Count);
        foreach (var annotation in _original.Annotations ?? new List<ChartAnnotation>())
            AddAnnotationRow(annotation);
        AttachEvents();
        UpdatePreview();
        Opened += (_, _) => Ui.ScaleFonts(this, App.InterfaceScale);
    }

    private void BuildLayout()
    {
        var left = new StackPanel { Spacing = 10 };
        left.Children.Add(Ui.FormRow("Title", _title));
        left.Children.Add(Ui.FormRow("Chart kind", _kind));
        left.Children.Add(Ui.Section("Data",
            new TextBlock
            {
                Text = "First row: Category,Series 1,Series 2…  ·  one row per category",
                FontSize = 10.5,
                Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
            },
            _data,
            Ui.FormRow("Series colours", _colors),
            new TextBlock
            {
                Text = "Comma-separated hex colours, one per series. Values may be expressions using x, i, n.",
                FontSize = 10.5,
                TextWrapping = TextWrapping.Wrap,
                Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
            },
            _seriesOptionsPanel));
        var logRow = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 18 };
        logRow.Children.Add(_legend);
        logRow.Children.Add(_logX);
        logRow.Children.Add(_logY);
        left.Children.Add(Ui.Section("Display", logRow,
            Ui.FormRow("Trend line", _trend),
            Ui.FormRow("Trend series", _trendSeries),
            Ui.FormRow("X axis label", _xLabel),
            Ui.FormRow("Y axis label", _yLabel)));
        left.Children.Add(Ui.Section("Annotations",
            AnnotationHeader(),
            _annotationsPanel,
            Ui.Button("Add annotation", AddAnnotationRow)));
        var ranges = new Grid
        {
            ColumnDefinitions = new ColumnDefinitions("*,*"),
            RowDefinitions = new RowDefinitions("Auto,Auto"),
        };
        var xRange = new Grid { ColumnDefinitions = new ColumnDefinitions("*,*") };
        xRange.Children.Add(_xMin);
        Grid.SetColumn(_xMax, 1);
        xRange.Children.Add(_xMax);
        var yRange = new Grid { ColumnDefinitions = new ColumnDefinitions("*,*") };
        yRange.Children.Add(_yMin);
        Grid.SetColumn(_yMax, 1);
        yRange.Children.Add(_yMax);
        ranges.Children.Add(Ui.FormRow("X min / max", xRange, 92));
        var yRow = Ui.FormRow("Y min / max", yRange, 92);
        Grid.SetRow(yRow, 1);
        ranges.Children.Add(yRow);
        left.Children.Add(Ui.Section("Axis ranges (blank for automatic)", ranges));

        var import = Ui.Button("Import CSV…", async () => await ImportCsv());
        left.Children.Add(new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Spacing = 8,
            Children = { import, Ui.Label("Charts stay bound to this data.", muted: true) },
        });

        var previewCard = new Border
        {
            Background = Brushes.White,
            BorderBrush = new SolidColorBrush(Color.Parse("#E2DDD2")),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(10),
            Padding = new Thickness(18),
            Margin = new Thickness(16, 0, 0, 0),
            Child = _preview,
        };
        var main = new Grid { ColumnDefinitions = new ColumnDefinitions("430,*") };
        main.Children.Add(new ScrollViewer
        {
            Content = left,
            Padding = new Thickness(0, 0, 12, 12),
            HorizontalScrollBarVisibility = Avalonia.Controls.Primitives.ScrollBarVisibility.Disabled,
        });
        Grid.SetColumn(previewCard, 1);
        main.Children.Add(previewCard);

        var footer = Ui.DialogFooter(() => Close(), Save, "Save chart");
        footer.Margin = new Thickness(0, 12, 0, 0);
        var root = new Grid
        {
            RowDefinitions = new RowDefinitions("*,Auto"),
            Margin = new Thickness(18),
        };
        root.Children.Add(main);
        Grid.SetRow(footer, 1);
        root.Children.Add(footer);
        Content = root;
    }

    private void AttachEvents()
    {
        _kind.SelectionChanged += (_, _) => { UpdateKindAvailability(); UpdatePreview(); };
        _title.TextChanged += (_, _) => UpdatePreview();
        _data.TextChanged += (_, _) =>
        {
            SyncSeriesCountFromData();
            UpdatePreview();
        };
        _colors.TextChanged += (_, _) => UpdatePreview();
        _legend.IsCheckedChanged += (_, _) => UpdatePreview();
        _logX.IsCheckedChanged += (_, _) => UpdatePreview();
        _logY.IsCheckedChanged += (_, _) => UpdatePreview();
        _trend.SelectionChanged += (_, _) => UpdatePreview();
        _trendSeries.SelectionChanged += (_, _) => UpdatePreview();
        _xMin.TextChanged += (_, _) => UpdatePreview();
        _xMax.TextChanged += (_, _) => UpdatePreview();
        _yMin.TextChanged += (_, _) => UpdatePreview();
        _yMax.TextChanged += (_, _) => UpdatePreview();
        _xLabel.TextChanged += (_, _) => UpdatePreview();
        _yLabel.TextChanged += (_, _) => UpdatePreview();
        UpdateKindAvailability();
    }

    private ChartKind SelectedKind =>
        _kind.SelectedIndex >= 0 && _kind.SelectedIndex < Enum.GetValues<ChartKind>().Length
            ? Enum.GetValues<ChartKind>()[_kind.SelectedIndex]
            : ChartKind.Line;

    private void UpdateKindAvailability()
    {
        var kind = SelectedKind;
        _logX.IsEnabled = kind.SupportsLogarithmicX();
        _logY.IsEnabled = kind.SupportsLogarithmicY();
        _trend.IsEnabled = kind.SupportsTrendLine();
        if (!kind.SupportsLogarithmicX()) _logX.IsChecked = false;
        if (!kind.SupportsLogarithmicY()) _logY.IsChecked = false;
        if (!kind.SupportsTrendLine()) _trend.SelectedIndex = 0;
    }

    private ChartData ReadChart()
    {
        var chart = InkdownJson.Deserialize<ChartData>(InkdownJson.Serialize(_original)) ?? new ChartData();
        chart.Title = string.IsNullOrWhiteSpace(_title.Text) ? "Untitled chart" : _title.Text!.Trim();
        chart.Kind = SelectedKind;
        var table = ChartCsv.Parse(_data.Text ?? "");
        if (table is not null && table.Rows.Count > 0)
        {
            chart.Labels = table.Rows.Select(row => row.FirstOrDefault() ?? "").ToList();
            var colors = (_colors.Text ?? "").Split(',', StringSplitOptions.RemoveEmptyEntries)
                .Select(color => color.Trim()).ToList();
            var series = new List<ChartSeries>();
            for (var column = 1; column < table.ColumnCount; column++)
            {
                var existing = column - 1 < _original.Series.Count ? _original.Series[column - 1] : null;
                series.Add(new ChartSeries
                {
                    Id = existing?.Id ?? Guid.NewGuid(),
                    Name = string.IsNullOrWhiteSpace(table.Header[column]) ? $"Series {column}" : table.Header[column],
                    Values = table.Rows.Select(row => ChartTableBinding.NumericValue(
                        column < row.Count ? row[column] : "")).ToList(),
                    ColorHex = column - 1 < colors.Count
                        ? colors[column - 1]
                        : existing?.ColorHex ?? ChartData.Palette[(column - 1) % ChartData.Palette.Length],
                    Expressions = existing?.Expressions,
                });
            }
            chart.Series = series;
        }
        ApplySeriesOptions(chart);
        chart.ShowLegend = _legend.IsChecked == true;
        chart.LogarithmicX = chart.Kind.SupportsLogarithmicX() && _logX.IsChecked == true ? true : null;
        chart.LogarithmicY = chart.Kind.SupportsLogarithmicY() && _logY.IsChecked == true ? true : null;
        chart.XAxisRange = ParseRange(_xMin.Text, _xMax.Text);
        chart.YAxisRange = ParseRange(_yMin.Text, _yMax.Text);
        chart.TrendLine = _trend.SelectedIndex > 0 && chart.Series.Count > 0
            ? new ChartTrendLine
            {
                Kind = (ChartTrendKind)(_trend.SelectedIndex - 1),
                SeriesIndex = Math.Clamp(_trendSeries.SelectedIndex, 0, chart.Series.Count - 1),
            }
            : null;
        chart.Annotations = _annotationRows
            .Where(row => !string.IsNullOrWhiteSpace(row.Text.Text))
            .Select(row => new ChartAnnotation
            {
                Id = row.Source?.Id ?? Guid.NewGuid(),
                Text = row.Text.Text!.Trim(),
                SeriesIndex = Math.Max(0, ParseInt(row.Series.Text)),
                PointIndex = Math.Max(0, ParseInt(row.Point.Text)),
            })
            .ToList();
        chart.XAxisLabel = string.IsNullOrWhiteSpace(_xLabel.Text) ? null : _xLabel.Text!.Trim();
        chart.YAxisLabel = string.IsNullOrWhiteSpace(_yLabel.Text) ? null : _yLabel.Text!.Trim();
        chart.Normalize();
        return chart;
    }

    private static ChartAxisRange? ParseRange(string? minimum, string? maximum)
    {
        if (!double.TryParse(minimum, out var min) || !double.TryParse(maximum, out var max)) return null;
        return new ChartAxisRange(min, max).Normalized();
    }

    private void UpdatePreview()
    {
        try
        {
            _preview.Chart = ReadChart();
            _preview.Dark = false;
        }
        catch
        {
            // Keep the last good preview while the user is typing.
        }
    }

    private async Task ImportCsv()
    {
        var files = await StorageProvider.OpenFilePickerAsync(new Avalonia.Platform.Storage.FilePickerOpenOptions
        {
            Title = "Import CSV",
            AllowMultiple = false,
            FileTypeFilter = new[]
            {
                new Avalonia.Platform.Storage.FilePickerFileType("CSV") { Patterns = new[] { "*.csv", "*.tsv", "*.txt" } },
            },
        });
        if (files.Count == 0) return;
        var path = files[0].TryGetLocalPath();
        if (path is null) return;
        var text = ChartCsv.DecodeText(await File.ReadAllBytesAsync(path));
        if (text is not null) _data.Text = text;
    }

    private void Save()
    {
        Chart = ReadChart();
        Close(true);
    }

    private void LoadSeriesOptions(int count)
    {
        count = Math.Clamp(count, 0, 12);
        while (_seriesOptionRows.Count < count)
            AddSeriesOptionRow(_seriesOptionRows.Count);
        while (_seriesOptionRows.Count > count)
        {
            var row = _seriesOptionRows[^1];
            _seriesOptionsPanel.Children.Remove(row.Root);
            _seriesOptionRows.RemoveAt(_seriesOptionRows.Count - 1);
        }
        UpdateSeriesOptionHeaders();
    }

    private void AddSeriesOptionRow(int index)
    {
        var source = index < _original.Series.Count ? _original.Series[index] : null;
        var header = new TextBlock
        {
            Text = source?.Name ?? $"Series {index + 1}",
            FontSize = 11.5,
            FontWeight = FontWeight.SemiBold,
        };
        var secondary = new CheckBox
        {
            Content = "Plot on the secondary axis",
            IsChecked = source is not null && _original.SecondarySeriesIDs?.Contains(source.Id) == true,
            FontSize = 11.5,
        };
        var expressions = Ui.Field(string.Join("\n", source?.Expressions ?? new List<string>()),
            multiline: true, height: 58);
        expressions.Watermark = "One expression per point";
        var error = _original.ErrorBars?.FirstOrDefault(bar => source is not null && bar.SeriesID == source.Id);
        var lower = Ui.Field(error is null ? "" : string.Join(", ", error.Lower));
        var upper = Ui.Field(error is null ? "" : string.Join(", ", error.Upper));
        lower.Watermark = "Lower error per point";
        upper.Watermark = "Upper error per point (blank = lower)";
        var errorRow = new Grid { ColumnDefinitions = new ColumnDefinitions("*,*") };
        errorRow.Children.Add(lower);
        Grid.SetColumn(upper, 1);
        errorRow.Children.Add(upper);
        var content = new StackPanel { Spacing = 5 };
        content.Children.Add(secondary);
        content.Children.Add(new TextBlock
        {
            Text = "Expressions override the table values for this series (use x, i, or n).",
            FontSize = 10.5,
            TextWrapping = TextWrapping.Wrap,
            Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
        });
        content.Children.Add(expressions);
        content.Children.Add(new TextBlock
        {
            Text = "Error bars (comma-separated, one value per point)",
            FontSize = 10.5,
            TextWrapping = TextWrapping.Wrap,
            Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
        });
        content.Children.Add(errorRow);
        var root = new Expander
        {
            Header = header,
            Content = content,
            IsExpanded = false,
            Margin = new Thickness(0, 1),
        };
        var row = new SeriesOptionRow(source?.Id, root, header, secondary, expressions, lower, upper);
        _seriesOptionsPanel.Children.Add(root);
        _seriesOptionRows.Add(row);
        secondary.IsCheckedChanged += (_, _) => UpdatePreview();
        expressions.TextChanged += (_, _) => UpdatePreview();
        lower.TextChanged += (_, _) => UpdatePreview();
        upper.TextChanged += (_, _) => UpdatePreview();
    }

    private void UpdateSeriesOptionHeaders()
    {
        for (var index = 0; index < _seriesOptionRows.Count; index++)
        {
            var row = _seriesOptionRows[index];
            row.Header.Text = index < _original.Series.Count
                ? _original.Series[index].Name
                : $"Series {index + 1}";
        }
        var selected = _trendSeries.SelectedIndex;
        _trendSeries.ItemsSource = _seriesOptionRows.Select(row => row.Header.Text).ToList();
        _trendSeries.SelectedIndex = _seriesOptionRows.Count == 0 ? -1
            : Math.Clamp(selected, 0, _seriesOptionRows.Count - 1);
    }

    private void SyncSeriesCountFromData()
    {
        var table = ChartCsv.Parse(_data.Text ?? "");
        var count = table is null ? 0 : Math.Max(0, table.ColumnCount - 1);
        if (count != _seriesOptionRows.Count) LoadSeriesOptions(count);
    }

    private void ApplySeriesOptions(ChartData chart)
    {
        var secondary = new List<Guid>();
        var errors = new List<ChartErrorBar>();
        for (var index = 0; index < chart.Series.Count && index < _seriesOptionRows.Count; index++)
        {
            var series = chart.Series[index];
            var row = _seriesOptionRows[index];
            if (row.Secondary.IsChecked == true) secondary.Add(series.Id);

            var expressions = (row.Expressions.Text ?? "")
                .Split(new[] { '\n', '\r' }, StringSplitOptions.None)
                .Select(value => value.Trim()).ToList();
            if (expressions.Any(value => value.Length > 0))
            {
                while (expressions.Count < chart.Labels.Count) expressions.Add("");
                series.Expressions = expressions;
            }
            else
            {
                series.Expressions = null;
            }

            var lower = ParseNumbers(row.Lower.Text);
            var upper = ParseNumbers(row.Upper.Text);
            if (upper.Count == 0) upper = lower.ToList();
            if (lower.Count == 0) lower = upper.ToList();
            if (lower.Any(value => value != 0) || upper.Any(value => value != 0))
            {
                errors.Add(new ChartErrorBar
                {
                    SeriesID = series.Id,
                    Lower = lower,
                    Upper = upper,
                });
            }
        }
        chart.SecondarySeriesIDs = secondary.Count == 0 ? null : secondary;
        chart.ErrorBars = errors.Count == 0 ? null : errors;
    }

    private static List<double> ParseNumbers(string? text)
    {
        if (string.IsNullOrWhiteSpace(text)) return new List<double>();
        var values = new List<double>();
        foreach (var part in text.Split(new[] { ',', ';', ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries))
        {
            if (double.TryParse(part, System.Globalization.NumberStyles.Float,
                    System.Globalization.CultureInfo.CurrentCulture, out var value)
                || double.TryParse(part, System.Globalization.NumberStyles.Float,
                    System.Globalization.CultureInfo.InvariantCulture, out value))
                values.Add(double.IsFinite(value) ? value : 0);
            else values.Add(0);
        }
        return values;
    }

    private static int ParseInt(string? text) =>
        int.TryParse(text, out var value) ? value : 0;

    private static Grid AnnotationHeader()
    {
        var grid = new Grid { ColumnDefinitions = new ColumnDefinitions("*,44,44,24"), Margin = new Thickness(0, 0, 0, 1) };
        var labels = new[] { "Text", "Series", "Point", "" };
        for (var index = 0; index < labels.Length; index++)
        {
            var label = Ui.Label(labels[index], muted: true, size: 10);
            grid.Children.Add(label);
            Grid.SetColumn(label, index);
        }
        return grid;
    }

    private void AddAnnotationRow() => AddAnnotationRow(null);

    private void AddAnnotationRow(ChartAnnotation? source)
    {
        var text = Ui.Field(source?.Text ?? "", height: 28);
        text.FontSize = 11.5;
        text.Watermark = "Label";
        var series = Ui.Field((source?.SeriesIndex ?? 0).ToString(), height: 28);
        var point = Ui.Field((source?.PointIndex ?? 0).ToString(), height: 28);
        var grid = new Grid { ColumnDefinitions = new ColumnDefinitions("*,44,44,24") };
        var remove = Ui.Button("×", () => { });
        remove.Padding = new Thickness(4);
        remove.MinHeight = 24;
        var row = new AnnotationRow(source, grid, text, series, point);
        grid.Children.Add(text);
        grid.Children.Add(series);
        grid.Children.Add(point);
        grid.Children.Add(remove);
        Grid.SetColumn(series, 1);
        Grid.SetColumn(point, 2);
        Grid.SetColumn(remove, 3);
        remove.Click += (_, _) =>
        {
            _annotationsPanel.Children.Remove(grid);
            _annotationRows.Remove(row);
            UpdatePreview();
        };
        _annotationsPanel.Children.Add(grid);
        _annotationRows.Add(row);
        text.TextChanged += (_, _) => UpdatePreview();
        series.TextChanged += (_, _) => UpdatePreview();
        point.TextChanged += (_, _) => UpdatePreview();
    }

    private static string BuildDataText(ChartData chart)
    {
        var builder = new System.Text.StringBuilder();
        builder.Append("Category");
        foreach (var series in chart.Series)
        {
            builder.Append(',');
            builder.Append(series.Name.Contains(',') ? $"\"{series.Name}\"" : series.Name);
        }
        builder.AppendLine();
        for (var row = 0; row < chart.Labels.Count; row++)
        {
            builder.Append(chart.Labels[row]);
            foreach (var series in chart.Series)
            {
                builder.Append(',');
                builder.Append(row < series.Values.Count
                    ? series.Values[row].ToString("0.######", System.Globalization.CultureInfo.InvariantCulture)
                    : "0");
            }
            builder.AppendLine();
        }
        return builder.ToString().TrimEnd();
    }

    private sealed record SeriesOptionRow(Guid? Id, Expander Root, TextBlock Header, CheckBox Secondary,
        TextBox Expressions, TextBox Lower, TextBox Upper);

    private sealed record AnnotationRow(ChartAnnotation? Source, Grid Root, TextBox Text,
        TextBox Series, TextBox Point);
}

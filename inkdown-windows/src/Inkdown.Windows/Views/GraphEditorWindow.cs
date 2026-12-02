using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Inkdown.Core;
using Inkdown.Windows.Controls;

namespace Inkdown.Windows.Views;

public sealed class GraphEditorWindow : Window
{
    private readonly GraphData _source;
    private readonly TextBox _title;
    private readonly StackPanel _functionsPanel = new() { Spacing = 5 };
    private readonly StackPanel _parametersPanel = new() { Spacing = 5 };
    private readonly StackPanel _implicitPanel = new() { Spacing = 5 };
    private readonly StackPanel _parametricPanel = new() { Spacing = 5 };
    private readonly StackPanel _polarPanel = new() { Spacing = 5 };
    private readonly StackPanel _annotationsPanel = new() { Spacing = 3 };
    private readonly TextBlock _constructionsSummary;
    private readonly TextBox _xMin;
    private readonly TextBox _xMax;
    private readonly TextBox _yMin;
    private readonly TextBox _yMax;
    private readonly CheckBox _grid;
    private readonly CheckBox _axes;
    private readonly CheckBox _keys;
    private readonly GraphView _preview;
    private readonly List<FunctionRow> _functionRows = new();
    private readonly List<ParameterRow> _parameterRows = new();
    private readonly List<ImplicitRow> _implicitRows = new();
    private readonly List<ParametricRow> _parametricRows = new();
    private readonly List<PolarRow> _polarRows = new();
    private readonly List<AnnotationRow> _annotationRows = new();
    private List<GeometryConstruction> _constructions;

    public GraphData Graph { get; private set; }

    public GraphEditorWindow(GraphData source)
    {
        _source = InkdownJson.Deserialize<GraphData>(InkdownJson.Serialize(source)) ?? new GraphData();
        Graph = source;
        Title = "Graph editor";
        Width = 1110;
        Height = 760;
        MinWidth = 900;
        MinHeight = 600;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Background = new SolidColorBrush(Color.Parse("#F4F2EC"));

        _title = Ui.Field(_source.Title);
        _xMin = Ui.Field(_source.Viewport.XMin.ToString("0.###"));
        _xMax = Ui.Field(_source.Viewport.XMax.ToString("0.###"));
        _yMin = Ui.Field(_source.Viewport.YMin.ToString("0.###"));
        _yMax = Ui.Field(_source.Viewport.YMax.ToString("0.###"));
        _grid = new CheckBox { Content = "Grid", IsChecked = _source.ShowsGrid, FontSize = 12 };
        _axes = new CheckBox { Content = "Axes", IsChecked = _source.ShowsAxes, FontSize = 12 };
        _keys = new CheckBox { Content = "Roots & intersections", IsChecked = _source.ShowsKeyPoints, FontSize = 12 };
        _constructions = InkdownJson.Deserialize<List<GeometryConstruction>>(
            InkdownJson.Serialize(_source.Constructions ?? new List<GeometryConstruction>()))
            ?? new List<GeometryConstruction>();
        _constructionsSummary = Ui.Label("", muted: true);
        _preview = new GraphView { Graph = _source };

        BuildLayout();
        LoadRows();
        foreach (var annotation in _source.Annotations ?? new List<GraphAnnotation>())
            AddAnnotationRow(annotation);
        UpdateConstructionSummary();
        UpdatePreview();
        Opened += (_, _) => Ui.ScaleFonts(this, App.InterfaceScale);
    }

    private void BuildLayout()
    {
        var left = new StackPanel { Spacing = 10 };
        left.Children.Add(Ui.FormRow("Title", _title));
        left.Children.Add(Ui.Section("Functions",
            Header("Label", "f(x) =", "Colour", "Show", "d/dx", ""),
            _functionsPanel,
            Ui.Button("Add function", AddFunctionRow)));
        left.Children.Add(Ui.Section("Parameters",
            Header("Name", "Value", "Min", "Max", "Step", ""),
            _parametersPanel,
            Ui.Button("Add parameter", AddParameterRow)));
        left.Children.Add(Ui.Section("Implicit relations",
            Header("Equation", "Colour", "Show", ""),
            _implicitPanel,
            Ui.Button("Add implicit relation", AddImplicitRow)));
        left.Children.Add(Ui.Section("Parametric curves",
            Header("Label", "x(t)", "y(t)", "t min", "t max", "Colour", "Show", ""),
            _parametricPanel,
            Ui.Button("Add parametric curve", AddParametricRow)));
        left.Children.Add(Ui.Section("Polar curves",
            Header("Label", "r(θ)", "θ min", "θ max", "Colour", "Show", ""),
            _polarPanel,
            Ui.Button("Add polar curve", AddPolarRow)));
        left.Children.Add(Ui.Section("Annotations",
            AnnotationHeader(),
            _annotationsPanel,
            Ui.Button("Add annotation", AddAnnotationRow)));
        left.Children.Add(Ui.Section("Geometry constructions",
            new TextBlock
            {
                Text = "Named points, segments, and circles drawn over the graph. Drag points in the preview when editing is not needed.",
                FontSize = 10.5,
                TextWrapping = TextWrapping.Wrap,
                Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
            },
            _constructionsSummary,
            Ui.Button("Edit constructions…", EditConstructions)));

        var viewportGrid = new Grid { ColumnDefinitions = new ColumnDefinitions("*,*"), RowDefinitions = new RowDefinitions("Auto,Auto") };
        var xRow = new Grid { ColumnDefinitions = new ColumnDefinitions("*,*") };
        xRow.Children.Add(_xMin);
        Grid.SetColumn(_xMax, 1);
        xRow.Children.Add(_xMax);
        var yRow = new Grid { ColumnDefinitions = new ColumnDefinitions("*,*") };
        yRow.Children.Add(_yMin);
        Grid.SetColumn(_yMax, 1);
        yRow.Children.Add(_yMax);
        viewportGrid.Children.Add(Ui.FormRow("X min / max", xRow, 88));
        var yForm = Ui.FormRow("Y min / max", yRow, 88);
        Grid.SetRow(yForm, 1);
        viewportGrid.Children.Add(yForm);
        var presets = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        presets.Children.Add(Ui.Button("Standard", () => ApplyViewport(GraphViewport.Standard)));
        presets.Children.Add(Ui.Button("Trigonometric", () => ApplyViewport(GraphViewport.Trigonometric)));
        presets.Children.Add(Ui.Button("Calculus", () => ApplyViewport(GraphViewport.Calculus)));
        var options = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 16 };
        options.Children.Add(_grid);
        options.Children.Add(_axes);
        options.Children.Add(_keys);
        left.Children.Add(Ui.Section("Viewport", viewportGrid, presets, options));

        var previewCard = new Border
        {
            Background = Brushes.White,
            BorderBrush = new SolidColorBrush(Color.Parse("#E2DDD2")),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(10),
            Padding = new Thickness(16),
            Margin = new Thickness(16, 0, 0, 0),
            Child = _preview,
        };
        var main = new Grid { ColumnDefinitions = new ColumnDefinitions("560,*") };
        main.Children.Add(new ScrollViewer
        {
            Content = left,
            Padding = new Thickness(0, 0, 12, 12),
            HorizontalScrollBarVisibility = Avalonia.Controls.Primitives.ScrollBarVisibility.Disabled,
        });
        Grid.SetColumn(previewCard, 1);
        main.Children.Add(previewCard);

        var footer = Ui.DialogFooter(() => Close(), Save, "Save graph");
        footer.Margin = new Thickness(0, 12, 0, 0);
        var root = new Grid { RowDefinitions = new RowDefinitions("*,Auto"), Margin = new Thickness(18) };
        root.Children.Add(main);
        Grid.SetRow(footer, 1);
        root.Children.Add(footer);
        Content = root;
    }

    private void ApplyViewport(GraphViewport viewport)
    {
        _xMin.Text = viewport.XMin.ToString("0.###");
        _xMax.Text = viewport.XMax.ToString("0.###");
        _yMin.Text = viewport.YMin.ToString("0.###");
        _yMax.Text = viewport.YMax.ToString("0.###");
        UpdatePreview();
    }

    private static Grid Header(params string[] labels)
    {
        var grid = new Grid { Margin = new Thickness(0, 0, 0, 2) };
        var columns = new List<string>();
        foreach (var label in labels)
        {
            var text = Ui.Label(label, muted: true, size: 10);
            grid.Children.Add(text);
            columns.Add(label switch
            {
                "Label" or "Name" => "38",
                "Show" or "d/dx" => "36",
                "Colour" => "66",
                "Value" or "Min" or "Max" or "Step" or "t min" or "t max" or "θ min" or "θ max" => "58",
                "" => "22",
                _ => "*",
            });
        }
        for (var index = 0; index < labels.Length; index++)
            Grid.SetColumn(grid.Children[index], index);
        grid.ColumnDefinitions = new ColumnDefinitions(string.Join(",", columns));
        return grid;
    }

    private void LoadRows()
    {
        foreach (var function in _source.Functions) AddFunctionRow(function);
        foreach (var parameter in _source.Parameters) AddParameterRow(parameter);
        foreach (var relation in _source.ImplicitRelations ?? new List<ImplicitRelation>()) AddImplicitRow(relation);
        foreach (var curve in _source.ParametricCurves ?? new List<ParametricCurve>()) AddParametricRow(curve);
        foreach (var curve in _source.PolarCurves ?? new List<PolarCurve>()) AddPolarRow(curve);
    }

    private void AddFunctionRow() => AddFunctionRow(null);

    private void AddFunctionRow(GraphFunction? source)
    {
        var function = source ?? new GraphFunction
        {
            Label = _source.NextFunctionLabel(),
            Expression = "x",
            ColorHex = ChartData.Palette[_functionRows.Count % ChartData.Palette.Length],
        };
        var label = Ui.Field(function.Label, height: 28);
        label.FontSize = 11.5;
        var expression = Ui.Field(function.Expression, height: 28);
        expression.FontSize = 11.5;
        expression.FontFamily = new FontFamily("Cascadia Mono, Consolas");
        var color = Ui.Field(function.ColorHex, height: 28);
        color.FontSize = 11;
        var visible = new CheckBox { IsChecked = function.IsVisible, VerticalAlignment = VerticalAlignment.Center };
        var derivative = new CheckBox { IsChecked = function.ShowsDerivative, VerticalAlignment = VerticalAlignment.Center };
        FunctionRow row = null!;
        var remove = Ui.Button("×", () => RemoveRow(_functionsPanel, row.Root, _functionRows, row));
        remove.Padding = new Thickness(4);
        remove.MinHeight = 24;
        var grid = new Grid
        {
            ColumnDefinitions = new ColumnDefinitions("38,*,66,36,36,22"),
        };
        row = new FunctionRow(function, grid, label, expression, color, visible, derivative);
        grid.Children.Add(label);
        grid.Children.Add(expression);
        grid.Children.Add(color);
        grid.Children.Add(visible);
        grid.Children.Add(derivative);
        grid.Children.Add(remove);
        Grid.SetColumn(expression, 1);
        Grid.SetColumn(color, 2);
        Grid.SetColumn(visible, 3);
        Grid.SetColumn(derivative, 4);
        Grid.SetColumn(remove, 5);
        _functionsPanel.Children.Add(grid);
        _functionRows.Add(row);
        foreach (var input in new[] { label, expression, color })
            input.TextChanged += (_, _) => UpdatePreview();
        visible.IsCheckedChanged += (_, _) => UpdatePreview();
        derivative.IsCheckedChanged += (_, _) => UpdatePreview();
    }

    private void AddParameterRow() => AddParameterRow(null);

    private void AddParameterRow(GraphParameter? source)
    {
        var parameter = source ?? new GraphParameter { Name = NextParameterName() };
        var name = Ui.Field(parameter.Name, height: 28);
        name.FontSize = 11.5;
        var value = Ui.Field(parameter.Value.ToString("0.###"), height: 28);
        var minimum = Ui.Field(parameter.Minimum.ToString("0.###"), height: 28);
        var maximum = Ui.Field(parameter.Maximum.ToString("0.###"), height: 28);
        var step = Ui.Field(parameter.Step.ToString("0.###"), height: 28);
        foreach (var input in new[] { name, value, minimum, maximum, step }) input.FontSize = 11;
        var remove = Ui.Button("×", () => { });
        remove.Padding = new Thickness(4);
        remove.MinHeight = 24;
        var grid = new Grid { ColumnDefinitions = new ColumnDefinitions("48,58,58,58,58,22") };
        var row = new ParameterRow(parameter, grid, name, value, minimum, maximum, step);
        var controls = new Control[] { name, value, minimum, maximum, step, remove };
        for (var index = 0; index < controls.Length; index++)
        {
            grid.Children.Add(controls[index]);
            Grid.SetColumn(controls[index], index);
        }
        remove.Click += (_, _) => RemoveRow(_parametersPanel, grid, _parameterRows, row);
        _parametersPanel.Children.Add(grid);
        _parameterRows.Add(row);
        foreach (var input in new[] { name, value, minimum, maximum, step })
            input.TextChanged += (_, _) => UpdatePreview();
    }

    private void AddImplicitRow() => AddImplicitRow(null);

    private void AddImplicitRow(ImplicitRelation? source)
    {
        var relation = source ?? new ImplicitRelation
        {
            Equation = "x^2 + y^2 = 25",
            ColorHex = ChartData.Palette[1],
        };
        var equation = Ui.Field(relation.Equation, height: 28);
        equation.FontSize = 11.5;
        equation.FontFamily = new FontFamily("Cascadia Mono, Consolas");
        var color = Ui.Field(relation.ColorHex, height: 28);
        color.FontSize = 11;
        var visible = new CheckBox { IsChecked = relation.IsVisible, VerticalAlignment = VerticalAlignment.Center };
        var remove = Ui.Button("×", () => { });
        remove.Padding = new Thickness(4);
        remove.MinHeight = 24;
        var grid = new Grid { ColumnDefinitions = new ColumnDefinitions("*,66,36,22") };
        var row = new ImplicitRow(relation, grid, equation, color, visible);
        grid.Children.Add(equation);
        grid.Children.Add(color);
        grid.Children.Add(visible);
        grid.Children.Add(remove);
        Grid.SetColumn(color, 1);
        Grid.SetColumn(visible, 2);
        Grid.SetColumn(remove, 3);
        remove.Click += (_, _) => RemoveRow(_implicitPanel, grid, _implicitRows, row);
        _implicitPanel.Children.Add(grid);
        _implicitRows.Add(row);
        equation.TextChanged += (_, _) => UpdatePreview();
        color.TextChanged += (_, _) => UpdatePreview();
        visible.IsCheckedChanged += (_, _) => UpdatePreview();
    }

    private void AddParametricRow() => AddParametricRow(null);

    private void AddParametricRow(ParametricCurve? source)
    {
        var curve = source ?? new ParametricCurve();
        var label = Ui.Field(curve.Label, height: 28);
        var x = Ui.Field(curve.XExpression, height: 28);
        var y = Ui.Field(curve.YExpression, height: 28);
        var minimum = Ui.Field(curve.TMin.ToString("0.###"), height: 28);
        var maximum = Ui.Field(curve.TMax.ToString("0.###"), height: 28);
        var color = Ui.Field(curve.ColorHex, height: 28);
        foreach (var input in new[] { label, x, y, minimum, maximum, color }) input.FontSize = 11;
        x.FontFamily = y.FontFamily = new FontFamily("Cascadia Mono, Consolas");
        var visible = new CheckBox { IsChecked = curve.IsVisible, VerticalAlignment = VerticalAlignment.Center };
        var remove = Ui.Button("×", () => { });
        remove.Padding = new Thickness(4);
        remove.MinHeight = 24;
        var grid = new Grid { ColumnDefinitions = new ColumnDefinitions("40,*,*,56,56,66,36,22") };
        var row = new ParametricRow(curve, grid, label, x, y, minimum, maximum, color, visible);
        var controls = new Control[] { label, x, y, minimum, maximum, color, visible, remove };
        for (var index = 0; index < controls.Length; index++)
        {
            grid.Children.Add(controls[index]);
            Grid.SetColumn(controls[index], index);
        }
        remove.Click += (_, _) => RemoveRow(_parametricPanel, grid, _parametricRows, row);
        _parametricPanel.Children.Add(grid);
        _parametricRows.Add(row);
        foreach (var input in new[] { x, y, minimum, maximum, color })
            input.TextChanged += (_, _) => UpdatePreview();
        visible.IsCheckedChanged += (_, _) => UpdatePreview();
    }

    private void AddPolarRow() => AddPolarRow(null);

    private void AddPolarRow(PolarCurve? source)
    {
        var curve = source ?? new PolarCurve();
        var label = Ui.Field(curve.Label, height: 28);
        var expression = Ui.Field(curve.Expression, height: 28);
        var minimum = Ui.Field(curve.ThetaMin.ToString("0.###"), height: 28);
        var maximum = Ui.Field(curve.ThetaMax.ToString("0.###"), height: 28);
        var color = Ui.Field(curve.ColorHex, height: 28);
        foreach (var input in new[] { label, expression, minimum, maximum, color }) input.FontSize = 11;
        expression.FontFamily = new FontFamily("Cascadia Mono, Consolas");
        var visible = new CheckBox { IsChecked = curve.IsVisible, VerticalAlignment = VerticalAlignment.Center };
        var remove = Ui.Button("×", () => { });
        remove.Padding = new Thickness(4);
        remove.MinHeight = 24;
        var grid = new Grid { ColumnDefinitions = new ColumnDefinitions("40,*,56,56,62,36,22") };
        var row = new PolarRow(curve, grid, label, expression, minimum, maximum, color, visible);
        var controls = new Control[] { label, expression, minimum, maximum, color, visible, remove };
        for (var index = 0; index < controls.Length; index++)
        {
            grid.Children.Add(controls[index]);
            Grid.SetColumn(controls[index], index);
        }
        remove.Click += (_, _) => RemoveRow(_polarPanel, grid, _polarRows, row);
        _polarPanel.Children.Add(grid);
        _polarRows.Add(row);
        expression.TextChanged += (_, _) => UpdatePreview();
        color.TextChanged += (_, _) => UpdatePreview();
        visible.IsCheckedChanged += (_, _) => UpdatePreview();
    }

    private static Grid AnnotationHeader()
    {
        var grid = new Grid
        {
            ColumnDefinitions = new ColumnDefinitions("*,60,60,66,24"),
            Margin = new Thickness(0, 0, 0, 1),
        };
        var labels = new[] { "Text", "X", "Y", "Colour", "" };
        for (var index = 0; index < labels.Length; index++)
        {
            var label = Ui.Label(labels[index], muted: true, size: 10);
            grid.Children.Add(label);
            Grid.SetColumn(label, index);
        }
        return grid;
    }

    private void AddAnnotationRow() => AddAnnotationRow(null);

    private void AddAnnotationRow(GraphAnnotation? source)
    {
        var text = Ui.Field(source?.Text ?? "", height: 28);
        text.FontSize = 11.5;
        text.Watermark = "Label";
        var x = Ui.Field((source?.X ?? 0).ToString("0.###"), height: 28);
        var y = Ui.Field((source?.Y ?? 0).ToString("0.###"), height: 28);
        var color = Ui.Field(source?.ColorHex ?? ChartData.Palette[4], height: 28);
        foreach (var input in new[] { x, y, color }) input.FontSize = 11;
        var grid = new Grid
        {
            ColumnDefinitions = new ColumnDefinitions("*,60,60,66,24"),
        };
        var remove = Ui.Button("×", () => { });
        remove.Padding = new Thickness(4);
        remove.MinHeight = 24;
        var row = new AnnotationRow(source, grid, text, x, y, color);
        var controls = new Control[] { text, x, y, color, remove };
        for (var index = 0; index < controls.Length; index++)
        {
            grid.Children.Add(controls[index]);
            Grid.SetColumn(controls[index], index);
        }
        remove.Click += (_, _) =>
        {
            _annotationsPanel.Children.Remove(grid);
            _annotationRows.Remove(row);
            UpdatePreview();
        };
        _annotationsPanel.Children.Add(grid);
        _annotationRows.Add(row);
        foreach (var input in new[] { text, x, y, color })
            input.TextChanged += (_, _) => UpdatePreview();
    }

    private void UpdateConstructionSummary()
    {
        _constructionsSummary.Text = _constructions.Count == 0
            ? "No constructions yet."
            : $"{_constructions.Count} construction{(_constructions.Count == 1 ? "" : "s")} · "
              + string.Join(", ", _constructions.Select(item => item.Title));
    }

    private async void EditConstructions()
    {
        var dialog = new ConstructionEditorWindow(_constructions);
        var result = await dialog.ShowDialog<bool?>(this);
        if (result != true) return;
        _constructions = dialog.Constructions;
        UpdateConstructionSummary();
        UpdatePreview();
    }

    private string NextParameterName()
    {
        var used = _parameterRows.Select(row => row.Name.Text?.Trim() ?? "")
            .ToHashSet(StringComparer.OrdinalIgnoreCase);
        for (var letter = 'a'; letter <= 'z'; letter++)
        {
            var candidate = letter.ToString();
            if (!used.Contains(candidate)) return candidate;
        }
        return "a" + (_parameterRows.Count + 1);
    }

    private static void RemoveRow<T>(Panel panel, Control row, List<T> rows, T item)
    {
        panel.Children.Remove(row);
        rows.Remove(item);
    }

    private void UpdatePreview()
    {
        try { _preview.Graph = ReadGraph(); }
        catch { }
    }

    private static double Number(string? text, double fallback = 0) =>
        double.TryParse(text, System.Globalization.NumberStyles.Float,
            System.Globalization.CultureInfo.CurrentCulture, out var value) && double.IsFinite(value)
            ? value : fallback;

    private GraphData ReadGraph()
    {
        var graph = InkdownJson.Deserialize<GraphData>(InkdownJson.Serialize(_source)) ?? new GraphData();
        graph.Title = string.IsNullOrWhiteSpace(_title.Text) ? "Function graph" : _title.Text!.Trim();
        graph.Functions = _functionRows.Select(row => new GraphFunction
        {
            Id = row.Source.Id,
            Label = string.IsNullOrWhiteSpace(row.Label.Text) ? "f" : row.Label.Text!.Trim(),
            Expression = row.Expression.Text ?? "x",
            ColorHex = string.IsNullOrWhiteSpace(row.Color.Text)
                ? ChartData.Palette[_functionRows.IndexOf(row) % ChartData.Palette.Length]
                : row.Color.Text!.Trim(),
            IsVisible = row.Visible.IsChecked == true,
            ShowsDerivative = row.Derivative.IsChecked == true,
        }).ToList();
        if (graph.Functions.Count == 0) graph.Functions.Add(new GraphFunction());
        graph.Parameters = _parameterRows.Select(row =>
        {
            var parameter = new GraphParameter
            {
                Id = row.Source.Id,
                Name = row.Name.Text?.Trim() ?? "a",
                Value = Number(row.Value.Text),
                Minimum = Number(row.Minimum.Text, -5),
                Maximum = Number(row.Maximum.Text, 5),
                Step = Number(row.Step.Text, 0.1),
            };
            parameter.Clamp();
            return parameter;
        }).ToList();
        graph.ImplicitRelations = _implicitRows.Select(row => new ImplicitRelation
        {
            Id = row.Source.Id,
            Equation = row.Equation.Text ?? "",
            ColorHex = string.IsNullOrWhiteSpace(row.Color.Text) ? ChartData.Palette[1] : row.Color.Text!.Trim(),
            IsVisible = row.Visible.IsChecked == true,
        }).ToList();
        graph.ParametricCurves = _parametricRows.Select(row => new ParametricCurve
        {
            Id = row.Source.Id,
            Label = row.Label.Text ?? "p",
            XExpression = row.X.Text ?? "cos(t)",
            YExpression = row.Y.Text ?? "sin(t)",
            TMin = Number(row.Minimum.Text),
            TMax = Number(row.Maximum.Text, 2 * Math.PI),
            ColorHex = string.IsNullOrWhiteSpace(row.Color.Text) ? ChartData.Palette[2] : row.Color.Text!.Trim(),
            IsVisible = row.Visible.IsChecked == true,
        }).ToList();
        graph.PolarCurves = _polarRows.Select(row => new PolarCurve
        {
            Id = row.Source.Id,
            Label = row.Label.Text ?? "r",
            Expression = row.Expression.Text ?? "1 + cos(x)",
            ThetaMin = Number(row.Minimum.Text),
            ThetaMax = Number(row.Maximum.Text, 2 * Math.PI),
            ColorHex = string.IsNullOrWhiteSpace(row.Color.Text) ? ChartData.Palette[3] : row.Color.Text!.Trim(),
            IsVisible = row.Visible.IsChecked == true,
        }).ToList();
        graph.Annotations = _annotationRows
            .Where(row => !string.IsNullOrWhiteSpace(row.Text.Text))
            .Select(row => new GraphAnnotation
            {
                Id = row.Source?.Id ?? Guid.NewGuid(),
                Text = row.Text.Text!.Trim(),
                X = Number(row.X.Text),
                Y = Number(row.Y.Text),
                ColorHex = string.IsNullOrWhiteSpace(row.Color.Text)
                    ? ChartData.Palette[4] : row.Color.Text!.Trim(),
            })
            .ToList();
        graph.Constructions = InkdownJson.Deserialize<List<GeometryConstruction>>(
            InkdownJson.Serialize(_constructions)) ?? new List<GeometryConstruction>();
        var viewport = new GraphViewport(
            Number(_xMin.Text, -10), Number(_xMax.Text, 10),
            Number(_yMin.Text, -6), Number(_yMax.Text, 6)).Normalized();
        graph.Viewport = viewport;
        graph.HomeViewport = viewport;
        graph.ShowsGrid = _grid.IsChecked == true;
        graph.ShowsAxes = _axes.IsChecked == true;
        graph.ShowsKeyPoints = _keys.IsChecked == true;
        graph.Normalize();
        return graph;
    }

    private void Save()
    {
        Graph = ReadGraph();
        Close(true);
    }

    private sealed record FunctionRow(GraphFunction Source, Grid Root, TextBox Label, TextBox Expression,
        TextBox Color, CheckBox Visible, CheckBox Derivative);

    private sealed record ParameterRow(GraphParameter Source, Grid Root, TextBox Name, TextBox Value,
        TextBox Minimum, TextBox Maximum, TextBox Step);

    private sealed record ImplicitRow(ImplicitRelation Source, Grid Root, TextBox Equation, TextBox Color,
        CheckBox Visible);

    private sealed record ParametricRow(ParametricCurve Source, Grid Root, TextBox Label, TextBox X,
        TextBox Y, TextBox Minimum, TextBox Maximum, TextBox Color, CheckBox Visible);

    private sealed record PolarRow(PolarCurve Source, Grid Root, TextBox Label, TextBox Expression,
        TextBox Minimum, TextBox Maximum, TextBox Color, CheckBox Visible);

    private sealed record AnnotationRow(GraphAnnotation? Source, Grid Root, TextBox Text, TextBox X,
        TextBox Y, TextBox Color);
}

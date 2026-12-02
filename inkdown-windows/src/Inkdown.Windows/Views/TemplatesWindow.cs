using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Inkdown.Core;

namespace Inkdown.Windows.Views;

public sealed class TemplatesWindow : Window
{
    private readonly Workspace _workspace;
    private readonly ListBox _list;
    private readonly TextBlock _summary;
    private readonly TextBlock _preview;

    public TemplatesWindow(Workspace workspace)
    {
        _workspace = workspace;
        Title = "Templates";
        Width = 760;
        Height = 600;
        MinWidth = 540;
        MinHeight = 380;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Background = new SolidColorBrush(Color.Parse("#F4F2EC"));
        _list = new ListBox();
        _list.SelectionChanged += (_, _) => ShowPreview();
        _summary = Ui.Label("", muted: true);
        _preview = new TextBlock
        {
            TextWrapping = TextWrapping.Wrap,
            FontSize = 12,
            Foreground = new SolidColorBrush(Color.Parse("#4A463E")),
        };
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
        var titles = new StackPanel { Spacing = 2 };
        titles.Children.Add(new TextBlock { Text = "Templates", FontSize = 21, FontWeight = FontWeight.SemiBold });
        titles.Children.Add(_summary);
        header.Children.Add(titles);
        var close = Ui.Button("Close", () => Close());
        Grid.SetColumn(close, 1);
        header.Children.Add(close);
        root.Children.Add(header);

        var main = new Grid { ColumnDefinitions = new ColumnDefinitions("250,*"), Margin = new Thickness(0, 12, 0, 10) };
        main.Children.Add(new Border
        {
            Background = Brushes.White,
            BorderBrush = new SolidColorBrush(Color.Parse("#E2DDD2")),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(8),
            Child = _list,
        });
        var previewCard = new Border
        {
            Background = Brushes.White,
            BorderBrush = new SolidColorBrush(Color.Parse("#E2DDD2")),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(8),
            Padding = new Thickness(14),
            Margin = new Thickness(10, 0, 0, 0),
            Child = new ScrollViewer { Content = _preview },
        };
        Grid.SetColumn(previewCard, 1);
        main.Children.Add(previewCard);
        Grid.SetRow(main, 1);
        root.Children.Add(main);

        var buttons = new WrapPanel();
        void Add(Control control)
        {
            control.Margin = new Thickness(0, 0, 6, 6);
            buttons.Children.Add(control);
        }
        Add(Ui.Button("Create note from template", CreateNote, primary: true));
        Add(Ui.Button("Save current note as template…", SaveCurrent));
        Add(Ui.Button("Delete template", DeleteTemplate));
        Grid.SetRow(buttons, 2);
        root.Children.Add(buttons);
        Content = root;
    }

    private void Refresh()
    {
        var selected = _list.SelectedIndex;
        _list.ItemsSource = null;
        _list.ItemsSource = _workspace.Templates.Select(template => template.Name).ToList();
        _summary.Text = _workspace.Templates.Count == 0
            ? "No templates yet. Save a note as a template to reuse its structure."
            : $"{_workspace.Templates.Count} template{(_workspace.Templates.Count == 1 ? "" : "s")}";
        if (_workspace.Templates.Count > 0)
            _list.SelectedIndex = Math.Clamp(selected, 0, _workspace.Templates.Count - 1);
        ShowPreview();
    }

    private (string Name, CanvasDocument Document)? Selected =>
        _list.SelectedIndex >= 0 && _list.SelectedIndex < _workspace.Templates.Count
            ? _workspace.Templates[_list.SelectedIndex] : null;

    private void ShowPreview()
    {
        if (Selected is not { } template)
        {
            _preview.Text = "Select a template to preview it.";
            return;
        }
        var body = DocumentExport.Markdown(template.Document);
        _preview.Text = body.Length > 2400 ? body[..2400] + "\n…" : body;
    }

    private void CreateNote()
    {
        if (Selected is not { } template) return;
        _workspace.CreateFromTemplate(template);
        Close();
    }

    private async void SaveCurrent()
    {
        if (_workspace.ActiveTab is null)
        {
            Ui.ShowMessage(this, "Templates", "Open a note before saving a template.");
            return;
        }
        var name = await Dialogs.Prompt(this, "Save template", "Template name", _workspace.ActiveTab.Document.Title);
        if (name is null) return;
        _workspace.SaveAsTemplate(name);
        Refresh();
    }

    private async void DeleteTemplate()
    {
        if (Selected is not { } template) return;
        if (!await Dialogs.Confirm(this, "Delete template", $"Delete the template “{template.Name}”?", "Delete")) return;
        _workspace.DeleteTemplate(template.Name);
        Refresh();
    }
}

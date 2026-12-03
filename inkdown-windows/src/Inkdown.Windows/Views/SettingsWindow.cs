using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform.Storage;
using Inkdown.Windows.Services;

namespace Inkdown.Windows.Views;

public sealed class SettingsWindow : Window
{
    private readonly AppSettings _settings;
    private readonly ComboBox _theme;
    private readonly ComboBox _scale;
    private readonly ComboBox _readingAid;
    private readonly ComboBox _colorVision;
    private readonly ComboBox _pageSize;
    private readonly TextBox _folder;
    private readonly Slider _autosave;
    private readonly TextBlock _autosaveLabel;
    private readonly CheckBox _confirmDelete;
    private readonly CheckBox _wordCount;
    private readonly CheckBox _readingWidth;

    public bool Changed { get; private set; }

    public SettingsWindow(AppSettings settings)
    {
        _settings = settings;
        Title = "Settings";
        Width = 620;
        Height = 690;
        CanResize = false;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Background = new SolidColorBrush(Color.Parse("#F4F2EC"));

        // macOS sends Command-W to the key window; this window is the key
        // window while it is open, so the chord closes it, not a note tab.
        KeyDown += (_, e) =>
        {
            if (e.Key == Key.W && e.KeyModifiers == KeyModifiers.Control)
            {
                Close();
                e.Handled = true;
            }
        };

        _theme = Combo(new[] { "Light", "Dark", "System" }, settings.Theme);
        _scale = Combo(new[] { "Standard", "Large", "Extra Large", "Largest" }, settings.InterfaceScale);
        _readingAid = Combo(new[] { "Standard", "Dyslexia comfort", "Dyslexia spacious" }, settings.ReadingAid);
        _colorVision = Combo(new[]
        {
            "Standard", "Protanopia", "Deuteranopia", "Tritanopia", "Monochrome",
        }, settings.ColorVision);
        _pageSize = Combo(new[] { "A4", "US Letter", "A3", "Infinite canvas" }, settings.DefaultPageSize);
        _folder = Ui.Field(settings.NotesFolder ?? "");
        _folder.IsReadOnly = true;
        _autosave = new Slider
        {
            Minimum = 0.3,
            Maximum = 5,
            Value = Math.Clamp(settings.AutosaveSeconds, 0.3, 5),
            Width = 190,
        };
        _autosaveLabel = Ui.Label($"{_autosave.Value:0.0} s", muted: true);
        _confirmDelete = new CheckBox { Content = "Ask before deleting a note", IsChecked = settings.ConfirmDelete, FontSize = 12 };
        _wordCount = new CheckBox { Content = "Show word counts in the sidebar", IsChecked = settings.ShowWordCount, FontSize = 12 };
        _readingWidth = new CheckBox { Content = "Show the readable column on wide windows", IsChecked = settings.ShowReadingWidth, FontSize = 12 };

        BuildLayout();
        Opened += (_, _) => Ui.ScaleFonts(this, App.InterfaceScale);
        _autosave.PropertyChanged += (_, args) =>
        {
            if (args.Property == Slider.ValueProperty)
                _autosaveLabel.Text = $"{_autosave.Value:0.0} s";
        };
    }

    private static ComboBox Combo(IEnumerable<string> values, string selected)
    {
        var list = values.ToList();
        return new ComboBox
        {
            ItemsSource = list,
            SelectedIndex = Math.Max(0, list.IndexOf(selected)),
            FontSize = 12.5,
            MinHeight = 32,
            Width = 230,
            HorizontalAlignment = HorizontalAlignment.Left,
        };
    }

    private void BuildLayout()
    {
        var folderRow = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto") };
        folderRow.Children.Add(_folder);
        var browse = Ui.Button("Choose…", async () => await BrowseFolder());
        Grid.SetColumn(browse, 1);
        folderRow.Children.Add(browse);

        var autosaveRow = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        autosaveRow.Children.Add(_autosave);
        autosaveRow.Children.Add(_autosaveLabel);

        var panel = new StackPanel { Spacing = 8 };
        panel.Children.Add(Ui.Section("Appearance",
            Ui.FormRow("Theme", _theme),
            Ui.FormRow("Interface size", _scale)));
        panel.Children.Add(Ui.Section("Reading",
            Ui.FormRow("Reading aid", _readingAid),
            Ui.FormRow("Colour vision", _colorVision),
            new TextBlock
            {
                Text = "Reading aids change only how the page is displayed. Your Markdown and per-paragraph sizes are never rewritten.",
                FontSize = 10.5,
                TextWrapping = TextWrapping.Wrap,
                Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
            },
            _readingWidth));
        panel.Children.Add(Ui.Section("Writing",
            Ui.FormRow("Default page size", _pageSize),
            Ui.FormRow("Autosave delay", autosaveRow),
            _confirmDelete,
            _wordCount));
        panel.Children.Add(Ui.Section("Vault",
            Ui.FormRow("Notes folder", folderRow),
            new TextBlock
            {
                Text = "Notes are readable .inkdown files. Backups, templates, versions, and images live in hidden folders beside them.",
                FontSize = 10.5,
                TextWrapping = TextWrapping.Wrap,
                Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
            }));
        panel.Children.Add(Ui.Section("Maintenance",
            StackPanelRow(
                Ui.Button("Clean up images…", CleanupImages),
                Ui.Button("Open vault folder", () =>
                {
                    try
                    {
                        System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo
                        {
                            FileName = _settings.NotesFolder ?? App.Workspace.VaultPath,
                            UseShellExecute = true,
                        });
                    }
                    catch
                    {
                    }
                }))));

        var footer = Ui.DialogFooter(() => Close(), Save);
        footer.Margin = new Thickness(0, 10, 0, 0);
        var root = new Grid { RowDefinitions = new RowDefinitions("*,Auto"), Margin = new Thickness(18) };
        root.Children.Add(new ScrollViewer { Content = panel });
        Grid.SetRow(footer, 1);
        root.Children.Add(footer);
        Content = root;
    }

    private static StackPanel StackPanelRow(params Control[] children)
    {
        var panel = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        foreach (var child in children) panel.Children.Add(child);
        return panel;
    }

    private async Task BrowseFolder()
    {
        var folders = await StorageProvider.OpenFolderPickerAsync(new Avalonia.Platform.Storage.FolderPickerOpenOptions
        {
            Title = "Choose the notes folder",
            AllowMultiple = false,
        });
        if (folders.Count == 0) return;
        var path = folders[0].TryGetLocalPath();
        if (path is not null) _folder.Text = path;
    }

    private void CleanupImages()
    {
        var removed = App.Workspace.CleanupImages();
        Ui.ShowMessage(this, "Image cleanup",
            removed == 0 ? "No unreferenced images were found."
                : $"{removed} unreferenced image{(removed == 1 ? " was" : "s were")} moved out of the vault.");
    }

    private void Save()
    {
        _settings.Theme = _theme.SelectedItem as string ?? "Light";
        _settings.InterfaceScale = _scale.SelectedItem as string ?? "Standard";
        _settings.ReadingAid = _readingAid.SelectedItem as string ?? "Standard";
        _settings.ColorVision = _colorVision.SelectedItem as string ?? "Standard";
        _settings.DefaultPageSize = _pageSize.SelectedItem as string ?? "A4";
        _settings.NotesFolder = string.IsNullOrWhiteSpace(_folder.Text) ? null : _folder.Text!.Trim();
        _settings.AutosaveSeconds = Math.Round(_autosave.Value, 1);
        _settings.ConfirmDelete = _confirmDelete.IsChecked == true;
        _settings.ShowWordCount = _wordCount.IsChecked == true;
        _settings.ShowReadingWidth = _readingWidth.IsChecked == true;
        SettingsStore.Save(_settings);
        Changed = true;
        Close(true);
    }
}

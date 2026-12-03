using System.Collections.ObjectModel;
using System.ComponentModel;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Input;
using Avalonia.Interactivity;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform.Storage;
using Avalonia.Threading;
using Avalonia.VisualTree;
using Inkdown.Core;
using Inkdown.Windows.Controls;
using Inkdown.Windows.Services;

namespace Inkdown.Windows.Views;

public partial class MainWindow : Window
{
    private readonly Workspace _workspace;
    private readonly PageView _page;
    private readonly ObservableCollection<SidebarNote> _notes = new();
    private readonly DispatcherTimer _searchTimer;
    private string _query = "";
    private bool _syncing;
    private string _sidebarSignature = "";
    private bool _inspectorVisible;
    private string _inspectorTab = "Outline";
    private Point _pointerPosition;

    // Native pickers cannot be driven in a headless harness. These seams let
    // the key checks substitute paths and still run the real export, import and
    // open code, proving the chord reaches the command.
    internal Func<string?>? ExportPathOverride { get; set; }
    internal Func<IReadOnlyList<string>>? ImportPathOverride { get; set; }
    internal Func<string?>? OpenPathOverride { get; set; }

    public MainWindow(Workspace workspace)
    {
        _workspace = workspace;
        App.Workspace = workspace;
        InitializeComponent();

        _page = new PageView(workspace);
        PageScroll.Content = _page;
        _page.SelectionChanged += (_, item) => OnSelectionChanged(item);
        NotesList.ItemsSource = _notes;
        NotesList.SelectionChanged += OnNoteSelected;
        _searchTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(180) };
        _searchTimer.Tick += (_, _) =>
        {
            _searchTimer.Stop();
            _query = SearchBox.Text?.Trim() ?? "";
            RefreshNotes();
        };

        WireButtons();
        BuildMenu();
        NameShellControls();

        _workspace.PropertyChanged += OnWorkspacePropertyChanged;
        _workspace.LibraryChanged += (_, _) => RefreshAll();
        _workspace.ActiveChanged += (_, _) =>
        {
            _page.RefreshDocument();
            RebuildTabs();
            RefreshNotes();
            UpdateChrome();
            if (_inspectorVisible) BuildInspector();
        };
        _workspace.DocumentChanged += (_, _) =>
        {
            RebuildTabs();
            UpdateChrome();
            if (_inspectorVisible && _inspectorTab != "Info") BuildInspector();
            UpdateToolbarTitle();
        };

        LoadWindowState();
        RefreshAll();
        ApplyAppearance();
        _page.RefreshTheme(App.IsDark);
        UpdateChrome();

        Closing += (_, _) =>
        {
            SaveWindowState();
            _workspace.SaveAll();
            _workspace.SaveSession();
            SettingsStore.Save(App.Settings);
        };
        Opened += (_, _) => FitToWorkArea();
        PositionChanged += (_, _) => EnsureCaptionReachable();
        AddHandler(KeyDownEvent, OnShortcutKeyDown, RoutingStrategies.Tunnel, handledEventsToo: true);
        DragDrop.SetAllowDrop(this, true);
        AddHandler(DragDrop.DragOverEvent, (_, e) => e.DragEffects = DragDropEffects.Copy);
        AddHandler(DragDrop.DropEvent, OnDropFile);
    }

    // MARK: - Wiring

    private void WireButtons()
    {
        NewNoteButton.Click += (_, _) => NewNote();
        DailyNoteButton.Click += (_, _) => _workspace.CreateDailyNote();
        VaultSearchButton.Click += (_, _) => OpenVaultSearch();
        AllFilterButton.Click += (_, _) => SetFilter("All", "");
        FavoritesFilterButton.Click += (_, _) => SetFilter("Favorites", "");
        PinnedFilterButton.Click += (_, _) => SetFilter("Pinned", "");
        ClearFilterButton.Click += (_, _) => SetFilter("All", "");
        AddFolderButton.Click += (_, _) => CreateFolder();
        TrashButton.Click += (_, _) => OpenTrash();
        TemplatesButton.Click += (_, _) => OpenTemplates();
        SettingsButton.Click += (_, _) => OpenSettings();
        UndoButton.Click += (_, _) => { _workspace.Undo(); _page.RefreshDocument(); };
        RedoButton.Click += (_, _) => { _workspace.Redo(); _page.RefreshDocument(); };
        ChartButton.Click += (_, _) => _page.AddChart();
        GraphButton.Click += (_, _) => _page.AddGraph();
        TextBoxButton.Click += (_, _) => _page.AddTextBox();
        ImageButton.Click += async (_, _) => await ImportImage();
        InkButton.Flyout = BuildInkFlyout();
        OutlineButton.Click += (_, _) => ShowInspector("Outline");
        BacklinksButton.Click += (_, _) => ShowInspector("Links");
        VersionsButton.Click += (_, _) => OpenVersionHistory();
        ExportButton.Flyout = BuildExportFlyout();
        ZoomOutButton.Click += (_, _) => ChangeZoom(-0.1);
        ZoomInButton.Click += (_, _) => ChangeZoom(0.1);
        ZoomButton.Click += (_, _) => ChangeZoom(0, reset: true);
        ThemeButton.Click += (_, _) => ToggleTheme();
        InspectorOutlineButton.Click += (_, _) => { _inspectorTab = "Outline"; BuildInspector(); };
        InspectorLinksButton.Click += (_, _) => { _inspectorTab = "Links"; BuildInspector(); };
        InspectorInfoButton.Click += (_, _) => { _inspectorTab = "Info"; BuildInspector(); };
        InspectorCloseButton.Click += (_, _) => HideInspector();
        NotesList.AddHandler(PointerPressedEvent, OnNotesPointerPressed, RoutingStrategies.Tunnel);
    }

    private void NameShellControls()
    {
        Ui.Name(ClearFilterButton, "Clear filter");
        Ui.Name(AddFolderButton, "New folder");
        Ui.Name(TrashButton, "Open trash");
        Ui.Name(TemplatesButton, "Open templates");
        Ui.Name(SettingsButton, "Open settings");
        Ui.Name(UndoButton, "Undo", "Ctrl+Z");
        Ui.Name(RedoButton, "Redo", "Ctrl+Y");
        Ui.Name(ChartButton, "Add chart");
        Ui.Name(GraphButton, "Add function graph");
        Ui.Name(ImageButton, "Add image");
        Ui.Name(TextBoxButton, "Add text box");
        Ui.Name(InkButton, "Ink and shapes");
        Ui.Name(OutlineButton, "Show outline");
        Ui.Name(BacklinksButton, "Show links");
        Ui.Name(VersionsButton, "Show version history");
        Ui.Name(ExportButton, "Export note");
        Ui.Name(ZoomOutButton, "Zoom out", "Ctrl+minus");
        Ui.Name(ZoomButton, "Reset zoom", "Ctrl+0");
        Ui.Name(ZoomInButton, "Zoom in", "Ctrl+plus");
        Ui.Name(ThemeButton, "Toggle light and dark theme");
        Ui.Name(InspectorCloseButton, "Close inspector");
        Ui.Name(InspectorOutlineButton, "Inspector outline");
        Ui.Name(InspectorLinksButton, "Inspector links");
        Ui.Name(InspectorInfoButton, "Inspector information");
    }

    private void BuildMenu()
    {
        var menu = new MenuFlyout();
        void Add(string header, Action action, KeyGesture? gesture = null)
        {
            var item = new MenuItem { Header = header };
            if (gesture is not null) item.InputGesture = gesture;
            item.Click += (_, _) => action();
            menu.Items.Add(item);
        }
        void Separator() => menu.Items.Add(new Separator());

        Add("New note", NewNote, new KeyGesture(Key.N, KeyModifiers.Control));
        Add("Open .inkdown or Markdown file…", async () => await PickAndOpenFile(),
            new KeyGesture(Key.O, KeyModifiers.Control));
        Add("Import notes…", async () => await ImportNotes(),
            new KeyGesture(Key.O, KeyModifiers.Control | KeyModifiers.Shift));
        Add("New daily note", () => _workspace.CreateDailyNote());
        Add("New folder…", CreateFolder);
        Add("Add paragraph", () => _page.AddParagraph());
        Separator();
        Add("Save", () => _workspace.SaveActive(), new KeyGesture(Key.S, KeyModifiers.Control));
        Add("Save all notes", () => _workspace.SaveAll());
        Separator();
        Add("Search vault…", OpenVaultSearch, new KeyGesture(Key.F, KeyModifiers.Control | KeyModifiers.Shift));
        Separator();
        Add("Select all ink", () => { _page.SelectAllInk(); StatusText.Text = "Ink selected."; },
            new KeyGesture(Key.A, KeyModifiers.Control));
        Add("Group ink selection", () => { _page.GroupSelectedInk(); StatusText.Text = "Ink grouped."; },
            new KeyGesture(Key.G, KeyModifiers.Control | KeyModifiers.Alt));
        Add("Ungroup ink selection", () => { _page.UngroupSelectedInk(); StatusText.Text = "Ink ungrouped."; },
            new KeyGesture(Key.G, KeyModifiers.Control | KeyModifiers.Alt | KeyModifiers.Shift));
        Add("Delete selected ink", () => _page.DeleteSelectedInk());
        Separator();
        Add("Export Markdown…", async () => await ExportMarkdown(),
            new KeyGesture(Key.E, KeyModifiers.Control | KeyModifiers.Shift));
        Add("Version history…", OpenVersionHistory);
        Add("Trash…", OpenTrash, new KeyGesture(Key.T, KeyModifiers.Control | KeyModifiers.Alt));
        Add("Templates…", OpenTemplates);
        Add("Note graph…", OpenNoteGraph, new KeyGesture(Key.G, KeyModifiers.Control));
        Separator();
        Add("Settings…", OpenSettings);
        Add("About Inkdown", ShowAbout);
        MenuButton.Flyout = menu;
    }

    private Flyout BuildInkFlyout()
    {
        var panel = new StackPanel { Spacing = 8, Width = 246 };
        panel.Children.Add(Ui.Label("INK & SHAPES"));
        var tools = new WrapPanel { Orientation = Orientation.Horizontal };
        void ToolButton(string label, DrawingTool tool)
        {
            var button = Ui.Button(label, () =>
            {
                _page.InkTool = tool;
                _page.InkFilled = false;
                InkButton.Classes.Add("active");
                StatusText.Text = $"{label} — draw on the page";
            });
            button.Margin = new Thickness(0, 0, 4, 4);
            button.Padding = new Thickness(8, 4);
            tools.Children.Add(button);
        }
        ToolButton("Pen", DrawingTool.Pen);
        ToolButton("Highlighter", DrawingTool.Highlighter);
        ToolButton("Line", DrawingTool.Line);
        ToolButton("Arrow", DrawingTool.Arrow);
        ToolButton("Rectangle", DrawingTool.Rectangle);
        ToolButton("Ellipse", DrawingTool.Ellipse);
        ToolButton("Diamond", DrawingTool.Diamond);
        ToolButton("Eraser", InkToolExtensions.EraserCompat);
        ToolButton("Lasso", InkToolExtensions.LassoTool);
        panel.Children.Add(tools);
        panel.Children.Add(new TextBlock
        {
            Text = "Lasso selects ink. Drag the selection to move it; Ctrl+G groups, Ctrl+Shift+G ungroups, and Delete removes it.",
            FontSize = 10.5,
            TextWrapping = TextWrapping.Wrap,
            Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
        });

        var colors = new WrapPanel();
        var activeSwatch = new Border();
        void Swatch(string hex)
        {
            var swatch = new Border
            {
                Width = 22, Height = 22, CornerRadius = new CornerRadius(11),
                Background = new SolidColorBrush(Color.Parse(hex)),
                BorderBrush = new SolidColorBrush(Color.Parse("#B9B3A6")),
                BorderThickness = new Thickness(1),
                Margin = new Thickness(0, 0, 5, 5),
                Cursor = new Cursor(StandardCursorType.Hand),
            };
            swatch.PointerPressed += (_, _) =>
            {
                _page.InkColor = hex;
                activeSwatch.BorderBrush = new SolidColorBrush(Color.Parse(hex));
            };
            colors.Children.Add(swatch);
        }
        foreach (var color in new[] { "#25221C", "#2F6B4F", "#A3543F", "#3D6B8C", "#7D5A6B", "#B0894A", "#F2D14E" })
            Swatch(color);
        panel.Children.Add(Ui.Label("Colour", muted: true));
        panel.Children.Add(colors);

        var width = new Slider { Minimum = 0.8, Maximum = 8, Value = 2, Width = 220 };
        var widthLabel = Ui.Label("2.0 pt", muted: true);
        width.PropertyChanged += (_, args) =>
        {
            if (args.Property != Slider.ValueProperty) return;
            _page.InkWidth = width.Value;
            widthLabel.Text = $"{width.Value:0.0} pt";
        };
        panel.Children.Add(new Grid
        {
            ColumnDefinitions = new ColumnDefinitions("*,Auto"),
            Children = { width, widthLabel },
        });
        panel.Children.Add(Ui.Button("Stop drawing", () =>
        {
            _page.InkTool = null;
            InkButton.Classes.Remove("active");
            StatusText.Text = "Selection mode";
        }));
        return new Flyout { Content = panel, Placement = PlacementMode.BottomEdgeAlignedLeft };
    }

    private Flyout BuildExportFlyout()
    {
        var panel = new StackPanel { Spacing = 5, Width = 210 };
        panel.Children.Add(Ui.Label("EXPORT"));
        panel.Children.Add(Ui.Button("Markdown (.md)", async () => await ExportMarkdown()));
        panel.Children.Add(Ui.Button("HTML (offline, script-free)", async () => await ExportHtml()));
        panel.Children.Add(Ui.Button("PDF (.pdf)", async () => await ExportPdf()));
        panel.Children.Add(Ui.Button("Page image (PNG)", async () => await ExportPageImage()));
        return new Flyout { Content = panel, Placement = PlacementMode.BottomEdgeAlignedRight };
    }

    // MARK: - Sidebar

    private void SetFilter(string filter, string value)
    {
        _workspace.Filter = filter;
        _workspace.FilterValue = value;
        RefreshFilterChips();
        RefreshNotes();
    }

    private void RefreshAll()
    {
        RefreshFilterChips();
        RefreshNotes();
        RefreshFolders();
        RefreshTags();
        RebuildTabs();
        UpdateChrome();
        if (_inspectorVisible) BuildInspector();
    }

    private void RefreshNotes()
    {
        IEnumerable<NoteSummary> source = _workspace.Summaries;
        if (_workspace.Filter == "Favorites") source = source.Where(note => note.Favorite);
        else if (_workspace.Filter == "Pinned") source = source.Where(note => note.Pinned);
        else if (_workspace.Filter == "Folder")
        {
            source = _workspace.FilterValue.Length == 0
                ? source.Where(note => note.Folder.Length == 0)
                : source.Where(note => note.Folder == _workspace.FilterValue
                    || note.Folder.StartsWith(_workspace.FilterValue + "/", StringComparison.OrdinalIgnoreCase));
        }
        else if (_workspace.Filter == "Tag")
        {
            source = source.Where(note => note.Tags.Contains(_workspace.FilterValue, StringComparer.OrdinalIgnoreCase));
        }
        if (_query.Length > 0)
        {
            source = source.Where(note => note.Title.Contains(_query, StringComparison.CurrentCultureIgnoreCase)
                || note.Corpus.Contains(_query, StringComparison.CurrentCultureIgnoreCase));
        }
        var ordered = source.OrderByDescending(note => note.Pinned)
            .ThenByDescending(note => note.UpdatedAt)
            .ToList();
        // Switching tabs only changes which row is selected. Rebuilding the
        // list for that (clear + refill) destroys the row that has keyboard
        // focus, so arrow-key navigation would stop after one step; it also
        // re-enters the list's own selection transaction. Rebuild only when
        // the rows themselves changed.
        var signature = string.Join("\u0001", ordered.Select(note =>
            $"{note.Id}|{note.Title}|{note.Snippet}|{note.Folder}|{note.Favorite}|{note.Pinned}|{note.WordCount}"));
        if (signature == _sidebarSignature)
        {
            _syncing = true;
            var current = _workspace.ActiveTab?.Document.Id;
            NotesList.SelectedItem = current is null ? null : _notes.FirstOrDefault(note => note.Id == current);
            _syncing = false;
            return;
        }
        _sidebarSignature = signature;
        _syncing = true;
        _notes.Clear();
        foreach (var note in ordered)
            _notes.Add(new SidebarNote(note, App.Settings.ShowWordCount));
        var active = _workspace.ActiveTab?.Document.Id;
        NotesList.SelectedItem = active is null ? null : _notes.FirstOrDefault(note => note.Id == active);
        _syncing = false;
        NoteCountText.Text = $"{_notes.Count} shown · {_workspace.Summaries.Count} total";
    }

    private void RefreshFilterChips()
    {
        AllFilterButton.Classes.Set("active", _workspace.Filter == "All");
        FavoritesFilterButton.Classes.Set("active", _workspace.Filter == "Favorites");
        PinnedFilterButton.Classes.Set("active", _workspace.Filter == "Pinned");
        var filtered = _workspace.Filter is not ("All" or "Favorites" or "Pinned");
        ClearFilterButton.IsVisible = filtered;
        ClearFilterButton.Content = _workspace.Filter switch
        {
            "Folder" => $"Folder: {(_workspace.FilterValue.Length == 0 ? "Root" : _workspace.FilterValue)}  ×",
            "Tag" => $"#{_workspace.FilterValue}  ×",
            _ => "×",
        };
    }

    private void RefreshFolders()
    {
        FoldersPanel.Children.Clear();
        var rootButton = FolderButton("All notes", "", -1);
        FoldersPanel.Children.Add(rootButton);
        foreach (var folder in _workspace.Folders)
        {
            var depth = folder.Count(character => character == '/');
            FoldersPanel.Children.Add(FolderButton(
                (depth > 0 ? new string(' ', depth * 2) : "") + Path.GetFileName(folder),
                folder, depth));
        }
    }

    private Button FolderButton(string label, string path, int depth)
    {
        var button = new Button
        {
            Content = label,
            Classes = { "sidebar" },
            FontSize = 11.5,
            Padding = new Thickness(8 + Math.Max(0, depth) * 8, 4),
        };
        if (_workspace.Filter == "Folder" && _workspace.FilterValue == path)
            button.Classes.Add("active");
        button.Click += (_, _) => SetFilter("Folder", path);
        var menu = new ContextMenu();
        if (path.Length > 0)
        {
            var rename = new MenuItem { Header = "Rename folder…" };
            rename.Click += async (_, _) =>
            {
                var name = await Prompt("Rename folder", "Folder name", Path.GetFileName(path));
                if (name is not null) _workspace.RenameFolder(path, name);
            };
            var remove = new MenuItem { Header = "Remove empty folder" };
            remove.Click += async (_, _) =>
            {
                if (await Confirm("Remove folder", $"Remove “{path}” if it is empty?"))
                    _workspace.RemoveFolder(path);
            };
            menu.Items.Add(rename);
            menu.Items.Add(remove);
        }
        else
        {
            var add = new MenuItem { Header = "New folder…" };
            add.Click += (_, _) => CreateFolder();
            menu.Items.Add(add);
        }
        button.ContextMenu = menu;
        return button;
    }

    private void RefreshTags()
    {
        TagsPanel.Children.Clear();
        foreach (var tag in _workspace.Tags)
        {
            var button = new Button
            {
                Content = "#" + tag,
                Classes = { "chip" },
                FontSize = 10,
                Margin = new Thickness(0, 0, 3, 3),
            };
            if (_workspace.Filter == "Tag" && _workspace.FilterValue == tag)
                button.Classes.Add("active");
            button.Click += (_, _) => SetFilter("Tag", tag);
            TagsPanel.Children.Add(button);
        }
        if (_workspace.Tags.Count == 0)
        {
            TagsPanel.Children.Add(new TextBlock
            {
                Text = "No tags yet — add #tag in a note",
                FontSize = 10.5,
                Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
                TextWrapping = TextWrapping.Wrap,
            });
        }
    }

    private void OnNoteSelected(object? sender, SelectionChangedEventArgs e)
    {
        if (_syncing) return;
        if (NotesList.SelectedItem is not SidebarNote row) return;
        // A tab change rebuilds this list. Doing that synchronously from inside
        // the list's own selection transaction (which is where an arrow-key
        // move raises SelectionChanged) invalidates the items the control is
        // still iterating and throws. Let the control finish first.
        Dispatcher.UIThread.Post(() => _workspace.SelectNote(row.Summary));
    }

    private void OnNotesPointerPressed(object? sender, PointerPressedEventArgs e)
    {
        _pointerPosition = e.GetPosition(NotesList);
        var point = e.GetCurrentPoint(NotesList);
        if (!point.Properties.IsRightButtonPressed) return;
        NoteSummary? summary = null;
        foreach (var child in NotesList.GetVisualDescendants())
        {
            if (child is Control { DataContext: SidebarNote candidate } control
                && control.Bounds.Contains(e.GetPosition(control)))
            {
                summary = candidate.Summary;
                break;
            }
        }
        summary ??= (NotesList.SelectedItem as SidebarNote)?.Summary;
        if (summary is null) return;
        ShowNoteMenu(summary);
        e.Handled = true;
    }

    private void ShowNoteMenu(NoteSummary summary)
    {
        var menu = new ContextMenu();
        MenuItem Item(string header, Action action)
        {
            var item = new MenuItem { Header = header };
            item.Click += (_, _) => action();
            menu.Items.Add(item);
            return item;
        }
        Item("Rename…", async () =>
        {
            var name = await Prompt("Rename note", "Note title", summary.Title);
            if (name is not null) _workspace.RenameNote(summary, name);
        });
        Item("Duplicate", () => _workspace.DuplicateNote(summary));
        Item(summary.Favorite ? "Remove from favourites" : "Add to favourites", () => _workspace.ToggleFavorite(summary));
        Item(summary.Pinned ? "Unpin" : "Pin to top", () => _workspace.TogglePin(summary));
        var move = new MenuItem { Header = "Move to folder" };
        var root = new MenuItem { Header = "Top level" };
        root.Click += (_, _) => MoveNote(summary, "");
        move.Items.Add(root);
        foreach (var folder in _workspace.Folders)
        {
            var target = new MenuItem { Header = folder };
            target.Click += (_, _) => MoveNote(summary, folder);
            move.Items.Add(target);
        }
        menu.Items.Add(move);
        Item("Save as template…", async () =>
        {
            var name = await Prompt("Save template", "Template name", summary.Title);
            if (name is null) return;
            var entry = _workspace.Library.FirstOrDefault(item => item.Document.Id == summary.Id);
            if (entry is null) return;
            try
            {
                _workspace.Repository.SaveTemplate(entry.Document, name);
                _workspace.RefreshTemplates();
                StatusText.Text = $"Saved template “{name}”.";
            }
            catch (Exception error)
            {
                Ui.ShowMessage(this, "Template", error.Message);
            }
        });
        menu.Items.Add(new Separator());
        Item("Move to trash", async () =>
        {
            if (!App.Settings.ConfirmDelete
                || await Confirm("Move to trash", $"Move “{summary.Title}” to the trash?"))
                _workspace.DeleteNote(summary);
        });
        menu.Open(NotesList);
    }

    private void MoveNote(NoteSummary summary, string folder)
    {
        var entry = _workspace.Library.FirstOrDefault(item => item.Document.Id == summary.Id);
        if (entry is null) return;
        Directory.CreateDirectory(_workspace.Repository.FolderURLFor(folder));
        entry.Folder = folder;
        entry.Path = _workspace.Repository.Save(entry.Document, entry.Path, folder);
        var tab = _workspace.Tabs.FirstOrDefault(item => item.Entry == entry);
        if (tab is not null) tab.Entry.Folder = folder;
        _workspace.RebuildFolders();
        _workspace.RebuildSummaries();
        StatusText.Text = $"Moved to {folder}.";
        RefreshAll();
    }

    // MARK: - Tabs

    private void RebuildTabs()
    {
        TabsPanel.Children.Clear();
        foreach (var tab in _workspace.Tabs)
        {
            var active = ReferenceEquals(tab, _workspace.ActiveTab);
            var border = new Border
            {
                Background = active
                    ? new SolidColorBrush(Color.Parse(App.IsDark ? "#26332A" : "#E7F0EA"))
                    : Brushes.Transparent,
                CornerRadius = new CornerRadius(6),
                Padding = new Thickness(9, 4, 4, 4),
                MaxWidth = 210,
                Cursor = new Cursor(StandardCursorType.Hand),
            };
            var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 5 };
            var title = new TextBlock
            {
                Text = (tab.IsDirty ? "• " : "") + tab.Document.Title,
                FontSize = 11.5,
                MaxWidth = 160,
                TextTrimming = TextTrimming.CharacterEllipsis,
                VerticalAlignment = VerticalAlignment.Center,
                Foreground = active
                    ? new SolidColorBrush(Color.Parse(App.IsDark ? "#A7E0BD" : "#235C40"))
                    : new SolidColorBrush(Color.Parse(App.IsDark ? "#A8A399" : "#5C564B")),
            };
            row.Children.Add(title);
            var close = new Button
            {
                Content = "×",
                FontSize = 13,
                Padding = new Thickness(3, 0),
                Background = Brushes.Transparent,
                BorderThickness = new Thickness(0),
                Foreground = new SolidColorBrush(Color.Parse(App.IsDark ? "#A8A399" : "#7A746A")),
            };
            close.Click += (_, _) => _workspace.CloseTab(tab);
            Ui.Name(close, $"Close {tab.Document.Title}");
            row.Children.Add(close);
            border.Child = row;
            Ui.Name(border, $"Note tab: {tab.Document.Title}",
                active ? "Active tab" : "Activate this tab");
            border.PointerPressed += (_, e) =>
            {
                if (e.GetCurrentPoint(border).Properties.IsLeftButtonPressed) _workspace.SelectTab(tab);
            };
            TabsPanel.Children.Add(border);
        }
        var add = new Button { Content = "+", Classes = { "tool" }, Padding = new Thickness(7, 0), FontSize = 15 };
        add.Click += (_, _) => NewNote();
        ToolTip.SetTip(add, "New note");
        TabsPanel.Children.Add(add);
        Ui.ScaleFonts(TabsPanel, App.InterfaceScale);
    }

    // MARK: - Chrome

    private void UpdateChrome()
    {
        var document = _workspace.ActiveTab?.Document;
        UpdateToolbarTitle();
        SaveStateText.Text = _workspace.SaveStateText;
        SaveStateText.Foreground = new SolidColorBrush(Color.Parse(
            _workspace.SaveState == SaveState.Error ? "#A34433"
            : _workspace.SaveState == SaveState.Editing ? "#8A6A27"
            : App.IsDark ? "#7DCE9F" : "#2F6B4F"));
        WordCountText.Text = document is null ? "" : $"{document.WordCount} words";
        StatusText.Text = _workspace.Status;
        VaultStatusText.Text = _workspace.VaultPath;
        ZoomText.Text = $"{Math.Round(_page.Zoom * 100)}%";
        ZoomButton.Content = $"{Math.Round(_page.Zoom * 100)}%";
        UndoButton.IsEnabled = _workspace.ActiveTab?.UndoStack.Count > 0;
        RedoButton.IsEnabled = _workspace.ActiveTab?.RedoStack.Count > 0;
        NoteCountText.Text = $"{_workspace.Summaries.Count} notes";
    }

    private void UpdateToolbarTitle()
    {
        ToolbarTitle.Text = _workspace.ActiveTab?.Document.Title ?? "No note open";
        Title = _workspace.ActiveTab is null ? "Inkdown" : $"{_workspace.ActiveTab.Document.Title} — Inkdown";
    }

    private void OnWorkspacePropertyChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName is nameof(Workspace.SaveState) or nameof(Workspace.Status)
            or nameof(Workspace.ActiveTitle))
        {
            UpdateChrome();
        }
    }

    // MARK: - Inspector

    private void ShowInspector(string tab)
    {
        _inspectorTab = tab;
        _inspectorVisible = true;
        InspectorPanel.IsVisible = true;
        Shell.ColumnDefinitions[2].Width = new GridLength(320);
        BuildInspector();
    }

    private void HideInspector()
    {
        _inspectorVisible = false;
        InspectorPanel.IsVisible = false;
        Shell.ColumnDefinitions[2].Width = new GridLength(0);
    }

    private void BuildInspector()
    {
        InspectorContent.Children.Clear();
        foreach (var button in new[] { InspectorOutlineButton, InspectorLinksButton, InspectorInfoButton })
            button.Classes.Remove("active");
        var active = _inspectorTab switch
        {
            "Links" => InspectorLinksButton,
            "Info" => InspectorInfoButton,
            _ => InspectorOutlineButton,
        };
        active.Classes.Add("active");
        if (_workspace.ActiveTab is not { } tab)
        {
            InspectorContent.Children.Add(Ui.Label("Open a note to see its structure.", muted: true));
            return;
        }
        switch (_inspectorTab)
        {
            case "Links":
                BuildLinks(tab);
                break;
            case "Info":
                BuildInfo(tab);
                break;
            default:
                BuildOutline(tab);
                break;
        }
    }

    private void BuildOutline(NoteTab tab)
    {
        var outline = NoteSearch.Outline(tab.Document);
        if (outline.Count == 0)
        {
            InspectorContent.Children.Add(Ui.Label("No headings yet. Start a line with # to add one.", muted: true));
            return;
        }
        foreach (var entry in outline)
        {
            var button = new Button
            {
                Content = entry.Title,
                Classes = { "sidebar" },
                FontSize = 12,
                Padding = new Thickness(8 + (entry.Level - 1) * 9, 4),
                HorizontalContentAlignment = HorizontalAlignment.Left,
            };
            button.Click += (_, _) => _page.ScrollToItem(entry.ItemId);
            InspectorContent.Children.Add(button);
        }
    }

    private void BuildLinks(NoteTab tab)
    {
        var report = _workspace.BacklinksForActive();
        void Section(string title, List<BacklinkEntry> entries, string empty)
        {
            InspectorContent.Children.Add(new TextBlock
            {
                Text = title.ToUpperInvariant(),
                FontSize = 10,
                FontWeight = FontWeight.SemiBold,
                Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
                Margin = new Thickness(0, 6, 0, 1),
            });
            if (entries.Count == 0)
            {
                InspectorContent.Children.Add(new TextBlock
                {
                    Text = empty, FontSize = 11, TextWrapping = TextWrapping.Wrap,
                    Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
                });
                return;
            }
            foreach (var entry in entries.GroupBy(item => item.NoteId).Select(group => group.First()))
            {
                var button = new Button
                {
                    Classes = { "sidebar" },
                    FontSize = 11.5,
                    HorizontalContentAlignment = HorizontalAlignment.Left,
                };
                var stack = new StackPanel { Spacing = 1 };
                stack.Children.Add(new TextBlock { Text = entry.NoteTitle, FontWeight = FontWeight.SemiBold, FontSize = 11.5 });
                stack.Children.Add(new TextBlock
                {
                    Text = entry.Snippet,
                    FontSize = 10.5,
                    TextWrapping = TextWrapping.Wrap,
                    MaxLines = 2,
                    Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
                });
                button.Content = stack;
                button.Click += (_, _) => _workspace.OpenNote(entry.NoteId, null, entry.Fragment);
                InspectorContent.Children.Add(button);
            }
        }
        Section("Linked mentions", report.Linked, "No notes link here yet.");
        Section("Unlinked mentions", report.Unlinked, "No unlinked mentions.");
        Section("Unresolved links", report.Unresolved, "Every link resolves.");
    }

    private void BuildInfo(NoteTab tab)
    {
        var document = tab.Document;
        InspectorContent.Children.Add(Ui.Label("NOTE", muted: true));
        InfoPair("Title", document.Title);
        InfoPair("Folder", tab.Folder.Length == 0 ? "Top level" : tab.Folder);
        InfoPair("Words", document.WordCount.ToString());
        InfoPair("Tags", document.Tags.Count == 0 ? "None" : string.Join(" ", document.Tags.Select(tag => "#" + tag)));
        InfoPair("File", Path.GetFileName(tab.Path ?? "Not saved yet"));
        InfoPair("Updated", document.UpdatedAt.ToLocalTime().ToString("d MMM yyyy, HH:mm"));
        InspectorContent.Children.Add(new Separator { Margin = new Thickness(0, 8) });
        if (_page.SelectedItem is { } item)
        {
            InspectorContent.Children.Add(Ui.Label("SELECTED OBJECT", muted: true));
            InfoPair("Type", item.Chart is not null ? "Chart" : item.Graph is not null ? "Graph"
                : item.Image is not null ? "Image" : item.TextBox is not null ? "Text box"
                : item.Paragraph is not null ? "Paragraph" : "Ink");
            if (item.Paragraph is not null)
            {
                var size = new TextBox { Text = item.Paragraph.FontSize.ToString("0.#"), Width = 70 };
                size.LostFocus += (_, _) =>
                {
                    if (!double.TryParse(size.Text, out var value)) return;
                    _workspace.PushUndo();
                    item.Paragraph.FontSize = Math.Clamp(value, 9, 48);
                    _workspace.MarkDirty();
                    _page.RefreshDocument();
                };
                InspectorContent.Children.Add(Ui.FormRow("Font size", size));
            }
            if (item.Chart is not null) InfoPair("Chart", item.Chart.Kind.DisplayName());
            if (item.Graph is not null) InfoPair("Graph", item.Graph.Title);
            if (item.Image is not null) InfoPair("File", item.Image.FileName);
            InspectorContent.Children.Add(new TextBlock
            {
                Text = $"x {item.X:0.#}  ·  y {item.Y:0.#}  ·  {item.Width:0.#} × {item.Height:0.#}",
                FontSize = 10.5,
                Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
            });
            var actions = new WrapPanel { Margin = new Thickness(0, 4) };
            void Action(string label, Action run)
            {
                var button = Ui.Button(label, run);
                button.Margin = new Thickness(0, 0, 5, 5);
                actions.Children.Add(button);
            }
            Action(item.IsLocked ? "Unlock" : "Lock", () => _page.ToggleLockSelected());
            Action("Send back", () => MoveSelectedLayer(-1));
            Action("Bring front", () => MoveSelectedLayer(1));
            Action("Delete", () => _page.DeleteSelected());
            InspectorContent.Children.Add(actions);
        }
        else
        {
            InspectorContent.Children.Add(Ui.Label("Click an object on the page to edit its properties.", muted: true));
        }
        InspectorContent.Children.Add(new Separator { Margin = new Thickness(0, 8) });
        InspectorContent.Children.Add(Ui.Button("Version history…", OpenVersionHistory));
        InspectorContent.Children.Add(Ui.Button("Save as template…", async () =>
        {
            var name = await Prompt("Save template", "Template name", document.Title);
            if (name is not null) _workspace.SaveAsTemplate(name);
        }));
    }

    private void MoveSelectedLayer(int delta)
    {
        if (_page.SelectedItem is not { } item) return;
        _workspace.PushUndo();
        item.Layer = Math.Clamp((item.Layer ?? 0) + delta, -20, 80);
        _workspace.MarkDirty();
        _page.RefreshDocument();
    }

    private void InfoPair(string label, string value)
    {
        var panel = new StackPanel { Spacing = 1 };
        panel.Children.Add(new TextBlock
        {
            Text = label, FontSize = 10, Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
        });
        panel.Children.Add(new TextBlock { Text = value, FontSize = 11.5, TextWrapping = TextWrapping.Wrap });
        InspectorContent.Children.Add(panel);
    }

    private void OnSelectionChanged(CanvasItem? item)
    {
        if (_inspectorVisible && _inspectorTab == "Info") BuildInspector();
    }

    // MARK: - Commands

    private void NewNote()
    {
        _workspace.CreateNote();
        RefreshAll();
    }

    private void ChangeZoom(double delta, bool reset = false)
    {
        var target = reset ? 1.0 : _page.Zoom + delta;
        _page.SetZoom(target);
        App.Settings.Zoom = _page.Zoom;
        UpdateChrome();
    }

    private void ToggleTheme()
    {
        App.Settings.Theme = App.IsDark ? "Light" : "Dark";
        App.ApplyTheme(App.Settings.Theme);
        SettingsStore.Save(App.Settings);
        Dispatcher.UIThread.Post(() =>
        {
            _page.RefreshTheme(App.IsDark);
            ApplyAppearance();
            RebuildTabs();
            UpdateChrome();
        });
    }

    private void ApplyAppearance()
    {
        var scale = App.InterfaceScale;
        FontSize = 13 * scale;
        Shell.ColumnDefinitions[0].Width = new GridLength(280 * scale);
        if (_inspectorVisible)
            Shell.ColumnDefinitions[2].Width = new GridLength(320 * scale);
        foreach (var chrome in new Control[]
                 {
                     Sidebar, TopToolbar, TabStrip, InspectorPanel, StatusBar,
                 })
            Ui.ScaleFonts(chrome, scale);
        Dispatcher.UIThread.Post(() =>
        {
            Ui.ScaleFonts(Sidebar, scale);
            Ui.ScaleFonts(TabStrip, scale);
        }, DispatcherPriority.Background);
    }

    private async Task ImportImage()
    {
        var files = await StorageProvider.OpenFilePickerAsync(new FilePickerOpenOptions
        {
            Title = "Import an image",
            AllowMultiple = false,
            FileTypeFilter = new[]
            {
                new FilePickerFileType("Images")
                {
                    Patterns = new[] { "*.png", "*.jpg", "*.jpeg", "*.gif", "*.webp", "*.bmp", "*.svg" },
                },
            },
        });
        if (files.Count == 0) return;
        var path = files[0].TryGetLocalPath();
        if (path is null) return;
        var name = _workspace.ImportImage(path);
        if (name is null) return;
        _page.AddImage(name);
    }

    private async Task ExportMarkdown()
    {
        if (_workspace.ActiveTab is not { } tab) return;
        string? path;
        if (ExportPathOverride is not null)
        {
            path = ExportPathOverride();
            if (path is null) return;
        }
        else
        {
            var file = await StorageProvider.SaveFilePickerAsync(new FilePickerSaveOptions
            {
                Title = "Export Markdown",
                SuggestedFileName = NotesRepository.SanitizedFilename(tab.Document.Title) + ".md",
                FileTypeChoices = new[] { new FilePickerFileType("Markdown") { Patterns = new[] { "*.md" } } },
            });
            if (file is null) return;
            path = file.Path.LocalPath;
        }
        await File.WriteAllTextAsync(path, DocumentExport.Markdown(tab.Document));
        StatusText.Text = $"Exported {Path.GetFileName(path)}.";
    }

    private async Task ExportHtml()
    {
        if (_workspace.ActiveTab is not { } tab) return;
        var file = await StorageProvider.SaveFilePickerAsync(new FilePickerSaveOptions
        {
            Title = "Export HTML",
            SuggestedFileName = NotesRepository.SanitizedFilename(tab.Document.Title) + ".html",
            FileTypeChoices = new[] { new FilePickerFileType("HTML") { Patterns = new[] { "*.html" } } },
        });
        if (file is null) return;
        var images = new Dictionary<string, byte[]>(StringComparer.OrdinalIgnoreCase);
        foreach (var image in tab.Document.ImageItems)
        {
            var name = image.Image!.FileName;
            var path = _workspace.ImagePath(name);
            if (path is null || !File.Exists(path)) continue;
            try
            {
                var bytes = await File.ReadAllBytesAsync(path);
                images[name] = bytes;
                images[Path.GetFileNameWithoutExtension(name)] = bytes;
            }
            catch
            {
            }
        }
        var visuals = _page.RenderVisuals();
        var html = DocumentExport.Html(tab.Document, images: images, visuals: visuals);
        await File.WriteAllTextAsync(file.Path.LocalPath, html);
        StatusText.Text = $"Exported {Path.GetFileName(file.Path.LocalPath)} (offline, script-free).";
    }

    private async Task ExportPdf()
    {
        if (_workspace.ActiveTab is not { } tab) return;
        var file = await StorageProvider.SaveFilePickerAsync(new FilePickerSaveOptions
        {
            Title = "Export PDF",
            SuggestedFileName = NotesRepository.SanitizedFilename(tab.Document.Title) + ".pdf",
            FileTypeChoices = new[] { new FilePickerFileType("PDF") { Patterns = new[] { "*.pdf" } } },
        });
        if (file is null) return;
        var png = _page.RenderPagePng();
        if (png is null)
        {
            Ui.ShowMessage(this, "Export PDF", "The page has not been laid out yet. Try again once the note is visible.");
            return;
        }
        try
        {
            PdfExport.Write(png, tab.Document.ResolvedPageSize, file.Path.LocalPath,
                _page.RenderTextRuns());
            StatusText.Text = $"Exported {Path.GetFileName(file.Path.LocalPath)} with selectable text.";
        }
        catch (Exception error)
        {
            Ui.ShowMessage(this, "Export PDF", error.Message);
        }
    }

    private async Task ExportPageImage()
    {
        if (_workspace.ActiveTab is null) return;
        var file = await StorageProvider.SaveFilePickerAsync(new FilePickerSaveOptions
        {
            Title = "Export page image",
            SuggestedFileName = NotesRepository.SanitizedFilename(_workspace.ActiveTab.Document.Title) + ".png",
            FileTypeChoices = new[] { new FilePickerFileType("PNG image") { Patterns = new[] { "*.png" } } },
        });
        if (file is null) return;
        var bitmap = new Avalonia.Media.Imaging.RenderTargetBitmap(new PixelSize(
            Math.Max(1, (int)_page.Bounds.Width), Math.Max(1, (int)_page.Bounds.Height)));
        bitmap.Render(_page);
        bitmap.Save(file.Path.LocalPath);
        StatusText.Text = $"Exported {Path.GetFileName(file.Path.LocalPath)}.";
    }

    private void OpenVaultSearch()
    {
        var window = new VaultSearchWindow(_workspace);
        window.ShowDialog(this);
    }

    private void OpenVersionHistory()
    {
        if (_workspace.ActiveTab is null) return;
        var window = new VersionHistoryWindow(_workspace);
        window.ShowDialog(this);
    }

    private void OpenTrash()
    {
        new TrashWindow(_workspace).ShowDialog(this);
    }

    private void OpenTemplates()
    {
        new TemplatesWindow(_workspace).ShowDialog(this);
    }

    private void OpenNoteGraph()
    {
        new NoteGraphWindow(_workspace).ShowDialog(this);
    }

    private void OpenSettings()
    {
        var previousFolder = App.Settings.NotesFolder;
        var window = new SettingsWindow(App.Settings);
        window.ShowDialog<bool?>(this).ContinueWith(result =>
        {
            if (result.Result != true) return;
            Dispatcher.UIThread.Post(() =>
            {
                App.ApplyTheme(App.Settings.Theme);
                _workspace.SetSaveDelay(App.Settings.AutosaveSeconds);
                var switched = !string.Equals(previousFolder, App.Settings.NotesFolder,
                    StringComparison.OrdinalIgnoreCase)
                    && _workspace.SwitchVaultInPlace(App.Settings.NotesFolder ?? "");
                _page.RefreshTheme(App.IsDark);
                _page.RefreshDocument();
                ApplyAppearance();
                RebuildTabs();
                RefreshAll();
                UpdateChrome();
                if (switched) _page.RefreshDocument();
            });
        }, TaskScheduler.Default);
    }

    /// <summary>Opens a file passed by Explorer, drag and drop, or the command line.</summary>
    public void OpenExternalFile(string path)
    {
        if (!_workspace.ImportFile(path)) return;
        _page.RefreshTheme(App.IsDark);
        _page.RefreshDocument();
        RefreshAll();
        UpdateChrome();
    }

    /// <summary>Imports one or more Markdown/Inkdown files into the vault, the
    /// macOS ⇧⌘O command. Ctrl+O already imports a single file through the same
    /// <see cref="Workspace.ImportFile"/> path, so this only adds the multi-file
    /// picker the menu chord needs.</summary>
    private async Task ImportNotes()
    {
        IReadOnlyList<string> paths;
        if (ImportPathOverride is not null)
        {
            paths = ImportPathOverride();
        }
        else
        {
            var files = await StorageProvider.OpenFilePickerAsync(new FilePickerOpenOptions
            {
                Title = "Import notes into the vault",
                AllowMultiple = true,
                FileTypeFilter = new[]
                {
                    new FilePickerFileType("Inkdown and Markdown")
                    {
                        Patterns = new[] { "*.inkdown", "*.md", "*.markdown", "*.txt" },
                    },
                },
            });
            paths = files.Select(file => file.TryGetLocalPath()).OfType<string>().ToList();
        }
        if (paths.Count == 0) return;
        foreach (var path in paths) _workspace.ImportFile(path);
        _page.RefreshTheme(App.IsDark);
        _page.RefreshDocument();
        RefreshAll();
        UpdateChrome();
    }

    private async Task PickAndOpenFile()
    {
        string? path;
        if (OpenPathOverride is not null)
        {
            path = OpenPathOverride();
        }
        else
        {
            var files = await StorageProvider.OpenFilePickerAsync(new FilePickerOpenOptions
            {
                Title = "Open an Inkdown note or Markdown file",
                AllowMultiple = false,
                FileTypeFilter = new[]
                {
                    new FilePickerFileType("Inkdown and Markdown")
                    {
                        Patterns = new[] { "*.inkdown", "*.md", "*.markdown", "*.txt" },
                    },
                },
            });
            if (files.Count == 0) return;
            path = files[0].TryGetLocalPath();
        }
        if (path is not null) OpenExternalFile(path);
    }

    private void OnDropFile(object? sender, DragEventArgs e)
    {
        var file = e.Data.GetFiles()?.FirstOrDefault();
        var path = file?.TryGetLocalPath();
        if (path is not null) OpenExternalFile(path);
        e.Handled = true;
    }

    private async void CreateFolder()
    {
        var name = await Prompt("New folder", "Folder name", "New folder");
        if (name is not null) _workspace.CreateFolder(name, _workspace.Filter == "Folder" ? _workspace.FilterValue : "");
    }

    private void ShowAbout()
    {
        Ui.ShowMessage(this, "Inkdown for Windows",
            "Inkdown 2.0 — a native Windows writing workspace for Markdown, mathematics, charts, graphs, and ink.\n\n"
            + "Your notes are readable .inkdown files. Vaults are interchangeable with the macOS app.\n\n"
            + "Built with C# and .NET 8.");
    }

    // MARK: - Keyboard and session

    private enum FocusScope
    {
        Text,
        List,
        Canvas,
        Other,
    }

    /// <summary>
    /// Which control owns the keyboard, in the terms the shortcut table cares
    /// about. macOS sends menu chords ahead of the focused control but leaves
    /// editing chords (undo, select all, caret arrows) to a text editor; that
    /// split is reproduced here instead of testing "is a text box focused".
    /// </summary>
    private FocusScope FocusedScope()
    {
        var focused = FocusManager?.GetFocusedElement();
        if (focused is TextBox) return FocusScope.Text;
        if (focused is Visual visual)
        {
            for (Visual? current = visual; current is not null; current = current.GetVisualParent())
            {
                if (current is ListBox or TreeView) return FocusScope.List;
                if (current is PageView) return FocusScope.Canvas;
            }
        }
        return FocusScope.Other;
    }

    private bool EditingText => FocusedScope() == FocusScope.Text;

    private void OnShortcutKeyDown(object? sender, KeyEventArgs e) => HandleShortcut(e);

    /// <summary>
    /// The single shortcut table for the window. It is installed as a tunnel
    /// handler so a focused text box, list, or canvas cannot consume a menu
    /// chord first. Chords that belong to text editing are deliberately handed
    /// back to the editor (return false), so typing, caret movement, and
    /// word-wise selection keep their native behaviour.
    /// </summary>
    internal bool HandleShortcut(KeyEventArgs e)
    {
        var scope = FocusedScope();
        var editing = scope == FocusScope.Text;
        var inList = scope == FocusScope.List;
        var ctrl = e.KeyModifiers.HasFlag(KeyModifiers.Control);
        var shift = e.KeyModifiers.HasFlag(KeyModifiers.Shift);
        var alt = e.KeyModifiers.HasFlag(KeyModifiers.Alt);

        // Option+Command chords: ink grouping and the trash.
        if (ctrl && alt)
        {
            if (e.Key == Key.G)
            {
                if (editing) return false;
                if (shift) _page.UngroupSelectedInk();
                else _page.GroupSelectedInk();
            }
            else if (e.Key == Key.T)
            {
                OpenTrash();
            }
            else
            {
                return false;
            }
            e.Handled = true;
            return true;
        }

        if (ctrl && shift)
        {
            if (e.Key is Key.Left or Key.Right or Key.Up or Key.Down)
            {
                if (editing || inList || _page.SelectedItem is null) return false;
                _page.ResizeSelected(
                    e.Key == Key.Left ? -8 : e.Key == Key.Right ? 8 : 0,
                    e.Key == Key.Up ? -8 : e.Key == Key.Down ? 8 : 0);
                e.Handled = true;
                return true;
            }
            switch (e.Key)
            {
                case Key.E: _ = ExportMarkdown(); break;
                case Key.D: DuplicateActiveNote(); break;
                case Key.F: OpenVaultSearch(); break;
                case Key.O: _ = ImportNotes(); break;
                case Key.G: _page.AddGraph(); break;
                case Key.Tab: _workspace.PreviousTab(); break;
                case Key.Z:
                    if (editing) return false;
                    _workspace.Redo();
                    _page.RefreshDocument();
                    break;
                default: return false;
            }
            e.Handled = true;
            return true;
        }

        if (ctrl)
        {
            switch (e.Key)
            {
                case Key.N: NewNote(); break;
                case Key.O: _ = PickAndOpenFile(); break;
                case Key.S: _workspace.SaveActive(); break;
                case Key.W:
                    if (_workspace.ActiveTab is { } tab) _workspace.CloseTab(tab);
                    break;
                case Key.G: OpenNoteGraph(); break;
                case Key.F:
                    // No in-note find on Windows, so the caret keeps Ctrl+F
                    // rather than having focus stolen by the sidebar filter.
                    if (editing) return false;
                    SearchBox.Focus();
                    SearchBox.SelectAll();
                    break;
                case Key.Tab: _workspace.NextTab(); break;
                case Key.Z:
                    if (editing) return false;
                    _workspace.Undo();
                    _page.RefreshDocument();
                    break;
                case Key.Y:
                    if (editing) return false;
                    _workspace.Redo();
                    _page.RefreshDocument();
                    break;
                case Key.A:
                    if (editing) return false;
                    _page.SelectAllInk();
                    break;
                case Key.Delete:
                    if (editing || inList || !DeleteSelection()) return false;
                    break;
                case Key.OemPlus or Key.Add: ChangeZoom(0.1); break;
                case Key.OemMinus or Key.Subtract: ChangeZoom(-0.1); break;
                case Key.D0 or Key.NumPad0: ChangeZoom(0, reset: true); break;
                default: return false;
            }
            e.Handled = true;
            return true;
        }

        if (alt && shift && (e.Key is Key.Left or Key.Right or Key.Up or Key.Down))
        {
            if (editing || inList || _page.SelectedItem is null) return false;
            _page.ResizeSelected(
                e.Key == Key.Left ? -8 : e.Key == Key.Right ? 8 : 0,
                e.Key == Key.Up ? -8 : e.Key == Key.Down ? 8 : 0);
            e.Handled = true;
            return true;
        }

        if (e.Key == Key.Escape)
        {
            _page.InkTool = null;
            _page.ClearInkSelection();
            InkButton.Classes.Remove("active");
            // Not handled: Escape still reaches a dialog or an editor that
            // wants it.
            return false;
        }

        if (e.Key is Key.Delete or Key.Back)
        {
            if (editing || inList || !DeleteSelection()) return false;
            e.Handled = true;
            return true;
        }

        if (e.Key is Key.Left or Key.Right or Key.Up or Key.Down)
        {
            // Caret movement and list navigation keep the arrows; only a
            // canvas selection turns them into a nudge.
            if (editing || inList) return false;
            if (_page.SelectedInkIds.Count == 0 && _page.SelectedItem is null) return false;
            var step = shift ? 10 : 2;
            var dx = e.Key == Key.Left ? -step : e.Key == Key.Right ? step : 0;
            var dy = e.Key == Key.Up ? -step : e.Key == Key.Down ? step : 0;
            if (_page.SelectedInkIds.Count > 0) _page.NudgeSelectedInk(dx, dy);
            else _page.NudgeSelected(dx, dy);
            e.Handled = true;
            return true;
        }

        if (e.Key == Key.F2 && !editing && _workspace.ActiveTab is { } activeTab)
        {
            _ = PromptRename(activeTab);
            e.Handled = true;
            return true;
        }

        return false;
    }

    private bool DeleteSelection()
    {
        if (_page.SelectedInkIds.Count > 0) _page.DeleteSelectedInk();
        else if (_page.SelectedItem is not null) _page.DeleteSelected();
        else return false;
        return true;
    }

    private void DuplicateActiveNote()
    {
        if (_workspace.ActiveTab is not { } tab) return;
        var summary = _workspace.Summaries.FirstOrDefault(item => item.Id == tab.Document.Id);
        if (summary is not null) _workspace.DuplicateNote(summary);
    }

    private async Task PromptRename(NoteTab tab)
    {
        var name = await Prompt("Rename note", "Note title", tab.Document.Title);
        if (name is not null) _workspace.RenameActive(name);
    }

    private void LoadWindowState()
    {
        var session = SettingsStore.LoadSession();
        Width = Math.Max(MinWidth, session.WindowWidth);
        Height = Math.Max(MinHeight, session.WindowHeight);
        if (session.Maximized) WindowState = WindowState.Maximized;
        if (session.InspectorVisible)
        {
            _inspectorTab = session.InspectorTab;
            ShowInspector(_inspectorTab);
        }
        else
        {
            Shell.ColumnDefinitions[2].Width = new GridLength(0);
        }
        _workspace.Filter = session.Filter is "" ? "All" : session.Filter;
        _workspace.FilterValue = session.FilterValue;
    }

    /// <summary>
    /// Window frame allowance, in interface pixels, when clamping to the
    /// monitor's working area. Avalonia reports sizes without the title bar and
    /// borders, so a window restored at the working-area height would still
    /// push its caption buttons above the top edge.
    /// </summary>
    private const double WindowFrameWidth = 16;
    private const double WindowFrameHeight = 48;

    /// <summary>
    /// Keeps the restored window inside the monitor's working area. A session
    /// saved on a larger display, or a default size taller than the screen,
    /// otherwise leaves the title bar above the top edge, hiding the minimize,
    /// maximize, and close buttons.
    /// </summary>
    private void FitToWorkArea()
    {
        var screen = Screens.ScreenFromWindow(this) ?? Screens.Primary;
        if (screen is null) return;
        var scale = screen.Scaling <= 0 ? 1 : screen.Scaling;
        var area = screen.WorkingArea;
        var maxWidth = Math.Max(MinWidth, area.Width / scale - WindowFrameWidth);
        var maxHeight = Math.Max(MinHeight, area.Height / scale - WindowFrameHeight);
        if (WindowState == WindowState.Normal)
        {
            if (Width > maxWidth) Width = maxWidth;
            if (Height > maxHeight) Height = maxHeight;
            var position = Position;
            var x = Math.Clamp(position.X, area.X, Math.Max(area.X, area.Right - 160));
            var y = Math.Clamp(position.Y, area.Y, Math.Max(area.Y, area.Bottom - 160));
            if (x != position.X || y != position.Y) Position = new PixelPoint(x, y);
        }
    }

    private bool _fittingPosition;

    /// <summary>
    /// A window dragged completely off the screen loses its caption, and with it
    /// the minimize, maximize, and close buttons. Pull it back as soon as the
    /// title bar can no longer be reached. Windows already keeps a window that
    /// is merely partly off-screen.
    /// </summary>
    private void EnsureCaptionReachable()
    {
        if (_fittingPosition || WindowState != WindowState.Normal) return;
        var screen = Screens.ScreenFromWindow(this) ?? Screens.Primary;
        if (screen is null) return;
        var scale = screen.Scaling <= 0 ? 1 : screen.Scaling;
        var area = screen.WorkingArea;
        var position = Position;
        const int captionHeight = 40;
        var pixelWidth = (int)Math.Round(Width * scale);
        var unreachable = position.Y + captionHeight < area.Y
            || position.Y > area.Bottom - captionHeight
            || position.X + pixelWidth < area.X
            || position.X > area.Right;
        if (!unreachable) return;
        _fittingPosition = true;
        try
        {
            Position = new PixelPoint(
                Math.Clamp(position.X, area.X, Math.Max(area.X, area.Right - pixelWidth)),
                area.Y);
        }
        finally
        {
            _fittingPosition = false;
        }
    }

    private void SaveWindowState()
    {
        var session = SettingsStore.LoadSession();
        session.WindowWidth = Width;
        session.WindowHeight = Height;
        session.Maximized = WindowState == WindowState.Maximized;
        session.InspectorVisible = _inspectorVisible;
        session.InspectorTab = _inspectorTab;
        session.Filter = _workspace.Filter;
        session.FilterValue = _workspace.FilterValue;
        session.SidebarVisible = true;
        SettingsStore.SaveSession(session);
    }

    // MARK: - Small dialogs

    private async Task<string?> Prompt(string title, string label, string initial)
    {
        var window = new Window
        {
            Title = title,
            Width = 430,
            Height = 180,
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
        var cancel = Ui.Button("Cancel", () => window.Close());
        var save = Ui.Button("OK", () => { result = field.Text; window.Close(); }, primary: true);
        buttons.Children.Add(cancel);
        buttons.Children.Add(save);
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
        await window.ShowDialog(this);
        return string.IsNullOrWhiteSpace(result) ? null : result!.Trim();
    }

    private async Task<bool> Confirm(string title, string message)
    {
        var window = new Window
        {
            Title = title,
            Width = 440,
            Height = 190,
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
        buttons.Children.Add(Ui.Button("OK", () => { result = true; window.Close(); }, primary: true));
        window.Content = new StackPanel
        {
            Margin = new Thickness(22),
            Spacing = 18,
            Children = { text, buttons },
        };
        await window.ShowDialog(this);
        return result;
    }
}

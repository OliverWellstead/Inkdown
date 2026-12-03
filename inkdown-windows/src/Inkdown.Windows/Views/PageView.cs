using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using Avalonia.Platform.Storage;
using Avalonia.Threading;
using Inkdown.Core;
using Inkdown.Windows.Controls;
using Inkdown.Windows.Rendering;
using Inkdown.Windows.Services;

namespace Inkdown.Windows.Views;

/// <summary>
/// The continuous page. Prose reflows, floating objects keep their anchored
/// position, and ink stays above the paper. Paragraphs are edited in place.
/// </summary>
public sealed class PageView : UserControl
{
    private readonly Workspace _workspace;
    private readonly Border _paper;
    private readonly Canvas _canvas;
    private readonly InkLayer _ink;
    private readonly TextBlock _title;
    private readonly TextBlock _meta;
    private readonly Border _resizeHandle;
    private readonly Dictionary<Guid, Control> _itemViews = new();
    private readonly Dictionary<Guid, double> _paragraphTops = new();
    private readonly Dictionary<Guid, TextBlock> _hints = new();
    private readonly Dictionary<string, Bitmap?> _imageCache = new(StringComparer.OrdinalIgnoreCase);

    private CanvasItem? _selected;
    private TextBox? _paragraphEditor;
    private CanvasItem? _editingParagraph;
    private TextBox? _textBoxEditor;
    private CanvasItem? _editingTextBox;
    private TextBox? _titleEditor;
    private bool _titleEditing;
    private bool _dark;
    private double _zoom = 1.0;
    private double _pageWidth;
    private double _pageHeight;

    public PageView(Workspace workspace)
    {
        _workspace = workspace;
        _zoom = Math.Clamp(workspace.Settings.Zoom, 0.5, 2.0);
        Focusable = true;

        _canvas = new Canvas { ClipToBounds = true };
        _ink = new InkLayer(workspace, this);
        _paper = new Border
        {
            Background = Brush("#FFFFFF"),
            CornerRadius = new CornerRadius(2),
            BoxShadow = new BoxShadows(new BoxShadow { Blur = 40, OffsetY = 10, Color = Color.Parse("#24000000") }),
            HorizontalAlignment = HorizontalAlignment.Center,
            Child = new Grid
            {
                Children = { _canvas, _ink },
            },
        };
        _title = new TextBlock
        {
            FontFamily = new FontFamily("Segoe UI"),
            FontWeight = FontWeight.SemiBold,
            TextWrapping = TextWrapping.Wrap,
            Foreground = Brush("#26241F"),
        };
        _meta = new TextBlock
        {
            FontFamily = new FontFamily("Segoe UI"),
            FontSize = 11,
            Foreground = Brush("#8A857A"),
        };
        _title.PointerPressed += (_, _) => BeginTitleEdit();
        _title.Cursor = new Cursor(StandardCursorType.Ibeam);

        _resizeHandle = new Border
        {
            Width = 12,
            Height = 12,
            Background = Brush("#3B7F5B"),
            CornerRadius = new CornerRadius(3),
            IsVisible = false,
            Cursor = new Cursor(StandardCursorType.BottomRightCorner),
        };
        _resizeHandle.PointerPressed += OnResizePressed;
        _resizeHandle.PointerMoved += OnResizeMoved;
        _resizeHandle.PointerReleased += OnResizeReleased;

        Content = new Border
        {
            Padding = new Thickness(36, 32, 36, 72),
            Child = _paper,
        };
        Background = Brush("#E8E5DC");
        HorizontalAlignment = HorizontalAlignment.Center;
        SizeChanged += (_, _) => { };
        _workspace.DocumentChanged += (_, _) =>
        {
            if (_paragraphEditor is null && _textBoxEditor is null && _titleEditor is null)
                RefreshDocument();
        };
        _workspace.ActiveChanged += (_, _) => RefreshDocument();
        RefreshDocument();
    }

    public double Zoom => _zoom;

    public Guid? SelectedItemId => _selected?.Id;

    public CanvasItem? SelectedItem => _selected;

    public event EventHandler<CanvasItem?>? SelectionChanged;

    public DrawingTool? InkTool
    {
        get => _ink.Tool;
        set
        {
            _ink.Tool = value;
            _ink.IsHitTestVisible = value is not null;
        }
    }

    public string InkColor
    {
        get => _ink.InkColor;
        set => _ink.InkColor = value;
    }

    public double InkWidth
    {
        get => _ink.InkWidth;
        set => _ink.InkWidth = value;
    }

    public bool InkFilled
    {
        get => _ink.Filled;
        set => _ink.Filled = value;
    }

    private static IBrush Brush(string hex) => new SolidColorBrush(Color.Parse(hex));

    private CanvasDocument? Document => _workspace.ActiveTab?.Document;

    public void SetZoom(double zoom)
    {
        _zoom = Math.Clamp(zoom, 0.5, 2.0);
        _workspace.Settings.Zoom = _zoom;
        _ink.Zoom = _zoom;
        RefreshDocument();
    }

    public void RefreshTheme(bool dark)
    {
        _dark = dark;
        Background = Brush(dark ? "#0B0B0A" : "#E8E5DC");
        _paper.Background = Brush(dark
            ? _workspace.Settings.ReadingAid == "Comfortable" ? "#15130E"
                : _workspace.Settings.ReadingAid == "Spacious" ? "#12100B" : "#101010"
            : _workspace.Settings.ReadingAid == "Comfortable" ? "#FBF7EC"
                : _workspace.Settings.ReadingAid == "Spacious" ? "#F9F3E2" : "#FFFFFF");
        _title.Foreground = Brush(dark ? "#EEEAE2" : "#26241F");
        _meta.Foreground = Brush(dark ? "#A8A399" : "#8A857A");
        _ink.Dark = dark;
        RefreshDocument();
    }

    public void RefreshDocument()
    {
        if (_editingParagraph is not null || _editingTextBox is not null || _titleEditing) return;
        Rebuild();
    }

    public void Rebuild()
    {
        var document = Document;
        if (document is null)
        {
            _canvas.Children.Clear();
            _itemViews.Clear();
            _hints.Clear();
            _paragraphTops.Clear();
            _resizeHandle.IsVisible = false;
            _paper.Width = 0;
            _paper.Height = 0;
            return;
        }

        // A page rebuild follows every edit. Keep the existing controls in the
        // canvas and only re-measure paragraphs whose text, width or style
        // changed, so editing near the top of a long note does not rebuild
        // every visual on the page.
        _resizeHandle.IsVisible = false;
        _paragraphTops.Clear();
        var live = new HashSet<Guid>();
        var hintIds = new HashSet<Guid>();

        var dark = _dark || App.IsDark;
        var readingAid = ParseReadingAid(_workspace.Settings.ReadingAid);
        var colorVision = ParseColorVision(_workspace.Settings.ColorVision);
        var page = document.ResolvedPageSize;
        _pageWidth = page.Width() * _zoom;
        _paper.Width = _pageWidth;
        _paper.Background = Brush(dark
            ? readingAid.PageDarkHex() : readingAid.PageHex());

        var margin = PageMetrics.Margin * _zoom;
        var pagePadding = 96 * _zoom;
        var maxWidth = page.IsInfinite() ? Math.Max(720, AvailableWidth()) : _pageWidth;
        // The readable-column preference is independent of the dyslexia aids:
        // turning it off lets prose use the full paper width.
        var lineWidthCap = _workspace.Settings.ShowReadingWidth
            ? readingAid.MaxLineWidth()
            : null;
        var contentWidth = Math.Min(maxWidth - margin * 2,
            (lineWidthCap ?? (maxWidth - margin * 2)) * _zoom);
        contentWidth = Math.Max(180, contentWidth);
        var contentLeft = lineWidthCap is null
            ? Math.Clamp(PageMetrics.Margin * _zoom, 24, Math.Max(24, maxWidth - contentWidth - 24))
            : (_pageWidth - contentWidth) / 2;

        _canvas.Width = _pageWidth;
        _ink.Width = _pageWidth;
        _ink.Zoom = _zoom;
        _ink.Dark = dark;
        _ink.ColorVision = colorVision;

        var titleSize = 32 * _zoom;
        _title.FontSize = titleSize;
        _title.Text = document.Title;
        _title.Width = contentWidth;
        Canvas.SetLeft(_title, contentLeft);
        Canvas.SetTop(_title, 34 * _zoom);
        EnsureChild(_title);
        _meta.Text = $"{document.Items.Sum(item => item.Paragraph?.Markdown.Split(' ', StringSplitOptions.RemoveEmptyEntries).Length ?? 0)} words · updated {document.UpdatedAt.ToLocalTime():d MMM yyyy, HH:mm}";
        _meta.FontSize = 11 * _zoom;
        _meta.Width = contentWidth;
        Canvas.SetLeft(_meta, contentLeft);
        Canvas.SetTop(_meta, 34 * _zoom + titleSize * 1.22);
        EnsureChild(_meta);

        var y = Math.Max(PageMetrics.ContentTop * _zoom, 34 * _zoom + titleSize * 1.22 + 24 * _zoom + 16);
        var paragraphs = document.Paragraphs
            .OrderBy(item => item.Y)
            .ThenBy(item => item.X)
            .ToList();
        foreach (var item in paragraphs)
        {
            if (item.Paragraph is null) continue;
            var width = Math.Min(Math.Max(120, item.Width * _zoom), contentWidth);
            var markdown = item.Paragraph.Markdown;
            MarkdownPresenter presenter;
            var textChanged = true;
            if (_itemViews.TryGetValue(item.Id, out var previous)
                && previous is MarkdownPresenter reusable)
            {
                presenter = reusable;
                textChanged = !string.Equals(presenter.Markdown, markdown, StringComparison.Ordinal);
            }
            else
            {
                if (_itemViews.TryGetValue(item.Id, out var stale)) _canvas.Children.Remove(stale);
                presenter = new MarkdownPresenter { ImageResolver = ResolveImage };
                presenter.EmbedActivated += (_, embed) => _workspace.OpenAttachment(embed);
                presenter.PointerPressed += OnParagraphPressed;
            }
            presenter.Markdown = markdown;
            presenter.BaseFontSize = item.Paragraph.FontSize * _zoom;
            presenter.ReadingAid = readingAid;
            presenter.ColorVision = colorVision;
            presenter.Dark = dark;
            presenter.Width = width;
            if (presenter.NeedsLayout(width))
                presenter.Measure(new Size(width, double.PositiveInfinity));
            var height = Math.Max(presenter.ContentHeight, 24 * _zoom);
            presenter.Height = height;
            Canvas.SetLeft(presenter, contentLeft + (item.X - PageMetrics.Margin) * _zoom);
            Canvas.SetTop(presenter, y);
            SetZ(presenter, 2);
            presenter.Tag = item;
            if (textChanged || presenter.Parent is null)
            {
                var plain = MarkdownSyntax.PlainText(markdown);
                Ui.Name(presenter,
                    plain.Length == 0 ? "Empty paragraph"
                        : "Paragraph: " + plain[..Math.Min(60, plain.Length)],
                    "Press Enter or click to edit this paragraph.");
            }
            EnsureChild(presenter);
            _itemViews[item.Id] = presenter;
            live.Add(item.Id);
            _paragraphTops[item.Id] = y;
            if (string.IsNullOrWhiteSpace(markdown))
            {
                if (!_hints.TryGetValue(item.Id, out var hint))
                {
                    hint = new TextBlock
                    {
                        Text = "Click to write…",
                        FontStyle = FontStyle.Italic,
                        IsHitTestVisible = false,
                    };
                    _hints[item.Id] = hint;
                }
                hint.FontSize = 14 * _zoom;
                hint.Foreground = Brush(dark ? "#4A463E" : "#B8B2A6");
                Canvas.SetLeft(hint, contentLeft + (item.X - PageMetrics.Margin) * _zoom + 2);
                Canvas.SetTop(hint, y + 2);
                SetZ(hint, 3);
                EnsureChild(hint);
                hintIds.Add(item.Id);
            }
            y += Math.Max(height, 30 * _zoom) + 13 * _zoom;
        }

        var contentBottom = y;
        var floats = document.Items.Where(item => item.Paragraph is null).ToList();
        foreach (var item in floats)
        {
            var top = item.Y * _zoom;
            if (item.Anchor is { } anchor && _paragraphTops.TryGetValue(anchor.ParagraphID, out var anchorTop))
                top = anchorTop + anchor.OffsetY * _zoom;
            var left = Math.Clamp(item.X * _zoom, 0, Math.Max(0, _pageWidth - item.Width * _zoom));
            var width = Math.Max(60, item.Width * _zoom);
            var height = Math.Max(40, item.Height * _zoom);
            if (_itemViews.TryGetValue(item.Id, out var oldView)) _canvas.Children.Remove(oldView);
            var view = CreateFloatingView(item, width, height, dark, colorVision, readingAid);
            if (view is null) continue;
            Canvas.SetLeft(view, left);
            Canvas.SetTop(view, top);
            SetZ(view, 10 + item.ResolvedLayer);
            view.Tag = item;
            Ui.Name(view, item.Chart is not null ? "Chart: " + item.Chart.Title
                : item.Graph is not null ? "Graph: " + item.Graph.Title
                : item.Image is not null ? "Image: " + item.Image.AltText
                : item.TextBox is not null ? "Text box" : "Canvas object",
                "Press Enter to edit. Arrow keys move it; Delete removes it.");
            EnsureChild(view);
            _itemViews[item.Id] = view;
            live.Add(item.Id);
            contentBottom = Math.Max(contentBottom, top + height + 20);
        }

        foreach (var drawing in document.DrawingItems)
        {
            var bottom = drawing.Drawing!.Bounds;
            contentBottom = Math.Max(contentBottom, (bottom.Y + bottom.Height) * _zoom + 44);
        }

        _pageHeight = Math.Max(page.Height() * _zoom, contentBottom + 100 * _zoom);
        if (page.IsInfinite()) _pageHeight = contentBottom + 160 * _zoom;
        _paper.Height = _pageHeight;
        _canvas.Height = _pageHeight;
        _ink.Height = _pageHeight;
        _ink.Updated();
        EnsureChild(_resizeHandle);

        foreach (var pair in _itemViews.Where(pair => !live.Contains(pair.Key)).ToList())
        {
            _canvas.Children.Remove(pair.Value);
            _itemViews.Remove(pair.Key);
        }
        foreach (var pair in _hints.Where(pair => !hintIds.Contains(pair.Key)).ToList())
        {
            _canvas.Children.Remove(pair.Value);
            _hints.Remove(pair.Key);
        }

        if (_selected is not null)
        {
            var still = document.ItemById(_selected.Id);
            if (still is null) SelectItem(null);
            else { _selected = still; UpdateSelectionVisual(); }
        }

        var pending = _workspace.PendingScrollItemId;
        if (pending is { } pendingId && _itemViews.TryGetValue(pendingId, out var target))
        {
            _workspace.PendingScrollItemId = null;
            Dispatcher.UIThread.Post(() => target.BringIntoView(), DispatcherPriority.Background);
        }
        Height = _pageHeight + 104;
        Width = _pageWidth + 72;
    }

    private double AvailableWidth() =>
        Parent is ScrollViewer viewer && viewer.Bounds.Width > 200
            ? Math.Max(600, viewer.Bounds.Width - 90)
            : Math.Max(_pageWidth, 900);

    private Control? CreateFloatingView(CanvasItem item, double width, double height,
        bool dark, ColorVisionMode colorVision, ReadingAid readingAid)
    {
        if (item.Drawing is not null) return null;
        var frame = new Border
        {
            Width = width,
            Height = height,
            Background = Brushes.Transparent,
            BorderBrush = Brushes.Transparent,
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(6),
            ClipToBounds = true,
        };
        var grid = new Grid { RowDefinitions = new RowDefinitions("22,*") };
        var title = item switch
        {
            _ when item.Chart is not null => item.Chart!.Title,
            _ when item.Graph is not null => item.Graph!.Title,
            _ when item.Image is not null => item.Image!.AltText.Length > 0 ? item.Image.AltText : item.Image.FileName,
            _ when item.TextBox is not null => "Text box",
            _ => "",
        };
        var grip = new Border
        {
            Background = Brush(dark ? "#18FFFFFF" : "#0C000000"),
            Padding = new Thickness(7, 2),
            CornerRadius = new CornerRadius(5, 5, 0, 0),
            Cursor = new Cursor(StandardCursorType.SizeAll),
        };
        grip.Child = new TextBlock
        {
            Text = title,
            FontSize = 10.5,
            Foreground = Brush(dark ? "#A8A399" : "#6B675E"),
            VerticalAlignment = VerticalAlignment.Center,
            TextTrimming = TextTrimming.CharacterEllipsis,
        };
        grip.PointerPressed += (_, e) => OnFloatGripPressed(item, frame, e);
        grip.PointerMoved += OnFloatGripMoved;
        grip.PointerReleased += OnFloatGripReleased;
        grid.Children.Add(grip);
        Control content;
        if (item.Chart is not null)
        {
            var chart = new ChartView { Chart = item.Chart, Dark = dark, ColorVision = colorVision };
            chart.EditRequested += async (_, _) => await EditChart(item);
            content = chart;
        }
        else if (item.Graph is not null)
        {
            var graph = new GraphView { Graph = item.Graph, Dark = dark, ColorVision = colorVision };
            graph.EditRequested += async (_, _) => await EditGraph(item);
            graph.ViewportChanged += (_, _) => { };
            graph.InteractionCompleted += (_, _) =>
            {
                _workspace.MarkDirty();
                _workspace.SaveActive();
            };
            content = graph;
        }
        else if (item.Image is not null)
        {
            var path = _workspace.ImagePath(item.Image.FileName);
            var image = new Image { Stretch = Stretch.Uniform, Margin = new Thickness(1) };
            if (path is not null && File.Exists(path))
            {
                try { image.Source = new Bitmap(path); } catch { }
            }
            image.PointerPressed += (_, _) => SelectItem(item);
            image.DoubleTapped += async (_, _) => await ReplaceImage(item);
            content = image;
        }
        else if (item.TextBox is not null)
        {
            var text = new TextBlock
            {
                Text = item.TextBox.Text,
                TextWrapping = TextWrapping.Wrap,
                FontSize = Math.Max(9, item.TextBox.FontSize * _zoom),
                Padding = new Thickness(8, 4),
                Foreground = Brush(colorVision == ColorVisionMode.Standard
                    ? (dark ? "#7DCE9F" : "#2F6B4F")
                    : (dark ? colorVision.PageAccentDarkHex() : colorVision.PageAccentHex())),
            };
            text.PointerPressed += (_, _) => SelectItem(item);
            text.DoubleTapped += (_, _) => BeginTextBoxEdit(item, frame);
            content = text;
        }
        else return null;
        Grid.SetRow(content, 1);
        grid.Children.Add(content);
        frame.Child = grid;
        frame.PointerPressed += (_, e) =>
        {
            if (item.Locked == true) return;
            SelectItem(item);
        };
        frame.DoubleTapped += async (_, _) =>
        {
            if (item.Chart is not null) await EditChart(item);
            else if (item.Graph is not null) await EditGraph(item);
            else if (item.TextBox is not null) BeginTextBoxEdit(item, frame);
        };
        return frame;
    }

    private void OnParagraphPressed(object? sender, PointerPressedEventArgs e)
    {
        if (_ink.IsHitTestVisible) return;
        if (sender is not Control control) return;
        var item = control.Tag as CanvasItem;
        if (item?.Paragraph is null) return;
        if (!e.GetCurrentPoint(control).Properties.IsLeftButtonPressed) return;
        SelectItem(item);
        BeginParagraphEdit(item);
        e.Handled = true;
    }

    private void SelectItem(CanvasItem? item)
    {
        _selected = item;
        UpdateSelectionVisual();
        SelectionChanged?.Invoke(this, item);
    }

    private void UpdateSelectionVisual()
    {
        foreach (var pair in _itemViews)
        {
            if (pair.Value is Border border)
                border.BorderBrush = Brushes.Transparent;
        }
        if (_selected is null || _selected.IsLocked)
        {
            _resizeHandle.IsVisible = false;
            return;
        }
        if (!_itemViews.TryGetValue(_selected.Id, out var view)) return;
        if (view is Border frame)
        {
            frame.BorderBrush = Brush(_dark ? "#7DCE9F" : "#3B7F5B");
            var left = Canvas.GetLeft(frame);
            var top = Canvas.GetTop(frame);
            Canvas.SetLeft(_resizeHandle, left + frame.Width - 7);
            Canvas.SetTop(_resizeHandle, top + frame.Height - 7);
            _resizeHandle.IsVisible = _selected.Paragraph is null;
        }
    }

    // MARK: - Paragraph editing

    private void BeginParagraphEdit(CanvasItem item)
    {
        if (_paragraphEditor is not null) CommitParagraphEdit();
        if (item.Paragraph is null) return;
        _editingParagraph = item;
        if (_hints.TryGetValue(item.Id, out var hint)) hint.IsVisible = false;
        var view = _itemViews[item.Id];
        var left = Canvas.GetLeft(view);
        var top = Canvas.GetTop(view);
        var width = view.Width > 0 ? view.Width : view.Bounds.Width;
        var height = Math.Max(view.Bounds.Height, 34);
        _workspace.PushUndo();
        _paragraphEditor = new TextBox
        {
            Text = item.Paragraph.Markdown,
            Width = width,
            MinHeight = height,
            AcceptsReturn = true,
            TextWrapping = TextWrapping.Wrap,
            FontFamily = new FontFamily("Cascadia Mono, Consolas"),
            FontSize = Math.Max(11, 13 * _zoom),
            Background = Brush(_dark ? "#1A1A18" : "#FCFBF7"),
            Foreground = Brush(_dark ? "#EEEAE2" : "#26241F"),
            BorderBrush = Brush(_dark ? "#7DCE9F" : "#3B7F5B"),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(4),
            Padding = new Thickness(6, 4),
            SelectionBrush = Brush("#3B7F5B"),
        };
        Canvas.SetLeft(_paragraphEditor, left);
        Canvas.SetTop(_paragraphEditor, top);
        SetZ(_paragraphEditor, 100);
        _canvas.Children.Add(_paragraphEditor);
        var previous = item.Paragraph.Markdown;
        _paragraphEditor.TextChanged += (_, _) =>
        {
            if (_editingParagraph?.Paragraph is null) return;
            _editingParagraph.Paragraph.Markdown = _paragraphEditor?.Text ?? "";
            _workspace.UpdateAutoTitle();
            _workspace.MarkDirty();
        };
        _paragraphEditor.LostFocus += (_, _) => CommitParagraphEdit();
        _paragraphEditor.KeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape)
            {
                if (_editingParagraph?.Paragraph is not null)
                    _editingParagraph.Paragraph.Markdown = previous;
                CommitParagraphEdit();
                e.Handled = true;
            }
            else if (e.Key == Key.Enter && e.KeyModifiers.HasFlag(KeyModifiers.Control))
            {
                CommitParagraphEdit();
                AddParagraph();
                e.Handled = true;
            }
        };
        Dispatcher.UIThread.Post(() =>
        {
            if (_paragraphEditor is { } editor)
            {
                editor.Focus();
                editor.CaretIndex = editor.Text?.Length ?? 0;
            }
        }, DispatcherPriority.Input);
    }

    private void CommitParagraphEdit()
    {
        if (_paragraphEditor is null) return;
        var editor = _paragraphEditor;
        _paragraphEditor = null;
        _editingParagraph = null;
        if (editor.Parent is Panel parent) parent.Children.Remove(editor);
        _workspace.MarkDirty();
        Rebuild();
    }

    public void AddParagraph()
    {
        var document = Document;
        if (document is null) return;
        CommitParagraphEdit();
        _workspace.PushUndo();
        var paragraphs = document.Paragraphs.OrderBy(p => p.Y).ToList();
        var last = paragraphs.LastOrDefault();
        var y = last is null ? 96 : last.Y + Math.Max(48, last.Height) + 20;
        var item = CanvasItem.NewParagraph(PageMetrics.Margin, y, PageMetrics.ColumnWidth);
        document.Items.Add(item);
        _workspace.MarkDirty();
        Rebuild();
        SelectItem(item);
        BeginParagraphEdit(item);
    }

    // MARK: - Floating object editing

    private async Task EditChart(CanvasItem item)
    {
        if (item.Chart is null || TopLevel.GetTopLevel(this) is not Window owner) return;
        var dialog = new ChartEditorWindow(item.Chart);
        var result = await dialog.ShowDialog<bool?>(owner);
        if (result == true)
        {
            _workspace.PushUndo();
            item.Kind = new ChartPayload { Value = dialog.Chart };
            item.Height = Math.Max(200, item.Height);
            _workspace.MarkDirty();
            Rebuild();
        }
    }

    private async Task EditGraph(CanvasItem item)
    {
        if (item.Graph is null || TopLevel.GetTopLevel(this) is not Window owner) return;
        var dialog = new GraphEditorWindow(item.Graph);
        var result = await dialog.ShowDialog<bool?>(owner);
        if (result == true)
        {
            _workspace.PushUndo();
            item.Kind = new GraphPayload { Value = dialog.Graph };
            _workspace.MarkDirty();
            Rebuild();
        }
    }

    private async Task ReplaceImage(CanvasItem item)
    {
        if (TopLevel.GetTopLevel(this) is not Window owner) return;
        var files = await owner.StorageProvider.OpenFilePickerAsync(new Avalonia.Platform.Storage.FilePickerOpenOptions
        {
            Title = "Choose an image",
            AllowMultiple = false,
            FileTypeFilter = new[]
            {
                new Avalonia.Platform.Storage.FilePickerFileType("Images")
                {
                    Patterns = new[] { "*.png", "*.jpg", "*.jpeg", "*.gif", "*.webp", "*.bmp", "*.svg" },
                },
            },
        });
        if (files.Count == 0) return;
        var local = files[0].TryGetLocalPath();
        if (local is null) return;
        var name = _workspace.ImportImage(local);
        if (name is null || item.Image is null) return;
        _workspace.PushUndo();
        item.Image.FileName = name;
        _imageCache.Clear();
        InvalidateImageLayouts();
        _workspace.MarkDirty();
        Rebuild();
    }

    private void BeginTextBoxEdit(CanvasItem item, Control frame)
    {
        if (item.TextBox is null || _textBoxEditor is not null) return;
        _editingTextBox = item;
        _workspace.PushUndo();
        var editor = new TextBox
        {
            Text = item.TextBox.Text,
            Width = frame.Width - 2,
            MinHeight = frame.Height - 24,
            AcceptsReturn = true,
            TextWrapping = TextWrapping.Wrap,
            FontSize = Math.Max(11, item.TextBox.FontSize * _zoom),
            Background = Brush(_dark ? "#1A1A18" : "#FCFBF7"),
            Foreground = Brush(_dark ? "#EEEAE2" : "#26241F"),
            BorderBrush = Brush("#3B7F5B"),
            BorderThickness = new Thickness(1),
            Padding = new Thickness(6, 4),
        };
        Canvas.SetLeft(editor, Canvas.GetLeft(frame) + 1);
        Canvas.SetTop(editor, Canvas.GetTop(frame) + 24);
        SetZ(editor, 100);
        _textBoxEditor = editor;
        _canvas.Children.Add(editor);
        editor.LostFocus += (_, _) => CommitTextBoxEdit();
        editor.KeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape) CommitTextBoxEdit();
        };
        Dispatcher.UIThread.Post(() => editor.Focus());
    }

    private void CommitTextBoxEdit()
    {
        if (_textBoxEditor is null) return;
        var editor = _textBoxEditor;
        _textBoxEditor = null;
        if (_editingTextBox?.TextBox is not null) _editingTextBox.TextBox.Text = editor.Text ?? "";
        _editingTextBox = null;
        if (editor.Parent is Panel parent) parent.Children.Remove(editor);
        _workspace.MarkDirty();
        Rebuild();
    }

    // MARK: - Title editing

    private void BeginTitleEdit()
    {
        if (_titleEditor is not null || Document is null) return;
        _titleEditing = true;
        _workspace.PushUndo();
        var editor = new TextBox
        {
            Text = Document.Title,
            Width = _title.Width,
            FontSize = _title.FontSize,
            FontWeight = FontWeight.SemiBold,
            FontFamily = new FontFamily("Segoe UI"),
            Background = Brush(_dark ? "#1A1A18" : "#FCFBF7"),
            BorderThickness = new Thickness(0),
            Padding = new Thickness(0),
            AcceptsReturn = false,
        };
        Canvas.SetLeft(editor, Canvas.GetLeft(_title));
        Canvas.SetTop(editor, Canvas.GetTop(_title));
        SetZ(editor, 110);
        _canvas.Children.Add(editor);
        _titleEditor = editor;
        editor.LostFocus += (_, _) => CommitTitleEdit();
        editor.KeyDown += (_, e) =>
        {
            if (e.Key == Key.Enter) { CommitTitleEdit(); e.Handled = true; }
            else if (e.Key == Key.Escape) { CancelTitleEdit(); e.Handled = true; }
        };
        Dispatcher.UIThread.Post(() =>
        {
            editor.Focus();
            editor.SelectAll();
        });
    }


    private void CommitTitleEdit()
    {
        if (_titleEditor is null) return;
        var value = _titleEditor.Text ?? "";
        CancelTitleEdit();
        _workspace.RenameActive(value);
        _workspace.SaveActive();
        Rebuild();
    }

    private void CancelTitleEdit()
    {
        if (_titleEditor is not null && _titleEditor.Parent is Panel parent)
            parent.Children.Remove(_titleEditor);
        _titleEditor = null;
        _titleEditing = false;
    }

    // MARK: - Selection commands

    public void DeleteSelected()
    {
        if (_selected is null || Document is null || _selected.IsLocked) return;
        var document = Document;
        _workspace.PushUndo();
        if (_selected.Paragraph is not null && document.Paragraphs.Count <= 1)
        {
            _selected.Paragraph.Markdown = "";
        }
        else
        {
            document.Items.RemoveAll(item => item.Id == _selected.Id);
        }
        SelectItem(null);
        _workspace.MarkDirty();
        Rebuild();
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        if (e.Handled) return;
        if (e.Key == Key.Tab)
        {
            CycleCanvasItem(e.KeyModifiers.HasFlag(KeyModifiers.Shift) ? -1 : 1);
            e.Handled = true;
        }
        else if (e.Key == Key.Enter && _selected is { } item)
        {
            ActivateItem(item);
            e.Handled = true;
        }
    }

    private void CycleCanvasItem(int direction)
    {
        var document = Document;
        if (document is null) return;
        var items = document.Items
            .Where(item => _itemViews.ContainsKey(item.Id))
            .OrderBy(item => item.Y).ThenBy(item => item.X).ToList();
        if (items.Count == 0) return;
        var index = _selected is null ? -1 : items.FindIndex(item => item.Id == _selected.Id);
        index = (index + direction + items.Count) % items.Count;
        SelectItem(items[index]);
        if (_itemViews.TryGetValue(items[index].Id, out var view)) view.BringIntoView();
    }

    private void ActivateItem(CanvasItem item)
    {
        if (item.Paragraph is not null) BeginParagraphEdit(item);
        else if (item.TextBox is not null && _itemViews.TryGetValue(item.Id, out var view))
            BeginTextBoxEdit(item, view);
        else if (item.Chart is not null) _ = EditChart(item);
        else if (item.Graph is not null) _ = EditGraph(item);
        else if (item.Image is not null) _ = ReplaceImage(item);
    }

    public void ResizeSelected(double widthDelta, double heightDelta)
    {
        if (_selected is null || _selected.IsLocked || _selected.Paragraph is not null) return;
        _workspace.PushUndo();
        _selected.Width = Math.Max(120, _selected.Width + widthDelta);
        _selected.Height = Math.Max(60, _selected.Height + heightDelta);
        _workspace.MarkDirty();
        Rebuild();
    }

    public IReadOnlyCollection<Guid> SelectedInkIds => _ink.SelectedIds;

    public void DeleteSelectedInk() => _ink.DeleteSelected();

    public void NudgeSelectedInk(double dx, double dy) => _ink.NudgeSelected(dx, dy);

    public void GroupSelectedInk() => _ink.GroupSelected();

    public void UngroupSelectedInk() => _ink.UngroupSelected();

    public void SelectAllInk() => _ink.SelectAllInk();

    public void ClearInkSelection() => _ink.ClearSelection();

    public void NudgeSelected(double dx, double dy)
    {
        if (_selected is null || _selected.IsLocked) return;
        if (_selected.Paragraph is not null) return;
        _workspace.PushUndo();
        _selected.X += dx;
        _selected.Y += dy;
        _workspace.MarkDirty();
        Rebuild();
    }

    public void ToggleLockSelected()
    {
        if (_selected is null) return;
        _workspace.PushUndo();
        _selected.Locked = !_selected.IsLocked;
        _workspace.MarkDirty();
        Rebuild();
    }

    public void AddChart()
    {
        var document = Document;
        if (document is null) return;
        CommitParagraphEdit();
        _workspace.PushUndo();
        var paragraph = document.Paragraphs.OrderBy(p => p.Y).LastOrDefault();
        var item = new CanvasItem
        {
            X = PageMetrics.Margin,
            Y = document.MaxContentY + 40,
            Width = PageMetrics.ColumnWidth,
            Height = 300,
            Kind = new ChartPayload { Value = ChartData.Starter() },
            Anchor = paragraph is null ? null : new CanvasAnchor(paragraph.Id, 52),
        };
        item.Y = (document.MaxContentY + 40) / _zoom;
        document.Items.Add(item);
        _workspace.MarkDirty();
        Rebuild();
        SelectItem(item);
    }

    public void AddGraph()
    {
        var document = Document;
        if (document is null) return;
        CommitParagraphEdit();
        _workspace.PushUndo();
        var paragraph = document.Paragraphs.OrderBy(p => p.Y).LastOrDefault();
        var item = new CanvasItem
        {
            X = PageMetrics.Margin,
            Y = document.MaxContentY + 40,
            Width = PageMetrics.ColumnWidth,
            Height = 340,
            Kind = new GraphPayload { Value = GraphData.Starter() },
            Anchor = paragraph is null ? null : new CanvasAnchor(paragraph.Id, 52),
        };
        item.Y = (document.MaxContentY + 40) / _zoom;
        document.Items.Add(item);
        _workspace.MarkDirty();
        Rebuild();
        SelectItem(item);
    }

    public void AddTextBox()
    {
        var document = Document;
        if (document is null) return;
        _workspace.PushUndo();
        var item = new CanvasItem
        {
            X = PageMetrics.Margin,
            Y = document.MaxContentY + 30,
            Width = 320,
            Height = 110,
            Kind = new TextBoxPayload { Value = new TextBoxData("Double-click to edit this floating note.", 15) },
        };
        document.Items.Add(item);
        _workspace.MarkDirty();
        Rebuild();
        SelectItem(item);
        if (_itemViews.TryGetValue(item.Id, out var view))
            BeginTextBoxEdit(item, view);
    }

    public void AddImage(string fileName)
    {
        var document = Document;
        if (document is null) return;
        _workspace.PushUndo();
        _imageCache.Clear();
        InvalidateImageLayouts();
        var item = new CanvasItem
        {
            X = PageMetrics.Margin,
            Y = document.MaxContentY + 30,
            Width = 380,
            Height = 280,
            Kind = new ImagePayload { Value = new ImageData(fileName, Path.GetFileNameWithoutExtension(fileName)) },
        };
        document.Items.Add(item);
        _workspace.MarkDirty();
        Rebuild();
        SelectItem(item);
    }

    public void AddInkItem(DrawingData drawing)
    {
        var document = Document;
        if (document is null) return;
        var bounds = drawing.Bounds;
        var item = new CanvasItem
        {
            X = bounds.X,
            Y = bounds.Y,
            Width = Math.Max(2, bounds.Width),
            Height = Math.Max(2, bounds.Height),
            Kind = new DrawingPayload { Value = drawing },
        };
        document.Items.Add(item);
        _inksChanged?.Invoke(this, EventArgs.Empty);
        _ink.Updated();
        _workspace.MarkDirty();
    }

    private EventHandler? _inksChanged;
    public event EventHandler InksChanged
    {
        add => _inksChanged += value;
        remove => _inksChanged -= value;
    }

    public void RemoveDrawing(CanvasItem item)
    {
        if (Document is null) return;
        _workspace.PushUndo();
        Document.Items.RemoveAll(candidate => candidate.Id == item.Id);
        _ink.Updated();
        _workspace.MarkDirty();
    }

    public void RemoveDrawings(IEnumerable<CanvasItem> items)
    {
        if (Document is null) return;
        var set = items.Select(item => item.Id).ToHashSet();
        if (set.Count == 0) return;
        _workspace.PushUndo();
        Document.Items.RemoveAll(item => set.Contains(item.Id));
        _ink.Updated();
        _workspace.MarkDirty();
    }

    /// <summary>Embedded Markdown images keep their bitmap in the cached
    /// paragraph layout, so a replaced or newly imported image must rebuild it.</summary>
    private void InvalidateImageLayouts()
    {
        foreach (var view in _itemViews.Values)
        {
            if (view is MarkdownPresenter presenter) presenter.InvalidateLayout();
        }
    }

    private Bitmap? ResolveImage(string name)
    {
        if (_imageCache.TryGetValue(name, out var cached)) return cached;
        var path = _workspace.ImagePath(name);
        Bitmap? bitmap = null;
        if (path is not null && File.Exists(path))
        {
            try { bitmap = new Bitmap(path); } catch { }
        }
        _imageCache[name] = bitmap;
        return bitmap;
    }

    // MARK: - Dragging and resizing

    private CanvasItem? _dragItem;
    private Control? _dragView;
    private Point _dragStart;
    private double _dragLeft;
    private double _dragTop;
    private bool _dragging;

    private void OnFloatGripPressed(CanvasItem item, Border frame, PointerPressedEventArgs e)
    {
        if (_ink.IsHitTestVisible) return;
        SelectItem(item);
        if (item.IsLocked) return;
        var point = e.GetCurrentPoint(_canvas);
        if (!point.Properties.IsLeftButtonPressed) return;
        _workspace.PushUndo();
        _dragItem = item;
        _dragView = frame;
        _dragStart = point.Position;
        _dragLeft = Canvas.GetLeft(frame);
        _dragTop = Canvas.GetTop(frame);
        _dragging = true;
        e.Pointer.Capture(frame);
        frame.Cursor = new Cursor(StandardCursorType.SizeAll);
        e.Handled = true;
    }

    private void OnFloatGripMoved(object? sender, PointerEventArgs e)
    {
        if (!_dragging || _dragItem is null || _dragView is null) return;
        var position = e.GetPosition(_canvas);
        var left = Math.Clamp(_dragLeft + position.X - _dragStart.X, 0, Math.Max(0, _paper.Width - _dragView.Width));
        var top = Math.Max(0, _dragTop + position.Y - _dragStart.Y);
        left = Snap(left);
        top = Snap(top);
        Canvas.SetLeft(_dragView, left);
        Canvas.SetTop(_dragView, top);
        _dragItem.X = left / _zoom;
        _dragItem.Y = top / _zoom;
        if (_dragItem.Anchor is not null) _dragItem.Anchor = null;
        if (_selected?.Id == _dragItem.Id) UpdateSelectionVisual();
        e.Handled = true;
    }

    private void OnFloatGripReleased(object? sender, PointerReleasedEventArgs e)
    {
        if (!_dragging) return;
        _dragging = false;
        _dragItem = null;
        _dragView = null;
        _workspace.MarkDirty();
        Rebuild();
        e.Pointer.Capture(null);
    }

    private CanvasItem? _resizeItem;
    private Control? _resizeView;
    private Point _resizeStart;
    private double _resizeWidth;
    private double _resizeHeight;

    private void OnResizePressed(object? sender, PointerPressedEventArgs e)
    {
        if (_selected is null || !_itemViews.TryGetValue(_selected.Id, out var view)) return;
        _workspace.PushUndo();
        _resizeItem = _selected;
        _resizeView = view;
        _resizeStart = e.GetPosition(_canvas);
        _resizeWidth = view.Width > 0 ? view.Width : view.Bounds.Width;
        _resizeHeight = view.Height > 0 ? view.Height : view.Bounds.Height;
        e.Pointer.Capture(_resizeHandle);
        e.Handled = true;
    }

    private void OnResizeMoved(object? sender, PointerEventArgs e)
    {
        if (_resizeItem is null || _resizeView is null) return;
        var position = e.GetPosition(_canvas);
        var width = Snap(Math.Max(120, _resizeWidth + position.X - _resizeStart.X));
        var height = Snap(Math.Max(60, _resizeHeight + position.Y - _resizeStart.Y));
        _resizeView.Width = width;
        _resizeView.Height = height;
        _resizeItem.Width = width / _zoom;
        _resizeItem.Height = height / _zoom;
        Canvas.SetLeft(_resizeHandle, Canvas.GetLeft(_resizeView) + width - 7);
        Canvas.SetTop(_resizeHandle, Canvas.GetTop(_resizeView) + height - 7);
        e.Handled = true;
    }

    private void OnResizeReleased(object? sender, PointerReleasedEventArgs e)
    {
        if (_resizeItem is null) return;
        _resizeItem = null;
        _resizeView = null;
        _workspace.MarkDirty();
        Rebuild();
        e.Pointer.Capture(null);
    }

    private static ReadingAid ParseReadingAid(string value) => value switch
    {
        "Dyslexia comfort" or "Comfortable" => ReadingAid.Comfortable,
        "Dyslexia spacious" or "Spacious" => ReadingAid.Spacious,
        _ => ReadingAid.Standard,
    };

    private static ColorVisionMode ParseColorVision(string value) => value switch
    {
        "Protanopia" => ColorVisionMode.Protanopia,
        "Deuteranopia" => ColorVisionMode.Deuteranopia,
        "Tritanopia" => ColorVisionMode.Tritanopia,
        "Monochrome" or "Achromatopsia" => ColorVisionMode.Achromatopsia,
        _ => ColorVisionMode.Standard,
    };


    /// <summary>Text runs in page pixels for the selectable PDF text layer.</summary>
    public IReadOnlyList<PdfTextRun> RenderTextRuns()
    {
        var result = new List<PdfTextRun>();
        foreach (var view in _itemViews.Values)
        {
            if (view is not MarkdownPresenter presenter) continue;
            var left = Canvas.GetLeft(presenter);
            var top = Canvas.GetTop(presenter);
            if (double.IsNaN(left)) left = 0;
            if (double.IsNaN(top)) top = 0;
            foreach (var run in presenter.TextRuns())
                result.Add(new PdfTextRun(run.Text, left + run.X, top + run.Baseline, run.Height));
        }
        if (Document is not null)
        {
            var titleLeft = Canvas.GetLeft(_title);
            var titleTop = Canvas.GetTop(_title);
            result.Add(new PdfTextRun(Document.Title,
                double.IsNaN(titleLeft) ? 0 : titleLeft,
                (double.IsNaN(titleTop) ? 0 : titleTop) + _title.FontSize, _title.FontSize));
            var metaLeft = Canvas.GetLeft(_meta);
            var metaTop = Canvas.GetTop(_meta);
            result.Add(new PdfTextRun(_meta.Text ?? "",
                double.IsNaN(metaLeft) ? 0 : metaLeft,
                (double.IsNaN(metaTop) ? 0 : metaTop) + _meta.FontSize, _meta.FontSize));
        }
        return result;
    }

    /// <summary>Renders the paper surface at its current zoom for PDF export.</summary>
    public byte[]? RenderPagePng()
    {
        var width = (int)Math.Ceiling(_paper.Bounds.Width);
        var height = (int)Math.Ceiling(_paper.Bounds.Height);
        if (width < 2 || height < 2) return null;
        try
        {
            var bitmap = new RenderTargetBitmap(new PixelSize(width, height), new Vector(96, 96));
            bitmap.Render(_paper);
            using var stream = new MemoryStream();
            bitmap.Save(stream);
            return stream.ToArray();
        }
        catch
        {
            return null;
        }
    }

    /// <summary>PNG snapshots of charts, graphs, images, text boxes, and ink for HTML export.</summary>
    public Dictionary<Guid, byte[]> RenderVisuals()
    {
        var result = new Dictionary<Guid, byte[]>();
        foreach (var item in Document?.Items ?? new List<CanvasItem>())
        {
            if (item.Drawing is not null) continue;
            if (!_itemViews.TryGetValue(item.Id, out var view) || view.Bounds.Width < 2 || view.Bounds.Height < 2)
                continue;
            try
            {
                var width = (int)Math.Ceiling(view.Bounds.Width);
                var height = (int)Math.Ceiling(view.Bounds.Height);
                var bitmap = new RenderTargetBitmap(new PixelSize(Math.Max(1, width), Math.Max(1, height)),
                    new Vector(96, 96));
                bitmap.Render(view);
                using var stream = new MemoryStream();
                bitmap.Save(stream);
                result[item.Id] = stream.ToArray();
            }
            catch
            {
                // A single visual failing must not block the export.
            }
        }
        if (Document is null) return result;
        var pagePng = RenderPagePng();
        if (pagePng is { Length: > 0 })
        {
            try
            {
                using var pageBitmap = SkiaSharp.SKBitmap.Decode(pagePng);
                using var pageImage = SkiaSharp.SKImage.FromBitmap(pageBitmap);
                foreach (var item in Document.DrawingItems)
                {
                    var bounds = item.Drawing!.Bounds;
                    var left = Math.Max(0, (int)Math.Floor(bounds.X * _zoom));
                    var top = Math.Max(0, (int)Math.Floor(bounds.Y * _zoom));
                    var width = Math.Min(pageBitmap.Width - left, Math.Max(1, (int)Math.Ceiling(bounds.Width * _zoom)));
                    var height = Math.Min(pageBitmap.Height - top, Math.Max(1, (int)Math.Ceiling(bounds.Height * _zoom)));
                    if (width <= 0 || height <= 0) continue;
                    using var crop = pageImage.Subset(SkiaSharp.SKRectI.Create(left, top, width, height));
                    using var data = crop?.Encode(SkiaSharp.SKEncodedImageFormat.Png, 92);
                    if (data is not null) result[item.Id] = data.ToArray();
                }
            }
            catch
            {
                // Ink visual capture is best effort.
            }
        }
        return result;
    }

    /// <summary>Snaps a page-space coordinate to the 8-point layout grid when
    /// the pointer is within four points of it.</summary>
    private static double Snap(double value)
    {
        var snapped = Math.Round(value / 8) * 8;
        return Math.Abs(snapped - value) <= 4 ? snapped : value;
    }

    private static void SetZ(Control control, int value) =>
        control.SetValue(Panel.ZIndexProperty, value);

    private void EnsureChild(Control control)
    {
        if (control.Parent is null) _canvas.Children.Add(control);
    }

    public void ScrollToItem(Guid itemId)
    {
        if (_itemViews.TryGetValue(itemId, out var view))
            view.BringIntoView();
    }
}

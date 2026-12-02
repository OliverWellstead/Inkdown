using System.Text.RegularExpressions;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Shapes;
using Avalonia.Layout;
using Avalonia.Media;

namespace Inkdown.Windows.Views;

public sealed class NoteGraphWindow : Window
{
    private static readonly Regex WikiLink = new(@"(?<!!)\[\[([^\]|#]+)", RegexOptions.Compiled);
    private readonly Workspace _workspace;
    private readonly Canvas _canvas;
    private readonly TextBlock _summary;

    public NoteGraphWindow(Workspace workspace)
    {
        _workspace = workspace;
        Title = "Note graph";
        Width = 980;
        Height = 740;
        MinWidth = 680;
        MinHeight = 480;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Background = new SolidColorBrush(Color.Parse("#F4F2EC"));
        _canvas = new Canvas { Background = Brushes.White };
        _summary = Ui.Label("", muted: true);
        BuildLayout();
        BuildGraph();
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
        titles.Children.Add(new TextBlock { Text = "Note graph", FontSize = 21, FontWeight = FontWeight.SemiBold });
        titles.Children.Add(_summary);
        header.Children.Add(titles);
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
            Margin = new Thickness(0, 12, 0, 8),
            Child = new ScrollViewer
            {
                Content = _canvas,
                HorizontalScrollBarVisibility = Avalonia.Controls.Primitives.ScrollBarVisibility.Auto,
                VerticalScrollBarVisibility = Avalonia.Controls.Primitives.ScrollBarVisibility.Auto,
            },
        };
        Grid.SetRow(card, 1);
        root.Children.Add(card);

        var footer = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto") };
        footer.Children.Add(new TextBlock
        {
            Text = "Each line is a [[wiki link]] between notes. Click a note to open it.",
            FontSize = 10.5,
            Foreground = new SolidColorBrush(Color.Parse("#8A857A")),
            VerticalAlignment = VerticalAlignment.Center,
        });
        var refresh = Ui.Button("Refresh", BuildGraph);
        Grid.SetColumn(refresh, 1);
        footer.Children.Add(refresh);
        Grid.SetRow(footer, 2);
        root.Children.Add(footer);
        Content = root;
    }

    private void BuildGraph()
    {
        _canvas.Children.Clear();
        var documents = _workspace.Library.Select(entry => entry.Document).ToList();
        var byTitle = new Dictionary<string, Core.CanvasDocument>(StringComparer.CurrentCultureIgnoreCase);
        foreach (var document in documents)
        {
            var title = document.Title.Trim();
            if (title.Length > 0 && !byTitle.ContainsKey(title)) byTitle[title] = document;
        }
        var edges = new HashSet<(Guid, Guid)>();
        foreach (var document in documents)
        {
            foreach (var paragraph in document.Paragraphs)
            {
                foreach (Match match in WikiLink.Matches(paragraph.Paragraph?.Markdown ?? ""))
                {
                    var target = match.Groups[1].Value.Trim();
                    if (target.Length == 0 || !byTitle.TryGetValue(target, out var other)) continue;
                    if (other.Id == document.Id) continue;
                    var pair = document.Id.CompareTo(other.Id) < 0
                        ? (document.Id, other.Id) : (other.Id, document.Id);
                    edges.Add(pair);
                }
            }
        }

        var count = Math.Max(1, documents.Count);
        var size = Math.Max(780, (int)Math.Ceiling(Math.Sqrt(count) * 210));
        _canvas.Width = size;
        _canvas.Height = size;
        var positions = Layout(documents, edges, size);

        foreach (var (from, to) in edges)
        {
            if (!positions.TryGetValue(from, out var start) || !positions.TryGetValue(to, out var end)) continue;
            var line = new Line
            {
                StartPoint = new Point(start.X + 75, start.Y + 18),
                EndPoint = new Point(end.X + 75, end.Y + 18),
                Stroke = new SolidColorBrush(Color.Parse(App.IsDark ? "#4A5148" : "#C8C2B5")),
                StrokeThickness = 1.2,
            };
            _canvas.Children.Add(line);
        }

        var activeId = _workspace.ActiveTab?.Document.Id;
        foreach (var document in documents)
        {
            if (!positions.TryGetValue(document.Id, out var position)) continue;
            var active = document.Id == activeId;
            var folder = _workspace.Library.FirstOrDefault(entry => entry.Document.Id == document.Id)?.Folder ?? "";
            var button = new Button
            {
                Content = new StackPanel
                {
                    Spacing = 1,
                    Children =
                    {
                        new TextBlock
                        {
                            Text = document.Title,
                            FontSize = 11.5,
                            FontWeight = FontWeight.SemiBold,
                            TextTrimming = TextTrimming.CharacterEllipsis,
                            MaxWidth = 150,
                        },
                        new TextBlock
                        {
                            Text = folder.Length == 0 ? "Top level" : folder,
                            FontSize = 9.5,
                            Foreground = new SolidColorBrush(Color.Parse(active ? "#DCEFE3" : "#8A857A")),
                            TextTrimming = TextTrimming.CharacterEllipsis,
                            MaxWidth = 150,
                        },
                    },
                },
                Width = 166,
                Padding = new Thickness(9, 6),
                CornerRadius = new CornerRadius(7),
                Background = new SolidColorBrush(Color.Parse(active
                    ? (App.IsDark ? "#2F6B4F" : "#3B7F5B")
                    : (App.IsDark ? "#242420" : "#F7F5EF"))),
                Foreground = new SolidColorBrush(Color.Parse(active
                    ? "#FFFFFF" : (App.IsDark ? "#E8E3D8" : "#33302A"))),
                BorderBrush = new SolidColorBrush(Color.Parse(active ? "#3B7F5B" : "#E0DACD")),
                BorderThickness = new Thickness(1),
            };
            ToolTip.SetTip(button, document.Title + (folder.Length > 0 ? "\n" + folder : ""));
            button.Click += (_, _) =>
            {
                _workspace.OpenNote(document.Id);
                Close();
            };
            Canvas.SetLeft(button, position.X);
            Canvas.SetTop(button, position.Y);
            _canvas.Children.Add(button);
        }
        _summary.Text = $"{documents.Count} notes · {edges.Count} link{(edges.Count == 1 ? "" : "s")}";
    }

    /// <summary>
    /// Deterministic force layout: repulsion between notes, spring attraction
    /// along links, and a gentle pull toward the centre.
    /// </summary>
    private static Dictionary<Guid, Point> Layout(List<Core.CanvasDocument> documents,
        HashSet<(Guid, Guid)> edges, int size)
    {
        var count = documents.Count;
        var points = new Dictionary<Guid, (double X, double Y)>();
        var center = size / 2.0;
        for (var index = 0; index < count; index++)
        {
            var angle = -Math.PI / 2 + index * (2 * Math.PI / Math.Max(1, count));
            var radius = Math.Min(center - 140, 70 + Math.Sqrt(index + 1) * 38);
            points[documents[index].Id] = (center + Math.Cos(angle) * radius,
                center + Math.Sin(angle) * radius);
        }

        var ids = documents.Select(document => document.Id).ToList();
        var cooling = 1.0;
        for (var iteration = 0; iteration < 180; iteration++)
        {
            var forces = ids.ToDictionary(id => id, _ => (X: 0.0, Y: 0.0));
            for (var i = 0; i < ids.Count; i++)
            {
                for (var j = i + 1; j < ids.Count; j++)
                {
                    var a = points[ids[i]];
                    var b = points[ids[j]];
                    var dx = a.X - b.X;
                    var dy = a.Y - b.Y;
                    var distance = Math.Max(12, Math.Sqrt(dx * dx + dy * dy));
                    var strength = 5200 / (distance * distance);
                    forces[ids[i]] = (forces[ids[i]].X + dx / distance * strength,
                        forces[ids[i]].Y + dy / distance * strength);
                    forces[ids[j]] = (forces[ids[j]].X - dx / distance * strength,
                        forces[ids[j]].Y - dy / distance * strength);
                }
            }
            foreach (var (from, to) in edges)
            {
                if (!points.TryGetValue(from, out var a) || !points.TryGetValue(to, out var b)) continue;
                var dx = b.X - a.X;
                var dy = b.Y - a.Y;
                var distance = Math.Max(12, Math.Sqrt(dx * dx + dy * dy));
                var strength = (distance - 190) * 0.012;
                forces[from] = (forces[from].X + dx / distance * strength,
                    forces[from].Y + dy / distance * strength);
                forces[to] = (forces[to].X - dx / distance * strength,
                    forces[to].Y - dy / distance * strength);
            }
            foreach (var id in ids)
            {
                var current = points[id];
                var gravity = 0.0016;
                var fx = forces[id].X + (center - current.X) * gravity;
                var fy = forces[id].Y + (center - current.Y) * gravity;
                points[id] = (
                    Math.Clamp(current.X + fx * cooling * 8, 110, size - 230),
                    Math.Clamp(current.Y + fy * cooling * 8, 70, size - 70));
            }
            cooling *= 0.985;
        }

        return points.ToDictionary(pair => pair.Key,
            pair => new Point(pair.Value.X, pair.Value.Y));
    }
}

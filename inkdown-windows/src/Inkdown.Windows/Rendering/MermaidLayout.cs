using System.Globalization;
using System.Text.RegularExpressions;
using Avalonia;
using Avalonia.Media;

namespace Inkdown.Windows.Rendering;

/// <summary>
/// A native layout for the Mermaid diagrams Inkdown notes commonly use:
/// top-down/left-right flowcharts and sequence diagrams. Unsupported diagram
/// types return null so the caller can keep the safe source-block fallback.
/// </summary>
public sealed class MermaidLayout
{
    private static readonly FontFamily Family = new("Segoe UI");
    private static readonly Regex FlowHeader = new(
        @"^(flowchart|graph)\s+(TD|TB|BT|LR|RL)\s*$", RegexOptions.IgnoreCase | RegexOptions.Compiled);
    private static readonly Regex Edge = new(
        @"^(?<from>[A-Za-z0-9_]+)\s*(?<arrow>-->|---|==>|-\.->|--x|--o)\s*(?:\|(?<label>[^|]*)\|)?\s*(?<to>[A-Za-z0-9_]+)",
        RegexOptions.Compiled);
    private static readonly Regex TextEdge = new(
        @"^(?<from>[A-Za-z0-9_]+)\s*--\s*(?<label>[^>-]+?)\s*-->\s*(?<to>[A-Za-z0-9_]+)",
        RegexOptions.Compiled);
    private static readonly Regex NodeDefinition = new(
        @"(?<id>[A-Za-z0-9_]+)\s*(?<shape>\[\[(?<l1>[^\]]*)\]\]|\(\((?<l2>[^)]*)\)\)|\[(?<l3>[^\]]*)\]|\((?<l4>[^)]*)\)|\{(?<l5>[^}]*)\})",
        RegexOptions.Compiled);
    private static readonly Regex Message = new(
        @"^(?<from>[A-Za-z0-9_]+)\s*(?<arrow>-->>|->>|-->|->|--x|--\))\s*(?<to>[A-Za-z0-9_]+)\s*:\s*(?<text>.*)$",
        RegexOptions.Compiled);

    private readonly Diagram _diagram;
    private readonly double _scale;

    private MermaidLayout(Diagram diagram, double scale)
    {
        _diagram = diagram;
        _scale = scale;
        Width = diagram.Width * scale;
        Height = diagram.Height * scale;
    }

    public double Width { get; }
    public double Height { get; }

    public void Draw(DrawingContext context, double x, double y, IBrush text, IBrush muted,
        IBrush accent, IBrush fill, bool dark)
    {
        using var clip = context.PushClip(new Rect(x, y, Width, Height));
        _diagram.Draw(context, x, y, _scale, text, muted, accent, fill, dark);
    }

    public static MermaidLayout? TryCreate(string source, double fontSize, double maxWidth)
    {
        var lines = (source ?? "").Replace("\r", "").Split('\n')
            .Select(line => line.Trim())
            .Where(line => line.Length > 0 && !line.StartsWith("%%"))
            .ToList();
        if (lines.Count < 2) return null;
        var header = FlowHeader.Match(lines[0]);
        Diagram? diagram = null;
        if (header.Success)
        {
            diagram = Flowchart.Parse(lines.Skip(1).ToList(), header.Groups[2].Value,
                Math.Max(8, fontSize));
        }
        else if (lines[0].StartsWith("sequenceDiagram", StringComparison.OrdinalIgnoreCase))
        {
            diagram = Sequence.Parse(lines.Skip(1).ToList(), Math.Max(8, fontSize));
        }
        if (diagram is null || diagram.Width <= 0 || diagram.Height <= 0) return null;
        var scale = diagram.Width > maxWidth && maxWidth > 0
            ? Math.Max(0.35, maxWidth / diagram.Width)
            : 1.0;
        return new MermaidLayout(diagram, scale);
    }

    // MARK: - Shared helpers

    private static FormattedText Text(string value, double size, IBrush brush) =>
        new(value, CultureInfo.CurrentCulture, FlowDirection.LeftToRight,
            new Typeface(Family), size, brush);

    private static (double Width, double Height) Measure(string value, double size)
    {
        var text = Text(value, size, Brushes.Black);
        return (text.Width, text.Height);
    }

    private abstract class Diagram
    {
        public double Width { get; protected set; }
        public double Height { get; protected set; }
        public abstract void Draw(DrawingContext context, double x, double y, double scale,
            IBrush text, IBrush muted, IBrush accent, IBrush fill, bool dark);
    }

    private sealed class Flowchart : Diagram
    {
        private sealed class Node
        {
            public string Id = "";
            public string Label = "";
            public string Shape = "rect";
            public int Order;
            public int Rank;
            public double X;
            public double Y;
            public double Width;
            public double Height;
        }

        private sealed record Link(Node From, Node To, string Label, string Arrow);

        private readonly List<Node> _nodes = new();
        private readonly List<Link> _links = new();
        private readonly bool _vertical;
        private readonly bool _reverse;
        private readonly double _fontSize;

        private Flowchart(bool vertical, bool reverse, double fontSize)
        {
            _vertical = vertical;
            _reverse = reverse;
            _fontSize = fontSize;
        }

        public static Flowchart? Parse(List<string> lines, string direction, double fontSize)
        {
            var chart = new Flowchart(direction is "TD" or "TB" or "BT",
                direction is "BT" or "RL", fontSize);
            var byId = new Dictionary<string, Node>(StringComparer.Ordinal);
            Node NodeFor(string id)
            {
                if (byId.TryGetValue(id, out var node)) return node;
                node = new Node { Id = id, Label = id, Order = chart._nodes.Count };
                byId[id] = node;
                chart._nodes.Add(node);
                return node;
            }

            foreach (var raw in lines)
            {
                foreach (var part in raw.Split(';', StringSplitOptions.RemoveEmptyEntries))
                {
                    var line = part.Trim();
                    if (line.Length == 0) continue;
                    foreach (Match definition in NodeDefinition.Matches(line))
                    {
                        var id = definition.Groups["id"].Value;
                        var nodeLabel = new[] { "l1", "l2", "l3", "l4", "l5" }
                            .Select(group => definition.Groups[group].Value)
                            .FirstOrDefault(value => value.Length > 0) ?? id;
                        var shape = definition.Groups["shape"].Value;
                        var node = NodeFor(id);
                        node.Label = Clean(nodeLabel);
                        node.Shape = shape.StartsWith("[[") ? "round"
                            : shape.StartsWith("((") ? "circle"
                            : shape.StartsWith("{") ? "diamond"
                            : shape.StartsWith("(") ? "round" : "rect";
                    }
                    var edge = Edge.Match(line);
                    if (!edge.Success) edge = TextEdge.Match(line);
                    if (!edge.Success) continue;
                    var from = NodeFor(edge.Groups["from"].Value);
                    var to = NodeFor(edge.Groups["to"].Value);
                    var label = edge.Groups["label"].Success ? Clean(edge.Groups["label"].Value) : "";
                    chart._links.Add(new Link(from, to, label, edge.Groups["arrow"].Value));
                }
            }
            if (chart._nodes.Count == 0) return null;
            chart.Layout();
            return chart;
        }

        private static string Clean(string value) =>
            value.Trim().Trim('"').Replace(":::class", "").Trim();

        private void Layout()
        {
            var rank = _nodes.ToDictionary(node => node.Id, _ => 0);
            for (var pass = 0; pass < _nodes.Count; pass++)
            {
                foreach (var link in _links)
                {
                    if (link.From == link.To) continue;
                    rank[link.To.Id] = Math.Min(_nodes.Count,
                        Math.Max(rank[link.To.Id], rank[link.From.Id] + 1));
                }
            }
            foreach (var node in _nodes)
            {
                node.Rank = rank[node.Id];
                var size = Measure(node.Label, _fontSize);
                node.Width = Math.Max(56, size.Width + 22);
                node.Height = node.Shape == "diamond" ? Math.Max(44, size.Height + 22)
                    : Math.Max(28, size.Height + 14);
            }

            var groups = _nodes.GroupBy(node => node.Rank)
                .OrderBy(group => group.Key).Select(group => group.OrderBy(node => node.Order).ToList())
                .ToList();
            if (_reverse) groups.Reverse();
            const double nodeGap = 26;
            const double rankGap = 38;
            var rankExtent = new List<double>();
            if (_vertical)
            {
                Width = groups.Select(group => group.Sum(node => node.Width)
                    + nodeGap * Math.Max(0, group.Count - 1)).DefaultIfEmpty(0).Max();
                var y = 0.0;
                foreach (var group in groups)
                {
                    var groupWidth = group.Sum(node => node.Width) + nodeGap * Math.Max(0, group.Count - 1);
                    var x = (Width - groupWidth) / 2;
                    var height = group.Max(node => node.Height);
                    foreach (var node in group)
                    {
                        node.X = x;
                        node.Y = y + (height - node.Height) / 2;
                        x += node.Width + nodeGap;
                    }
                    y += height + rankGap;
                    rankExtent.Add(height);
                }
                Height = y - rankGap;
            }
            else
            {
                Height = groups.Select(group => group.Sum(node => node.Height)
                    + nodeGap * Math.Max(0, group.Count - 1)).DefaultIfEmpty(0).Max();
                var x = 0.0;
                foreach (var group in groups)
                {
                    var groupHeight = group.Sum(node => node.Height) + nodeGap * Math.Max(0, group.Count - 1);
                    var y = (Height - groupHeight) / 2;
                    var width = group.Max(node => node.Width);
                    foreach (var node in group)
                    {
                        node.X = x + (width - node.Width) / 2;
                        node.Y = y;
                        y += node.Height + nodeGap;
                    }
                    x += width + rankGap;
                    rankExtent.Add(width);
                }
                Width = x - rankGap;
            }
        }

        public override void Draw(DrawingContext context, double x, double y, double scale,
            IBrush textBrush, IBrush muted, IBrush accent, IBrush fill, bool dark)
        {
            var border = new Pen(accent, Math.Max(0.8, 1.1 * scale));
            foreach (var link in _links)
            {
                var start = new Point(x + (link.From.X + link.From.Width / 2) * scale,
                    y + (_vertical ? link.From.Y + link.From.Height : link.From.Y + link.From.Height / 2) * scale);
                var end = new Point(x + (link.To.X + link.To.Width / 2) * scale,
                    y + (_vertical ? link.To.Y : link.To.Y + link.To.Height / 2) * scale);
                if (_vertical && link.To.Rank <= link.From.Rank)
                {
                    var side = link.To.X < link.From.X ? -1 : 1;
                    var middleX = x + (link.From.X + link.From.Width / 2 + side * 22) * scale;
                    context.DrawLine(border, start, new Point(middleX, start.Y));
                    context.DrawLine(border, new Point(middleX, start.Y), new Point(middleX, end.Y));
                    context.DrawLine(border, new Point(middleX, end.Y), end);
                }
                else if (_vertical)
                {
                    context.DrawLine(border, start, end);
                }
                else
                {
                    context.DrawLine(border, start, end);
                }
                DrawArrow(context, border, end, start);
                if (link.Label.Length > 0)
                {
                    var label = Text(link.Label, Math.Max(7, _fontSize * 0.78 * scale), muted);
                    var middle = new Point((start.X + end.X) / 2 - label.Width / 2,
                        (start.Y + end.Y) / 2 - label.Height / 2);
                    context.DrawRectangle(fill, null,
                        new Rect(middle.X - 2, middle.Y - 1, label.Width + 4, label.Height + 2));
                    context.DrawText(label, middle);
                }
            }

            foreach (var node in _nodes)
            {
                var rect = new Rect(x + node.X * scale, y + node.Y * scale,
                    node.Width * scale, node.Height * scale);
                switch (node.Shape)
                {
                    case "diamond":
                    {
                        var geometry = new StreamGeometry();
                        using (var ctx = geometry.Open())
                        {
                            ctx.BeginFigure(new Point(rect.Center.X, rect.Top), true);
                            ctx.LineTo(new Point(rect.Right, rect.Center.Y));
                            ctx.LineTo(new Point(rect.Center.X, rect.Bottom));
                            ctx.LineTo(new Point(rect.Left, rect.Center.Y));
                            ctx.EndFigure(true);
                        }
                        context.DrawGeometry(fill, border, geometry);
                        break;
                    }
                    case "circle":
                        context.DrawEllipse(fill, border, rect.Center, rect.Width / 2, rect.Height / 2);
                        break;
                    case "round":
                        context.DrawRectangle(fill, border, rect, rect.Height / 2, rect.Height / 2);
                        break;
                    default:
                        context.DrawRectangle(fill, border, rect, 5, 5);
                        break;
                }
                var label = Text(node.Label, Math.Max(7, _fontSize * scale), textBrush);
                context.DrawText(label, new Point(rect.Center.X - label.Width / 2,
                    rect.Center.Y - label.Height / 2));
            }
        }

        public static void DrawArrow(DrawingContext context, Pen pen, Point tip, Point from)
        {
            var angle = Math.Atan2(tip.Y - from.Y, tip.X - from.X);
            const double length = 7;
            context.DrawLine(pen, tip, new Point(tip.X - Math.Cos(angle - 0.42) * length,
                tip.Y - Math.Sin(angle - 0.42) * length));
            context.DrawLine(pen, tip, new Point(tip.X - Math.Cos(angle + 0.42) * length,
                tip.Y - Math.Sin(angle + 0.42) * length));
        }
    }

    private sealed class Sequence : Diagram
    {
        private sealed record Actor(string Name, string Label, double X, double Width);

        private sealed record Step(string From, string To, string Text, string Arrow);

        private readonly List<Actor> _actors = new();
        private readonly List<Step> _steps = new();
        private readonly double _fontSize;

        private Sequence(double fontSize) => _fontSize = fontSize;

        public static Sequence? Parse(List<string> lines, double fontSize)
        {
            var diagram = new Sequence(fontSize);
            var byId = new Dictionary<string, Actor>(StringComparer.Ordinal);
            Actor ActorFor(string id)
            {
                if (byId.TryGetValue(id, out var actor)) return actor;
                actor = new Actor(id, id, 0, 0);
                byId[id] = actor;
                diagram._actors.Add(actor);
                return actor;
            }

            foreach (var raw in lines)
            {
                var line = raw.Trim();
                if (line.Length == 0 || line.StartsWith("%%")) continue;
                if (line.StartsWith("participant ", StringComparison.OrdinalIgnoreCase)
                    || line.StartsWith("actor ", StringComparison.OrdinalIgnoreCase))
                {
                    var body = line[(line.IndexOf(' ') + 1)..];
                    var asIndex = body.IndexOf(" as ", StringComparison.OrdinalIgnoreCase);
                    var id = asIndex < 0 ? body.Trim() : body[..asIndex].Trim();
                    var label = asIndex < 0 ? id : body[(asIndex + 4)..].Trim();
                    ActorFor(id);
                    var replacement = new Actor(id, label, 0, 0);
                    var actorIndex = diagram._actors.FindIndex(actor => actor.Name == id);
                    if (actorIndex >= 0) diagram._actors[actorIndex] = replacement;
                    else diagram._actors.Add(replacement);
                    byId[id] = replacement;
                    continue;
                }
                if (line.StartsWith("Note ", StringComparison.OrdinalIgnoreCase)) continue;
                var message = Message.Match(line);
                if (!message.Success) continue;
                var from = ActorFor(CleanId(message.Groups["from"].Value));
                var to = ActorFor(CleanId(message.Groups["to"].Value));
                diagram._steps.Add(new Step(from.Name, to.Name, message.Groups["text"].Value.Trim(),
                    message.Groups["arrow"].Value));
            }
            if (diagram._actors.Count == 0) return null;
            diagram.Layout();
            return diagram;
        }

        private static string CleanId(string value) => value.Trim();

        private void Layout()
        {
            const double gap = 36;
            var x = 0.0;
            for (var index = 0; index < _actors.Count; index++)
            {
                var actor = _actors[index];
                var size = Measure(actor.Label, _fontSize);
                var width = Math.Max(70, size.Width + 24);
                _actors[index] = actor with { X = x, Width = width };
                x += width + gap;
            }
            Width = Math.Max(0, x - gap);
            Height = 54 + _steps.Count * 38 + 18;
        }

        public override void Draw(DrawingContext context, double x, double y, double scale,
            IBrush textBrush, IBrush muted, IBrush accent, IBrush fill, bool dark)
        {
            var border = new Pen(accent, Math.Max(0.8, 1.0 * scale));
            var actorById = _actors.ToDictionary(actor => actor.Name, StringComparer.Ordinal);
            var top = y;
            foreach (var actor in _actors)
            {
                var rect = new Rect(x + actor.X * scale, top,
                    actor.Width * scale, 26 * scale);
                context.DrawRectangle(fill, border, rect, 4, 4);
                var label = Text(actor.Label, Math.Max(7, _fontSize * scale), textBrush);
                context.DrawText(label, new Point(rect.Center.X - label.Width / 2,
                    rect.Center.Y - label.Height / 2));
                context.DrawLine(new Pen(muted, Math.Max(0.6, 0.8 * scale),
                        new DashStyle(new double[] { 3, 4 }, 0)),
                    new Point(rect.Center.X, rect.Bottom),
                    new Point(rect.Center.X, y + Height * scale));
            }
            var stepY = top + 54 * scale;
            foreach (var step in _steps)
            {
                if (!actorById.TryGetValue(step.From, out var from)
                    || !actorById.TryGetValue(step.To, out var to)) continue;
                var startX = x + (from.X + from.Width / 2) * scale;
                var endX = x + (to.X + to.Width / 2) * scale;
                var start = new Point(startX, stepY);
                var end = new Point(endX, stepY);
                context.DrawLine(border, start, end);
                Flowchart.DrawArrow(context, border, end, start);
                if (step.Text.Length > 0)
                {
                    var label = Text(step.Text, Math.Max(7, _fontSize * 0.8 * scale), muted);
                    var labelY = stepY - label.Height - 1;
                    context.DrawRectangle(fill, null,
                        new Rect((startX + endX) / 2 - label.Width / 2 - 2, labelY - 1,
                            label.Width + 4, label.Height + 2));
                    context.DrawText(label,
                        new Point((startX + endX) / 2 - label.Width / 2, labelY));
                }
                stepY += 38 * scale;
            }
        }
    }
}

using System.Globalization;
using System.Text;
using Avalonia;
using Avalonia.Media;
using Inkdown.Core;

namespace Inkdown.Windows.Rendering;

/// <summary>
/// A small native TeX layout engine for display mathematics. It covers the
/// constructs used by Inkdown notes: fractions, radicals, scripts, large
/// operators with limits, matrices, delimited groups, accents, and text runs.
/// Unknown commands fall back to the shared Unicode mapping.
/// </summary>
public sealed class MathLayout
{
    private static readonly FontFamily MathFamily = new("Cambria Math, Times New Roman");
    private static readonly FontFamily TextFamily = new("Segoe UI");

    private readonly MathNode _root;

    private MathLayout(MathNode root)
    {
        _root = root;
        Width = root.Width;
        Ascent = root.Ascent;
        Descent = root.Descent;
    }

    public double Width { get; }
    public double Ascent { get; }
    public double Descent { get; }
    public double Height => Ascent + Descent;

    public static MathLayout? TryCreate(string latex, double fontSize, bool display)
    {
        try
        {
            var parser = new Parser(latex ?? "", fontSize, display);
            var root = parser.Parse();
            return root.Width <= 0 ? null : new MathLayout(root);
        }
        catch
        {
            return null;
        }
    }

    public void Draw(DrawingContext context, double x, double baseline, IBrush brush) =>
        _root.Draw(context, x, baseline, brush);

    // MARK: - Nodes

    private abstract class MathNode
    {
        public double Width { get; protected set; }
        public double Ascent { get; protected set; }
        public double Descent { get; protected set; }
        public double Height => Ascent + Descent;

        public abstract void Draw(DrawingContext context, double x, double baseline, IBrush brush);
    }

    private sealed class GlyphNode : MathNode
    {
        private readonly string _value;
        private readonly double _size;
        private readonly FontWeight _weight;
        private readonly FontStyle _style;
        private readonly FontFamily _family;

        public GlyphNode(string value, double size, FontWeight weight = FontWeight.Normal,
            FontStyle style = FontStyle.Normal, FontFamily? family = null)
        {
            _value = value;
            _size = size;
            _weight = weight;
            _style = style;
            _family = family ?? MathFamily;
            var metrics = Measure(value, size, weight, style, _family);
            Width = metrics.Width;
            Ascent = metrics.Ascent;
            Descent = metrics.Descent;
        }

        public override void Draw(DrawingContext context, double x, double baseline, IBrush brush)
        {
            var text = MakeText(_value, _size, _weight, _style, _family, brush);
            context.DrawText(text, new Point(x, baseline - text.Baseline));
        }
    }

    private sealed class SpaceNode : MathNode
    {
        public SpaceNode(double width) => Width = width;
        public override void Draw(DrawingContext context, double x, double baseline, IBrush brush) { }
    }

    private sealed class RowNode : MathNode
    {
        private readonly List<MathNode> _children;
        private readonly double _gap;

        public RowNode(List<MathNode> children, double gap)
        {
            _children = children;
            _gap = gap;
            Recompute();
        }

        private void Recompute()
        {
            Width = _children.Sum(child => child.Width) + _gap * Math.Max(0, _children.Count - 1);
            Ascent = _children.Count == 0 ? 0 : _children.Max(child => child.Ascent);
            Descent = _children.Count == 0 ? 0 : _children.Max(child => child.Descent);
        }

        public override void Draw(DrawingContext context, double x, double baseline, IBrush brush)
        {
            foreach (var child in _children)
            {
                child.Draw(context, x, baseline, brush);
                x += child.Width + _gap;
            }
        }
    }

    private sealed class ScriptNode : MathNode
    {
        private readonly MathNode _base;
        private readonly MathNode? _sup;
        private readonly MathNode? _sub;

        public ScriptNode(MathNode root, MathNode? sup, MathNode? sub)
        {
            _base = root;
            _sup = sup;
            _sub = sub;
            var lift = sup is null ? 0 : Math.Max(0, sup.Height - root.Ascent * 0.18);
            var drop = sub is null ? 0 : Math.Max(0, sub.Height - root.Descent * 0.18);
            Ascent = root.Ascent + lift * 0.55;
            Descent = root.Descent + drop * 0.45;
            var scriptWidth = Math.Max(sup?.Width ?? 0, sub?.Width ?? 0);
            Width = root.Width + (scriptWidth > 0 ? scriptWidth + root.Width * 0.04 : 0);
        }

        public override void Draw(DrawingContext context, double x, double baseline, IBrush brush)
        {
            _base.Draw(context, x, baseline, brush);
            var scriptX = x + _base.Width + _base.Width * 0.02;
            if (_sup is not null)
                _sup.Draw(context, scriptX, baseline - _base.Ascent * 0.62, brush);
            if (_sub is not null)
                _sub.Draw(context, scriptX, baseline + _sub.Ascent * 0.82 + _base.Descent * 0.15, brush);
        }
    }

    private sealed class FractionNode : MathNode
    {
        private readonly MathNode _numerator;
        private readonly MathNode _denominator;
        private readonly double _padding;
        private readonly double _gap;
        private readonly double _rule;

        public FractionNode(MathNode numerator, MathNode denominator, double size)
        {
            _numerator = numerator;
            _denominator = denominator;
            _padding = size * 0.18;
            _gap = size * 0.18;
            _rule = Math.Max(1, size * 0.055);
            Width = Math.Max(numerator.Width, denominator.Width) + _padding * 2;
            Ascent = numerator.Height + _gap + _rule;
            Descent = denominator.Height + _gap;
        }

        public override void Draw(DrawingContext context, double x, double baseline, IBrush brush)
        {
            var center = x + Width / 2;
            _numerator.Draw(context, center - _numerator.Width / 2,
                baseline - _gap - _rule - _numerator.Descent, brush);
            _denominator.Draw(context, center - _denominator.Width / 2,
                baseline + _gap + _denominator.Ascent, brush);
            var y = baseline - _rule / 2;
            context.DrawLine(new Pen(brush, _rule),
                new Point(x + _padding * 0.4, y), new Point(x + Width - _padding * 0.4, y));
        }
    }

    private sealed class RootNode : MathNode
    {
        private readonly MathNode _content;
        private readonly MathNode? _index;
        private readonly double _size;
        private readonly GlyphNode _radical;

        public RootNode(MathNode content, MathNode? index, double size)
        {
            _content = content;
            _index = index;
            _size = size;
            var scaled = Math.Max(size, content.Height * 1.05);
            _radical = new GlyphNode("√", scaled);
            var indexWidth = index?.Width ?? 0;
            Width = _radical.Width + content.Width + size * 0.08 + indexWidth;
            Ascent = Math.Max(content.Ascent + size * 0.16, _radical.Ascent);
            Descent = Math.Max(content.Descent, _radical.Descent);
        }

        public override void Draw(DrawingContext context, double x, double baseline, IBrush brush)
        {
            var radicalX = x + (_index?.Width ?? 0);
            _index?.Draw(context, x, baseline - _size * 0.75, brush);
            _radical.Draw(context, radicalX, baseline, brush);
            var contentX = radicalX + _radical.Width + _size * 0.02;
            _content.Draw(context, contentX, baseline, brush);
            var ruleY = baseline - _content.Ascent - _size * 0.06;
            context.DrawLine(new Pen(brush, Math.Max(1, _size * 0.045)),
                new Point(contentX, ruleY),
                new Point(contentX + _content.Width + _size * 0.06, ruleY));
        }
    }

    private sealed class DelimitedNode : MathNode
    {
        private readonly MathNode _content;
        private readonly string _left;
        private readonly string _right;
        private readonly double _size;
        private readonly double _delimiterSize;
        private readonly (double Width, double Ascent, double Descent) _leftMetrics;
        private readonly (double Width, double Ascent, double Descent) _rightMetrics;

        public DelimitedNode(MathNode content, string left, string right, double size)
        {
            _content = content;
            _left = left;
            _right = right;
            _size = size;
            _delimiterSize = Math.Max(size, content.Height * 0.95);
            _leftMetrics = Measure(left, _delimiterSize, FontWeight.Normal, FontStyle.Normal, MathFamily);
            _rightMetrics = Measure(right, _delimiterSize, FontWeight.Normal, FontStyle.Normal, MathFamily);
            Width = _leftMetrics.Width + content.Width + _rightMetrics.Width + size * 0.16;
            Ascent = Math.Max(content.Ascent, Math.Max(_leftMetrics.Ascent, _rightMetrics.Ascent));
            Descent = Math.Max(content.Descent, Math.Max(_leftMetrics.Descent, _rightMetrics.Descent));
        }

        public override void Draw(DrawingContext context, double x, double baseline, IBrush brush)
        {
            if (_left.Length > 0)
            {
                var text = MakeText(_left, _delimiterSize, FontWeight.Normal, FontStyle.Normal, MathFamily, brush);
                context.DrawText(text, new Point(x, baseline - text.Baseline));
            }
            var contentX = x + _leftMetrics.Width + _size * 0.08;
            _content.Draw(context, contentX, baseline, brush);
            if (_right.Length > 0)
            {
                var text = MakeText(_right, _delimiterSize, FontWeight.Normal, FontStyle.Normal, MathFamily, brush);
                context.DrawText(text, new Point(contentX + _content.Width + _size * 0.08, baseline - text.Baseline));
            }
        }
    }

    private sealed class BigOperatorNode : MathNode
    {
        private readonly GlyphNode _symbol;
        private readonly double _size;
        private MathNode? _above;
        private MathNode? _below;

        public BigOperatorNode(string symbol, double size)
        {
            _symbol = new GlyphNode(symbol, size * 1.45);
            _size = size;
            Recompute();
        }

        public void SetLimit(bool above, MathNode limit)
        {
            if (above) _above = limit;
            else _below = limit;
            Recompute();
        }

        private void Recompute()
        {
            Ascent = _symbol.Ascent + (_above is null ? 0 : _above.Height + _size * 0.12);
            Descent = _symbol.Descent + (_below is null ? 0 : _below.Height + _size * 0.12);
            Width = new[] { _symbol.Width, _above?.Width ?? 0, _below?.Width ?? 0 }.Max();
        }

        public override void Draw(DrawingContext context, double x, double baseline, IBrush brush)
        {
            _symbol.Draw(context, x + (Width - _symbol.Width) / 2, baseline, brush);
            if (_above is not null)
                _above.Draw(context, x + (Width - _above.Width) / 2,
                    baseline - _symbol.Ascent - _size * 0.12 - _above.Descent, brush);
            if (_below is not null)
                _below.Draw(context, x + (Width - _below.Width) / 2,
                    baseline + _symbol.Descent + _size * 0.12 + _below.Ascent, brush);
        }
    }

    private sealed class AccentNode : MathNode
    {
        private readonly MathNode _content;
        private readonly string _accent;
        private readonly double _size;
        private readonly GlyphNode _mark;

        public AccentNode(MathNode content, string accent, double size)
        {
            _content = content;
            _accent = accent;
            _size = size;
            _mark = new GlyphNode(accent, size * 0.9);
            Width = Math.Max(content.Width, _mark.Width);
            Ascent = content.Ascent + _mark.Height * 0.7;
            Descent = content.Descent;
        }

        public override void Draw(DrawingContext context, double x, double baseline, IBrush brush)
        {
            _content.Draw(context, x + (Width - _content.Width) / 2, baseline, brush);
            _mark.Draw(context, x + (Width - _mark.Width) / 2,
                baseline - _content.Ascent - _size * 0.02, brush);
        }
    }

    private sealed class MatrixNode : MathNode
    {
        private readonly List<List<MathNode>> _rows;
        private readonly List<double> _columnWidths = new();
        private readonly List<double> _rowHeights = new();
        private readonly double _gap;
        private readonly double _rowGap;

        public MatrixNode(List<List<MathNode>> rows, double size)
        {
            _rows = rows;
            _gap = size * 0.45;
            _rowGap = size * 0.25;
            var columns = rows.Count == 0 ? 0 : rows.Max(row => row.Count);
            for (var column = 0; column < columns; column++)
                _columnWidths.Add(rows.Max(row => column < row.Count ? row[column].Width : 0));
            foreach (var row in rows)
                _rowHeights.Add(row.Count == 0 ? 0 : row.Max(cell => cell.Height));
            Width = _columnWidths.Sum() + _gap * Math.Max(0, columns - 1);
            var total = _rowHeights.Sum() + _rowGap * Math.Max(0, rows.Count - 1);
            Ascent = total / 2 + size * 0.12;
            Descent = total / 2 - size * 0.12;
        }

        public override void Draw(DrawingContext context, double x, double baseline, IBrush brush)
        {
            var top = baseline - Ascent;
            for (var rowIndex = 0; rowIndex < _rows.Count; rowIndex++)
            {
                var row = _rows[rowIndex];
                var rowBaseline = top + _rowHeights[rowIndex] / 2 + _rows[rowIndex]
                    .Select(cell => cell.Height).DefaultIfEmpty(0).Max() / 2;
                var cellX = x;
                for (var column = 0; column < _columnWidths.Count; column++)
                {
                    if (column < row.Count)
                        row[column].Draw(context, cellX + (_columnWidths[column] - row[column].Width) / 2,
                            rowBaseline, brush);
                    cellX += _columnWidths[column] + _gap;
                }
                top += _rowHeights[rowIndex] + _rowGap;
            }
        }
    }

    // MARK: - Parser

    private sealed class Parser
    {
        private readonly string _source;
        private readonly double _size;
        private readonly bool _display;
        private int _index;

        public Parser(string source, double size, bool display)
        {
            _source = source;
            _size = Math.Max(6, size);
            _display = display;
        }

        public MathNode Parse() => ParseRow();

        private bool AtEnd => _index >= _source.Length;

        private char Current => AtEnd ? '\0' : _source[_index];

        private bool StartsWith(string value) =>
            _index <= _source.Length - value.Length
            && string.CompareOrdinal(_source, _index, value, 0, value.Length) == 0;

        private void SkipSpaces()
        {
            while (!AtEnd && char.IsWhiteSpace(Current)) _index++;
        }

        private MathNode ParseRow()
        {
            var nodes = new List<MathNode>();
            while (!AtEnd)
            {
                if (Current is '}' or '&') break;
                if (StartsWith("\\\\") || StartsWith("\\right") || StartsWith("\\end")) break;
                if (char.IsWhiteSpace(Current)) { _index++; continue; }
                var atom = ParseAtom();
                atom = ParseScripts(atom);
                if (atom.Width > 0 || atom.Height > 0) nodes.Add(atom);
            }
            return new RowNode(nodes, _size * 0.035);
        }

        private MathNode ParseScripts(MathNode root)
        {
            MathNode current = root;
            while (!AtEnd && (Current == '^' || Current == '_'))
            {
                var above = Current == '^';
                _index++;
                SkipSpaces();
                var script = ParseScriptAtom();
                if (current is BigOperatorNode big && _display)
                {
                    big.SetLimit(above, script);
                }
                else
                {
                    current = new ScriptNode(current,
                        above ? script : null,
                        above ? null : script);
                }
            }
            return current;
        }

        private MathNode ParseScriptAtom()
        {
            if (AtEnd) return new SpaceNode(0);
            if (Current == '{')
            {
                _index++;
                var row = ParseRow();
                if (!AtEnd && Current == '}') _index++;
                return row;
            }
            return ParseAtom();
        }

        private MathNode ParseGroup()
        {
            SkipSpaces();
            if (AtEnd) return new SpaceNode(0);
            if (Current != '{') return ParseAtom();
            _index++;
            var row = ParseRow();
            if (!AtEnd && Current == '}') _index++;
            return row;
        }

        private string ReadRawGroup()
        {
            SkipSpaces();
            if (AtEnd || Current != '{') return ReadSingleToken();
            _index++;
            var depth = 1;
            var builder = new StringBuilder();
            while (!AtEnd)
            {
                var character = Current;
                _index++;
                if (character == '{') depth++;
                else if (character == '}')
                {
                    depth--;
                    if (depth == 0) break;
                }
                builder.Append(character);
            }
            return builder.ToString();
        }

        private string ReadSingleToken()
        {
            SkipSpaces();
            if (AtEnd) return "";
            if (Current == '\\')
            {
                _index++;
                if (AtEnd) return "";
                if (char.IsLetter(Current))
                {
                    var start = _index;
                    while (!AtEnd && char.IsLetter(Current)) _index++;
                    return _source[start.._index];
                }
                var token = Current.ToString();
                _index++;
                return token;
            }
            var value = Current.ToString();
            _index++;
            return value;
        }

        private MathNode ParseAtom()
        {
            if (AtEnd) return new SpaceNode(0);
            var character = Current;
            if (character == '{')
            {
                _index++;
                var row = ParseRow();
                if (!AtEnd && Current == '}') _index++;
                return row;
            }
            if (character == '\\')
            {
                _index++;
                if (AtEnd) return new SpaceNode(0);
                var command = char.IsLetter(Current) ? ReadLetters() : ReadSymbolCommand();
                return ParseCommand(command);
            }
            if (character is '^' or '_')
            {
                _index++;
                var script = ParseScriptAtom();
                return new ScriptNode(new SpaceNode(0),
                    character == '^' ? script : null,
                    character == '_' ? script : null);
            }
            _index++;
            if (character == '~') return new SpaceNode(_size * 0.35);
            if (character == '&') return new SpaceNode(0);
            if (character == '-') character = '−';
            var glyph = new GlyphNode(character.ToString(), _size,
                style: char.IsLetter(character) ? FontStyle.Italic : FontStyle.Normal);
            return glyph;
        }

        private string ReadLetters()
        {
            var start = _index;
            while (!AtEnd && char.IsLetter(Current)) _index++;
            return _source[start.._index];
        }

        private string ReadSymbolCommand()
        {
            var symbol = Current.ToString();
            _index++;
            return symbol switch
            {
                "{" => "{",
                "}" => "}",
                "_" => "_",
                "%" => "%",
                "," => "thinspace",
                ";" => "medspace",
                "!" => "negspace",
                " " => "space",
                _ => symbol,
            };
        }

        private MathNode ParseCommand(string command)
        {
            switch (command)
            {
                case "frac":
                case "dfrac":
                case "tfrac":
                {
                    var numerator = ParseGroup();
                    var denominator = ParseGroup();
                    return new FractionNode(numerator, denominator, _size);
                }
                case "sqrt":
                {
                    SkipSpaces();
                    MathNode? index = null;
                    if (!AtEnd && Current == '[')
                    {
                        _index++;
                        index = ParseRow();
                        if (!AtEnd && Current == ']') _index++;
                    }
                    return new RootNode(ParseGroup(), index, _size);
                }
                case "left":
                {
                    var left = ParseDelimiter();
                    var content = ParseRow();
                    var right = "";
                    if (StartsWith("\\right"))
                    {
                        _index += "\\right".Length;
                        right = ParseDelimiter();
                    }
                    return new DelimitedNode(content, left, right, _size);
                }
                case "right":
                {
                    var delimiter = ParseDelimiter();
                    return new GlyphNode(delimiter, _size);
                }
                case "begin":
                    return ParseEnvironment();
                case "text":
                case "textrm":
                case "mathrm":
                    return TextNode(ReadRawGroup(), FontWeight.Normal, FontStyle.Normal);
                case "mathbf":
                case "textbf":
                    return TextNode(ReadRawGroup(), FontWeight.SemiBold, FontStyle.Normal);
                case "mathit":
                    return TextNode(ReadRawGroup(), FontWeight.Normal, FontStyle.Italic);
                case "operatorname":
                    return new GlyphNode(ReadRawGroup(), _size, FontWeight.Normal, FontStyle.Normal, TextFamily);
                case "mathbb":
                    return TextNode(MathBlackboard(ReadRawGroup()), FontWeight.Normal, FontStyle.Normal);
                case "bar":
                case "overline":
                    return new AccentNode(ParseGroup(), "‾", _size);
                case "hat":
                case "widehat":
                    return new AccentNode(ParseGroup(), "^", _size);
                case "vec":
                    return new AccentNode(ParseGroup(), "→", _size);
                case "tilde":
                case "widetilde":
                    return new AccentNode(ParseGroup(), "~", _size);
                case "dot":
                    return new AccentNode(ParseGroup(), "˙", _size);
                case "ddot":
                    return new AccentNode(ParseGroup(), "¨", _size);
                case "sum":
                    return new BigOperatorNode("∑", _size);
                case "prod":
                    return new BigOperatorNode("∏", _size);
                case "int":
                    return new BigOperatorNode("∫", _size);
                case "oint":
                    return new BigOperatorNode("∮", _size);
                case "iint":
                    return new BigOperatorNode("∬", _size);
                case "lim":
                    return new GlyphNode("lim", _size, FontWeight.Normal, FontStyle.Normal, TextFamily);
                case "sin":
                case "cos":
                case "tan":
                case "log":
                case "ln":
                case "exp":
                case "max":
                case "min":
                case "det":
                case "gcd":
                    return new GlyphNode(command, _size, FontWeight.Normal, FontStyle.Normal, TextFamily);
                case ",":
                case "thinspace":
                    return new SpaceNode(_size * 0.2);
                case ";":
                case "medspace":
                    return new SpaceNode(_size * 0.32);
                case "!":
                case "negspace":
                    return new SpaceNode(-_size * 0.12);
                case " ":
                case "space":
                    return new SpaceNode(_size * 0.3);
                case "quad":
                    return new SpaceNode(_size * 1.0);
                case "qquad":
                    return new SpaceNode(_size * 2.0);
                case "\\":
                    return new SpaceNode(0);
                case "{":
                    return new GlyphNode("{", _size);
                case "}":
                    return new GlyphNode("}", _size);
                case "_":
                    return new GlyphNode("_", _size);
                case "%":
                    return new GlyphNode("%", _size);
                case "color":
                case "class":
                case "label":
                    _ = ReadRawGroup();
                    return new SpaceNode(0);
                case "displaystyle":
                case "textstyle":
                case "limits":
                case "nolimits":
                    return new SpaceNode(0);
                default:
                {
                    var display = MathText.ToDisplay("\\" + command);
                    if (string.IsNullOrEmpty(display)) display = command;
                    return new GlyphNode(display, _size,
                        style: char.IsLetter(display[0]) ? FontStyle.Italic : FontStyle.Normal);
                }
            }
        }

        private MathNode TextNode(string value, FontWeight weight, FontStyle style) =>
            new GlyphNode(value, _size, weight, style, TextFamily);

        private MathNode ParseEnvironment()
        {
            var environment = ReadRawGroup();
            var rows = new List<List<MathNode>>();
            var row = new List<MathNode>();
            while (!AtEnd && !StartsWith("\\end"))
            {
                var cell = ParseRow();
                row.Add(cell);
                if (StartsWith("&"))
                {
                    _index++;
                    continue;
                }
                if (StartsWith("\\\\"))
                {
                    _index += 2;
                    rows.Add(row);
                    row = new List<MathNode>();
                    continue;
                }
                break;
            }
            if (row.Count > 0 && row.Any(cell => cell.Width > 0)) rows.Add(row);
            if (StartsWith("\\end"))
            {
                _index += "\\end".Length;
                _ = ReadRawGroup();
            }
            var matrix = new MatrixNode(rows, _size);
            return environment switch
            {
                "pmatrix" => new DelimitedNode(matrix, "(", ")", _size),
                "bmatrix" => new DelimitedNode(matrix, "[", "]", _size),
                "Bmatrix" => new DelimitedNode(matrix, "{", "}", _size),
                "vmatrix" => new DelimitedNode(matrix, "|", "|", _size),
                "cases" => new DelimitedNode(matrix, "{", "", _size),
                _ => matrix,
            };
        }

        private string ParseDelimiter()
        {
            SkipSpaces();
            if (AtEnd) return "";
            if (Current == '\\')
            {
                _index++;
                if (AtEnd) return "";
                if (char.IsLetter(Current))
                {
                    var name = ReadLetters();
                    return name switch
                    {
                        "langle" => "⟨",
                        "rangle" => "⟩",
                        "lvert" or "vert" => "|",
                        "rvert" => "|",
                        "lVert" or "Vert" => "‖",
                        "rVert" => "‖",
                        "{" => "{",
                        "}" => "}",
                        _ => "",
                    };
                }
                var symbol = Current.ToString();
                _index++;
                return symbol switch
                {
                    "{" => "{",
                    "}" => "}",
                    _ => symbol,
                };
            }
            var character = Current.ToString();
            _index++;
            return character == "." ? "" : character;
        }

        private static string MathBlackboard(string value)
        {
            var builder = new StringBuilder();
            foreach (var character in value)
            {
                builder.Append(character switch
                {
                    'R' => "ℝ",
                    'N' => "ℕ",
                    'Z' => "ℤ",
                    'Q' => "ℚ",
                    'C' => "ℂ",
                    'P' => "ℙ",
                    _ => character.ToString(),
                });
            }
            return builder.ToString();
        }
    }

    // MARK: - Text helpers

    private static FormattedText MakeText(string value, double size, FontWeight weight,
        FontStyle style, FontFamily family, IBrush brush) =>
        new(value, CultureInfo.CurrentCulture, FlowDirection.LeftToRight,
            new Typeface(family, style, weight), size, brush);

    private static (double Width, double Ascent, double Descent) Measure(string value,
        double size, FontWeight weight, FontStyle style, FontFamily family)
    {
        var text = MakeText(value, size, weight, style, family, Brushes.Black);
        return (text.Width, text.Baseline, Math.Max(0, text.Height - text.Baseline));
    }
}

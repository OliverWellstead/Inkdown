using System.Collections.Concurrent;
using System.Globalization;
using System.Text;

namespace Inkdown.Core;

/// <summary>
/// A compiled arithmetic expression with named variables and a mathematical
/// function library. Parsing supports implicit multiplication (`2x`, `3(x+1)`),
/// right-associative powers, constants, and the usual trigonometry/calculus
/// functions. Compiled expressions are cached by source text.
/// </summary>
public sealed class MathExpression
{
    private static readonly ConcurrentDictionary<string, (MathExpression? Expression, string? Error)> Cache = new();

    private readonly Node _root;
    private readonly HashSet<string> _variables;

    private MathExpression(Node root, HashSet<string> variables)
    {
        _root = root;
        _variables = variables;
    }

    public IReadOnlyCollection<string> Variables => _variables;

    public static bool TryCompile(string source, out MathExpression expression)
    {
        expression = null!;
        if (string.IsNullOrWhiteSpace(source)) return false;
        var key = source.Trim();
        var cached = Cache.GetOrAdd(key, text =>
        {
            try
            {
                var variables = new HashSet<string>(StringComparer.Ordinal);
                var parser = new Parser(text, variables);
                var root = parser.Parse();
                return (new MathExpression(root, variables), null);
            }
            catch (Exception error)
            {
                return (null, error.Message);
            }
        });
        if (cached.Expression is null) return false;
        expression = cached.Expression;
        return true;
    }

    public static MathExpression Compile(string source) =>
        TryCompile(source, out var expression)
            ? expression
            : throw new FormatException($"Could not parse expression “{source}”.");

    public static string? ErrorFor(string source)
    {
        TryCompile(source, out _);
        return Cache.TryGetValue(source.Trim(), out var cached) ? cached.Error : null;
    }

    public double Evaluate(double x)
    {
        var context = new Dictionary<string, double>(StringComparer.Ordinal) { ["x"] = x };
        return _root.Evaluate(context);
    }

    public double Evaluate(double x, IReadOnlyDictionary<string, double> parameters)
    {
        var context = new Dictionary<string, double>(parameters, StringComparer.Ordinal) { ["x"] = x };
        return _root.Evaluate(context);
    }

    public double Evaluate(IReadOnlyDictionary<string, double> variables) => _root.Evaluate(variables);

    private abstract class Node
    {
        public abstract double Evaluate(IReadOnlyDictionary<string, double> variables);
    }

    private sealed class NumberNode(double value) : Node
    {
        public override double Evaluate(IReadOnlyDictionary<string, double> variables) => value;
    }

    private sealed class VariableNode(string name) : Node
    {
        public override double Evaluate(IReadOnlyDictionary<string, double> variables) =>
            variables.TryGetValue(name, out var value) ? value : double.NaN;
    }

    private sealed class UnaryNode(char op, Node operand) : Node
    {
        public override double Evaluate(IReadOnlyDictionary<string, double> variables)
        {
            var value = operand.Evaluate(variables);
            return op == '-' ? -value : value;
        }
    }

    private sealed class BinaryNode(char op, Node left, Node right) : Node
    {
        public override double Evaluate(IReadOnlyDictionary<string, double> variables)
        {
            var a = left.Evaluate(variables);
            var b = right.Evaluate(variables);
            return op switch
            {
                '+' => a + b,
                '-' => a - b,
                '*' => a * b,
                '/' => a / b,
                '%' => a % b,
                '^' => Math.Pow(a, b),
                _ => double.NaN,
            };
        }
    }

    private sealed class FactorialNode(Node operand) : Node
    {
        public override double Evaluate(IReadOnlyDictionary<string, double> variables)
        {
            var value = operand.Evaluate(variables);
            if (!double.IsFinite(value) || value < 0 || value > 170) return double.NaN;
            var n = (int)Math.Floor(value);
            if (Math.Abs(value - n) > 1e-9) return double.NaN;
            var result = 1.0;
            for (var i = 2; i <= n; i++) result *= i;
            return result;
        }
    }

    private sealed class FunctionNode(string name, List<Node> arguments) : Node
    {
        public override double Evaluate(IReadOnlyDictionary<string, double> variables)
        {
            var values = new double[arguments.Count];
            for (var i = 0; i < values.Length; i++)
            {
                values[i] = arguments[i].Evaluate(variables);
                if (!double.IsFinite(values[i]) && name != "sign") return double.NaN;
            }
            var x = values.Length > 0 ? values[0] : double.NaN;
            return name switch
            {
                "sin" => Math.Sin(x),
                "cos" => Math.Cos(x),
                "tan" => Math.Tan(x),
                "cot" => 1 / Math.Tan(x),
                "sec" => 1 / Math.Cos(x),
                "csc" => 1 / Math.Sin(x),
                "asin" or "arcsin" => Math.Asin(x),
                "acos" or "arccos" => Math.Acos(x),
                "atan" or "arctan" => Math.Atan(x),
                "sinh" => Math.Sinh(x),
                "cosh" => Math.Cosh(x),
                "tanh" => Math.Tanh(x),
                "asinh" => Math.Asinh(x),
                "acosh" => Math.Acosh(x),
                "atanh" => Math.Atanh(x),
                "ln" or "log" => values.Length > 1 ? Math.Log(x, values[1]) : Math.Log(x),
                "log2" => Math.Log2(x),
                "log10" => Math.Log10(x),
                "sqrt" => Math.Sqrt(x),
                "cbrt" => Math.Cbrt(x),
                "abs" => Math.Abs(x),
                "exp" => Math.Exp(x),
                "floor" => Math.Floor(x),
                "ceil" or "ceiling" => Math.Ceiling(x),
                "round" => Math.Round(x),
                "sign" => Math.Sign(x),
                "min" => values.Length == 0 ? double.NaN : values.Min(),
                "max" => values.Length == 0 ? double.NaN : values.Max(),
                "pow" => values.Length > 1 ? Math.Pow(x, values[1]) : double.NaN,
                "mod" => values.Length > 1 ? x % values[1] : double.NaN,
                "atan2" => values.Length > 1 ? Math.Atan2(x, values[1]) : double.NaN,
                "hypot" => values.Length > 1 ? Math.Sqrt(x * x + values[1] * values[1]) : double.NaN,
                "clamp" => values.Length > 2 ? Math.Clamp(x, values[1], values[2]) : double.NaN,
                "gcd" => values.Length > 1 ? Gcd((long)Math.Abs(x), (long)Math.Abs(values[1])) : double.NaN,
                "lcm" => values.Length > 1 ? Lcm((long)Math.Abs(x), (long)Math.Abs(values[1])) : double.NaN,
                _ => double.NaN,
            };
        }

        private static double Gcd(long a, long b)
        {
            while (b != 0) (a, b) = (b, a % b);
            return a;
        }

        private static double Lcm(long a, long b) => a == 0 || b == 0 ? 0 : a / Gcd(a, b) * b;
    }

    private enum TokenKind
    {
        Number,
        Identifier,
        Operator,
        Open,
        Close,
        Comma,
        End,
    }

    private readonly record struct Token(TokenKind Kind, string Text, double Number = 0);

    private sealed class Parser(string source, HashSet<string> variables)
    {
        private static readonly Dictionary<string, double> Constants = new(StringComparer.Ordinal)
        {
            ["pi"] = Math.PI,
            ["π"] = Math.PI,
            ["tau"] = Math.Tau,
            ["τ"] = Math.Tau,
            ["e"] = Math.E,
            ["phi"] = (1 + Math.Sqrt(5)) / 2,
            ["φ"] = (1 + Math.Sqrt(5)) / 2,
            ["inf"] = double.PositiveInfinity,
            ["infinity"] = double.PositiveInfinity,
        };

        private static readonly HashSet<string> Functions = new(StringComparer.Ordinal)
        {
            "sin", "cos", "tan", "cot", "sec", "csc",
            "asin", "acos", "atan", "arcsin", "arccos", "arctan",
            "sinh", "cosh", "tanh", "asinh", "acosh", "atanh",
            "ln", "log", "log2", "log10", "sqrt", "cbrt", "abs", "exp",
            "floor", "ceil", "ceiling", "round", "sign", "min", "max",
            "pow", "mod", "atan2", "hypot", "clamp", "gcd", "lcm",
        };

        private readonly List<Token> _tokens = Tokenize(source);
        private int _index;

        public Node Parse()
        {
            var node = ParseAdditive();
            if (Current.Kind != TokenKind.End)
                throw new FormatException($"Unexpected “{Current.Text}”.");
            return node;
        }

        private Token Current => _tokens[Math.Min(_index, _tokens.Count - 1)];
        private Token Advance() => _tokens[Math.Min(_index++, _tokens.Count - 1)];

        private static List<Token> Tokenize(string text)
        {
            var tokens = new List<Token>();
            var index = 0;
            while (index < text.Length)
            {
                var c = text[index];
                if (char.IsWhiteSpace(c)) { index++; continue; }
                if (char.IsDigit(c) || (c == '.' && index + 1 < text.Length && char.IsDigit(text[index + 1])))
                {
                    var start = index;
                    while (index < text.Length && char.IsDigit(text[index])) index++;
                    if (index < text.Length && text[index] == '.')
                    {
                        index++;
                        while (index < text.Length && char.IsDigit(text[index])) index++;
                    }
                    if (index < text.Length && (text[index] == 'e' || text[index] == 'E'))
                    {
                        var exponentStart = index;
                        index++;
                        if (index < text.Length && (text[index] == '+' || text[index] == '-')) index++;
                        if (index < text.Length && char.IsDigit(text[index]))
                        {
                            while (index < text.Length && char.IsDigit(text[index])) index++;
                        }
                        else
                        {
                            index = exponentStart;
                        }
                    }
                    var slice = text[start..index];
                    tokens.Add(new Token(TokenKind.Number, slice,
                        double.Parse(slice, CultureInfo.InvariantCulture)));
                    continue;
                }
                if (char.IsLetter(c) || c == 'π' || c == 'τ' || c == 'φ' || c == '_')
                {
                    var start = index;
                    while (index < text.Length
                           && (char.IsLetterOrDigit(text[index]) || text[index] is '_' or 'π' or 'τ' or 'φ'))
                        index++;
                    tokens.Add(new Token(TokenKind.Identifier, text[start..index]));
                    continue;
                }
                switch (c)
                {
                    case '(' or '[':
                        tokens.Add(new Token(TokenKind.Open, "("));
                        index++;
                        continue;
                    case ')' or ']':
                        tokens.Add(new Token(TokenKind.Close, ")"));
                        index++;
                        continue;
                    case ',':
                        tokens.Add(new Token(TokenKind.Comma, ","));
                        index++;
                        continue;
                    case '+' or '-' or '*' or '/' or '^' or '%' or '!':
                        tokens.Add(new Token(TokenKind.Operator, c.ToString()));
                        index++;
                        continue;
                    case '\\':
                    {
                        // Accept a limited set of LaTeX command spellings.
                        var start = index++;
                        while (index < text.Length && char.IsLetter(text[index])) index++;
                        var command = text[start..index];
                        tokens.Add(new Token(TokenKind.Identifier, command switch
                        {
                            "\\pi" => "pi",
                            "\\tau" => "tau",
                            "\\phi" => "phi",
                            "\\sqrt" => "sqrt",
                            "\\sin" => "sin",
                            "\\cos" => "cos",
                            "\\tan" => "tan",
                            "\\ln" => "ln",
                            "\\log" => "log",
                            "\\abs" => "abs",
                            "\\cdot" or "\\times" => "*",
                            _ => command.TrimStart('\\'),
                        }));
                        continue;
                    }
                    default:
                        throw new FormatException($"Unexpected character “{c}”.");
                }
            }
            tokens.Add(new Token(TokenKind.End, ""));
            return tokens;
        }

        private Node ParseAdditive()
        {
            var node = ParseMultiplicative();
            while (Current.Kind == TokenKind.Operator && (Current.Text == "+" || Current.Text == "-"))
            {
                var op = Advance().Text[0];
                node = new BinaryNode(op, node, ParseMultiplicative());
            }
            return node;
        }

        private Node ParseMultiplicative()
        {
            var node = ParseUnary();
            while (true)
            {
                if (Current.Kind == TokenKind.Operator && Current.Text is "*" or "/" or "%")
                {
                    var op = Advance().Text[0];
                    node = new BinaryNode(op, node, ParseUnary());
                    continue;
                }
                // Implicit multiplication: 2x, 3(x + 1), x sin(x), (x+1)(x-1).
                if (Current.Kind is TokenKind.Number or TokenKind.Identifier or TokenKind.Open)
                {
                    node = new BinaryNode('*', node, ParseUnary());
                    continue;
                }
                break;
            }
            return node;
        }

        private Node ParseUnary()
        {
            if (Current.Kind == TokenKind.Operator && (Current.Text == "+" || Current.Text == "-"))
            {
                var op = Advance().Text[0];
                return new UnaryNode(op, ParseUnary());
            }
            return ParsePower();
        }

        private Node ParsePower()
        {
            var node = ParsePostfix();
            if (Current.Kind == TokenKind.Operator && Current.Text == "^")
            {
                Advance();
                node = new BinaryNode('^', node, ParseUnary());
            }
            return node;
        }

        private Node ParsePostfix()
        {
            var node = ParsePrimary();
            while (Current.Kind == TokenKind.Operator && Current.Text == "!")
            {
                Advance();
                node = new FactorialNode(node);
            }
            return node;
        }

        private Node ParsePrimary()
        {
            if (Current.Kind == TokenKind.Number)
            {
                return new NumberNode(Advance().Number);
            }
            if (Current.Kind == TokenKind.Identifier)
            {
                var name = Advance().Text;
                if (Current.Kind == TokenKind.Open && Functions.Contains(name.ToLowerInvariant()))
                {
                    Advance();
                    var arguments = new List<Node>();
                    if (Current.Kind != TokenKind.Close)
                    {
                        arguments.Add(ParseAdditive());
                        while (Current.Kind == TokenKind.Comma)
                        {
                            Advance();
                            arguments.Add(ParseAdditive());
                        }
                    }
                    if (Current.Kind != TokenKind.Close)
                        throw new FormatException($"Missing close parenthesis after {name}.");
                    Advance();
                    return new FunctionNode(name.ToLowerInvariant(), arguments);
                }
                if (Constants.TryGetValue(name, out var constant)) return new NumberNode(constant);
                if (Current.Kind == TokenKind.Open)
                    throw new FormatException($"Unknown function “{name}”.");
                variables.Add(name);
                return new VariableNode(name);
            }
            if (Current.Kind == TokenKind.Open)
            {
                Advance();
                var node = ParseAdditive();
                if (Current.Kind != TokenKind.Close)
                    throw new FormatException("Missing close parenthesis.");
                Advance();
                return node;
            }
            if (Current.Kind == TokenKind.End)
                throw new FormatException("Expression ends unexpectedly.");
            throw new FormatException($"Unexpected “{Current.Text}”.");
        }
    }
}

/// <summary>Converts a LaTeX fragment into readable Unicode for the native page renderer.</summary>
public static class MathText
{
    private static readonly (string Latex, string Unicode)[] Symbols =
    {
        ("\\longrightarrow", "⟶"), ("\\rightarrow", "→"), ("\\leftarrow", "←"),
        ("\\Rightarrow", "⇒"), ("\\Leftarrow", "⇐"), ("\\leftrightarrow", "↔"),
        ("\\infty", "∞"), ("\\partial", "∂"), ("\\nabla", "∇"),
        ("\\sum", "∑"), ("\\prod", "∏"), ("\\int", "∫"), ("\\oint", "∮"),
        ("\\alpha", "α"), ("\\beta", "β"), ("\\gamma", "γ"), ("\\delta", "δ"),
        ("\\epsilon", "ε"), ("\\varepsilon", "ε"), ("\\zeta", "ζ"), ("\\eta", "η"),
        ("\\theta", "θ"), ("\\vartheta", "ϑ"), ("\\iota", "ι"), ("\\kappa", "κ"),
        ("\\lambda", "λ"), ("\\mu", "μ"), ("\\nu", "ν"), ("\\xi", "ξ"),
        ("\\pi", "π"), ("\\rho", "ρ"), ("\\sigma", "σ"), ("\\tau", "τ"),
        ("\\upsilon", "υ"), ("\\phi", "φ"), ("\\varphi", "φ"), ("\\chi", "χ"),
        ("\\psi", "ψ"), ("\\omega", "ω"),
        ("\\Gamma", "Γ"), ("\\Delta", "Δ"), ("\\Theta", "Θ"), ("\\Lambda", "Λ"),
        ("\\Xi", "Ξ"), ("\\Pi", "Π"), ("\\Sigma", "Σ"), ("\\Phi", "Φ"),
        ("\\Psi", "Ψ"), ("\\Omega", "Ω"),
        ("\\cdot", "·"), ("\\times", "×"), ("\\div", "÷"), ("\\pm", "±"), ("\\mp", "∓"),
        ("\\le", "≤"), ("\\leq", "≤"), ("\\ge", "≥"), ("\\geq", "≥"),
        ("\\ne", "≠"), ("\\neq", "≠"), ("\\approx", "≈"), ("\\equiv", "≡"),
        ("\\in", "∈"), ("\\notin", "∉"), ("\\subset", "⊂"), ("\\cup", "∪"),
        ("\\cap", "∩"), ("\\forall", "∀"), ("\\exists", "∃"), ("\\emptyset", "∅"),
        ("\\angle", "∠"), ("\\degree", "°"), ("\\prime", "′"), ("\\ell", "ℓ"),
        ("\\hbar", "ℏ"), ("\\ldots", "…"), ("\\cdots", "⋯"), ("\\dots", "…"),
        ("\\to", "→"), ("\\perp", "⊥"), ("\\parallel", "∥"), ("\\cong", "≅"),
        ("\\sim", "∼"), ("\\propto", "∝"), ("\\therefore", "∴"), ("\\because", "∵"),
    };

    private static readonly Dictionary<char, char> Superscripts = new()
    {
        ['0'] = '⁰', ['1'] = '¹', ['2'] = '²', ['3'] = '³', ['4'] = '⁴',
        ['5'] = '⁵', ['6'] = '⁶', ['7'] = '⁷', ['8'] = '⁸', ['9'] = '⁹',
        ['+'] = '⁺', ['-'] = '⁻', ['='] = '⁼', ['('] = '⁽', [')'] = '⁾',
        ['n'] = 'ⁿ', ['i'] = 'ⁱ', ['t'] = 'ᵗ', ['x'] = 'ˣ', ['y'] = 'ʸ',
    };

    private static readonly Dictionary<char, char> Subscripts = new()
    {
        ['0'] = '₀', ['1'] = '₁', ['2'] = '₂', ['3'] = '₃', ['4'] = '₄',
        ['5'] = '₅', ['6'] = '₆', ['7'] = '₇', ['8'] = '₈', ['9'] = '₉',
        ['+'] = '₊', ['-'] = '₋', ['='] = '₌', ['('] = '₍', [')'] = '₎',
        ['a'] = 'ₐ', ['e'] = 'ₑ', ['i'] = 'ᵢ', ['j'] = 'ⱼ', ['k'] = 'ₖ',
        ['m'] = 'ₘ', ['n'] = 'ₙ', ['o'] = 'ₒ', ['p'] = 'ₚ', ['r'] = 'ᵣ',
        ['s'] = 'ₛ', ['t'] = 'ₜ', ['u'] = 'ᵤ', ['v'] = 'ᵥ', ['x'] = 'ₓ',
    };

    public static string ToDisplay(string latex)
    {
        if (string.IsNullOrWhiteSpace(latex)) return "";
        var text = latex.Trim();
        if (text.StartsWith("$$") && text.EndsWith("$$") && text.Length >= 4) text = text[2..^2];
        else if (text.StartsWith('$') && text.EndsWith('$') && text.Length >= 2) text = text[1..^1];

        text = ReplaceCommandArguments(text, "\\frac", 2, args => $"{Wrap(args[0])}/{Wrap(args[1])}");
        text = ReplaceCommandArguments(text, "\\dfrac", 2, args => $"{Wrap(args[0])}/{Wrap(args[1])}");
        text = ReplaceCommandArguments(text, "\\sqrt", 1, args => $"√({args[0]})");
        text = ReplaceCommandArguments(text, "\\text", 1, args => args[0]);
        text = ReplaceCommandArguments(text, "\\mathrm", 1, args => args[0]);
        text = ReplaceCommandArguments(text, "\\mathbf", 1, args => args[0]);
        text = ReplaceCommandArguments(text, "\\operatorname", 1, args => args[0]);

        foreach (var (command, unicode) in Symbols.OrderByDescending(s => s.Latex.Length))
            text = text.Replace(command, unicode);

        text = text.Replace("\\left", "").Replace("\\right", "")
            .Replace("\\,", " ").Replace("\\;", " ").Replace("\\!", "")
            .Replace("\\quad", "  ").Replace("\\qquad", "    ")
            .Replace("\\\\", "\n").Replace("&", " ")
            .Replace("\\{", "{").Replace("\\}", "}").Replace("\\_", "_");

        text = ConvertScripts(text);
        text = text.Replace("{", "").Replace("}", "");
        if (text.Contains('\\'))
        {
            text = System.Text.RegularExpressions.Regex.Replace(text, @"\\[A-Za-z]+", "");
        }
        return text.Trim();
    }

    private static string Wrap(string value) =>
        value.Contains('+') || value.Contains('-') ? $"({value})" : value;

    private static string ReplaceCommandArguments(string text, string command, int count, Func<string[], string> build)
    {
        var index = 0;
        var output = new StringBuilder();
        while (true)
        {
            var start = text.IndexOf(command, index, StringComparison.Ordinal);
            if (start < 0)
            {
                output.Append(text[index..]);
                break;
            }
            output.Append(text[index..start]);
            var cursor = start + command.Length;
            var arguments = new List<string>();
            var parsed = true;
            for (var argument = 0; argument < count; argument++)
            {
                while (cursor < text.Length && text[cursor] == ' ') cursor++;
                if (cursor >= text.Length || text[cursor] != '{') { parsed = false; break; }
                var depth = 0;
                var argumentStart = cursor + 1;
                var end = cursor;
                for (; end < text.Length; end++)
                {
                    if (text[end] == '{') depth++;
                    else if (text[end] == '}')
                    {
                        depth--;
                        if (depth == 0) break;
                    }
                }
                if (end >= text.Length) { parsed = false; break; }
                arguments.Add(text[argumentStart..end]);
                cursor = end + 1;
            }
            if (!parsed)
            {
                output.Append(text[start..(start + command.Length)]);
                index = start + command.Length;
                continue;
            }
            output.Append(build(arguments.ToArray()));
            index = cursor;
        }
        return output.ToString();
    }

    private static string ConvertScripts(string text)
    {
        var output = new StringBuilder();
        var index = 0;
        while (index < text.Length)
        {
            var c = text[index];
            if (c is '^' or '_' && index + 1 < text.Length)
            {
                var superscript = c == '^';
                var cursor = index + 1;
                string content;
                if (text[cursor] == '{')
                {
                    var depth = 0;
                    var end = cursor;
                    for (; end < text.Length; end++)
                    {
                        if (text[end] == '{') depth++;
                        else if (text[end] == '}')
                        {
                            depth--;
                            if (depth == 0) break;
                        }
                    }
                    if (end >= text.Length)
                    {
                        output.Append(c);
                        index++;
                        continue;
                    }
                    content = text[(cursor + 1)..end];
                    cursor = end + 1;
                }
                else
                {
                    var start = cursor;
                    while (cursor < text.Length && char.IsLetterOrDigit(text[cursor])) cursor++;
                    if (cursor == start) { output.Append(c); index++; continue; }
                    content = text[start..cursor];
                }
                var converted = new StringBuilder();
                foreach (var character in content)
                {
                    var map = superscript ? Superscripts : Subscripts;
                    if (map.TryGetValue(character, out var unicode)) converted.Append(unicode);
                    else if (character == ' ') converted.Append(' ');
                    else { converted.Clear(); break; }
                }
                if (converted.Length > 0) output.Append(converted);
                else output.Append(superscript ? $"^({content})" : $"_{content}");
                index = cursor;
                continue;
            }
            output.Append(c);
            index++;
        }
        return output.ToString();
    }
}

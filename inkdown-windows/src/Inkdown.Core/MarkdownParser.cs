using System.Text;
using System.Text.RegularExpressions;

namespace Inkdown.Core;

public sealed class MarkdownListItem
{
    public string Text { get; set; } = "";
    public bool? Checked { get; set; }
    public int Level { get; set; }
    public bool? Ordered { get; set; }
}

public abstract record MarkdownBlock;
public sealed record HeadingBlock(int Level, string Text) : MarkdownBlock;
public sealed record ParagraphBlock(string Text) : MarkdownBlock;
public sealed record ListBlock(IReadOnlyList<MarkdownListItem> Items, bool Ordered) : MarkdownBlock;
public sealed record QuoteBlock(string Text) : MarkdownBlock;
public sealed record CodeBlock(string? Language, string Content) : MarkdownBlock;
public sealed record RuleBlock : MarkdownBlock;
public sealed record MathBlock(string Latex) : MarkdownBlock;
public sealed record TableBlock(string[] Headers, MarkdownTableAlignment[] Alignments, string[][] Rows) : MarkdownBlock;
public sealed record ImageBlock(string Alt, string Source) : MarkdownBlock;
public sealed record HtmlBlock(string Html) : MarkdownBlock;
public sealed record MermaidBlock(string Source) : MarkdownBlock;
public sealed record EmbedBlock(MarkdownEmbed Embed) : MarkdownBlock;
public sealed record CalloutBlock(string Kind, string Title, string Text, bool? Collapsed) : MarkdownBlock;
public sealed record FootnoteBlock(string Id, string Text) : MarkdownBlock;
public sealed record FrontmatterBlock(Dictionary<string, string> Values) : MarkdownBlock;

/// <summary>A CommonMark-flavoured parser covering the syntax the Mac app stores.</summary>
public static class MarkdownParser
{
    private static readonly Regex ListItemRegex = new(
        @"^(\s*)([-*+]|\d+[.)])\s+(.*)$", RegexOptions.Compiled);
    private static readonly Regex TableDelimiterCell = new(
        @"^:?-{1,}:?$", RegexOptions.Compiled);
    private static readonly Regex ImageLineRegex = new(
        @"^!\[([^\]]*)\]\((.*)\)$", RegexOptions.Compiled);
    private static readonly Regex EmbedLineRegex = new(
        @"^!\[\[(.+)\]\]$", RegexOptions.Compiled);
    private static readonly Regex CalloutHeaderRegex = new(
        @"^>\s*\[!([A-Za-z-]+)\]([+-])?\s*(.*)$", RegexOptions.Compiled);
    private static readonly Regex FootnoteRegex = new(
        @"^\[\^([^\]]+)\]:\s*(.*)$", RegexOptions.Compiled);
    private static readonly Regex BlockHtmlRegex = new(
        @"^<([A-Za-z][A-Za-z0-9]*)(\s|>|/)", RegexOptions.Compiled);

    private static readonly HashSet<string> BlockHtmlTags = new(StringComparer.OrdinalIgnoreCase)
    {
        "address", "article", "aside", "audio", "blockquote", "canvas", "details", "div",
        "figure", "figcaption", "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6",
        "header", "iframe", "main", "nav", "ol", "p", "pre", "section", "style", "svg",
        "table", "ul", "video", "script",
    };

    private static readonly HashSet<string> VoidHtmlTags = new(StringComparer.OrdinalIgnoreCase)
    {
        "hr", "br", "img", "input", "meta", "link",
    };

    public static List<MarkdownBlock> Parse(string? source)
    {
        var blocks = new List<MarkdownBlock>();
        if (string.IsNullOrWhiteSpace(source)) return blocks;

        var normalized = MarkdownSyntax.RemoveComments(source)
            .Replace("\r\n", "\n").Replace('\r', '\n');
        var extracted = MarkdownSyntax.ExtractReferenceDefinitions(normalized);
        normalized = MarkdownSyntax.ExpandReferenceLinks(extracted.Source, extracted.Definitions);
        var lines = normalized.Split('\n');
        var index = 0;

        index = ParseFrontmatter(lines, blocks, index);

        while (index < lines.Length)
        {
            var line = lines[index];
            var trimmed = line.Trim();
            if (trimmed.Length == 0)
            {
                index++;
                continue;
            }

            // Fenced code.
            if (trimmed.StartsWith("```") || trimmed.StartsWith("~~~"))
            {
                var fenceCharacter = trimmed[0];
                var fenceLength = 0;
                while (fenceLength < trimmed.Length && trimmed[fenceLength] == fenceCharacter) fenceLength++;
                var fence = new string(fenceCharacter, fenceLength);
                var info = trimmed[fenceLength..].Trim();
                var language = info.Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault();
                var codeLines = new List<string>();
                index++;
                while (index < lines.Length)
                {
                    var candidate = lines[index].Trim();
                    var closingLength = 0;
                    while (closingLength < candidate.Length && candidate[closingLength] == fenceCharacter)
                        closingLength++;
                    if (candidate.StartsWith(fence, StringComparison.Ordinal)
                        && closingLength >= fenceLength
                        && candidate[closingLength..].Trim().Length == 0)
                    {
                        index++;
                        break;
                    }
                    codeLines.Add(lines[index]);
                    index++;
                }
                var content = string.Join("\n", codeLines);
                if (string.Equals(language, "mermaid", StringComparison.OrdinalIgnoreCase))
                    blocks.Add(new MermaidBlock(content));
                else
                    blocks.Add(new CodeBlock(string.IsNullOrEmpty(language) ? null : language, content));
                continue;
            }

            // HTML comment block.
            if (trimmed.StartsWith("<!--"))
            {
                var htmlLines = new List<string> { trimmed };
                index++;
                while (index < lines.Length)
                {
                    htmlLines.Add(lines[index]);
                    var done = lines[index].Contains("-->", StringComparison.Ordinal);
                    index++;
                    if (done) break;
                }
                blocks.Add(new HtmlBlock(string.Join("\n", htmlLines)));
                continue;
            }

            // Block-level raw HTML.
            var htmlMatch = BlockHtmlRegex.Match(trimmed);
            if (htmlMatch.Success)
            {
                var tag = htmlMatch.Groups[1].Value;
                if (BlockHtmlTags.Contains(tag))
                {
                    var htmlLines = new List<string> { trimmed };
                    index++;
                    var selfContained = trimmed.Contains("/>", StringComparison.Ordinal)
                        || trimmed.Contains($"</{tag}>", StringComparison.OrdinalIgnoreCase);
                    if (!VoidHtmlTags.Contains(tag) && !selfContained)
                    {
                        while (index < lines.Length)
                        {
                            var candidate = lines[index];
                            htmlLines.Add(candidate);
                            index++;
                            if (candidate.Contains($"</{tag}>", StringComparison.OrdinalIgnoreCase)) break;
                        }
                    }
                    blocks.Add(new HtmlBlock(string.Join("\n", htmlLines)));
                    continue;
                }
            }

            // Display mathematics.
            if (trimmed.StartsWith("$$"))
            {
                if (trimmed.Length > 4 && trimmed.EndsWith("$$", StringComparison.Ordinal))
                {
                    blocks.Add(new MathBlock(trimmed[2..^2].Trim()));
                    index++;
                    continue;
                }
                var mathLines = new List<string>();
                index++;
                while (index < lines.Length)
                {
                    var candidate = lines[index].Trim();
                    if (candidate == "$$") { index++; break; }
                    mathLines.Add(lines[index]);
                    index++;
                }
                blocks.Add(new MathBlock(string.Join("\n", mathLines)));
                continue;
            }
            if (trimmed.StartsWith("\\["))
            {
                var first = trimmed[2..];
                var close = first.IndexOf("\\]", StringComparison.Ordinal);
                if (close >= 0)
                {
                    blocks.Add(new MathBlock(first[..close].Trim()));
                    index++;
                    continue;
                }
                var mathLines = new List<string>();
                if (first.Length > 0) mathLines.Add(first);
                index++;
                while (index < lines.Length)
                {
                    var candidate = lines[index];
                    var end = candidate.IndexOf("\\]", StringComparison.Ordinal);
                    if (end >= 0)
                    {
                        mathLines.Add(candidate[..end]);
                        index++;
                        break;
                    }
                    mathLines.Add(candidate);
                    index++;
                }
                blocks.Add(new MathBlock(string.Join("\n", mathLines)));
                continue;
            }

            // ATX heading.
            var headingLevel = MarkdownSyntax.HeadingLevel(trimmed);
            if (headingLevel is not null)
            {
                blocks.Add(new HeadingBlock(headingLevel.Value,
                    MarkdownSyntax.CleanedHeadingText(trimmed[headingLevel.Value..])));
                index++;
                continue;
            }

            if (IsRule(trimmed))
            {
                blocks.Add(new RuleBlock());
                index++;
                continue;
            }

            // Table.
            if (trimmed.Contains('|') && index + 1 < lines.Length
                && IsTableDelimiter(lines[index + 1]))
            {
                var headers = ParseTableRow(trimmed);
                var alignments = ParseTableAlignments(lines[index + 1]);
                var rows = new List<string[]>();
                index += 2;
                while (index < lines.Length)
                {
                    var candidate = lines[index].Trim();
                    if (candidate.Length == 0 || !candidate.Contains('|')) break;
                    var cells = ParseTableRow(candidate);
                    if (cells.Length < headers.Length)
                        cells = cells.Concat(new string[headers.Length - cells.Length]).ToArray();
                    else if (cells.Length > headers.Length)
                        cells = cells[..headers.Length];
                    rows.Add(cells);
                    index++;
                }
                blocks.Add(new TableBlock(headers, alignments, rows.ToArray()));
                continue;
            }

            // Footnote definition, including indented continuation lines.
            var footnote = FootnoteRegex.Match(trimmed);
            if (footnote.Success)
            {
                var id = footnote.Groups[1].Value;
                var footnoteLines = new List<string> { footnote.Groups[2].Value.Trim() };
                index++;
                while (index < lines.Length && (lines[index].StartsWith("  ") || lines[index].StartsWith('\t')))
                {
                    footnoteLines.Add(lines[index].Trim());
                    index++;
                }
                blocks.Add(new FootnoteBlock(id,
                    string.Join("\n", footnoteLines.Where(l => l.Length > 0))));
                continue;
            }

            // Obsidian callout.
            var callout = CalloutHeaderRegex.Match(trimmed);
            if (callout.Success)
            {
                var kind = callout.Groups[1].Value;
                var collapsed = callout.Groups[2].Value switch
                {
                    "+" => (bool?)false,
                    "-" => true,
                    _ => null,
                };
                var title = callout.Groups[3].Value.Trim();
                var quoteLines = new List<string>();
                index++;
                while (index < lines.Length)
                {
                    var candidate = lines[index].Trim();
                    if (!candidate.StartsWith('>')) break;
                    var content = candidate[1..];
                    if (content.StartsWith(' ')) content = content[1..];
                    quoteLines.Add(content);
                    index++;
                }
                if (title.Length == 0) title = char.ToUpperInvariant(kind[0]) + kind[1..];
                blocks.Add(new CalloutBlock(kind, title, string.Join("\n", quoteLines), collapsed));
                continue;
            }

            // Block quote.
            if (trimmed.StartsWith('>'))
            {
                var quoteLines = new List<string>();
                while (index < lines.Length)
                {
                    var candidate = lines[index].Trim();
                    if (!candidate.StartsWith('>')) break;
                    var content = candidate[1..];
                    if (content.StartsWith(' ')) content = content[1..];
                    quoteLines.Add(content);
                    index++;
                }
                blocks.Add(new QuoteBlock(string.Join("\n", quoteLines)));
                continue;
            }

            // Lists.
            if (ListItemRegex.IsMatch(line))
            {
                var items = new List<MarkdownListItem>();
                var orderedBlock = false;
                var first = true;
                while (index < lines.Length)
                {
                    var match = ListItemRegex.Match(lines[index]);
                    if (!match.Success) break;
                    var ordered = char.IsDigit(match.Groups[2].Value[0]);
                    if (first)
                    {
                        orderedBlock = ordered;
                        first = false;
                    }
                    var indent = match.Groups[1].Value.Replace("\t", "    ").Length;
                    var text = match.Groups[3].Value;
                    bool? checkbox = null;
                    if (text.StartsWith("[ ]") || text.StartsWith("[x]") || text.StartsWith("[X]"))
                    {
                        checkbox = text[1] is 'x' or 'X';
                        text = text.Length > 3 ? text[4..].TrimStart() : "";
                    }
                    items.Add(new MarkdownListItem
                    {
                        Text = text,
                        Checked = checkbox,
                        Level = Math.Clamp(indent / 2, 0, 8),
                        Ordered = ordered,
                    });
                    index++;
                    // Indented continuation lines belong to the previous item.
                    while (index < lines.Length && lines[index].Length > 0
                           && !ListItemRegex.IsMatch(lines[index])
                           && (lines[index].StartsWith("  ") || lines[index].StartsWith('\t')))
                    {
                        items[^1].Text += " " + lines[index].Trim();
                        index++;
                    }
                    if (index < lines.Length && lines[index].Trim().Length == 0) break;
                }
                blocks.Add(new ListBlock(items, orderedBlock));
                continue;
            }

            // Standalone image or embed.
            var image = ImageLineRegex.Match(trimmed);
            if (image.Success)
            {
                blocks.Add(new ImageBlock(image.Groups[1].Value, image.Groups[2].Value));
                index++;
                continue;
            }
            var embedMatch = EmbedLineRegex.Match(trimmed);
            if (embedMatch.Success)
            {
                var embed = MarkdownEmbed.Parse(embedMatch.Groups[1].Value);
                if (embed is not null)
                {
                    blocks.Add(embed.Kind == MarkdownEmbedKind.Image
                        ? new ImageBlock(embed.Label ?? embed.Target, embed.Target)
                        : new EmbedBlock(embed));
                    index++;
                    continue;
                }
            }

            // Paragraph: collect until a blank line or the start of another block.
            var paragraphLines = new List<string> { trimmed };
            index++;
            while (index < lines.Length)
            {
                var candidate = lines[index];
                var candidateTrimmed = candidate.Trim();
                if (candidateTrimmed.Length == 0) break;
                if (StartsNewBlock(lines, index)) break;
                paragraphLines.Add(candidateTrimmed);
                index++;
            }
            blocks.Add(new ParagraphBlock(string.Join("\n", paragraphLines)));
        }

        return blocks;
    }

    private static int ParseFrontmatter(string[] lines, List<MarkdownBlock> blocks, int index)
    {
        var cursor = index;
        while (cursor < lines.Length && lines[cursor].Trim().Length == 0) cursor++;
        if (cursor >= lines.Length || lines[cursor].Trim() != "---") return index;

        var properties = new Dictionary<string, string>(StringComparer.Ordinal);
        string? pendingKey = null;
        var pendingValues = new List<string>();
        var lineIndex = cursor + 1;
        for (; lineIndex < lines.Length; lineIndex++)
        {
            var line = lines[lineIndex];
            var trimmed = line.Trim();
            if (trimmed == "---")
            {
                if (pendingKey is not null && pendingValues.Count > 0)
                    properties[pendingKey] = string.Join(", ", pendingValues);
                blocks.Add(new FrontmatterBlock(properties));
                return lineIndex + 1;
            }
            if (trimmed.Length == 0) continue;
            if (trimmed.StartsWith("- ") || trimmed == "-")
            {
                var value = trimmed.TrimStart('-').Trim();
                if (pendingKey is not null && value.Length > 0) pendingValues.Add(value);
                continue;
            }
            var separator = trimmed.IndexOf(':');
            if (separator > 0)
            {
                var key = trimmed[..separator].Trim();
                var value = trimmed[(separator + 1)..].Trim();
                if (key.Length == 0) continue;
                if (pendingKey is not null && pendingValues.Count > 0)
                    properties[pendingKey] = string.Join(", ", pendingValues);
                pendingValues.Clear();
                pendingKey = key;
                if (value.StartsWith('[') && value.EndsWith(']'))
                {
                    properties[key] = string.Join(", ",
                        value[1..^1].Split(',').Select(part => part.Trim()));
                    pendingKey = null;
                }
                else if (value.Length == 0)
                {
                    // A following indented list fills this key.
                }
                else
                {
                    properties[key] = value.Trim('"', '\'');
                    pendingKey = null;
                }
                continue;
            }
            if (pendingKey is not null && pendingValues.Count > 0)
            {
                properties[pendingKey] = string.Join(", ", pendingValues);
                pendingValues.Clear();
            }
        }
        return index;
    }

    private static bool StartsNewBlock(string[] lines, int index)
    {
        var line = lines[index];
        var trimmed = line.Trim();
        if (trimmed.StartsWith("```") || trimmed.StartsWith("~~~")) return true;
        if (trimmed.StartsWith("$$") || trimmed.StartsWith("\\[")) return true;
        if (trimmed.StartsWith("<!--")) return true;
        if (MarkdownSyntax.HeadingLevel(trimmed) is not null) return true;
        if (IsRule(trimmed)) return true;
        if (triangleCallout(trimmed)) return true;
        if (trimmed.StartsWith('>')) return true;
        if (ListItemRegex.IsMatch(line)) return true;
        if (FootnoteRegex.IsMatch(trimmed)) return true;
        if (ImageLineRegex.IsMatch(trimmed) || EmbedLineRegex.IsMatch(trimmed)) return true;
        var htmlMatch = BlockHtmlRegex.Match(trimmed);
        if (htmlMatch.Success && BlockHtmlTags.Contains(htmlMatch.Groups[1].Value)) return true;
        if (trimmed.Contains('|') && index + 1 < lines.Length && IsTableDelimiter(lines[index + 1]))
            return true;
        return false;

        static bool triangleCallout(string value) => value.StartsWith("> [!");
    }

    private static bool IsRule(string trimmed)
    {
        if (trimmed.Length < 3) return false;
        var normalized = trimmed.Replace(" ", "");
        if (normalized.Length < 3) return false;
        var character = normalized[0];
        if (character is not ('-' or '*' or '_')) return false;
        return normalized.All(c => c == character);
    }

    private static bool IsTableDelimiter(string line)
    {
        var trimmed = line.Trim();
        if (!trimmed.Contains('-')) return false;
        var cells = ParseTableRow(trimmed);
        return cells.Length > 0 && cells.All(cell => TableDelimiterCell.IsMatch(cell));
    }

    private static string[] ParseTableRow(string line)
    {
        var trimmed = line.Trim();
        if (trimmed.StartsWith('|')) trimmed = trimmed[1..];
        if (trimmed.EndsWith('|')) trimmed = trimmed[..^1];
        var cells = new List<string>();
        var builder = new StringBuilder();
        var escaped = false;
        foreach (var c in trimmed)
        {
            if (escaped)
            {
                builder.Append(c);
                escaped = false;
                continue;
            }
            if (c == '\\') { escaped = true; continue; }
            if (c == '|')
            {
                cells.Add(builder.ToString().Trim());
                builder.Clear();
                continue;
            }
            builder.Append(c);
        }
        cells.Add(builder.ToString().Trim());
        return cells.ToArray();
    }

    private static MarkdownTableAlignment[] ParseTableAlignments(string line)
    {
        var cells = ParseTableRow(line.Trim());
        return cells.Select(cell =>
        {
            var starts = cell.StartsWith(':');
            var ends = cell.EndsWith(':');
            if (starts && ends) return MarkdownTableAlignment.Center;
            if (ends) return MarkdownTableAlignment.Right;
            if (starts) return MarkdownTableAlignment.Left;
            return MarkdownTableAlignment.None;
        }).ToArray();
    }

    public static HashSet<string> ExtractTags(string source) => MarkdownSyntax.ExtractTags(source);

    public static string PlainText(string source) => MarkdownSyntax.PlainText(source);

    public static string? TitleCandidate(string source) => MarkdownSyntax.TitleCandidate(source);
}

// MARK: - Inline spans

public enum InlineStyle
{
    Normal,
    Bold,
    Italic,
    BoldItalic,
    Code,
    Math,
    Link,
    Strikethrough,
    Highlight,
    Underline,
}

public sealed record InlineSpan(string Text, InlineStyle Style, string? Url = null, string? Latex = null);

/// <summary>
/// Parses inline Markdown into styled spans for the native page renderer.
/// Emphasis, code, maths, wiki links, standard links, images, highlights,
/// strikethrough, underline, entities, and escapes are supported.
/// </summary>
public static class InlineParser
{
    private static readonly Regex InlineLink = new(
        @"^!?\[([^\]]*)\]\(\s*(<[^>]*>|[^)\s]+)(?:\s+[""'][^""']*[""'])?\s*\)",
        RegexOptions.Compiled);
    private static readonly Regex WikiLink = new(
        @"^!?\[\[([^\]|#]+)(?:#([^\]|]+))?(?:\|([^\]]+))?\]\]",
        RegexOptions.Compiled);
    private static readonly Regex AutoLink = new(@"^<((?:https?|mailto):[^>\s]+)>", RegexOptions.Compiled);

    public static List<InlineSpan> Parse(string? source)
    {
        var spans = new List<InlineSpan>();
        if (string.IsNullOrEmpty(source)) return spans;
        ParseInto(source, InlineStyle.Normal, spans);
        return spans.Where(span => span.Text.Length > 0).ToList();
    }

    private static void ParseInto(string text, InlineStyle baseStyle, List<InlineSpan> spans)
    {
        var plain = new StringBuilder();
        void Flush()
        {
            if (plain.Length == 0) return;
            var value = MarkdownSyntax.DecodeEntities(plain.ToString());
            if (value.Length > 0) spans.Add(new InlineSpan(value, baseStyle));
            plain.Clear();
        }

        var index = 0;
        while (index < text.Length)
        {
            var c = text[index];

            if (c == '\\' && index + 1 < text.Length)
            {
                plain.Append(text[index + 1]);
                index += 2;
                continue;
            }

            if (c == '\n')
            {
                plain.Append(' ');
                index++;
                continue;
            }

            if (c == '`')
            {
                var run = 0;
                while (index + run < text.Length && text[index + run] == '`') run++;
                var closing = FindRun(text, index + run, '`', run);
                if (closing >= 0)
                {
                    Flush();
                    var content = text[(index + run)..closing];
                    if (content.StartsWith(' ') && content.EndsWith(' ') && content.Trim().Length > 0)
                        content = content[1..^1];
                    spans.Add(new InlineSpan(content, InlineStyle.Code));
                    index = closing + run;
                    continue;
                }
            }

            if (c == '$')
            {
                var display = index + 1 < text.Length && text[index + 1] == '$';
                var delimiter = display ? "$$" : "$";
                var contentStart = index + delimiter.Length;
                var closing = text.IndexOf(delimiter, contentStart, StringComparison.Ordinal);
                if (closing > contentStart)
                {
                    var latex = text[contentStart..closing].Trim();
                    if (latex.Length > 0)
                    {
                        Flush();
                        spans.Add(new InlineSpan(MathText.ToDisplay(latex), InlineStyle.Math, Latex: latex));
                        index = closing + delimiter.Length;
                        continue;
                    }
                }
            }

            if (c == '<')
            {
                var auto = AutoLink.Match(text[index..]);
                if (auto.Success)
                {
                    Flush();
                    var url = auto.Groups[1].Value;
                    spans.Add(new InlineSpan(url, InlineStyle.Link, url));
                    index += auto.Length;
                    continue;
                }
                if (text.AsSpan(index).StartsWith("<br", StringComparison.OrdinalIgnoreCase))
                {
                    var close = text.IndexOf('>', index);
                    if (close > index)
                    {
                        plain.Append(' ');
                        index = close + 1;
                        continue;
                    }
                }
                if (text.AsSpan(index).StartsWith("<u>", StringComparison.OrdinalIgnoreCase))
                {
                    var close = text.IndexOf("</u>", index + 3, StringComparison.OrdinalIgnoreCase);
                    if (close > 0)
                    {
                        Flush();
                        ParseInto(text[(index + 3)..close], InlineStyle.Underline, spans);
                        index = close + 4;
                        continue;
                    }
                }
                // Raw inline HTML is not drawn as markup.
                var tagClose = text.IndexOf('>', index);
                if (tagClose > index)
                {
                    index = tagClose + 1;
                    continue;
                }
            }

            if (c == '[' || (c == '!' && index + 1 < text.Length && text[index + 1] == '['))
            {
                var wiki = WikiLink.Match(text[index..]);
                if (wiki.Success)
                {
                    Flush();
                    var target = wiki.Groups[1].Value;
                    var fragment = wiki.Groups[2].Value;
                    var alias = wiki.Groups[3].Value;
                    var label = alias.Length > 0 ? alias
                        : fragment.Length > 0 && !fragment.StartsWith('^')
                            ? $"{target} › {fragment}" : target;
                    var url = "wiki:" + target + (fragment.Length > 0 ? "#" + fragment : "");
                    spans.Add(new InlineSpan(label, InlineStyle.Link, url));
                    index += wiki.Length;
                    continue;
                }
                var link = InlineLink.Match(text[index..]);
                if (link.Success)
                {
                    Flush();
                    var label = link.Groups[1].Value;
                    var destination = MarkdownSyntax.Destination(link.Groups[2].Value.Trim('<', '>'));
                    if (label.Length == 0) label = destination;
                    spans.Add(new InlineSpan(label, InlineStyle.Link, destination));
                    index += link.Length;
                    continue;
                }
            }

            if (c == '*' || c == '_')
            {
                var run = 0;
                while (index + run < text.Length && text[index + run] == c) run++;
                var markerLength = Math.Min(run, 3);
                // Prefer triple, then double, then single.
                for (var length = markerLength; length >= 1; length--)
                {
                    var marker = new string(c, length);
                    var close = text.IndexOf(marker, index + length, StringComparison.Ordinal);
                    if (close <= index + length) continue;
                    var content = text[(index + length)..close];
                    if (content.Length == 0 || content.All(char.IsWhiteSpace)) continue;
                    Flush();
                    var style = length switch
                    {
                        1 => InlineStyle.Italic,
                        2 => InlineStyle.Bold,
                        _ => InlineStyle.BoldItalic,
                    };
                    ParseInto(content, Combine(baseStyle, style), spans);
                    index = close + length;
                    goto continueOuter;
                }
            }

            if (c == '~' && index + 1 < text.Length && text[index + 1] == '~')
            {
                var close = text.IndexOf("~~", index + 2, StringComparison.Ordinal);
                if (close > index + 2)
                {
                    Flush();
                    ParseInto(text[(index + 2)..close], InlineStyle.Strikethrough, spans);
                    index = close + 2;
                    continue;
                }
            }

            if (c == '=' && index + 1 < text.Length && text[index + 1] == '=')
            {
                var close = text.IndexOf("==", index + 2, StringComparison.Ordinal);
                if (close > index + 2)
                {
                    Flush();
                    ParseInto(text[(index + 2)..close], InlineStyle.Highlight, spans);
                    index = close + 2;
                    continue;
                }
            }

            plain.Append(c);
            index++;
            continue;

        continueOuter: ;
        }
        Flush();
    }

    private static int FindRun(string text, int start, char character, int run)
    {
        var index = start;
        while (index < text.Length)
        {
            if (text[index] != character) { index++; continue; }
            var end = index;
            while (end < text.Length && text[end] == character) end++;
            if (end - index == run) return index;
            index = end;
        }
        return -1;
    }

    private static InlineStyle Combine(InlineStyle baseStyle, InlineStyle added)
    {
        if (added == InlineStyle.Bold)
        {
            return baseStyle switch
            {
                InlineStyle.Italic or InlineStyle.BoldItalic => InlineStyle.BoldItalic,
                _ => InlineStyle.Bold,
            };
        }
        if (added == InlineStyle.Italic)
        {
            return baseStyle switch
            {
                InlineStyle.Bold or InlineStyle.BoldItalic => InlineStyle.BoldItalic,
                _ => InlineStyle.Italic,
            };
        }
        return added;
    }
}

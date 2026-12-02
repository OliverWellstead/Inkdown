using System.Net;
using System.Text;
using System.Text.RegularExpressions;

namespace Inkdown.Core;

public enum MarkdownTableAlignment
{
    None,
    Left,
    Center,
    Right,
}

public enum MarkdownEmbedKind
{
    Image,
    Pdf,
    Audio,
    Video,
    Note,
    File,
}

public sealed class MarkdownEmbed
{
    public string Raw { get; set; } = "";
    public string Target { get; set; } = "";
    public string? Fragment { get; set; }
    public string? Label { get; set; }
    public MarkdownEmbedKind Kind { get; set; }
    public double? Width { get; set; }
    public double? Height { get; set; }
    public int? Page { get; set; }

    public string FileExtension => Path.GetExtension(Target).TrimStart('.').ToLowerInvariant();

    public string? Heading =>
        Kind == MarkdownEmbedKind.Note && Fragment is { Length: > 0 }
        && !Fragment.StartsWith('^') && !Fragment.Contains('=') ? Fragment : null;

    public string? BlockId =>
        Kind == MarkdownEmbedKind.Note && Fragment?.StartsWith('^') == true ? Fragment[1..] : null;

    public string DisplayTitle => !string.IsNullOrEmpty(Label) ? Label!
        : Heading is { } heading ? $"{Target} › {heading}" : Target;

    public static MarkdownEmbed? Parse(string reference)
    {
        var raw = reference.Trim();
        if (raw.Length == 0) return null;
        var body = raw;
        string? label = null;
        double? width = null;
        double? height = null;

        var pipe = body.LastIndexOf('|');
        if (pipe >= 0)
        {
            var suffix = body[(pipe + 1)..].Trim();
            var dimensions = ParseDimensions(suffix);
            if (dimensions is { } size)
            {
                width = size.Width;
                height = size.Height;
                body = body[..pipe];
            }
            else
            {
                label = suffix.Length == 0 ? null : suffix;
                body = body[..pipe];
            }
        }

        var target = body;
        string? fragment = null;
        var hash = body.IndexOf('#');
        if (hash >= 0)
        {
            target = body[..hash].Trim();
            fragment = body[(hash + 1)..].Trim();
        }
        if (target.Length == 0) return null;

        var extension = Path.GetExtension(target).TrimStart('.').ToLowerInvariant();
        var kind = extension switch
        {
            "png" or "jpg" or "jpeg" or "gif" or "heic" or "tiff" or "webp" or "svg" or "bmp" or "avif" =>
                MarkdownEmbedKind.Image,
            "pdf" => MarkdownEmbedKind.Pdf,
            "mp3" or "wav" or "m4a" or "aac" or "flac" or "ogg" or "aiff" => MarkdownEmbedKind.Audio,
            "mp4" or "mov" or "m4v" or "webm" or "avi" or "mkv" => MarkdownEmbedKind.Video,
            "" => MarkdownEmbedKind.Note,
            _ => MarkdownEmbedKind.File,
        };

        int? page = null;
        if (fragment is not null)
        {
            foreach (var component in fragment.Split('&'))
            {
                var pair = component.Split('=', 2);
                if (pair.Length != 2) continue;
                switch (pair[0].ToLowerInvariant())
                {
                    case "page" when int.TryParse(pair[1], out var value):
                        page = value;
                        break;
                    case "width" when double.TryParse(pair[1], out var value):
                        width = value;
                        break;
                    case "height" when double.TryParse(pair[1], out var value):
                        height = value;
                        break;
                }
            }
        }

        return new MarkdownEmbed
        {
            Raw = raw,
            Target = target,
            Fragment = fragment,
            Label = label,
            Kind = kind,
            Width = width,
            Height = height,
            Page = page,
        };
    }

    private static (double? Width, double? Height)? ParseDimensions(string value)
    {
        var parts = value.ToLowerInvariant().Split('x');
        if (parts.Length is < 1 or > 2) return null;
        if (!double.TryParse(parts[0], out var width) || width <= 0) return null;
        if (parts.Length == 1) return (width, null);
        if (!double.TryParse(parts[1], out var height) || height <= 0) return null;
        return (width, height);
    }
}

public sealed class MarkdownHeading
{
    public string Id { get; set; } = "";
    public int Level { get; set; }
    public string Title { get; set; } = "";
    public int SourceOffset { get; set; }
}

public sealed class MarkdownReferenceDefinition
{
    public string Destination { get; set; } = "";
    public string? Title { get; set; }
}

/// <summary>Shared Markdown grammar used by the parser, renderer, export, and search.</summary>
public static class MarkdownSyntax
{
    private static readonly Regex BlockIdentifier = new(@"(?m)[ \t]+\^[A-Za-z0-9-]+[ \t]*$", RegexOptions.Compiled);
    private static readonly Regex HeadingCloseSequence = new(@"\s+#+\s*$", RegexOptions.Compiled);
    private static readonly Regex ReferenceDefinition = new(
        @"^[ \t]{0,3}\[([^\]\^][^\]]*)\]:[ \t]*(\S+)(?:[ \t]+[""'(](.*?)[""')])?[ \t]*$",
        RegexOptions.Compiled);
    private static readonly Regex WikiLink = new(
        @"!?\[\[([^\]|#]+)(?:#([^\]|]+))?(?:\|([^\]]+))?\]\]", RegexOptions.Compiled);
    private static readonly Regex TagPattern = new(
        @"(?<![\w#!\[(/])#([A-Za-z][A-Za-z0-9_/-]*)", RegexOptions.Compiled);

    public static string RemoveBlockIdentifiers(string source) => BlockIdentifier.Replace(source, "");

    /// <summary>
    /// Removes paired Obsidian %%…%% comments outside code. An unmatched opener
    /// stays literal instead of hiding the rest of the note.
    /// </summary>
    public static string RemoveComments(string source)
    {
        var lines = source.Replace("\r\n", "\n").Replace('\r', '\n').Split('\n');
        var complete = FindCommentPairs(lines);
        if (complete.Count == 0) return source;

        var output = new List<string>(lines.Length);
        var inFence = false;
        var fence = "";
        var inComment = false;
        for (var lineIndex = 0; lineIndex < lines.Length; lineIndex++)
        {
            var line = lines[lineIndex];
            var trimmed = line.Trim();
            if (!inFence && (trimmed.StartsWith("```") || trimmed.StartsWith("~~~")))
            {
                inFence = true;
                fence = trimmed[..3];
                output.Add(line);
                continue;
            }
            if (inFence)
            {
                output.Add(line);
                if (trimmed.StartsWith(fence, StringComparison.Ordinal)) { inFence = false; fence = ""; }
                continue;
            }
            var builder = new StringBuilder(line.Length);
            var inCode = false;
            for (var column = 0; column < line.Length; column++)
            {
                if (line[column] == '`') { inCode = !inCode; if (!inComment) builder.Append('`'); continue; }
                if (!inCode && column + 1 < line.Length && line[column] == '%' && line[column + 1] == '%'
                    && complete.Contains((lineIndex, column)))
                {
                    inComment = !inComment;
                    column++;
                    continue;
                }
                if (!inComment) builder.Append(line[column]);
            }
            output.Add(builder.ToString());
        }
        return string.Join("\n", output);
    }

    private static HashSet<(int Line, int Column)> FindCommentPairs(string[] lines)
    {
        var markers = new List<(int Line, int Column)>();
        var inFence = false;
        var fence = "";
        for (var lineIndex = 0; lineIndex < lines.Length; lineIndex++)
        {
            var trimmed = lines[lineIndex].Trim();
            if (!inFence && (trimmed.StartsWith("```") || trimmed.StartsWith("~~~")))
            {
                inFence = true;
                fence = trimmed[..3];
                continue;
            }
            if (inFence)
            {
                if (trimmed.StartsWith(fence, StringComparison.Ordinal)) { inFence = false; fence = ""; }
                continue;
            }
            var inCode = false;
            var line = lines[lineIndex];
            for (var column = 0; column + 1 < line.Length; column++)
            {
                if (line[column] == '`') { inCode = !inCode; continue; }
                if (!inCode && line[column] == '%' && line[column + 1] == '%')
                {
                    markers.Add((lineIndex, column));
                    column++;
                }
            }
        }
        var complete = new HashSet<(int Line, int Column)>();
        for (var index = 0; index + 1 < markers.Count; index += 2)
        {
            complete.Add(markers[index]);
            complete.Add(markers[index + 1]);
        }
        return complete;
    }

    public static (string Source, Dictionary<string, MarkdownReferenceDefinition> Definitions)
        ExtractReferenceDefinitions(string source)
    {
        var definitions = new Dictionary<string, MarkdownReferenceDefinition>(StringComparer.OrdinalIgnoreCase);
        var output = new List<string>();
        var inFence = false;
        var fence = "";
        foreach (var line in source.Split('\n'))
        {
            var trimmed = line.Trim();
            if (trimmed.StartsWith("```") || trimmed.StartsWith("~~~"))
            {
                var marker = trimmed[..3];
                if (inFence && marker == fence) { inFence = false; fence = ""; }
                else if (!inFence) { inFence = true; fence = marker; }
                output.Add(line);
                continue;
            }
            if (!inFence)
            {
                var match = ReferenceDefinition.Match(line);
                if (match.Success)
                {
                    var label = match.Groups[1].Value.Trim().ToLowerInvariant();
                    var destination = match.Groups[2].Value.Trim('<', '>');
                    definitions[label] = new MarkdownReferenceDefinition
                    {
                        Destination = destination,
                        Title = match.Groups[3].Success ? match.Groups[3].Value : null,
                    };
                    continue;
                }
            }
            output.Add(line);
        }
        return (string.Join("\n", output), definitions);
    }

    public static string ExpandReferenceLinks(string source,
        Dictionary<string, MarkdownReferenceDefinition> definitions)
    {
        if (definitions.Count == 0) return source;
        var protectedSource = ProtectCode(source);
        var text = protectedSource.Source;

        text = Regex.Replace(text, @"(?<!\\)(!?)\[([^\]]+)\]\[([^\]]*)\]", match =>
        {
            var label = match.Groups[2].Value;
            var id = match.Groups[3].Value;
            var key = (id.Length == 0 ? label : id).ToLowerInvariant();
            if (!definitions.TryGetValue(key, out var definition)) return match.Value;
            var title = definition.Title is null ? "" : $" \"{definition.Title}\"";
            return $"{match.Groups[1].Value}[{label}]({definition.Destination}{title})";
        });

        text = Regex.Replace(text, @"(?<![!\\\[])\[([^\]\n]+)\](?![(\[])", match =>
        {
            var label = match.Groups[1].Value;
            if (!definitions.TryGetValue(label.ToLowerInvariant(), out var definition)) return match.Value;
            var title = definition.Title is null ? "" : $" \"{definition.Title}\"";
            return $"[{label}]({definition.Destination}{title})";
        });

        return RestoreCode(text, protectedSource.Values);
    }

    private static (string Source, List<string> Values) ProtectCode(string source)
    {
        var values = new List<string>();
        var output = new List<string>();
        var lines = source.Split('\n');
        var index = 0;
        while (index < lines.Length)
        {
            var trimmed = lines[index].Trim();
            if (trimmed.StartsWith("```") || trimmed.StartsWith("~~~"))
            {
                var marker = trimmed[..3];
                var end = index + 1;
                while (end < lines.Length)
                {
                    if (lines[end].Trim().StartsWith(marker, StringComparison.Ordinal)) { end++; break; }
                    end++;
                }
                values.Add(string.Join("\n", lines[index..Math.Min(end, lines.Length)]));
                output.Add($"\uE000code{values.Count - 1}\uE001");
                index = end;
            }
            else
            {
                output.Add(ProtectInlineCode(lines[index], values));
                index++;
            }
        }
        return (string.Join("\n", output), values);
    }

    private static string ProtectInlineCode(string line, List<string> values)
    {
        var builder = new StringBuilder();
        var index = 0;
        while (index < line.Length)
        {
            if (line[index] != '`')
            {
                builder.Append(line[index++]);
                continue;
            }
            var runEnd = index;
            while (runEnd < line.Length && line[runEnd] == '`') runEnd++;
            var run = runEnd - index;
            var closing = runEnd;
            var found = -1;
            while (closing < line.Length)
            {
                if (line[closing] != '`') { closing++; continue; }
                var closeEnd = closing;
                while (closeEnd < line.Length && line[closeEnd] == '`') closeEnd++;
                if (closeEnd - closing == run) { found = closeEnd; break; }
                closing = closeEnd;
            }
            if (found < 0)
            {
                builder.Append(line[index..runEnd]);
                index = runEnd;
                continue;
            }
            values.Add(line[index..found]);
            builder.Append($"\uE000code{values.Count - 1}\uE001");
            index = found;
        }
        return builder.ToString();
    }

    private static string RestoreCode(string source, List<string> values)
    {
        for (var i = 0; i < values.Count; i++)
            source = source.Replace($"\uE000code{i}\uE001", values[i]);
        return source;
    }

    public static string DecodeEntities(string source)
    {
        if (!source.Contains('&')) return source;
        return Regex.Replace(source, @"&(#x[0-9A-Fa-f]+|#[0-9]+|[A-Za-z][A-Za-z0-9]+);", match =>
        {
            var token = match.Groups[1].Value;
            if (token.StartsWith("#x", StringComparison.OrdinalIgnoreCase))
            {
                return int.TryParse(token[2..], System.Globalization.NumberStyles.HexNumber,
                    System.Globalization.CultureInfo.InvariantCulture, out var code)
                    ? char.ConvertFromUtf32(code)
                    : match.Value;
            }
            if (token.StartsWith('#'))
                return int.TryParse(token[1..], out var code) ? char.ConvertFromUtf32(code) : match.Value;
            var named = token.ToLowerInvariant() switch
            {
                "amp" => "&", "lt" => "<", "gt" => ">", "quot" => "\"", "apos" => "'",
                "nbsp" => "\u00A0", "copy" => "©", "reg" => "®", "trade" => "™",
                "mdash" => "—", "ndash" => "–", "hellip" => "…", "times" => "×",
                "divide" => "÷", "plusmn" => "±", "ne" => "≠", "le" => "≤", "ge" => "≥",
                "larr" => "←", "rarr" => "→", "uarr" => "↑", "darr" => "↓",
                "alpha" => "α", "beta" => "β", "gamma" => "γ", "delta" => "δ",
                "pi" => "π", "sigma" => "σ", "omega" => "ω", "infin" => "∞",
                _ => null,
            };
            return named ?? match.Value;
        });
    }

    public static string Slug(string title)
    {
        var folded = title.Normalize(NormalizationForm.FormD);
        var builder = new StringBuilder();
        foreach (var c in folded)
        {
            if (System.Globalization.CharUnicodeInfo.GetUnicodeCategory(c)
                == System.Globalization.UnicodeCategory.NonSpacingMark) continue;
            var character = char.ToLowerInvariant(c);
            builder.Append(char.IsLetterOrDigit(character) || character is '-' or '_' or ' '
                ? character : '-');
        }
        var collapsed = Regex.Replace(builder.ToString().Replace(' ', '-'), "-+", "-").Trim('-');
        return collapsed.Length == 0 ? "section" : collapsed;
    }

    public static List<MarkdownHeading> Headings(string source)
    {
        var cleaned = RemoveComments(source);
        var seen = new Dictionary<string, int>(StringComparer.Ordinal);
        var result = new List<MarkdownHeading>();
        var offset = 0;
        var inFence = false;
        var fence = "";
        foreach (var line in cleaned.Split('\n'))
        {
            var trimmed = line.Trim();
            if (trimmed.StartsWith("```") || trimmed.StartsWith("~~~"))
            {
                var marker = trimmed[..3];
                if (inFence && marker == fence) { inFence = false; fence = ""; }
                else if (!inFence) { inFence = true; fence = marker; }
                offset += line.Length + 1;
                continue;
            }
            if (!inFence)
            {
                var level = HeadingLevel(trimmed);
                if (level is not null)
                {
                    var title = CleanedHeadingText(trimmed[level.Value..]);
                    if (title.Length > 0)
                    {
                        var displayTitle = PlainInline(title);
                        var baseSlug = Slug(displayTitle);
                        seen.TryGetValue(baseSlug, out var count);
                        seen[baseSlug] = count + 1;
                        result.Add(new MarkdownHeading
                        {
                            Id = count == 0 ? baseSlug : $"{baseSlug}-{count}",
                            Level = level.Value,
                            Title = displayTitle,
                            SourceOffset = offset,
                        });
                    }
                }
            }
            offset += line.Length + 1;
        }
        return result;
    }

    public static string CleanedHeadingText(string raw)
    {
        var text = HeadingCloseSequence.Replace(raw, "");
        return text.Trim();
    }

    public static int? HeadingLevel(string line)
    {
        var level = 0;
        foreach (var c in line)
        {
            if (c == '#') level++;
            else break;
        }
        if (level is < 1 or > 6) return null;
        if (line.Length <= level || !char.IsWhiteSpace(line[level])) return null;
        return level;
    }

    public static string Destination(string source)
    {
        var path = source.Trim();
        if (path.StartsWith('<'))
        {
            var close = path.IndexOf('>');
            if (close > 0) return path[1..close];
        }
        var title = Regex.Match(path, @"\s+[""']");
        return title.Success ? path[..title.Index].Trim() : path;
    }

    public static string WikiLabel(string raw)
    {
        var parts = raw.Split('|', 2);
        if (parts.Length > 1) return parts[1];
        var target = parts[0];
        var hash = target.IndexOf('#');
        if (hash < 0) return target;
        var note = target[..hash];
        var fragment = target[(hash + 1)..];
        return fragment.StartsWith('^') ? note : $"{note} › {fragment}";
    }

    public static string PlainInline(string source)
    {
        var text = RemoveComments(source);
        text = WikiLink.Replace(text, match =>
        {
            var alias = match.Groups[3].Value;
            var fragment = match.Groups[2].Value;
            if (alias.Length > 0) return alias;
            if (fragment.Length > 0 && !fragment.StartsWith('^'))
                return $"{match.Groups[1].Value} › {fragment}";
            return match.Groups[1].Value;
        });

        var protectedValues = new List<string>();
        string Token(string value)
        {
            protectedValues.Add(value);
            return $"\uE000{protectedValues.Count - 1}\uE001";
        }

        var masked = new StringBuilder();
        for (var index = 0; index < text.Length;)
        {
            var c = text[index];
            if (c == '`')
            {
                var close = text.IndexOf('`', index + 1);
                if (close > index)
                {
                    masked.Append(Token(text[(index + 1)..close]));
                    index = close + 1;
                    continue;
                }
            }
            if (c == '$')
            {
                var display = index + 1 < text.Length && text[index + 1] == '$';
                var delimiter = display ? "$$" : "$";
                var contentStart = index + delimiter.Length;
                var close = text.IndexOf(delimiter, contentStart, StringComparison.Ordinal);
                if (close >= contentStart)
                {
                    masked.Append(Token(text[contentStart..close]));
                    index = close + delimiter.Length;
                    continue;
                }
            }
            if (c == '\\' && index + 1 < text.Length)
            {
                masked.Append(Token(text[index + 1].ToString()));
                index += 2;
                continue;
            }
            masked.Append(c);
            index++;
        }
        text = masked.ToString();
        text = Regex.Replace(text, @"!\[([^\]]*)\]\([^)]*\)", "$1");
        text = Regex.Replace(text, @"\[([^\]]+)\]\([^)]*\)", "$1");
        text = Regex.Replace(text, @"<[^>]+>", "");
        text = Regex.Replace(text, @"[`*_~^=]", "");
        text = Regex.Replace(text, @"\uE000(\d+)\uE001", match =>
            int.TryParse(match.Groups[1].Value, out var index)
                && index >= 0 && index < protectedValues.Count
                ? protectedValues[index] : "");
        return DecodeEntities(text);
    }

    /// <summary>
    /// Extracts inline tags. Wiki links, link destinations, code spans, and
    /// heading anchors are stripped first so `[[#Intro]]`, `[x](#anchor)`, and
    /// `#fff` colour literals never become tags.
    /// </summary>
    public static HashSet<string> ExtractTags(string source)
    {
        var result = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        if (string.IsNullOrEmpty(source)) return result;
        var text = RemoveComments(source);
        text = Regex.Replace(text, @"```.*?```", " ", RegexOptions.Singleline);
        text = Regex.Replace(text, @"`[^`]*`", " ");
        text = WikiLink.Replace(text, " ");
        text = Regex.Replace(text, @"!?\[([^\]]*)\]\([^)]*\)", "$1");
        text = Regex.Replace(text, @"<[^>]+>", " ");
        foreach (Match match in TagPattern.Matches(text))
        {
            var tag = match.Groups[1].Value.Trim('/', '-');
            if (tag.Length == 0) continue;
            if (tag.Length is 3 or 6 or 8 && tag.All(Uri.IsHexDigit)) continue;
            result.Add(tag.ToLowerInvariant());
        }
        return result;
    }

    public static string? TitleCandidate(string markdown)
    {
        if (string.IsNullOrWhiteSpace(markdown)) return null;
        var parsed = MarkdownParser.Parse(markdown);
        foreach (var block in parsed)
        {
            if (block is HeadingBlock heading)
            {
                var title = PlainInline(heading.Text).Trim();
                if (title.Length > 0) return Truncate(title);
            }
            if (block is ParagraphBlock paragraph)
            {
                var title = PlainInline(paragraph.Text).Trim();
                if (title.Length > 0) return Truncate(title);
            }
        }
        return null;
    }

    private static string Truncate(string value) =>
        value.Length <= 80 ? value : value[..80].TrimEnd() + "…";

    public static string PlainText(string markdown)
    {
        var blocks = MarkdownParser.Parse(markdown);
        var pieces = new List<string>();
        foreach (var block in blocks)
        {
            switch (block)
            {
                case HeadingBlock heading:
                    pieces.Add(PlainInline(heading.Text));
                    break;
                case ParagraphBlock paragraph:
                    pieces.Add(PlainInline(paragraph.Text));
                    break;
                case ListBlock list:
                    pieces.AddRange(list.Items.Select(item => PlainInline(item.Text)));
                    break;
                case QuoteBlock quote:
                    pieces.Add(PlainInline(quote.Text));
                    break;
                case CodeBlock code:
                    pieces.Add(code.Content);
                    break;
                case CalloutBlock callout:
                    pieces.Add(PlainInline(callout.Text));
                    break;
                case TableBlock table:
                    pieces.AddRange(table.Headers.Select(PlainInline));
                    pieces.AddRange(table.Rows.SelectMany(row => row.Select(PlainInline)));
                    break;
                case MathBlock math:
                    pieces.Add(MathText.ToDisplay(math.Latex));
                    break;
                case FootnoteBlock footnote:
                    pieces.Add(PlainInline(footnote.Text));
                    break;
            }
        }
        return string.Join(" ", pieces);
    }

    public static string StripHtml(string source) =>
        WebUtility.HtmlDecode(Regex.Replace(source, "<[^>]+>", ""));
}

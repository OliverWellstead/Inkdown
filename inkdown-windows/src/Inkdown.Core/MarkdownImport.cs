namespace Inkdown.Core;

/// <summary>
/// Frontmatter extracted while importing a Markdown file. The body is returned
/// without the YAML block because the canvas document stores properties
/// separately and the exporter writes them back in front of the prose.
/// </summary>
public sealed class ImportedMarkdown
{
    public string? Title { get; init; }
    public Dictionary<string, string>? Frontmatter { get; init; }
    public string Body { get; init; } = "";
}

public static class MarkdownImport
{
    public static ImportedMarkdown Parse(string source)
    {
        var normalized = source.Replace("\r\n", "\n");
        if (normalized.StartsWith('\uFEFF')) normalized = normalized[1..];
        var lines = normalized.Split('\n');
        if (lines.Length == 0 || lines[0].Trim() != "---")
            return new ImportedMarkdown { Body = source };

        var closing = -1;
        for (var index = 1; index < lines.Length; index++)
        {
            var trimmed = lines[index].Trim();
            if (trimmed is "---" or "...") { closing = index; break; }
        }
        if (closing < 0) return new ImportedMarkdown { Body = source };

        var properties = ParseFrontmatter(lines.Skip(1).Take(closing - 1).ToList());
        var body = string.Join("\n", lines.Skip(closing + 1));
        var title = properties.TryGetValue("title", out var value) && !string.IsNullOrWhiteSpace(value)
            ? value.Trim()
            : null;
        return new ImportedMarkdown
        {
            Title = title,
            Frontmatter = properties.Count == 0 ? null : properties,
            Body = body,
        };
    }

    /// <summary>
    /// Imports the practical subset of YAML used by note apps: nested mappings
    /// are flattened under dotted keys, `|` and `>` block scalars are folded,
    /// lists become comma-separated values, and explicit empty values survive.
    /// </summary>
    private static Dictionary<string, string> ParseFrontmatter(List<string> rawLines)
    {
        var lines = new List<FrontmatterLine>();
        foreach (var line in rawLines)
        {
            var trimmed = line.Trim();
            if (trimmed.Length == 0 || trimmed.StartsWith('#')) continue;
            var indent = 0;
            foreach (var character in line)
            {
                if (character == ' ') indent++;
                else if (character == '\t') indent += 2;
                else break;
            }
            lines.Add(new FrontmatterLine(indent, trimmed));
        }

        var properties = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        var index = 0;
        ParseBlock(lines, ref index, lines.Count == 0 ? 0 : lines[0].Indent, "", properties);
        return properties;
    }

    private static void ParseBlock(List<FrontmatterLine> lines, ref int index, int indent,
        string prefix, Dictionary<string, string> properties)
    {
        while (index < lines.Count)
        {
            var line = lines[index];
            if (line.Indent < indent) return;
            if (line.Indent > indent) { index++; continue; }
            var colon = line.Text.IndexOf(':');
            if (colon < 0) { index++; continue; }
            var key = line.Text[..colon].Trim().ToLowerInvariant();
            var value = line.Text[(colon + 1)..].Trim();
            if (key.Length == 0) { index++; continue; }
            index++;
            var fullKey = prefix + key;

            if (value is "|" or ">" or "|-" or ">-" or "|+" or ">+")
            {
                var block = new List<string>();
                while (index < lines.Count && lines[index].Indent > indent)
                {
                    block.Add(lines[index].Text);
                    index++;
                }
                var folded = value.StartsWith('>');
                var joined = folded ? string.Join(" ", block) : string.Join("\n", block);
                if (value.EndsWith('-')) joined = joined.Trim();
                properties[fullKey] = joined;
                continue;
            }

            if (value.Length == 0)
            {
                if (index < lines.Count && lines[index].Indent > indent)
                {
                    if (lines[index].Text.StartsWith("- "))
                    {
                        var items = new List<string>();
                        while (index < lines.Count && lines[index].Indent > indent
                               && lines[index].Text.StartsWith("- "))
                        {
                            items.Add(Unquoted(lines[index].Text[2..]));
                            index++;
                        }
                        properties[fullKey] = string.Join(", ", items);
                    }
                    else
                    {
                        var childIndent = lines[index].Indent;
                        ParseBlock(lines, ref index, childIndent, fullKey + ".", properties);
                    }
                }
                else
                {
                    properties[fullKey] = "";
                }
                continue;
            }

            properties[fullKey] = Unquoted(value);
        }
    }

    private static string Unquoted(string raw)
    {
        var value = raw.Trim();
        if (value.Length >= 2
            && ((value.StartsWith('"') && value.EndsWith('"'))
                || (value.StartsWith('\'') && value.EndsWith('\''))))
        {
            value = value[1..^1];
        }
        return value;
    }

    private sealed record FrontmatterLine(int Indent, string Text);
}

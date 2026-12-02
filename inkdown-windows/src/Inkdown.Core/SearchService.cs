using System.Text.RegularExpressions;

namespace Inkdown.Core;

public sealed class NoteSummary
{
    public Guid Id { get; init; }
    public string Title { get; init; } = "Untitled";
    public string Snippet { get; init; } = "";
    public string Path { get; init; } = "";
    public string Folder { get; init; } = "";
    public List<string> Tags { get; init; } = new();
    public int WordCount { get; init; }
    public bool Favorite { get; init; }
    public bool Pinned { get; init; }
    public DateTime UpdatedAt { get; init; }
    public string PlainBody { get; init; } = "";
    public string Corpus { get; init; } = "";
}

public sealed class SearchHit
{
    public Guid NoteId { get; init; }
    public string Title { get; init; } = "";
    public string Path { get; init; } = "";
    public string Snippet { get; init; } = "";
    public Guid? ItemId { get; init; }
    public bool TitleMatch { get; init; }
}

public sealed class BacklinkEntry
{
    public Guid NoteId { get; init; }
    public string NoteTitle { get; init; } = "";
    public string Path { get; init; } = "";
    public string Snippet { get; init; } = "";
    public string? Fragment { get; init; }
}

public sealed class BacklinksReport
{
    public List<BacklinkEntry> Linked { get; } = new();
    public List<BacklinkEntry> Unlinked { get; } = new();
    public List<BacklinkEntry> Unresolved { get; } = new();
}

public sealed class OutlineEntry
{
    public Guid ItemId { get; init; }
    public int Level { get; init; }
    public string Title { get; init; } = "";
}

public static class NoteSearch
{
    private static readonly Regex WikiLinkRegex = new(
        @"(?<!!)\[\[([^\]|#]+)(?:#([^\]|]+))?(?:\|([^\]]+))?\]\]",
        RegexOptions.Compiled);

    public static NoteSummary BuildSummary(StoredDocument stored)
    {
        var document = stored.Document;
        var pieces = new List<string>();
        var words = 0;
        foreach (var item in document.Items.OrderBy(i => i.Y).ThenBy(i => i.X))
        {
            if (item.Paragraph is { } paragraph)
            {
                var plain = MarkdownSyntax.PlainText(paragraph.Markdown);
                if (plain.Length > 0) pieces.Add(plain);
                words += paragraph.Markdown.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Length;
            }
            else if (item.TextBox is { } box)
            {
                if (box.Text.Length > 0) pieces.Add(box.Text);
                words += box.Text.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Length;
            }
            else if (item.Chart is { } chart)
            {
                pieces.Add(chart.Title);
            }
            else if (item.Graph is { } graph)
            {
                pieces.Add(graph.Title);
            }
        }
        var body = string.Join("\n", pieces.Where(piece => piece.Length > 0));
        var snippet = body.Length > 220 ? body[..220].TrimEnd() + "…" : body;
        var tags = document.Tags;
        var corpus = string.Join("\n", new[]
        {
            document.Title,
            body,
            string.Join(" ", tags),
            stored.Folder,
        });
        return new NoteSummary
        {
            Id = document.Id,
            Title = document.Title,
            Snippet = snippet.Replace('\n', ' '),
            Path = stored.Url,
            Folder = stored.Folder,
            Tags = tags,
            WordCount = words,
            Favorite = document.Favorite,
            Pinned = document.Pinned,
            UpdatedAt = document.UpdatedAt,
            PlainBody = body,
            Corpus = corpus,
        };
    }

    public static List<SearchHit> Search(IEnumerable<StoredDocument> documents, string query, int limit = 200)
    {
        var hits = new List<SearchHit>();
        var trimmed = (query ?? "").Trim();
        if (trimmed.Length == 0) return hits;
        var comparison = StringComparison.CurrentCultureIgnoreCase;
        foreach (var stored in documents)
        {
            var document = stored.Document;
            var titleMatch = document.Title.Contains(trimmed, comparison);
            Guid? itemId = null;
            var snippet = "";
            var body = new List<string>();
            foreach (var item in document.Items.OrderBy(i => i.Y).ThenBy(i => i.X))
            {
                var text = item.Paragraph is { } paragraph ? MarkdownSyntax.PlainText(paragraph.Markdown)
                    : item.TextBox is { } box ? box.Text
                    : item.Chart is { } chart ? $"{chart.Title} {chart.Kind.DisplayName()}"
                    : item.Graph is { } graph ? graph.Title
                    : null;
                if (text is null) continue;
                body.Add(text);
                if (itemId is null && text.Contains(trimmed, comparison))
                {
                    itemId = item.Id;
                    snippet = Snippet(text, trimmed);
                }
            }
            if (!titleMatch && itemId is null)
            {
                if (document.Frontmatter is not null && document.Frontmatter.Values
                        .Any(value => value.Contains(trimmed, comparison)))
                {
                    // A property match still counts; show the first body text.
                    snippet = Snippet(string.Join(" ", body), trimmed);
                    if (snippet.Length == 0) snippet = "Property match";
                }
                else continue;
            }
            if (snippet.Length == 0)
            {
                snippet = Snippet(string.Join(" ", body), trimmed);
                if (snippet.Length == 0) snippet = stored.Folder.Length > 0 ? stored.Folder : "Title match";
            }
            hits.Add(new SearchHit
            {
                NoteId = document.Id,
                Title = document.Title,
                Path = stored.Url,
                Snippet = snippet,
                ItemId = itemId,
                TitleMatch = titleMatch,
            });
            if (hits.Count >= limit) break;
        }
        return hits.OrderByDescending(hit => hit.TitleMatch).ToList();
    }

    private static string Snippet(string text, string query)
    {
        var normalized = text.Replace('\n', ' ');
        var index = normalized.IndexOf(query, StringComparison.CurrentCultureIgnoreCase);
        if (index < 0) return normalized.Length > 160 ? normalized[..160] + "…" : normalized;
        var start = Math.Max(0, index - 60);
        var length = Math.Min(normalized.Length - start, 180);
        var snippet = normalized.Substring(start, length).Trim();
        return (start > 0 ? "…" : "") + snippet + (start + length < normalized.Length ? "…" : "");
    }

    public static int ReplaceAll(CanvasDocument document, string find, string replace)
    {
        if (string.IsNullOrEmpty(find)) return 0;
        var count = 0;
        foreach (var item in document.Items)
        {
            if (item.Paragraph is { } paragraph)
            {
                var updated = paragraph.Markdown.Replace(find, replace, StringComparison.CurrentCultureIgnoreCase);
                if (updated != paragraph.Markdown)
                {
                    count += Occurrences(paragraph.Markdown, find);
                    paragraph.Markdown = updated;
                }
            }
            else if (item.TextBox is { } box)
            {
                var updated = box.Text.Replace(find, replace, StringComparison.CurrentCultureIgnoreCase);
                if (updated != box.Text)
                {
                    count += Occurrences(box.Text, find);
                    box.Text = updated;
                }
            }
        }
        if (count > 0) document.UpdatedAt = DateTime.UtcNow;
        return count;
    }

    private static int Occurrences(string source, string find)
    {
        var count = 0;
        var index = 0;
        while ((index = source.IndexOf(find, index, StringComparison.CurrentCultureIgnoreCase)) >= 0)
        {
            count++;
            index += find.Length;
        }
        return count;
    }

    public static BacklinksReport Backlinks(CanvasDocument target, IEnumerable<StoredDocument> all)
    {
        var report = new BacklinksReport();
        var targetTitle = target.Title.Trim();
        var documents = all.ToList();
        var titles = documents.Select(d => d.Document.Title.Trim())
            .Append(targetTitle)
            .ToHashSet(StringComparer.CurrentCultureIgnoreCase);

        foreach (var stored in documents)
        {
            if (stored.Document.Id == target.Id) continue;
            var anyLinked = false;
            foreach (var paragraph in stored.Document.Paragraphs)
            {
                var markdown = paragraph.Paragraph!.Markdown;
                foreach (Match match in WikiLinkRegex.Matches(markdown))
                {
                    var linkTarget = match.Groups[1].Value.Trim();
                    if (!string.Equals(linkTarget, targetTitle, StringComparison.CurrentCultureIgnoreCase)) continue;
                    anyLinked = true;
                    report.Linked.Add(new BacklinkEntry
                    {
                        NoteId = stored.Document.Id,
                        NoteTitle = stored.Document.Title,
                        Path = stored.Url,
                        Snippet = SnippetFor(markdown, match.Value),
                        Fragment = match.Groups[2].Value.Length > 0 ? match.Groups[2].Value : null,
                    });
                }
            }
            if (!anyLinked)
            {
                foreach (var paragraph in stored.Document.Paragraphs)
                {
                    var plain = MarkdownSyntax.PlainText(paragraph.Paragraph!.Markdown);
                    if (!plain.Contains(targetTitle, StringComparison.CurrentCultureIgnoreCase)) continue;
                    report.Unlinked.Add(new BacklinkEntry
                    {
                        NoteId = stored.Document.Id,
                        NoteTitle = stored.Document.Title,
                        Path = stored.Url,
                        Snippet = Snippet(plain, targetTitle),
                    });
                    break;
                }
            }
        }

        foreach (var paragraph in target.Paragraphs)
        {
            foreach (Match match in WikiLinkRegex.Matches(paragraph.Paragraph!.Markdown))
            {
                var linkTarget = match.Groups[1].Value.Trim();
                if (linkTarget.Length == 0 || titles.Contains(linkTarget)) continue;
                report.Unresolved.Add(new BacklinkEntry
                {
                    NoteId = target.Id,
                    NoteTitle = target.Title,
                    Path = "",
                    Snippet = SnippetFor(paragraph.Paragraph.Markdown, match.Value),
                    Fragment = match.Groups[2].Value.Length > 0 ? match.Groups[2].Value : null,
                });
            }
        }

        return report;
    }

    private static string SnippetFor(string markdown, string reference)
    {
        var index = markdown.IndexOf(reference, StringComparison.Ordinal);
        if (index < 0) return MarkdownSyntax.PlainInline(markdown).Take(160).ToString() ?? "";
        var start = Math.Max(0, index - 45);
        var length = Math.Min(markdown.Length - start, 150);
        return markdown.Substring(start, length).Replace('\n', ' ').Trim();
    }

    public static List<OutlineEntry> Outline(CanvasDocument document)
    {
        var entries = new List<OutlineEntry>();
        foreach (var item in document.Paragraphs.OrderBy(p => p.Y).ThenBy(p => p.X))
        {
            var headings = MarkdownSyntax.Headings(item.Paragraph!.Markdown);
            entries.AddRange(headings.Select(heading => new OutlineEntry
            {
                ItemId = item.Id,
                Level = heading.Level,
                Title = heading.Title,
            }));
        }
        return entries;
    }

    public static HashSet<string> ReferencedImages(IEnumerable<CanvasDocument> documents)
    {
        var referenced = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var document in documents)
        {
            foreach (var item in document.ImageItems)
            {
                var name = item.Image!.FileName;
                referenced.Add(name);
                referenced.Add(Path.GetFileNameWithoutExtension(name));
            }
            foreach (var paragraph in document.Paragraphs)
            {
                foreach (Match match in Regex.Matches(paragraph.Paragraph!.Markdown,
                             @"!\[\[([^\]|]+)(?:\|[^\]]*)?\]\]|!\[[^\]]*\]\(([^)]+)\)"))
                {
                    var name = match.Groups[1].Success ? match.Groups[1].Value : match.Groups[2].Value;
                    name = MarkdownSyntax.Destination(name);
                    name = Path.GetFileName(name);
                    referenced.Add(name);
                    referenced.Add(Path.GetFileNameWithoutExtension(name));
                }
            }
            foreach (var box in document.TextBoxItems)
            {
                foreach (Match match in Regex.Matches(box.TextBox!.Text, @"!\[\[([^\]|]+)(?:\|[^\]]*)?\]\]"))
                {
                    var name = Path.GetFileName(match.Groups[1].Value);
                    referenced.Add(name);
                    referenced.Add(Path.GetFileNameWithoutExtension(name));
                }
            }
        }
        return referenced;
    }
}

using System.Net;
using System.Text;
using System.Text.RegularExpressions;

namespace Inkdown.Core;

/// <summary>
/// Offline, script-free HTML export. Raw note HTML is sanitised, links are
/// restricted to safe schemes, and referenced images can be inlined as data
/// URIs so a shared note is self-contained.
/// </summary>
public static class DocumentExport
{
    private static readonly Regex ScriptTag = new(
        @"<\s*(script|style|iframe|object|embed|form|meta|link)\b[^>]*>.*?<\s*/\s*\1\s*>",
        RegexOptions.IgnoreCase | RegexOptions.Singleline | RegexOptions.Compiled);
    private static readonly Regex SelfClosingUnsafe = new(
        @"<\s*(script|style|iframe|object|embed|form|meta|link)\b[^>]*/?>",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);
    private static readonly Regex EventAttribute = new(
        @"\s+on[a-z]+\s*=\s*(""[^""]*""|'[^']*'|[^\s>]+)",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);
    private static readonly Regex DangerousUrl = new(
        @"(href|src)\s*=\s*(""[^""]*""|'[^']*'|[^\s>]+)",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    public static string Markdown(CanvasDocument document) => document.MarkdownExport();

    public static string Html(CanvasDocument document,
        CanvasPageSize? pageSize = null,
        IReadOnlyDictionary<string, byte[]>? images = null,
        IReadOnlyDictionary<Guid, byte[]>? visuals = null)
    {
        var size = pageSize ?? document.ResolvedPageSize;
        var markdown = string.Join("\n\n", document.Paragraphs
            .Select(item => item.Paragraph!.Markdown)
            .Where(text => !string.IsNullOrWhiteSpace(text)));
        var blocks = MarkdownParser.Parse(markdown);
        var headings = MarkdownSyntax.Headings(markdown);
        var headingCursor = 0;
        var prose = new StringBuilder();
        foreach (var block in blocks)
        {
            var id = HeadingId(block, headings, ref headingCursor);
            prose.AppendLine(Render(block, id, images));
        }

        var toc = headings.Count >= 3
            ? "<nav class=\"toc\"><strong>Contents</strong>\n"
              + string.Join("\n", headings.Select(h =>
                  $"<a class=\"level-{h.Level}\" href=\"#{Escape(h.Id)}\">{Escape(h.Title)}</a>"))
              + "\n</nav>\n"
            : "";

        var properties = blocks.Any(block => block is FrontmatterBlock)
            ? ""
            : PropertiesHtml(document);
        var figures = FiguresHtml(document, visuals, images);
        var tags = string.Join(" ", document.Tags.Select(tag => $"<span class=\"tag\">#{Escape(tag)}</span>"));
        var width = size.IsInfinite() ? 900 : (int)size.Width();
        var updated = document.UpdatedAt.ToLocalTime().ToString("d MMMM yyyy, HH:mm");

        return $$"""
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'none'; style-src 'unsafe-inline'; img-src data: file:; media-src data: file:; frame-src 'none'; font-src data:; connect-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'">
<title>{{Escape(document.Title)}}</title>
<style>
:root { color-scheme: light dark; }
body { margin: 0 auto; max-width: {{width}}px; padding: 56px 48px 96px; font: 17px/1.65 "Segoe UI", "Iowan Old Style", Georgia, serif; color: #26241f; background: #fbfaf7; }
header { margin-bottom: 38px; padding-bottom: 16px; border-bottom: 1px solid #ded9cf; }
h1 { font-size: 32px; line-height: 1.15; margin: 0 0 8px; letter-spacing: -0.02em; }
h2 { font-size: 24px; margin: 1.6em 0 0.5em; }
h3 { font-size: 19px; margin: 1.4em 0 0.4em; }
a { color: #9b5a2c; text-decoration-thickness: 1px; text-underline-offset: 2px; }
blockquote { margin: 1em 0; padding: 2px 0 2px 16px; border-left: 3px solid #c9bda9; color: #625c52; }
pre { overflow-x: auto; padding: 12px 14px; border-radius: 6px; background: #f0ede6; font-size: 14px; }
code { font: 0.88em "Cascadia Mono", Consolas, monospace; }
table { border-collapse: collapse; margin: 1em 0; width: 100%; font-size: 15px; }
th, td { border: 1px solid #ded9cf; padding: 6px 9px; text-align: left; }
th { background: #f3efe7; }
.callout { margin: 1em 0; padding: 12px 14px; border-left: 3px solid #9b5a2c; background: #f7f1e7; border-radius: 0 6px 6px 0; }
.callout-title { font-weight: 600; margin-bottom: 4px; }
.math { overflow-x: auto; padding: 4px 0; font: 0.95em "Cambria Math", "Times New Roman", serif; color: #3a3a3a; }
mark { background: #ffe6a3; color: inherit; }
kbd { font: 0.85em "Cascadia Mono", Consolas, monospace; padding: 1px 4px; border: 1px solid #c9bda9; border-radius: 3px; }
.mermaid { overflow-x: auto; padding: 12px; border-radius: 6px; background: rgba(127,127,127,0.07); }
.embed { margin: 1em 0; padding: 12px 14px; border: 1px solid #ded9cf; border-radius: 6px; }
.footnote { font-size: 13px; color: #625c52; }
.toc { margin: 1em 0 1.5em; padding: 12px 16px; border: 1px solid #ded9cf; border-radius: 6px; }
.toc a { display: block; margin: 2px 0; }
.toc .level-2 { margin-left: 14px; } .toc .level-3 { margin-left: 28px; }
.toc .level-4, .toc .level-5, .toc .level-6 { margin-left: 42px; }
.tag { display: inline-block; font: 12px "Cascadia Mono", Consolas, monospace; color: #7c4e2d; background: #f1e8db; border-radius: 10px; padding: 2px 7px; }
.meta { color: #7a746a; font-size: 13px; }
.textbox { margin: 1.2em 0; padding: 10px 12px; border-left: 3px solid #2f6b4f; color: #2f6b4f; background: #f2f8f4; white-space: pre-wrap; }
.figure { margin: 1.4em 0; } .figure img { display: block; max-width: 100%; height: auto; margin: .6em 0; border: 1px solid #ded9cf; border-radius: 6px; background: #fff; }
.properties { margin: 1em 0; font-size: 13px; } .properties td:first-child { width: 22%; font-weight: 600; color: #625c52; }
@media (prefers-color-scheme: dark) {
 body { color: #eeeae2; background: #111; }
 .textbox { color: #7dce9f; background: #16241b; border-left-color: #7dce9f; }
 .meta { color: #aaa; } th { background: #222; } th, td { border-color: #3a3a3a; }
 pre { background: #1b1b1b; } .callout { background: #231d16; } a { color: #e0b083; }
}
@media print { body { max-width: none; padding: 0; } a { color: inherit; } .toc { break-after: page; } }
</style>
</head>
<body>
<header>
<h1>{{Escape(document.Title)}}</h1>
<div class="meta">{Escape(updated)}</div>
<div>{{tags}}</div>
</header>
<main>
{{toc}}{{properties}}{{prose}}{{figures}}
</main>
</body>
</html>
""";
    }

    private static string? HeadingId(MarkdownBlock block, List<MarkdownHeading> headings, ref int cursor)
    {
        if (block is not HeadingBlock heading) return null;
        var target = MarkdownSyntax.PlainInline(heading.Text).Trim();
        for (var i = cursor; i < headings.Count; i++)
        {
            if (headings[i].Level == heading.Level
                && string.Equals(headings[i].Title, target, StringComparison.CurrentCultureIgnoreCase))
            {
                cursor = i + 1;
                return headings[i].Id;
            }
        }
        return null;
    }

    private static string PropertiesHtml(CanvasDocument document)
    {
        if (document.Frontmatter is not { Count: > 0 }) return "";
        var rows = document.Frontmatter.Keys.OrderBy(key => key, StringComparer.Ordinal)
            .Select(key => $"<tr><td>{Escape(key)}</td><td>{Inline(document.Frontmatter[key])}</td></tr>");
        return $"<table class=\"properties\"><tbody>{string.Join("", rows)}</tbody></table>\n";
    }

    private static string FiguresHtml(CanvasDocument document,
        IReadOnlyDictionary<Guid, byte[]>? visuals,
        IReadOnlyDictionary<string, byte[]>? images = null)
    {
        var output = new StringBuilder();
        string Visual(CanvasItem item, string alt)
        {
            if (visuals is null || !visuals.TryGetValue(item.Id, out var data) || data.Length == 0) return "";
            return $"<img src=\"data:image/png;base64,{Convert.ToBase64String(data)}\" alt=\"{Escape(alt)}\">";
        }

        foreach (var item in document.Items.OrderBy(i => i.Y).ThenBy(i => i.X))
        {
            if (item.Drawing is { } drawing)
            {
                var image = Visual(item, $"Ink {drawing.Tool.DisplayName().ToLowerInvariant()}");
                if (image.Length > 0) output.AppendLine($"<figure class=\"figure\">{image}</figure>");
            }
            else if (item.TextBox is { } box)
            {
                var text = Escape(box.Text).Replace("\n", "<br>");
                if (!string.IsNullOrWhiteSpace(text))
                    output.AppendLine($"<p class=\"textbox\" style=\"font-size:{Math.Round(box.FontSize)}px\">{text}</p>");
            }
            else if (item.Chart is { } chart)
            {
                var title = string.IsNullOrWhiteSpace(chart.Title) ? "Untitled chart" : chart.Title;
                output.AppendLine($"<section class=\"figure\">{Visual(item, "Chart: " + title)}");
                output.AppendLine($"<h2>{Escape(title)}</h2><p class=\"meta\">{Escape(chart.Kind.DisplayName())}</p>");
                output.AppendLine("<table><thead><tr><th>Category</th>");
                foreach (var series in chart.Series) output.Append($"<th>{Escape(series.Name)}</th>");
                output.AppendLine("</tr></thead><tbody>");
                for (var index = 0; index < chart.Labels.Count; index++)
                {
                    output.Append($"<tr><td>{Escape(chart.Labels[index])}</td>");
                    foreach (var series in chart.Series)
                    {
                        var value = index < series.Values.Count ? series.Values[index] : 0;
                        output.Append($"<td>{value.ToString("0.######", System.Globalization.CultureInfo.InvariantCulture)}</td>");
                    }
                    output.AppendLine("</tr>");
                }
                output.AppendLine("</tbody></table></section>");
            }
            else if (item.Graph is { } graph)
            {
                var title = string.IsNullOrWhiteSpace(graph.Title) ? "Function graph" : graph.Title;
                output.AppendLine($"<section class=\"figure\">{Visual(item, "Graph: " + title)}");
                output.AppendLine($"<h2>{Escape(title)}</h2><ul>");
                foreach (var function in graph.Functions.Where(f => f.IsVisible))
                    output.AppendLine($"<li>{Escape(function.DisplayLabel)}(x) = {Escape(function.Expression)}</li>");
                foreach (var relation in graph.ImplicitRelations ?? new List<ImplicitRelation>())
                    if (relation.IsVisible) output.AppendLine($"<li>{Escape(relation.Equation)}</li>");
                foreach (var curve in graph.ParametricCurves ?? new List<ParametricCurve>())
                    if (curve.IsVisible) output.AppendLine($"<li>x = {Escape(curve.XExpression)}, y = {Escape(curve.YExpression)}</li>");
                foreach (var curve in graph.PolarCurves ?? new List<PolarCurve>())
                    if (curve.IsVisible) output.AppendLine($"<li>r = {Escape(curve.Expression)}</li>");
                output.AppendLine("</ul></section>");
            }
            else if (item.Image is { } image)
            {
                var source = $"images/{Escape(image.FileName)}";
                if (images is not null)
                {
                    var key = images.Keys.FirstOrDefault(candidate =>
                        string.Equals(candidate, image.FileName, StringComparison.OrdinalIgnoreCase)
                        || string.Equals(Path.GetFileNameWithoutExtension(candidate),
                            Path.GetFileNameWithoutExtension(image.FileName), StringComparison.OrdinalIgnoreCase));
                    if (key is not null)
                        source = $"data:image/png;base64,{Convert.ToBase64String(images[key])}";
                }
                output.AppendLine($"<figure class=\"figure\"><img src=\"{source}\" alt=\"{Escape(image.AltText)}\"></figure>");
            }
        }
        return output.ToString();
    }

    private static string Render(MarkdownBlock block, string? headingId,
        IReadOnlyDictionary<string, byte[]>? images)
    {
        switch (block)
        {
            case HeadingBlock heading:
            {
                var tag = $"h{Math.Clamp(heading.Level, 1, 6)}";
                var id = headingId ?? MarkdownSyntax.Slug(MarkdownSyntax.PlainInline(heading.Text));
                return $"<{tag} id=\"{Escape(id)}\">{Inline(heading.Text)}</{tag}>";
            }
            case ParagraphBlock paragraph:
                return $"<p>{Inline(paragraph.Text)}</p>";
            case ListBlock list:
            {
                var tag = list.Ordered ? "ol" : "ul";
                var rows = string.Join("\n", list.Items.Select(item =>
                {
                    var checkbox = item.Checked switch { true => "☑ ", false => "☐ ", _ => "" };
                    return $"<li style=\"margin-left:{Math.Max(0, item.Level) * 18}px\">{checkbox}{Inline(item.Text)}</li>";
                }));
                return $"<{tag}>\n{rows}\n</{tag}>";
            }
            case QuoteBlock quote:
                return $"<blockquote>{Inline(quote.Text)}</blockquote>";
            case CodeBlock code:
            {
                var languageClass = code.Language is null ? "" : $" class=\"language-{Escape(code.Language)}\"";
                return $"<pre><code{languageClass}>{Escape(code.Content)}</code></pre>";
            }
            case RuleBlock:
                return "<hr>";
            case MathBlock math:
                return $"<div class=\"math\">{Escape(MathText.ToDisplay(math.Latex))}</div>";
            case TableBlock table:
            {
                string Align(int index) => index < table.Alignments.Length
                    ? table.Alignments[index] switch
                    {
                        MarkdownTableAlignment.Center => "center",
                        MarkdownTableAlignment.Right => "right",
                        _ => "left",
                    }
                    : "left";
                var head = string.Join("", table.Headers.Select((value, index) =>
                    $"<th style=\"text-align:{Align(index)}\">{Inline(value)}</th>"));
                var body = string.Join("\n", table.Rows.Select(row =>
                    "<tr>" + string.Join("", row.Select((value, index) =>
                        $"<td style=\"text-align:{Align(index)}\">{Inline(value)}</td>")) + "</tr>"));
                return $"<table><thead><tr>{head}</tr></thead><tbody>\n{body}\n</tbody></table>";
            }
            case ImageBlock image:
            {
                var destination = MarkdownSyntax.Destination(image.Source);
                var name = Path.GetFileName(destination);
                if (images is not null && images.TryGetValue(name, out var data))
                    return $"<img src=\"data:image/png;base64,{Convert.ToBase64String(data)}\" alt=\"{Escape(image.Alt)}\">";
                return $"<img src=\"images/{Escape(name)}\" alt=\"{Escape(image.Alt)}\">";
            }
            case HtmlBlock html:
                return SanitizeHtml(html.Html);
            case MermaidBlock mermaid:
                return $"<pre class=\"mermaid\">{Escape(mermaid.Source)}</pre>";
            case EmbedBlock embed:
                return $"<div class=\"embed\"><div class=\"embed-title\">{Escape(embed.Embed.DisplayTitle)}</div><div class=\"meta\">{Escape(embed.Embed.Kind.ToString())}</div></div>";
            case CalloutBlock callout:
            {
                var title = Escape(callout.Title);
                if (callout.Collapsed is { } collapsed)
                    return $"<details class=\"callout\"{(collapsed ? "" : " open")}><summary class=\"callout-title\">{title}</summary><div class=\"callout-body\">{Inline(callout.Text)}</div></details>";
                return $"<div class=\"callout\"><div class=\"callout-title\">{title}</div><div class=\"callout-body\">{Inline(callout.Text)}</div></div>";
            }
            case FootnoteBlock footnote:
                return $"<div class=\"footnote\" id=\"fn-{Escape(footnote.Id)}\">{Inline(footnote.Text)}</div>";
            case FrontmatterBlock frontmatter:
            {
                var rows = frontmatter.Values.Keys.OrderBy(key => key, StringComparer.Ordinal)
                    .Select(key => $"<tr><td>{Escape(key)}</td><td>{Inline(frontmatter.Values[key])}</td></tr>");
                return $"<table class=\"properties\"><tbody>{string.Join("", rows)}</tbody></table>";
            }
            default:
                return "";
        }
    }

    public static string Inline(string markdown)
    {
        var builder = new StringBuilder();
        foreach (var span in InlineParser.Parse(markdown))
        {
            var text = Escape(span.Text);
            switch (span.Style)
            {
                case InlineStyle.Bold:
                    builder.Append($"<strong>{text}</strong>");
                    break;
                case InlineStyle.Italic:
                    builder.Append($"<em>{text}</em>");
                    break;
                case InlineStyle.BoldItalic:
                    builder.Append($"<strong><em>{text}</em></strong>");
                    break;
                case InlineStyle.Code:
                    builder.Append($"<code>{text}</code>");
                    break;
                case InlineStyle.Math:
                    builder.Append($"<span class=\"math\">{text}</span>");
                    break;
                case InlineStyle.Strikethrough:
                    builder.Append($"<del>{text}</del>");
                    break;
                case InlineStyle.Highlight:
                    builder.Append($"<mark>{text}</mark>");
                    break;
                case InlineStyle.Underline:
                    builder.Append($"<u>{text}</u>");
                    break;
                case InlineStyle.Link:
                    if (SafeLink(span.Url) is { } url)
                        builder.Append($"<a href=\"{Escape(url)}\">{text}</a>");
                    else
                        builder.Append(text);
                    break;
                default:
                    builder.Append(text);
                    break;
            }
        }
        return builder.ToString();
    }

    private static string? SafeLink(string? url)
    {
        if (string.IsNullOrWhiteSpace(url)) return null;
        var trimmed = url.Trim();
        if (trimmed.StartsWith("wiki:", StringComparison.OrdinalIgnoreCase))
            return null;
        if (trimmed.StartsWith('#')) return trimmed;
        if (Regex.IsMatch(trimmed, @"^(https?://|mailto:)", RegexOptions.IgnoreCase)) return trimmed;
        if (Regex.IsMatch(trimmed, @"^(javascript|data|vbscript|file):", RegexOptions.IgnoreCase)) return null;
        if (trimmed.StartsWith("//")) return null;
        return trimmed;
    }

    public static string SanitizeHtml(string source)
    {
        var text = ScriptTag.Replace(source, "");
        text = SelfClosingUnsafe.Replace(text, "");
        text = EventAttribute.Replace(text, "");
        text = DangerousUrl.Replace(text, match =>
        {
            var value = match.Groups[2].Value.Trim('"', '\'');
            return SafeLink(value) is null ? "" : match.Value;
        });
        return text;
    }

    public static string Escape(string? value) => WebUtility.HtmlEncode(value ?? "");
}

//! Markdown and HTML export.
//!
//! HTML output is self-contained: no CDN, no scripts, no external stylesheet.
//! Raw note HTML is passed through a conservative allowlist sanitiser so a
//! shared note cannot run code in a recipient's browser.

use crate::markdown::{self, Alignment, Block, Inline};
use crate::mermaid;
use crate::models::{CanvasDocument, ChartData};
use std::collections::HashMap;

pub fn markdown(document: &CanvasDocument) -> String {
    document.markdown_export()
}

pub fn html(document: &CanvasDocument, dark: bool) -> String {
    let mut body = String::new();
    let mut ordered = document.items.clone();
    ordered.sort_by(|a, b| {
        if (a.y - b.y).abs() > 24.0 {
            a.y.partial_cmp(&b.y).unwrap_or(std::cmp::Ordering::Equal)
        } else {
            a.x.partial_cmp(&b.x).unwrap_or(std::cmp::Ordering::Equal)
        }
    });

    let toc = table_of_contents(&ordered);
    body.push_str(&toc);
    let mut anchors = HashMap::new();

    if let Some(frontmatter) = &document.frontmatter {
        if !frontmatter.is_empty() {
            body.push_str("<dl class=\"properties\">");
            for (key, value) in frontmatter {
                body.push_str(&format!(
                    "<dt>{}</dt><dd>{}</dd>",
                    escape_html(key),
                    escape_html(value)
                ));
            }
            body.push_str("</dl>");
        }
    }

    for item in &ordered {
        if let Some(paragraph) = item.paragraph_data() {
            body.push_str(&blocks_html_with_anchors(&paragraph.markdown, &mut anchors));
        } else if let Some(image) = item.image_data() {
            body.push_str(&format!(
                "<figure><img src=\"images/{}\" alt=\"{}\"><figcaption>{}</figcaption></figure>",
                escape_html(&image.file_name),
                escape_html(&image.alt_text),
                escape_html(&image.alt_text)
            ));
        } else if let Some(text_box) = item.text_box_data() {
            body.push_str(&format!("<aside class=\"note\">{}</aside>", blocks_html(&text_box.text, "")));
        } else if let Some(chart) = item.chart_data() {
            body.push_str(&chart_html(chart));
        } else if let Some(graph) = item.graph_data() {
            let expressions: Vec<String> = graph
                .visible_functions()
                .map(|f| format!("{}(x) = {}", f.display_label(), f.expression))
                .collect();
            body.push_str(&format!(
                "<figure class=\"graph\"><figcaption><strong>{}</strong>{}</figcaption></figure>",
                escape_html(if graph.title.is_empty() { "Function graph" } else { &graph.title }),
                if expressions.is_empty() {
                    String::new()
                } else {
                    format!("<br><code>{}</code>", escape_html(&expressions.join("; ")))
                }
            ));
        }
    }

    let palette = if dark {
        ("#171614", "#23211d", "#efe9dc", "#8f8677", "#2F6B4F")
    } else {
        ("#f4f1ea", "#fffdf8", "#25221c", "#776f63", "#2F6B4F")
    };
    let title = if document.title.trim().is_empty() { "Inkdown note" } else { &document.title };
    format!(
        r#"<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src 'self' data:; style-src 'unsafe-inline'">
<title>{title}</title>
<style>
:root {{ color-scheme: {scheme}; }}
body {{ margin: 0; background: {bg}; color: {ink}; font: 17px/1.65 ui-serif, Georgia, "DejaVu Serif", serif; }}
main {{ max-width: 720px; margin: 0 auto; padding: 56px 28px 96px; }}
h1, h2, h3, h4, h5, h6 {{ font-family: ui-sans-serif, "DejaVu Sans", sans-serif; line-height: 1.25; margin: 1.6em 0 0.6em; }}
h1 {{ font-size: 2.1em; }} h2 {{ font-size: 1.55em; }} h3 {{ font-size: 1.25em; }}
p {{ margin: 0 0 1em; white-space: pre-wrap; }}
a {{ color: {accent}; }}
code, pre {{ font-family: ui-monospace, "DejaVu Sans Mono", monospace; font-size: 0.9em; }}
pre {{ background: {panel}; padding: 16px; overflow: auto; border-radius: 8px; }}
blockquote {{ margin: 1em 0; padding: 0.2em 1em; border-left: 3px solid {accent}; color: {muted}; }}
table {{ border-collapse: collapse; width: 100%; margin: 1em 0; font-family: ui-sans-serif, sans-serif; font-size: 0.94em; }}
th, td {{ border: 1px solid {border}; padding: 7px 10px; text-align: left; }}
th {{ background: {panel}; }}
hr {{ border: 0; border-top: 1px solid {border}; margin: 2em 0; }}
img {{ max-width: 100%; height: auto; border-radius: 6px; }}
figure {{ margin: 1.5em 0; }}
figcaption {{ color: {muted}; font-size: 0.9em; }}
.callout {{ background: {panel}; border-left: 3px solid {accent}; padding: 0.7em 1em; border-radius: 4px; }}
.math {{ font-family: "Latin Modern Math", "STIX Two Math", "DejaVu Serif", serif; font-style: italic; }}
.math.block {{ display: block; text-align: center; margin: 1.4em 0; font-size: 1.15em; }}
.footnote {{ font-size: 0.86em; color: {muted}; margin: 0.5em 0; }}
.footnote-ref {{ font-size: 0.72em; vertical-align: super; }}
aside.note {{ background: {panel}; padding: 1em; border-radius: 6px; }}
dl.properties {{ display: grid; grid-template-columns: max-content 1fr; gap: 4px 16px; font-family: ui-sans-serif, sans-serif; font-size: 0.88em; color: {muted}; }}
.toc {{ margin: 1em 0 1.5em; padding: 12px 16px; border: 1px solid {border}; border-radius: 6px; font-family: ui-sans-serif, sans-serif; font-size: 0.9em; }}
.toc a {{ display: block; margin: 2px 0; }}
.toc .level-2 {{ margin-left: 14px; }}
.toc .level-3 {{ margin-left: 28px; }}
.toc .level-4, .toc .level-5, .toc .level-6 {{ margin-left: 42px; }}
figure.mermaid-diagram {{ text-align: center; }}
figure.mermaid-diagram svg {{ max-width: 100%; height: auto; }}
</style>
</head>
<body><main>
{body}
</main></body></html>"#,
        scheme = if dark { "dark" } else { "light" },
        bg = palette.0,
        panel = palette.1,
        ink = palette.2,
        muted = palette.3,
        accent = palette.4,
        border = if dark { "#3a362f" } else { "#ded7c8" },
        title = escape_html(title),
        body = body
    )
}

fn chart_html(chart: &ChartData) -> String {
    let mut output = format!(
        "<figure class=\"chart\"><figcaption><strong>{}</strong> — {}</figcaption>",
        escape_html(if chart.title.is_empty() { "Untitled chart" } else { &chart.title }),
        escape_html(chart.kind.display_name())
    );
    output.push_str("<table><thead><tr><th></th>");
    for series in &chart.series {
        output.push_str(&format!("<th>{}</th>", escape_html(&series.name)));
    }
    output.push_str("</tr></thead><tbody>");
    for (index, label) in chart.labels.iter().enumerate() {
        output.push_str(&format!("<tr><th scope=\"row\">{}</th>", escape_html(label)));
        for series in &chart.series {
            let value = series.values.get(index).copied().unwrap_or(0.0);
            output.push_str(&format!("<td>{}</td>", crate::math::format_number(value)));
        }
        output.push_str("</tr>");
    }
    output.push_str("</tbody></table></figure>");
    output
}

pub fn blocks_html(source: &str, _title: &str) -> String {
    blocks_html_with_anchors(source, &mut HashMap::new())
}

fn blocks_html_with_anchors(source: &str, anchors: &mut HashMap<String, usize>) -> String {
    let mut output = String::new();
    for block in markdown::parse(source) {
        match block {
            Block::Heading { level, text } => {
                let level = level.clamp(1, 6);
                output.push_str(&format!(
                    "<h{level} id=\"heading-{}\">{}</h{level}>\n",
                    heading_slug_unique(&text, anchors),
                    inline_html(&text)
                ));
            }
            Block::Paragraph(text) => {
                output.push_str(&format!("<p>{}</p>\n", inline_html(&text)));
            }
            Block::BulletList(items) => {
                output.push_str("<ul>\n");
                for item in items {
                    let checkbox = match item.checked {
                        Some(true) => "<input type=\"checkbox\" checked disabled> ",
                        Some(false) => "<input type=\"checkbox\" disabled> ",
                        None => "",
                    };
                    output.push_str(&format!("<li>{checkbox}{}</li>\n", inline_html(&item.text)));
                }
                output.push_str("</ul>\n");
            }
            Block::OrderedList(items) => {
                output.push_str("<ol>\n");
                for item in items {
                    let checkbox = match item.checked {
                        Some(true) => "<input type=\"checkbox\" checked disabled> ",
                        Some(false) => "<input type=\"checkbox\" disabled> ",
                        None => "",
                    };
                    output.push_str(&format!("<li>{checkbox}{}</li>\n", inline_html(&item.text)));
                }
                output.push_str("</ol>\n");
            }
            Block::Quote(text) => {
                output.push_str(&format!("<blockquote>{}</blockquote>\n", inline_html(&text)));
            }
            Block::Callout { kind, title, text, .. } => {
                output.push_str(&format!(
                    "<div class=\"callout\"><strong>{}</strong> <small>({})</small><p>{}</p></div>\n",
                    escape_html(&title),
                    escape_html(&kind),
                    inline_html(&text)
                ));
            }
            Block::Code { language, content } => {
                let language = language
                    .map(|l| format!(" class=\"language-{}\"", escape_html(&l)))
                    .unwrap_or_default();
                output.push_str(&format!("<pre><code{language}>{}</code></pre>\n", escape_html(&content)));
            }
            Block::Rule => output.push_str("<hr>\n"),
            Block::Math(text) => {
                output.push_str(&format!(
                    "<div class=\"math block\">{}</div>\n",
                    escape_html(text.trim())
                ));
            }
            Block::Table { headers, alignments, rows, .. } => {
                output.push_str("<table><thead><tr>");
                for (index, header) in headers.iter().enumerate() {
                    let align = alignment_name(alignments.get(index).copied().unwrap_or(Alignment::Left));
                    output.push_str(&format!("<th style=\"text-align:{align}\">{}</th>", inline_html(header)));
                }
                output.push_str("</tr></thead><tbody>");
                for row in rows {
                    output.push_str("<tr>");
                    for (index, cell) in row.iter().enumerate() {
                        let align = alignment_name(alignments.get(index).copied().unwrap_or(Alignment::Left));
                        output.push_str(&format!("<td style=\"text-align:{align}\">{}</td>", inline_html(cell)));
                    }
                    output.push_str("</tr>");
                }
                output.push_str("</tbody></table>\n");
            }
            Block::Image { alt, source } => {
                output.push_str(&format!(
                    "<figure><img src=\"{}\" alt=\"{}\"></figure>\n",
                    escape_html(&source),
                    escape_html(&alt)
                ));
            }
            Block::Embed(name) => {
                if crate::repository::IMAGE_EXTENSIONS.iter().any(|ext| name.to_lowercase().ends_with(&format!(".{ext}"))) {
                    output.push_str(&format!(
                        "<figure><img src=\"images/{}\" alt=\"\"></figure>\n",
                        escape_html(&name)
                    ));
                } else {
                    output.push_str(&format!("<p><code>![[{}]]</code></p>\n", escape_html(&name)));
                }
            }
            Block::Mermaid(text) => match mermaid_svg(&text) {
                Some(svg) => output.push_str(&format!(
                    "<figure class=\"mermaid-diagram\">{svg}</figure>\n"
                )),
                None => output.push_str(&format!(
                    "<pre class=\"mermaid\">{}</pre>\n",
                    escape_html(&text)
                )),
            },
            Block::Html(text) => output.push_str(&sanitize_html(&text)),
            Block::Footnote { id, text } => output.push_str(&format!(
                "<div class=\"footnote\" id=\"fn-{}\"><sup>{}</sup> {}</div>\n",
                escape_html(&id),
                escape_html(&id),
                inline_html(&text)
            )),
        }
    }
    output
}

/// Renders the native flowchart subset as an inline SVG so exported HTML
/// never needs a script or a network request to show a diagram.
fn mermaid_svg(source: &str) -> Option<String> {
    let diagram = mermaid::layout(source)?;
    let mut svg = format!(
        "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 {:.0} {:.0}\" role=\"img\">",
        diagram.width.ceil(),
        diagram.height.ceil()
    );
    for edge in &diagram.edges {
        let Some(((from_x, from_y), (to_x, to_y))) = mermaid::edge_points(&diagram, edge) else {
            continue;
        };
        svg.push_str(&format!(
            "<line x1=\"{from_x:.1}\" y1=\"{from_y:.1}\" x2=\"{to_x:.1}\" y2=\"{to_y:.1}\" stroke=\"#776f63\" stroke-width=\"{}\"{}/>",
            if edge.thick { 2.2 } else { 1.1 },
            if edge.dotted { " stroke-dasharray=\"5 4\"" } else { "" }
        ));
        let dx = to_x - from_x;
        let dy = to_y - from_y;
        let length = (dx * dx + dy * dy).sqrt().max(0.001);
        let (ux, uy) = (dx / length, dy / length);
        let (nx, ny) = (-uy, ux);
        let base_x = to_x - ux * 8.0;
        let base_y = to_y - uy * 8.0;
        svg.push_str(&format!(
            "<polygon points=\"{to_x:.1},{to_y:.1} {:.1},{:.1} {:.1},{:.1}\" fill=\"#776f63\"/>",
            base_x + nx * 3.5,
            base_y + ny * 3.5,
            base_x - nx * 3.5,
            base_y - ny * 3.5
        ));
        if !edge.label.is_empty() {
            svg.push_str(&format!(
                "<text x=\"{:.1}\" y=\"{:.1}\" text-anchor=\"middle\" font-family=\"sans-serif\" font-size=\"10\" fill=\"#776f63\">{}</text>",
                from_x + dx / 2.0,
                from_y + dy / 2.0 - 5.0,
                escape_html(&edge.label)
            ));
        }
    }
    for node in &diagram.nodes {
        let label = escape_html(&node.label);
        let font_size = (node.height * 0.30).clamp(9.0, 14.0);
        match node.shape {
            mermaid::NodeShape::Diamond => {
                let cx = node.x + node.width / 2.0;
                let cy = node.y + node.height / 2.0;
                svg.push_str(&format!(
                    "<polygon points=\"{cx:.1},{:.1} {:.1},{cy:.1} {cx:.1},{:.1} {:.1},{cy:.1}\" fill=\"#fffdf8\" stroke=\"#5c564c\" stroke-width=\"1.2\"/>",
                    node.y,
                    node.x + node.width,
                    node.y + node.height,
                    node.x
                ));
            }
            _ => {
                let radius = match node.shape {
                    mermaid::NodeShape::Rectangle => 4.0,
                    mermaid::NodeShape::Rounded => 9.0,
                    mermaid::NodeShape::Stadium => node.height / 2.0,
                    mermaid::NodeShape::Diamond => 0.0,
                };
                svg.push_str(&format!(
                    "<rect x=\"{:.1}\" y=\"{:.1}\" width=\"{:.1}\" height=\"{:.1}\" rx=\"{radius:.1}\" fill=\"#fffdf8\" stroke=\"#5c564c\" stroke-width=\"1.2\"/>" ,
                    node.x, node.y, node.width, node.height
                ));
            }
        }
        svg.push_str(&format!(
            "<text x=\"{:.1}\" y=\"{:.1}\" text-anchor=\"middle\" dominant-baseline=\"middle\" font-family=\"sans-serif\" font-size=\"{font_size:.1}\" fill=\"#25221c\">{label}</text>",
            node.x + node.width / 2.0,
            node.y + node.height / 2.0
        ));
    }
    svg.push_str("</svg>");
    Some(svg)
}

fn heading_slug(source: &str) -> String {
    let text = markdown::plain_text(source);
    let mut slug = String::new();
    for character in text.chars() {
        if character.is_alphanumeric() {
            slug.extend(character.to_lowercase());
        } else if (character.is_whitespace() || character == '-') && !slug.ends_with('-') {
            slug.push('-');
        }
    }
    let slug = slug.trim_matches('-');
    if slug.is_empty() {
        "section".into()
    } else {
        slug.chars().take(60).collect()
    }
}

fn heading_slug_unique(source: &str, anchors: &mut HashMap<String, usize>) -> String {
    let base = heading_slug(source);
    let count = anchors.entry(base.clone()).or_insert(0);
    let slug = if *count == 0 {
        base
    } else {
        format!("{base}-{}", *count)
    };
    *count += 1;
    slug
}

fn table_of_contents(items: &[crate::models::CanvasItem]) -> String {
    let mut headings: Vec<(usize, String, String)> = Vec::new();
    for item in items {
        let Some(paragraph) = item.paragraph_data() else {
            continue;
        };
        for block in markdown::parse(&paragraph.markdown) {
            if let Block::Heading { level, text } = block {
                headings.push((level, text.clone(), heading_slug(&text)));
            }
        }
    }
    if headings.is_empty() {
        return String::new();
    }
    let mut output = String::from("<nav class=\"toc\"><strong>Contents</strong>\n");
    let mut anchors = HashMap::new();
    for (level, text, _) in headings {
        output.push_str(&format!(
            "<a class=\"level-{}\" href=\"#heading-{}\">{}</a>\n",
            level.clamp(1, 6),
            heading_slug_unique(&text, &mut anchors),
            escape_html(&markdown::plain_text(&text))
        ));
    }
    output.push_str("</nav>\n");
    output
}

fn alignment_name(alignment: Alignment) -> &'static str {
    match alignment {
        Alignment::Left => "left",
        Alignment::Center => "center",
        Alignment::Right => "right",
    }
}

pub fn inline_html(source: &str) -> String {
    inline_tokens_html(&markdown::parse_inline(source))
}

fn inline_tokens_html(tokens: &[Inline]) -> String {
    let mut output = String::new();
    for token in tokens {
        match token {
            Inline::Text(text) => output.push_str(&escape_html(text).replace('\n', "<br>")),
            Inline::Emphasis(children) => {
                output.push_str(&format!("<em>{}</em>", inline_tokens_html(children)));
            }
            Inline::Strong(children) => {
                output.push_str(&format!("<strong>{}</strong>", inline_tokens_html(children)));
            }
            Inline::Strike(children) => {
                output.push_str(&format!("<del>{}</del>", inline_tokens_html(children)));
            }
            Inline::Highlight(children) => {
                output.push_str(&format!("<mark>{}</mark>", inline_tokens_html(children)));
            }
            Inline::Code(text) => output.push_str(&format!("<code>{}</code>", escape_html(text))),
            Inline::Math(text) => {
                output.push_str(&format!("<span class=\"math\">{}</span>", escape_html(text)));
            }
            Inline::Link { text, destination } => {
                if safe_destination(destination) {
                    output.push_str(&format!(
                        "<a href=\"{}\">{}</a>",
                        escape_html(destination),
                        inline_tokens_html(text)
                    ));
                } else {
                    output.push_str(&inline_tokens_html(text));
                }
            }
            Inline::Wiki { target, alias } => {
                output.push_str(&format!(
                    "<span class=\"wiki\">{}</span>",
                    escape_html(alias.as_deref().unwrap_or(target))
                ));
            }
            Inline::Image { alt, source } => {
                output.push_str(&format!(
                    "<img src=\"{}\" alt=\"{}\">",
                    escape_html(source),
                    escape_html(alt)
                ));
            }
            Inline::FootnoteRef(id) => output.push_str(&format!(
                "<sup class=\"footnote-ref\"><a href=\"#fn-{}\">{}</a></sup>",
                escape_html(id),
                escape_html(id)
            )),
        }
    }
    output
}

pub fn safe_destination(destination: &str) -> bool {
    // Browsers drop tabs and newlines from URLs, so `java\nscript:` must not
    // slip past the scheme checks as if it were a relative path.
    if destination.chars().any(char::is_control) {
        return false;
    }
    let trimmed = destination.trim().to_lowercase();
    if trimmed.starts_with("javascript:")
        || trimmed.starts_with("vbscript:")
        || trimmed.starts_with("data:")
        || trimmed.starts_with("file:")
    {
        return false;
    }
    true
}

pub fn escape_html(text: &str) -> String {
    let mut output = String::with_capacity(text.len());
    for character in text.chars() {
        match character {
            '&' => output.push_str("&amp;"),
            '<' => output.push_str("&lt;"),
            '>' => output.push_str("&gt;"),
            '"' => output.push_str("&quot;"),
            '\'' => output.push_str("&#39;"),
            other => output.push(other),
        }
    }
    output
}

/// Removes scripts, frames, event handlers and dangerous URLs from raw note
/// HTML. Everything else is preserved as authored.
pub fn sanitize_html(source: &str) -> String {
    let lower = source.to_ascii_lowercase();
    let mut output = String::with_capacity(source.len());
    let mut index = 0;

    while index < source.len() {
        if source[index..].starts_with("<!--") {
            let end = lower[index..]
                .find("-->")
                .map(|offset| index + offset + 3)
                .unwrap_or(index + 4);
            index = end;
            continue;
        }
        if source[index..].starts_with('<') {
            let Some(relative_end) = source[index..].find('>') else {
                break;
            };
            let end = index + relative_end;
            let tag = &source[index..=end];
            let tag_lower = tag.to_ascii_lowercase();
            let name = tag_lower
                .trim_start_matches('<')
                .trim_start_matches('/')
                .split(|c: char| c.is_whitespace() || c == '>' || c == '/')
                .next()
                .unwrap_or("")
                .to_string();

            let paired = matches!(name.as_str(), "script" | "style" | "iframe" | "object" | "form");
            let blocked = paired || matches!(name.as_str(), "link" | "meta" | "base" | "embed");
            if blocked {
                if paired && !tag_lower.starts_with("</") {
                    let closing = format!("</{name}");
                    let search_from = end + 1;
                    if let Some(offset) = lower[search_from..].find(&closing) {
                        let close_start = search_from + offset;
                        let close_end = source[close_start..]
                            .find('>')
                            .map(|offset| close_start + offset + 1)
                            .unwrap_or(source.len());
                        index = close_end;
                    } else {
                        index = source.len();
                    }
                } else {
                    index = end + 1;
                }
                continue;
            }
            output.push_str(&strip_event_handlers(tag));
            index = end + 1;
            continue;
        }
        let character = source[index..].chars().next().unwrap();
        output.push(character);
        index += character.len_utf8();
    }
    output
}

fn strip_event_handlers(tag: &str) -> String {
    let chars: Vec<char> = tag.chars().collect();
    let mut output = String::new();
    let mut index = 0;
    while index < chars.len() {
        if chars[index].is_whitespace() {
            let rest: String = chars[index + 1..].iter().collect();
            let lower = rest.to_ascii_lowercase();
            let name_len = lower
                .find(|c: char| c.is_whitespace() || c == '>' || c == '/' || c == '=')
                .unwrap_or(lower.len());
            let name = lower[..name_len].to_string();
            let is_handler = name.starts_with("on") && name.len() > 2;
            let is_dangerous_style = name == "style" && lower.contains("expression(");
            if is_handler || is_dangerous_style {
                let mut cursor = index + 1;
                while cursor < chars.len() && chars[cursor] != '=' && chars[cursor] != '>' {
                    cursor += 1;
                }
                if cursor < chars.len() && chars[cursor] == '=' {
                    cursor += 1;
                    while cursor < chars.len() && chars[cursor].is_whitespace() {
                        cursor += 1;
                    }
                    if cursor < chars.len() && (chars[cursor] == '"' || chars[cursor] == '\'') {
                        let quote = chars[cursor];
                        cursor += 1;
                        while cursor < chars.len() && chars[cursor] != quote {
                            cursor += 1;
                        }
                        cursor += 1;
                    } else {
                        while cursor < chars.len() && !chars[cursor].is_whitespace() && chars[cursor] != '>' {
                            cursor += 1;
                        }
                    }
                }
                index = cursor;
                continue;
            }
        }
        output.push(chars[index]);
        index += 1;
    }
    // Browsers drop tabs and newlines from URLs, so inspect a compact copy and
    // drop the whole tag rather than guess which attribute carried a script
    // URL.
    let compact: String = output
        .to_ascii_lowercase()
        .chars()
        .filter(|character| !character.is_control())
        .collect();
    if compact.contains("javascript:") || compact.contains("vbscript:") {
        return String::new();
    }
    output
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::{CanvasItem, ParagraphData};

    fn document() -> CanvasDocument {
        let mut document = CanvasDocument {
            title: "Export".into(),
            ..Default::default()
        };
        document.items.push(CanvasItem {
            id: crate::models::new_id(),
            x: 0.0,
            y: 0.0,
            width: 600.0,
            height: 40.0,
            kind: crate::models::ItemKind::paragraph(ParagraphData::new(
                "# Title\n\nHello **world** & <script>alert(1)</script>\n\n| A | B |\n| --- | --- |\n| 1 | 2 |",
            )),
            anchor: None,
            group_id: None,
            locked: None,
            layer: None,
        });
        document
    }

    #[test]
    fn html_is_self_contained_and_script_free() {
        let output = html(&document(), false);
        assert!(output.starts_with("<!doctype html>"));
        assert!(!output.contains("<script>"));
        assert!(output.contains("&lt;script&gt;"));
        assert!(output.contains("Content-Security-Policy"));
        assert!(!output.contains("cdn."));
    }

    #[test]
    fn sanitizer_removes_handlers_and_schemes() {
        let cleaned = sanitize_html("<span onclick=\"evil()\" style=\"color:red\">ok</span><script>x()</script><a href=\"javascript:alert(1)\">bad</a>");
        assert!(!cleaned.contains("onclick"));
        assert!(!cleaned.contains("javascript:"));
        assert!(!cleaned.contains("<script"));
        assert!(cleaned.contains("color:red"));
    }

    #[test]
    fn rejects_control_characters_in_destinations_and_tags() {
        assert!(!safe_destination("java\nscript:alert(1)"));
        assert!(safe_destination("notes/page.md"));
        let cleaned = sanitize_html("<a href=\"java\nscript:alert(1)\">bad</a>");
        assert!(!cleaned.contains("script:"));
        let mixed = sanitize_html("<a href=\"java\nscript:alert(1)\" title=\"javascript:x\">bad</a>");
        assert!(!mixed.contains("java"));
    }

    #[test]
    fn markdown_export_contains_text() {
        assert!(markdown(&document()).contains("# Title"));
    }

    #[test]
    fn html_has_a_linked_table_of_contents() {
        let output = html(&document(), false);
        assert!(output.contains("<nav class=\"toc\">"));
        assert!(output.contains("href=\"#heading-title\""));
        assert!(output.contains("id=\"heading-title\""));
    }

    #[test]
    fn duplicate_and_unicode_headings_get_unique_anchors() {
        let mut document = CanvasDocument::default();
        document.items.push(CanvasItem::paragraph(
            "# 日本語\n\n# 日本語\n\n# Résumé",
            0.0,
            0.0,
            600.0,
        ));
        let output = html(&document, false);
        assert!(output.contains("id=\"heading-日本語\""));
        assert!(output.contains("id=\"heading-日本語-1\""));
        assert!(output.contains("href=\"#heading-日本語-1\""));
        assert!(output.contains("id=\"heading-résumé\""));
    }

    #[test]
    fn mermaid_flowcharts_export_as_inline_svg() {
        let svg = mermaid_svg("graph TD\nA[Start] --> B[Done]").unwrap();
        assert!(svg.starts_with("<svg"));
        assert!(svg.contains("Start"));
        assert!(svg.contains("<line"));
        assert!(svg.contains("</svg>"));
        assert!(!svg.contains("<script"));
    }

    #[test]
    fn code_fence_language_is_escaped() {
        let mut document = CanvasDocument::default();
        document.items.push(CanvasItem::paragraph(
            "```\"><img src=x>\ncode\n```",
            0.0,
            0.0,
            600.0,
        ));
        let output = html(&document, false);
        assert!(!output.contains("<img src=x>"));
        assert!(output.contains("language-&quot;&gt;&lt;img src=x&gt;"));
    }

    #[test]
    fn unsupported_mermaid_keeps_its_source() {
        let mut document = CanvasDocument::default();
        document.items.push(CanvasItem::paragraph(
            "```mermaid\nsequenceDiagram\nA->>B: hi\n```",
            0.0,
            0.0,
            600.0,
        ));
        let output = html(&document, false);
        assert!(output.contains("<pre class=\"mermaid\">"));
        assert!(output.contains("sequenceDiagram"));
    }
}

//! Markdown and LaTeX typesetting into the page scene.

use inkdown_core::markdown::{self, Alignment as MarkdownAlignment, Block, Inline};
use inkdown_core::repository::NotesRepository;

use super::fonts::{FontBook, Role};
use super::scene::{Align, Scene, Span, Style};
use crate::theme::{alpha, color, Palette};

#[allow(clippy::too_many_arguments)]
pub fn draw(
    scene: &mut Scene,
    fonts: &FontBook,
    repo: &NotesRepository,
    source: &str,
    x: f32,
    y: f32,
    width: f32,
    base_size: f32,
    palette: &Palette,
) -> f32 {
    let ink = color(palette.ink);
    let muted = color(palette.muted);
    let faint = color(palette.faint);
    let border = color(palette.border);
    let panel = color(palette.panel);
    let mut cursor = y;
    let mut first = true;

    for block in markdown::parse(source) {
        if !first {
            cursor += block_gap(&block);
        }
        first = false;
        let height = match &block {
            Block::Heading { level, text } => {
                let size = match level {
                    1 => 28.0,
                    2 => 23.0,
                    3 => 19.0,
                    4 => 17.0,
                    5 => 15.5,
                    _ => 14.5,
                } * (base_size / 16.0).clamp(0.85, 1.35);
                let style = Style::new(Role::Sans, size, ink).bold(true);
                let spans = inline_spans(&markdown::parse_inline(text), &style, palette);
                let height = scene.text(fonts, &spans, x, cursor, width, Align::Left, 1.25);
                if *level == 1 {
                    scene.line(
                        x,
                        cursor + height + 3.0,
                        x + width,
                        cursor + height + 3.0,
                        border,
                        0.8,
                    );
                    height + 4.0
                } else {
                    height
                }
            }
            Block::Paragraph(text) => {
                let style = Style::new(Role::Serif, base_size, ink);
                let spans = inline_spans(&markdown::parse_inline(text), &style, palette);
                scene.text(fonts, &spans, x, cursor, width, Align::Left, 1.62)
            }
            Block::BulletList(items) => draw_list(
                scene, fonts, items, false, x, cursor, width, base_size, palette,
            ),
            Block::OrderedList(items) => draw_list(
                scene, fonts, items, true, x, cursor, width, base_size, palette,
            ),
            Block::Quote(text) => {
                let mut inner = Scene::new(width - 22.0);
                draw(
                    &mut inner,
                    fonts,
                    repo,
                    text,
                    x + 16.0,
                    cursor,
                    width - 22.0,
                    base_size * 0.97,
                    palette,
                );
                let bar_height = inner.height - cursor;
                scene.rect(
                    x,
                    cursor,
                    3.0,
                    bar_height.max(8.0),
                    alpha(palette.accent, 0.55),
                    1.5,
                );
                let height = bar_height;
                scene.append(inner, 0.0, 0.0);
                height
            }
            Block::Callout {
                kind, title, text, ..
            } => draw_callout(
                scene, fonts, repo, kind, title, text, x, cursor, width, base_size, palette,
            ),
            Block::Code { language, content } => draw_code(
                scene,
                fonts,
                language.as_deref(),
                content,
                x,
                cursor,
                width,
                palette,
            ),
            Block::Rule => {
                scene.line(x, cursor + 6.0, x + width, cursor + 6.0, border, 1.0);
                13.0
            }
            Block::Math(expression) => {
                let text = math_to_unicode(expression);
                let style = Style::new(Role::Serif, base_size * 1.12, ink).italic(true);
                let spans = vec![Span::new(text, style)];
                scene.text(fonts, &spans, x, cursor, width, Align::Center, 1.55) + 3.0
            }
            Block::Table {
                headers,
                alignments,
                rows,
                ..
            } => draw_table(
                scene, fonts, headers, alignments, rows, x, cursor, width, palette,
            ),
            Block::Image { alt, source } => {
                draw_image_block(scene, fonts, repo, alt, source, x, cursor, width, palette)
            }
            Block::Embed(source) => draw_placeholder(
                scene,
                fonts,
                &format!("Embedded: {source}"),
                x,
                cursor,
                width,
                palette,
            ),
            Block::Mermaid(content) => {
                let mut inner = Scene::new(width - 24.0);
                let label_style = Style::new(Role::Sans, 10.5, muted).bold(true);
                let mut inner_cursor = inner.text(
                    fonts,
                    &[Span::new("MERMAID DIAGRAM", label_style)],
                    0.0,
                    0.0,
                    width - 24.0,
                    Align::Left,
                    1.2,
                );
                inner_cursor += 4.0;
                let code_style = Style::new(Role::Mono, 11.5, color(palette.ink));
                inner_cursor += inner.text(
                    fonts,
                    &[Span::new(content.clone(), code_style)],
                    0.0,
                    inner_cursor,
                    width - 24.0,
                    Align::Left,
                    1.4,
                );
                let height = inner_cursor + 20.0;
                scene.rect(x, cursor, width, height, panel, 6.0);
                scene.append(inner, x + 12.0, cursor + 10.0);
                height
            }
            Block::Html(html) => {
                let mut inner = Scene::new(width - 20.0);
                let style = Style::new(Role::Mono, 12.0, muted);
                let content = markdown::plain_text(html);
                let text_height = inner.text(
                    fonts,
                    &[Span::new(content, style)],
                    0.0,
                    0.0,
                    width - 20.0,
                    Align::Left,
                    1.45,
                );
                let height = text_height + 16.0;
                scene.rect(x, cursor, width, height, panel, 5.0);
                scene.append(inner, x + 10.0, cursor + 8.0);
                height
            }
            Block::Footnote { id, text } => {
                let style = Style::new(Role::Sans, 11.0, faint);
                let spans = vec![Span::new(format!("{id}. {text}"), style)];
                scene.text(fonts, &spans, x, cursor, width, Align::Left, 1.45) + 2.0
            }
        };
        cursor += height;
    }
    cursor - y
}

fn block_gap(block: &Block) -> f32 {
    match block {
        Block::Heading { level, .. } => {
            if *level <= 2 {
                12.0
            } else {
                9.0
            }
        }
        Block::Paragraph(_) | Block::Footnote { .. } => 8.0,
        Block::BulletList(_) | Block::OrderedList(_) => 7.0,
        Block::Rule => 9.0,
        Block::Code { .. }
        | Block::Table { .. }
        | Block::Image { .. }
        | Block::Callout { .. }
        | Block::Math(_)
        | Block::Mermaid(_)
        | Block::Embed(_)
        | Block::Html(_) => 12.0,
        _ => 8.0,
    }
}

#[allow(clippy::too_many_arguments)]
fn draw_list(
    scene: &mut Scene,
    fonts: &FontBook,
    items: &[markdown::ListItem],
    ordered: bool,
    x: f32,
    y: f32,
    width: f32,
    base_size: f32,
    palette: &Palette,
) -> f32 {
    let ink = color(palette.ink);
    let muted = color(palette.muted);
    let accent = color(palette.accent);
    let mut cursor = y;
    for (index, item) in items.iter().enumerate() {
        let indent = 4.0 + item.level as f32 * 18.0;
        let marker_width = 23.0;
        let text_x = x + indent + marker_width;
        let text_width = (width - indent - marker_width).max(40.0);
        let style = Style::new(Role::Serif, base_size, ink);
        let spans = inline_spans(&markdown::parse_inline(&item.text), &style, palette);
        let height = scene.text(fonts, &spans, text_x, cursor, text_width, Align::Left, 1.55);

        let (line_ascent, _, _) = fonts.line_metrics(style.face(), style.size);
        let top = cursor + (line_ascent * 0.42).max(4.0);
        if let Some(checked) = item.checked {
            let size = 12.0;
            let box_x = x + indent + 2.0;
            let box_y = top - 3.0;
            let fill = if checked {
                accent
            } else {
                color(palette.paper)
            };
            scene.rect(box_x, box_y, size, size, fill, 2.5);
            if !checked {
                // Border only: four thin lines.
                scene.line(box_x, box_y, box_x + size, box_y, muted, 0.8);
                scene.line(box_x, box_y + size, box_x + size, box_y + size, muted, 0.8);
                scene.line(box_x, box_y, box_x, box_y + size, muted, 0.8);
                scene.line(box_x + size, box_y, box_x + size, box_y + size, muted, 0.8);
            } else {
                scene.line(
                    box_x + 2.5,
                    box_y + 6.0,
                    box_x + 5.0,
                    box_y + 9.0,
                    color("#FFFFFF"),
                    1.5,
                );
                scene.line(
                    box_x + 5.0,
                    box_y + 9.0,
                    box_x + 9.5,
                    box_y + 3.0,
                    color("#FFFFFF"),
                    1.5,
                );
            }
        } else {
            let marker = if ordered {
                format!("{}.", item.number.unwrap_or(index + 1))
            } else {
                match item.level {
                    0 => "•".to_string(),
                    1 => "◦".to_string(),
                    _ => "▪".to_string(),
                }
            };
            let marker_style = Style::new(Role::Sans, base_size * 0.88, muted);
            let marker_spans = vec![Span::new(marker, marker_style)];
            let marker_box = marker_width - 5.0;
            scene.text(
                fonts,
                &marker_spans,
                x + indent,
                cursor,
                marker_box,
                Align::Right,
                1.5,
            );
        }
        cursor += height + 4.0;
    }
    (cursor - y - 4.0).max(0.0)
}

#[allow(clippy::too_many_arguments)]
fn draw_callout(
    scene: &mut Scene,
    fonts: &FontBook,
    repo: &NotesRepository,
    kind: &str,
    title: &str,
    text: &str,
    x: f32,
    y: f32,
    width: f32,
    base_size: f32,
    palette: &Palette,
) -> f32 {
    let accent = color(palette.accent);
    let (tint, label) = match kind.to_lowercase().as_str() {
        "warning" | "caution" => (color("#C97B3D"), format!("⚠ {}", kind.to_uppercase())),
        "important" => (color(palette.danger), format!("! {}", kind.to_uppercase())),
        "tip" | "hint" => (color(palette.accent), format!("✦ {}", kind.to_uppercase())),
        "danger" | "error" => (color(palette.danger), format!("✕ {}", kind.to_uppercase())),
        _ => (accent, format!("◆ {}", kind.to_uppercase())),
    };
    let padding = 13.0;
    let inner_width = width - padding * 2.0;
    let mut inner = Scene::new(inner_width);
    let mut cursor = 0.0;
    let label_style = Style::new(Role::Sans, 10.0, tint).bold(true);
    let line = if title.trim().is_empty() {
        label
    } else {
        format!("{label}  ·  {}", title.trim())
    };
    cursor += inner.text(
        fonts,
        &[Span::new(line, label_style)],
        0.0,
        cursor,
        inner_width,
        Align::Left,
        1.3,
    );
    if !text.trim().is_empty() {
        cursor += 6.0;
        cursor += draw(
            &mut inner,
            fonts,
            repo,
            text,
            0.0,
            cursor,
            inner_width,
            base_size * 0.96,
            palette,
        );
    }
    let height = cursor + padding * 2.0;
    scene.rect(
        x,
        y,
        width,
        height,
        alpha(palette.accent_soft, if palette.dark { 0.8 } else { 0.65 }),
        7.0,
    );
    scene.rect(x, y, 3.5, height, tint, 1.75);
    scene.append(inner, x + padding, y + padding);
    height
}

fn draw_code(
    scene: &mut Scene,
    fonts: &FontBook,
    language: Option<&str>,
    content: &str,
    x: f32,
    y: f32,
    width: f32,
    palette: &Palette,
) -> f32 {
    let panel = color(palette.panel);
    let border = color(palette.border);
    let ink = color(palette.ink);
    let faint = color(palette.faint);
    let padding = 12.0;
    let mut scratch = Scene::new(width - padding * 2.0);
    let style = Style::new(Role::Mono, 12.0, ink);
    let text_height = scratch.text(
        fonts,
        &[Span::new(content, style.clone())],
        0.0,
        0.0,
        width - padding * 2.0,
        Align::Left,
        1.5,
    );
    let label_height = if language.is_some() { 15.0 } else { 0.0 };
    let height = text_height + padding * 2.0 + label_height + 4.0;
    scene.rect(x, y, width, height, panel, 6.0);
    scene.line(x + 0.5, y, x + 0.5, y + height, border, 1.0);
    scene.line(x, y + height, x + width, y + height, border, 1.0);
    if let Some(language) = language {
        let label_style = Style::new(Role::Sans, 9.5, faint).bold(true);
        scene.text(
            fonts,
            &[Span::new(language.to_uppercase(), label_style)],
            x + padding,
            y + 7.0,
            width - padding * 2.0,
            Align::Right,
            1.2,
        );
    }
    scene.append(scratch, x + padding, y + padding + label_height + 4.0);
    height
}

#[allow(clippy::too_many_arguments)]
fn draw_table(
    scene: &mut Scene,
    fonts: &FontBook,
    headers: &[String],
    alignments: &[MarkdownAlignment],
    rows: &[Vec<String>],
    x: f32,
    y: f32,
    width: f32,
    palette: &Palette,
) -> f32 {
    if headers.is_empty() {
        return 0.0;
    }
    let ink = color(palette.ink);
    let muted = color(palette.muted);
    let border = color(palette.border);
    let panel = color(palette.panel);
    let padding = 7.0;
    let count = headers.len();
    let mut natural: Vec<f32> = headers
        .iter()
        .map(|header| fonts.width(FaceKeyForTable::header(), header, 12.0) + padding * 2.0)
        .collect();
    for row in rows {
        for (index, cell) in row.iter().enumerate().take(count) {
            let plain = markdown::inline_plain_text(cell);
            natural[index] = natural[index]
                .max(fonts.width(FaceKeyForTable::cell(), &plain, 13.0) + padding * 2.0);
        }
    }
    for value in &mut natural {
        *value = value.clamp(58.0, 260.0);
    }
    let natural_total: f32 = natural.iter().sum();
    let available = width.max(120.0);
    let mut widths: Vec<f32> = if natural_total > available {
        natural
            .iter()
            .map(|value| value / natural_total * available)
            .collect()
    } else {
        natural.clone()
    };
    let used: f32 = widths.iter().sum();
    if let Some(last) = widths.last_mut() {
        *last += (available - used).max(0.0);
    }

    let header_style = Style::new(Role::Sans, 11.5, ink).bold(true);
    let cell_style = Style::new(Role::Serif, 13.0, ink);
    let mut heights: Vec<f32> = Vec::with_capacity(rows.len() + 1);
    let header_height = measure_row(fonts, headers, &widths, &header_style, padding);
    heights.push(header_height.max(28.0));
    for row in rows {
        let mut cells = row.clone();
        cells.resize(count, String::new());
        heights.push(measure_row(fonts, &cells, &widths, &cell_style, padding).max(26.0));
    }

    let total_height: f32 = heights.iter().sum();
    scene.rect(x, y, available, total_height, color(palette.paper), 2.0);

    // Header background.
    scene.rect(x, y, available, heights[0], panel, 3.0);

    let mut row_top = y;
    for (row_index, row) in std::iter::once(headers)
        .chain(rows.iter().map(|row| row.as_slice()))
        .enumerate()
    {
        let height = heights[row_index];
        let style = if row_index == 0 {
            &header_style
        } else {
            &cell_style
        };
        let mut cell_x = x;
        for column in 0..count {
            let cell_width = widths[column];
            let text = row.get(column).map(|value| value.as_str()).unwrap_or("");
            let spans = inline_spans(&markdown::parse_inline(text), style, palette);
            let align = match alignments
                .get(column)
                .copied()
                .unwrap_or(MarkdownAlignment::Left)
            {
                MarkdownAlignment::Left => Align::Left,
                MarkdownAlignment::Center => Align::Center,
                MarkdownAlignment::Right => Align::Right,
            };
            scene.text(
                fonts,
                &spans,
                cell_x + padding,
                row_top + padding,
                cell_width - padding * 2.0,
                align,
                1.38,
            );
            if column > 0 {
                scene.line(cell_x, row_top, cell_x, row_top + height, border, 0.7);
            }
            cell_x += cell_width;
        }
        scene.line(
            x,
            row_top + height,
            x + available,
            row_top + height,
            border,
            0.7,
        );
        row_top += height;
    }
    let _ = muted;
    total_height
}

fn measure_row(
    fonts: &FontBook,
    cells: &[String],
    widths: &[f32],
    style: &Style,
    padding: f32,
) -> f32 {
    let mut height: f32 = 0.0;
    for (index, cell) in cells.iter().enumerate() {
        let mut scratch = Scene::new((widths[index] - padding * 2.0).max(10.0));
        let spans = inline_spans(&markdown::parse_inline(cell), style, &crate::theme::LIGHT);
        let value = scratch.text(
            fonts,
            &spans,
            0.0,
            0.0,
            (widths[index] - padding * 2.0).max(10.0),
            Align::Left,
            1.38,
        );
        height = height.max(value);
    }
    height + padding * 2.0
}

// A table's metrics use the same faces as its rendered cells.
struct FaceKeyForTable;

impl FaceKeyForTable {
    fn header() -> super::fonts::FaceKey {
        super::fonts::FaceKey::new(Role::Sans, true, false)
    }

    fn cell() -> super::fonts::FaceKey {
        super::fonts::FaceKey::new(Role::Serif, false, false)
    }
}

fn draw_image_block(
    scene: &mut Scene,
    fonts: &FontBook,
    repo: &NotesRepository,
    alt: &str,
    source: &str,
    x: f32,
    y: f32,
    width: f32,
    palette: &Palette,
) -> f32 {
    let path = repo.resolve_image(source).or_else(|| {
        let direct = std::path::Path::new(source);
        direct.exists().then(|| direct.to_path_buf())
    });
    let Some(path) = path else {
        return draw_placeholder(
            scene,
            fonts,
            &if alt.is_empty() {
                format!("Image not found: {source}")
            } else {
                format!("{alt} — image not found")
            },
            x,
            y,
            width,
            palette,
        );
    };
    let dimensions = image::image_dimensions(&path).ok();
    let (pixel_width, pixel_height) = dimensions.unwrap_or((640, 400));
    let max_width = width.min(560.0);
    let ratio = pixel_height as f32 / pixel_width.max(1) as f32;
    let draw_width = max_width;
    let draw_height = (draw_width * ratio).min(520.0);
    scene.image(
        path,
        x + (width - draw_width) / 2.0,
        y,
        draw_width,
        draw_height,
    );
    let mut height = draw_height;
    if !alt.trim().is_empty() {
        let style = Style::new(Role::Sans, 11.0, color(palette.muted)).italic(true);
        height += scene.text(
            fonts,
            &[Span::new(alt.to_string(), style)],
            x,
            y + height + 4.0,
            width,
            Align::Center,
            1.35,
        ) + 4.0;
    }
    height
}

fn draw_placeholder(
    scene: &mut Scene,
    fonts: &FontBook,
    message: &str,
    x: f32,
    y: f32,
    width: f32,
    palette: &Palette,
) -> f32 {
    let style = Style::new(Role::Sans, 11.5, color(palette.muted));
    let mut scratch = Scene::new(width - 24.0);
    let height = scratch.text(
        fonts,
        &[Span::new(message.to_string(), style)],
        0.0,
        0.0,
        width - 24.0,
        Align::Left,
        1.4,
    );
    let total = height + 20.0;
    scene.rect(x, y, width, total, color(palette.panel), 6.0);
    scene.append(scratch, x + 12.0, y + 10.0);
    total
}

pub fn inline_spans(tokens: &[Inline], base: &Style, palette: &Palette) -> Vec<Span> {
    let mut spans = Vec::new();
    for token in tokens {
        match token {
            Inline::Text(text) => spans.push(Span::new(text.clone(), base.clone())),
            Inline::Emphasis(children) => {
                let mut style = base.clone();
                style.italic = true;
                spans.extend(inline_spans(children, &style, palette));
            }
            Inline::Strong(children) => {
                let mut style = base.clone();
                style.bold = true;
                spans.extend(inline_spans(children, &style, palette));
            }
            Inline::Strike(children) => {
                let mut style = base.clone();
                style.strike = true;
                spans.extend(inline_spans(children, &style, palette));
            }
            Inline::Highlight(children) => {
                let mut style = base.clone();
                style.background = Some(alpha(palette.highlight, 0.6));
                spans.extend(inline_spans(children, &style, palette));
            }
            Inline::Code(code) => {
                let mut style = base.clone();
                style.role = Role::Mono;
                style.size = base.size * 0.88;
                style.background = Some(color(palette.panel));
                spans.push(Span::new(code.clone(), style));
            }
            Inline::Math(expression) => {
                let mut style = base.clone();
                style.italic = true;
                style.size = base.size * 1.02;
                spans.push(Span::new(
                    format!(" {} ", math_to_unicode(expression)),
                    style,
                ));
            }
            Inline::Link { text, .. } => {
                let mut style = base.clone();
                style.color = color(palette.accent);
                style.underline = true;
                let children = inline_spans(text, &style, palette);
                if children.is_empty() {
                    spans.push(Span::new("link", style));
                } else {
                    spans.extend(children);
                }
            }
            Inline::Wiki { target, alias } => {
                let mut style = base.clone();
                style.color = color(palette.accent);
                style.underline = true;
                let label = alias.clone().unwrap_or_else(|| target.clone());
                spans.push(Span::new(label, style));
            }
            Inline::Image { alt, .. } => {
                let mut style = base.clone();
                style.italic = true;
                style.color = color(palette.muted);
                spans.push(Span::new(
                    if alt.is_empty() {
                        "[image]".to_string()
                    } else {
                        format!("[{alt}]")
                    },
                    style,
                ));
            }
            Inline::FootnoteRef(id) => {
                let mut style = base.clone();
                style.size = base.size * 0.72;
                style.color = color(palette.muted);
                spans.push(Span::new(format!("[{id}]"), style));
            }
        }
    }
    spans
}

/// Converts math-mode TeX into readable Unicode for the page renderer. This is
/// a typesetting fallback, not a full TeX engine; it keeps notation legible
/// without pulling in a browser or a font-shaping stack.
pub fn math_to_unicode(source: &str) -> String {
    let chars: Vec<char> = source.trim().trim_matches('$').chars().collect();
    let mut output = String::new();
    let mut index = 0;
    while index < chars.len() {
        let character = chars[index];
        match character {
            '\\' => {
                index += 1;
                if index >= chars.len() {
                    break;
                }
                if !chars[index].is_ascii_alphabetic() {
                    let symbol = chars[index];
                    index += 1;
                    match symbol {
                        ',' | ';' | ':' | '!' | ' ' => output.push(' '),
                        '\\' => output.push('\n'),
                        _ => output.push(symbol),
                    }
                    continue;
                }
                let start = index;
                while index < chars.len() && chars[index].is_ascii_alphabetic() {
                    index += 1;
                }
                let command: String = chars[start..index].iter().collect();
                match command.as_str() {
                    "frac" | "dfrac" | "tfrac" => {
                        let numerator = read_group(&chars, &mut index);
                        let denominator = read_group(&chars, &mut index);
                        output.push_str(&format!(
                            "({})/({})",
                            math_to_unicode(&numerator),
                            math_to_unicode(&denominator)
                        ));
                    }
                    "sqrt" => {
                        while index < chars.len() && chars[index].is_whitespace() {
                            index += 1;
                        }
                        let mut degree = None;
                        if index < chars.len() && chars[index] == '[' {
                            let mut depth = 1;
                            let start = index + 1;
                            index += 1;
                            while index < chars.len() && depth > 0 {
                                if chars[index] == '[' {
                                    depth += 1;
                                } else if chars[index] == ']' {
                                    depth -= 1;
                                }
                                index += 1;
                            }
                            degree = Some(
                                chars[start..index.saturating_sub(1)]
                                    .iter()
                                    .collect::<String>(),
                            );
                        }
                        let inner = read_group(&chars, &mut index);
                        if let Some(degree) = degree {
                            output.push_str(&format!("{degree}√({})", math_to_unicode(&inner)));
                        } else {
                            output.push_str(&format!("√({})", math_to_unicode(&inner)));
                        }
                    }
                    "text" | "mathrm" | "operatorname" | "mathbf" | "mathit" | "textbf"
                    | "textit" => {
                        output.push_str(&read_group(&chars, &mut index));
                    }
                    "" => output.push('\n'),
                    "left" | "right" | "big" | "Big" | "bigl" | "bigr" => {}
                    "quad" | "qquad" => output.push_str("  "),
                    "cdot" => output.push('·'),
                    "times" => output.push('×'),
                    "div" => output.push('÷'),
                    "pm" => output.push('±'),
                    "mp" => output.push('∓'),
                    "le" | "leq" => output.push('≤'),
                    "ge" | "geq" => output.push('≥'),
                    "ne" | "neq" => output.push('≠'),
                    "approx" => output.push('≈'),
                    "equiv" => output.push('≡'),
                    "to" | "rightarrow" => output.push('→'),
                    "leftarrow" => output.push('←'),
                    "leftrightarrow" => output.push('↔'),
                    "Rightarrow" => output.push('⇒'),
                    "infty" => output.push('∞'),
                    "partial" => output.push('∂'),
                    "nabla" => output.push('∇'),
                    "forall" => output.push('∀'),
                    "exists" => output.push('∃'),
                    "in" => output.push('∈'),
                    "notin" => output.push('∉'),
                    "subset" => output.push('⊂'),
                    "cup" => output.push('∪'),
                    "cap" => output.push('∩'),
                    "sum" => output.push('∑'),
                    "prod" => output.push('∏'),
                    "int" => output.push('∫'),
                    "oint" => output.push('∮'),
                    "alpha" => output.push('α'),
                    "beta" => output.push('β'),
                    "gamma" => output.push('γ'),
                    "delta" => output.push('δ'),
                    "epsilon" | "varepsilon" => output.push('ε'),
                    "zeta" => output.push('ζ'),
                    "eta" => output.push('η'),
                    "theta" => output.push('θ'),
                    "iota" => output.push('ι'),
                    "kappa" => output.push('κ'),
                    "lambda" => output.push('λ'),
                    "mu" => output.push('μ'),
                    "nu" => output.push('ν'),
                    "xi" => output.push('ξ'),
                    "pi" => output.push('π'),
                    "rho" => output.push('ρ'),
                    "sigma" => output.push('σ'),
                    "tau" => output.push('τ'),
                    "upsilon" => output.push('υ'),
                    "phi" => output.push('φ'),
                    "chi" => output.push('χ'),
                    "psi" => output.push('ψ'),
                    "omega" => output.push('ω'),
                    "Gamma" => output.push('Γ'),
                    "Delta" => output.push('Δ'),
                    "Theta" => output.push('Θ'),
                    "Lambda" => output.push('Λ'),
                    "Xi" => output.push('Ξ'),
                    "Pi" => output.push('Π'),
                    "Sigma" => output.push('Σ'),
                    "Phi" => output.push('Φ'),
                    "Psi" => output.push('Ψ'),
                    "Omega" => output.push('Ω'),
                    "," | ";" | ":" | "!" | " " => output.push(' '),
                    "\\" => output.push('\n'),
                    _ => output.push_str(&command),
                }
            }
            '^' | '_' => {
                let superscript = character == '^';
                index += 1;
                let group = if index < chars.len() && chars[index] == '{' {
                    read_group(&chars, &mut index)
                } else if index < chars.len() {
                    let value = chars[index].to_string();
                    index += 1;
                    value
                } else {
                    String::new()
                };
                let converted: String = group
                    .chars()
                    .map(|value| {
                        let map = if superscript {
                            SUPERSCRIPTS
                        } else {
                            SUBSCRIPTS
                        };
                        let source = if superscript {
                            SUPERSCRIPT_KEYS
                        } else {
                            SUBSCRIPT_KEYS
                        };
                        source
                            .chars()
                            .position(|key| key == value)
                            .and_then(|position| map.chars().nth(position))
                            .unwrap_or(value)
                    })
                    .collect();
                if converted.chars().all(|value| {
                    let source = if superscript {
                        SUPERSCRIPT_KEYS
                    } else {
                        SUBSCRIPT_KEYS
                    };
                    source.contains(value) || value.is_whitespace()
                }) {
                    output.push_str(&converted);
                } else {
                    output.push(character);
                    output.push_str(&group);
                }
            }
            '{' => {
                let inner = read_group(&chars, &mut index);
                output.push_str(&math_to_unicode(&inner));
            }
            '}' | '$' => index += 1,
            '&' => {
                output.push(' ');
                index += 1;
            }
            _ => {
                output.push(character);
                index += 1;
            }
        }
    }
    collapse_spaces(&output)
}

const SUPERSCRIPT_KEYS: &str = "0123456789+-=()nixyabk";
const SUPERSCRIPTS: &str = "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁼⁽⁾ⁿⁱˣʸᵃᵇᵏ";
const SUBSCRIPT_KEYS: &str = "0123456789+-=()nixyae";
const SUBSCRIPTS: &str = "₀₁₂₃₄₅₆₇₈₉₊₋₌₍₎ₙᵢₓᵧₐₑ";

fn read_group(chars: &[char], index: &mut usize) -> String {
    while *index < chars.len() && chars[*index].is_whitespace() {
        *index += 1;
    }
    if *index >= chars.len() {
        return String::new();
    }
    if chars[*index] != '{' {
        let value = chars[*index].to_string();
        *index += 1;
        return value;
    }
    let mut depth = 0;
    let mut content = String::new();
    while *index < chars.len() {
        let character = chars[*index];
        *index += 1;
        if character == '{' {
            depth += 1;
            if depth == 1 {
                continue;
            }
        } else if character == '}' {
            depth -= 1;
            if depth == 0 {
                break;
            }
        }
        content.push(character);
    }
    content
}

fn collapse_spaces(value: &str) -> String {
    let mut output = String::new();
    let mut previous_space = false;
    for character in value.chars() {
        if character.is_whitespace() {
            if !previous_space {
                output.push(' ');
            }
            previous_space = true;
        } else {
            output.push(character);
            previous_space = false;
        }
    }
    output.trim().to_string()
}

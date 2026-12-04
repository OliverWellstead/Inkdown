//! A small display list for the page.
//!
//! Markdown blocks are measured and laid out in page coordinates, then the
//! scene is rasterised once at the display scale. Keeping measure and paint
//! separate means the page height is known before the bitmap is allocated.

use tiny_skia::{
    Color, FillRule, LineCap, LineJoin, Paint, Path, PathBuilder, Pixmap, Rect, Stroke, Transform,
};

use super::fonts::{FaceKey, FontBook, Role};
use super::images::ImageCache;
use std::path::PathBuf;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Align {
    Left,
    Center,
    Right,
}

#[derive(Clone, Debug)]
pub struct Style {
    pub role: Role,
    pub size: f32,
    pub bold: bool,
    pub italic: bool,
    pub color: Color,
    pub background: Option<Color>,
    pub underline: bool,
    pub strike: bool,
}

impl Style {
    pub fn new(role: Role, size: f32, color: Color) -> Self {
        Self {
            role,
            size,
            bold: false,
            italic: false,
            color,
            background: None,
            underline: false,
            strike: false,
        }
    }

    pub fn face(&self) -> FaceKey {
        FaceKey::new(self.role, self.bold, self.italic)
    }

    pub fn width(&self, fonts: &FontBook, text: &str) -> f32 {
        fonts.width(self.face(), text, self.size)
    }

    pub fn bold(mut self, bold: bool) -> Self {
        self.bold = bold;
        self
    }

    pub fn italic(mut self, italic: bool) -> Self {
        self.italic = italic;
        self
    }
}

#[derive(Clone, Debug)]
pub struct Span {
    pub text: String,
    pub style: Style,
}

impl Span {
    pub fn new(text: impl Into<String>, style: Style) -> Self {
        Self {
            text: text.into(),
            style,
        }
    }
}

#[derive(Clone)]
struct LineSpan {
    x: f32,
    width: f32,
    text: String,
    style: Style,
}

#[derive(Clone)]
struct Line {
    top: f32,
    height: f32,
    baseline: f32,
    spans: Vec<LineSpan>,
}

enum Op {
    Shape {
        path: Path,
        fill: Option<Color>,
        stroke: Option<(Color, f32)>,
    },
    Rect {
        x: f32,
        y: f32,
        width: f32,
        height: f32,
        color: Color,
        radius: f32,
    },
    Line {
        x1: f32,
        y1: f32,
        x2: f32,
        y2: f32,
        color: Color,
        width: f32,
    },
    Text {
        lines: Vec<Line>,
    },
    Image {
        path: PathBuf,
        x: f32,
        y: f32,
        width: f32,
        height: f32,
    },
}

pub struct Scene {
    pub width: f32,
    pub height: f32,
    ops: Vec<Op>,
}

impl Scene {
    pub fn new(width: f32) -> Self {
        Self {
            width,
            height: 0.0,
            ops: Vec::new(),
        }
    }

    fn grow(&mut self, bottom: f32) {
        if bottom.is_finite() {
            self.height = self.height.max(bottom);
        }
    }

    pub fn rect(&mut self, x: f32, y: f32, width: f32, height: f32, color: Color, radius: f32) {
        if width <= 0.0 || height <= 0.0 {
            return;
        }
        self.ops.push(Op::Rect {
            x,
            y,
            width,
            height,
            color,
            radius,
        });
        self.grow(y + height);
    }

    pub fn line(&mut self, x1: f32, y1: f32, x2: f32, y2: f32, color: Color, width: f32) {
        self.ops.push(Op::Line {
            x1,
            y1,
            x2,
            y2,
            color,
            width,
        });
        self.grow(y1.max(y2) + width);
        self.grow(x1.max(x2));
    }

    pub fn path(
        &mut self,
        path: Path,
        fill: Option<Color>,
        stroke: Option<(Color, f32)>,
        bottom: f32,
    ) {
        self.ops.push(Op::Shape { path, fill, stroke });
        self.grow(bottom);
    }

    pub fn image(&mut self, path: PathBuf, x: f32, y: f32, width: f32, height: f32) {
        self.ops.push(Op::Image {
            path,
            x,
            y,
            width,
            height,
        });
        self.grow(y + height);
    }

    /// Lays out and records rich text. Returns the height that was used.
    #[allow(clippy::too_many_arguments)]
    pub fn text(
        &mut self,
        fonts: &FontBook,
        spans: &[Span],
        x: f32,
        y: f32,
        width: f32,
        align: Align,
        line_spacing: f32,
    ) -> f32 {
        if spans.is_empty() {
            return 0.0;
        }
        let width = width.max(24.0);
        let mut lines: Vec<Line> = Vec::new();
        let mut builder = LineBuilder::default();
        let mut pending_space: Option<Style> = None;

        for token in tokenize(spans) {
            if token.kind == TokenKind::Newline {
                if !builder.is_empty() {
                    builder.finish(fonts, &mut lines, x, y, align, line_spacing, width);
                }
                pending_space = None;
                continue;
            }
            if token.kind == TokenKind::Space {
                if !builder.is_empty() {
                    pending_space = Some(token.style);
                }
                continue;
            }
            let word_width = token.style.width(fonts, &token.text);
            let space_width = pending_space
                .as_ref()
                .map(|style| style.width(fonts, " "))
                .unwrap_or(0.0);
            if !builder.is_empty() && builder.width + space_width + word_width > width {
                builder.finish(fonts, &mut lines, x, y, align, line_spacing, width);
                pending_space = None;
            }
            if let Some(space_style) = pending_space.take() {
                builder.push(" ", space_style.clone(), space_width);
            }
            builder.push(&token.text, token.style, word_width);
        }
        if !builder.is_empty() {
            builder.finish(fonts, &mut lines, x, y, align, line_spacing, width);
        }

        let height = lines
            .last()
            .map(|line| line.top + line.height - y)
            .unwrap_or(0.0);
        if !lines.is_empty() {
            self.ops.push(Op::Text { lines });
            self.grow(y + height);
        }
        height
    }

    /// Appends another scene at an offset. Callout cards use this to measure
    /// their content before drawing the card behind it.
    pub fn append(&mut self, other: Scene, dx: f32, dy: f32) {
        for mut op in other.ops {
            match &mut op {
                Op::Shape { path, .. } => {
                    if let Some(translated) =
                        path.clone().transform(Transform::from_translate(dx, dy))
                    {
                        *path = translated;
                    }
                }
                Op::Rect { x, y, .. } => {
                    *x += dx;
                    *y += dy;
                }
                Op::Line { x1, y1, x2, y2, .. } => {
                    *x1 += dx;
                    *y1 += dy;
                    *x2 += dx;
                    *y2 += dy;
                }
                Op::Text { lines } => {
                    for line in lines {
                        line.top += dy;
                        line.baseline += dy;
                        for span in &mut line.spans {
                            span.x += dx;
                        }
                    }
                }
                Op::Image { x, y, .. } => {
                    *x += dx;
                    *y += dy;
                }
            }
            self.ops.push(op);
        }
        self.grow(other.height + dy);
        self.grow(other.width + dx);
    }

    pub fn execute(
        &self,
        fonts: &FontBook,
        images: &mut ImageCache,
        scale: f32,
        paper: Color,
    ) -> Pixmap {
        let width = (self.width * scale).ceil().max(1.0) as u32;
        let height = (self.height * scale).ceil().max(1.0) as u32;
        let mut pixmap = Pixmap::new(width, height).expect("page bitmap allocation");
        pixmap.fill(paper);
        let transform = Transform::from_scale(scale, scale);

        for op in &self.ops {
            match op {
                Op::Shape { path, fill, stroke } => {
                    if let Some(color) = fill {
                        pixmap.fill_path(path, &solid(*color), FillRule::Winding, transform, None);
                    }
                    if let Some((color, width)) = stroke {
                        pixmap.stroke_path(
                            path,
                            &solid(*color),
                            &Stroke {
                                width: (width * scale).max(0.6),
                                line_cap: LineCap::Round,
                                line_join: LineJoin::Round,
                                ..Default::default()
                            },
                            transform,
                            None,
                        );
                    }
                }
                Op::Rect {
                    x,
                    y,
                    width,
                    height,
                    color,
                    radius,
                } => {
                    let path = rounded_rect(*x, *y, *width, *height, *radius);
                    pixmap.fill_path(&path, &solid(*color), FillRule::Winding, transform, None);
                }
                Op::Line {
                    x1,
                    y1,
                    x2,
                    y2,
                    color,
                    width,
                } => {
                    let mut builder = PathBuilder::new();
                    builder.move_to(*x1, *y1);
                    builder.line_to(*x2, *y2);
                    if let Some(path) = builder.finish() {
                        pixmap.stroke_path(
                            &path,
                            &solid(*color),
                            &Stroke {
                                width: (width * scale).max(0.55),
                                line_cap: LineCap::Round,
                                line_join: LineJoin::Round,
                                ..Default::default()
                            },
                            transform,
                            None,
                        );
                    }
                }
                Op::Text { lines } => {
                    draw_lines(&mut pixmap, fonts, lines, scale);
                }
                Op::Image {
                    path,
                    x,
                    y,
                    width,
                    height,
                } => {
                    draw_image(&mut pixmap, images, path, *x, *y, *width, *height, scale);
                }
            }
        }
        pixmap
    }
}

fn solid(color: Color) -> Paint<'static> {
    let mut paint = Paint::default();
    paint.set_color(color);
    paint.anti_alias = true;
    paint
}

#[derive(Default)]
struct LineBuilder {
    width: f32,
    min_height: f32,
    spans: Vec<LineSpan>,
}

impl LineBuilder {
    fn is_empty(&self) -> bool {
        self.spans.is_empty()
    }

    fn push(&mut self, text: &str, style: Style, width: f32) {
        if self.is_empty() && text.trim().is_empty() {
            return;
        }
        let face = style.face();
        // Line metrics need a font; use the generic 16px values scaled by the
        // style, refined in `finish` where the font book is available.
        let _ = face;
        self.width += width;
        self.min_height = self.min_height.max(style.size);
        self.spans.push(LineSpan {
            x: 0.0,
            width,
            text: text.to_string(),
            style,
        });
    }

    fn finish(
        &mut self,
        fonts: &FontBook,
        lines: &mut Vec<Line>,
        origin_x: f32,
        origin_y: f32,
        align: Align,
        line_spacing: f32,
        available: f32,
    ) {
        let mut ascent: f32 = 0.0;
        let mut descent: f32 = 0.0;
        let mut natural_height: f32 = 0.0;
        for span in &mut self.spans {
            let (span_ascent, span_descent, span_line) =
                fonts.line_metrics(span.style.face(), span.style.size);
            ascent = ascent.max(span_ascent);
            descent = descent.max(span_descent);
            natural_height = natural_height.max(span_line);
        }
        let height = (ascent + descent + 2.0)
            .max(natural_height)
            .max(self.min_height * line_spacing);
        let top = lines
            .last()
            .map(|line| line.top + line.height)
            .unwrap_or(origin_y);
        let baseline = top + (height - ascent - descent) / 2.0 + ascent;
        let offset = match align {
            Align::Left => 0.0,
            Align::Center => ((available - self.width) / 2.0).max(0.0),
            Align::Right => (available - self.width).max(0.0),
        };
        let mut cursor = origin_x + offset;
        for span in &mut self.spans {
            span.x = cursor;
            cursor += span.width;
        }
        lines.push(Line {
            top,
            height,
            baseline,
            spans: std::mem::take(&mut self.spans),
        });
        *self = Self::default();
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum TokenKind {
    Word,
    Space,
    Newline,
}

struct Token {
    text: String,
    style: Style,
    kind: TokenKind,
}

fn tokenize(spans: &[Span]) -> Vec<Token> {
    let mut tokens = Vec::new();
    for span in spans {
        let mut word = String::new();
        for character in span.text.chars() {
            if character == '\n' {
                if !word.is_empty() {
                    tokens.push(Token {
                        text: std::mem::take(&mut word),
                        style: span.style.clone(),
                        kind: TokenKind::Word,
                    });
                }
                tokens.push(Token {
                    text: String::new(),
                    style: span.style.clone(),
                    kind: TokenKind::Newline,
                });
            } else if character.is_whitespace() {
                if !word.is_empty() {
                    tokens.push(Token {
                        text: std::mem::take(&mut word),
                        style: span.style.clone(),
                        kind: TokenKind::Word,
                    });
                }
                if tokens
                    .last()
                    .map(|token: &Token| {
                        token.kind != TokenKind::Space && token.kind != TokenKind::Newline
                    })
                    .unwrap_or(false)
                {
                    tokens.push(Token {
                        text: " ".into(),
                        style: span.style.clone(),
                        kind: TokenKind::Space,
                    });
                }
            } else {
                word.push(character);
            }
        }
        if !word.is_empty() {
            tokens.push(Token {
                text: word,
                style: span.style.clone(),
                kind: TokenKind::Word,
            });
        }
    }
    tokens
}

fn rounded_rect(x: f32, y: f32, width: f32, height: f32, radius: f32) -> Path {
    let radius = radius.min(width / 2.0).min(height / 2.0).max(0.0);
    let mut builder = PathBuilder::new();
    if radius <= 0.01 {
        builder.move_to(x, y);
        builder.line_to(x + width, y);
        builder.line_to(x + width, y + height);
        builder.line_to(x, y + height);
        builder.close();
    } else {
        let k = radius * 0.552_284_8;
        builder.move_to(x + radius, y);
        builder.line_to(x + width - radius, y);
        builder.cubic_to(
            x + width - radius + k,
            y,
            x + width,
            y + radius - k,
            x + width,
            y + radius,
        );
        builder.line_to(x + width, y + height - radius);
        builder.cubic_to(
            x + width,
            y + height - radius + k,
            x + width - radius + k,
            y + height,
            x + width - radius,
            y + height,
        );
        builder.line_to(x + radius, y + height);
        builder.cubic_to(
            x + radius - k,
            y + height,
            x,
            y + height - radius + k,
            x,
            y + height - radius,
        );
        builder.line_to(x, y + radius);
        builder.cubic_to(x, y + radius - k, x + radius - k, y, x + radius, y);
        builder.close();
    }
    builder.finish().unwrap_or_else(|| {
        let mut fallback = PathBuilder::new();
        fallback.move_to(0.0, 0.0);
        fallback.finish().expect("a single point is a valid path")
    })
}

fn draw_lines(pixmap: &mut Pixmap, fonts: &FontBook, lines: &[Line], scale: f32) {
    for line in lines {
        for span in &line.spans {
            let top = line.top * scale;
            let height = line.height * scale;
            if let Some(background) = span.style.background {
                let x = span.x * scale;
                let width = span.width * scale;
                fill_rect_px(pixmap, x, top, width, height, background);
            }

            let face = span.style.face();
            let size = span.style.size * scale;
            let mut pen_x = span.x * scale;
            let baseline = line.baseline * scale;
            for character in span.text.chars() {
                if character == '\t' || character == ' ' {
                    pen_x += fonts.width(face, &character.to_string(), size);
                    continue;
                }
                let glyph = fonts.glyph(face, character, size);
                let (metrics, bitmap) = &*glyph;
                let gx = pen_x + metrics.xmin as f32;
                let gy = baseline - metrics.ymin as f32 - metrics.height as f32;
                let color = span.style.color;
                for row in 0..metrics.height {
                    for column in 0..metrics.width {
                        let coverage = bitmap[row * metrics.width + column];
                        if coverage > 0 {
                            blend_pixel(
                                pixmap,
                                (gx + column as f32).round() as i32,
                                (gy + row as f32).round() as i32,
                                color,
                                coverage,
                            );
                        }
                    }
                }
                pen_x += metrics.advance_width;
            }

            if span.style.underline {
                let y = baseline + span.style.size * scale * 0.12;
                fill_rect_px(
                    pixmap,
                    span.x * scale,
                    y,
                    span.width * scale,
                    (scale * 0.7).max(0.7),
                    span.style.color,
                );
            }
            if span.style.strike {
                let y = baseline - span.style.size * scale * 0.28;
                fill_rect_px(
                    pixmap,
                    span.x * scale,
                    y,
                    span.width * scale,
                    (scale * 0.7).max(0.7),
                    span.style.color,
                );
            }
        }
    }
}

fn draw_image(
    pixmap: &mut Pixmap,
    images: &mut ImageCache,
    path: &std::path::Path,
    x: f32,
    y: f32,
    width: f32,
    height: f32,
    scale: f32,
) {
    let Some(source) = images.get(path) else {
        return;
    };
    let target_width = ((width * scale).round() as u32).max(1);
    let target_height = ((height * scale).round() as u32).max(1);
    let resized = image::imageops::resize(
        source.as_ref(),
        target_width,
        target_height,
        image::imageops::FilterType::Triangle,
    );
    let left = (x * scale).round() as i32;
    let top = (y * scale).round() as i32;
    for (column, row, pixel) in resized.enumerate_pixels() {
        let [red, green, blue, alpha] = pixel.0;
        if alpha == 0 {
            continue;
        }
        let px = left + column as i32;
        let py = top + row as i32;
        if px < 0 || py < 0 || px >= pixmap.width() as i32 || py >= pixmap.height() as i32 {
            continue;
        }
        let index = (py as u32 * pixmap.width() + px as u32) as usize * 4;
        let data = pixmap.data_mut();
        let alpha = alpha as f32 / 255.0;
        for (offset, value) in [red, green, blue].into_iter().enumerate() {
            data[index + offset] =
                (value as f32 * alpha + data[index + offset] as f32 * (1.0 - alpha)).round() as u8;
        }
        data[index + 3] = 255;
    }
}

fn fill_rect_px(pixmap: &mut Pixmap, x: f32, y: f32, width: f32, height: f32, color: Color) {
    let left = x.round().max(0.0) as u32;
    let top = y.round().max(0.0) as u32;
    let right = ((x + width).round() as i64)
        .min(pixmap.width() as i64)
        .max(0) as u32;
    let bottom = ((y + height).round() as i64)
        .min(pixmap.height() as i64)
        .max(0) as u32;
    if right <= left || bottom <= top {
        return;
    }
    let Some(rect) = Rect::from_xywh(
        left as f32,
        top as f32,
        (right - left) as f32,
        (bottom - top) as f32,
    ) else {
        return;
    };
    pixmap.fill_rect(rect, &solid(color), Transform::identity(), None);
}

fn blend_pixel(pixmap: &mut Pixmap, x: i32, y: i32, color: Color, coverage: u8) {
    if x < 0 || y < 0 || x >= pixmap.width() as i32 || y >= pixmap.height() as i32 {
        return;
    }
    let index = (y as u32 * pixmap.width() + x as u32) as usize * 4;
    let alpha = coverage as f32 / 255.0 * color.alpha();
    let data = pixmap.data_mut();
    data[index] = (color.red() * 255.0 * alpha + data[index] as f32 * (1.0 - alpha)).round() as u8;
    data[index + 1] =
        (color.green() * 255.0 * alpha + data[index + 1] as f32 * (1.0 - alpha)).round() as u8;
    data[index + 2] =
        (color.blue() * 255.0 * alpha + data[index + 2] as f32 * (1.0 - alpha)).round() as u8;
    data[index + 3] = 255;
}

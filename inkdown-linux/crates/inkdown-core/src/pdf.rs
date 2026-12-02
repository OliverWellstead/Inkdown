//! PDF export.
//!
//! The writer is deliberately small and self-contained: it emits PDF 1.7 with
//! the base-14 Times, Helvetica and Courier fonts, so an export needs no font
//! files, no renderer and no JavaScript runtime. Paper sizes and margins match
//! the macOS print layout (PostScript points, 48-point margins).
//!
//! Prose is laid out in a single paginated column. Canvas objects — charts,
//! function graphs, images, text boxes, ink and Mermaid flowcharts — are drawn
//! as vector graphics in page order, which keeps them crisp at any zoom and
//! avoids the raster step a web-view print would need. Decoded bitmap images
//! are embedded as Flate-compressed image XObjects.
//!
//! Text is encoded as WinAnsi (the base-14 default). Characters outside the
//! encoding fall back to a readable ASCII form (for example `α` becomes
//! `alpha`); scripts such as CJK are shown as `?`, so a note that needs them
//! should use HTML export instead.

use crate::graph;
use crate::markdown::{self, Alignment, Block, Inline};
use crate::models::{
    CanvasDocument, CanvasItem, CanvasPageSize, ChartData, ChartKind, DrawingData, DrawingTool,
    GraphData, Vec2,
};
use std::collections::BTreeMap;
use std::fmt::Write as _;

/// A decoded, tightly packed RGB8 bitmap ready to embed in a PDF.
#[derive(Clone, Debug)]
pub struct PdfImage {
    pub width: u32,
    pub height: u32,
    /// `width * height * 3` bytes of RGB data.
    pub rgb: Vec<u8>,
}

impl PdfImage {
    fn is_valid(&self) -> bool {
        self.width > 0
            && self.height > 0
            && self.rgb.len() == self.width as usize * self.height as usize * 3
    }
}

pub type PdfImages = BTreeMap<String, PdfImage>;

/// Exports a note without bitmap images. Image items are drawn as labelled
/// placeholders.
pub fn document(document: &CanvasDocument) -> Vec<u8> {
    document_with_images(document, &PdfImages::new())
}

/// Exports a note, embedding any bitmaps whose file name appears as a key.
pub fn document_with_images(document: &CanvasDocument, images: &PdfImages) -> Vec<u8> {
    let (width, height) = paper_size(document.resolved_page_size());
    let mut layout = Layout::new(width, height, 48.0, document.title.clone(), images);
    layout.title_block(document);

    if document.items.is_empty() {
        layout.paragraph_runs(&[Run::plain("This note is empty.")], 17.0);
    }

    for item in ordered_items(document) {
        if let Some(paragraph) = item.paragraph_data() {
            let scale = (paragraph.font_size / 16.0).clamp(0.75, 1.75);
            layout.render_markdown(&paragraph.markdown, scale);
        } else if let Some(chart) = item.chart_data() {
            layout.figure_chart(chart);
        } else if let Some(graph) = item.graph_data() {
            layout.figure_graph(graph);
        } else if let Some(drawing) = item.drawing_data() {
            layout.figure_drawing(drawing);
        } else if let Some(image) = item.image_data() {
            layout.figure_image(&image.file_name, &image.alt_text);
        } else if let Some(text_box) = item.text_box_data() {
            layout.figure_text_box(&text_box.text, text_box.font_size);
        }
    }

    let pages = layout.finish();
    assemble(width, height, &pages, images, &document.title)
}

/// The page size macOS uses for `NSPrintInfo`: 72 dpi PostScript points.
fn paper_size(size: CanvasPageSize) -> (f64, f64) {
    match size {
        CanvasPageSize::A4 => (595.0, 842.0),
        CanvasPageSize::Letter => (612.0, 792.0),
        CanvasPageSize::A3 => (842.0, 1191.0),
        // The macOS print layout falls back to Letter for infinite pages.
        CanvasPageSize::Infinite => (612.0, 792.0),
    }
}

/// Reading order: top to bottom, then left to right for objects on one line.
fn ordered_items(document: &CanvasDocument) -> Vec<&CanvasItem> {
    let mut items: Vec<&CanvasItem> = document.items.iter().collect();
    items.sort_by(|a, b| {
        if (a.y - b.y).abs() > 24.0 {
            a.y.partial_cmp(&b.y).unwrap_or(std::cmp::Ordering::Equal)
        } else {
            a.x.partial_cmp(&b.x).unwrap_or(std::cmp::Ordering::Equal)
        }
    });
    items
}

// ---------------------------------------------------------------------------
// Colours, fonts and text encoding
// ---------------------------------------------------------------------------

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Rgb {
    r: u8,
    g: u8,
    b: u8,
}

impl Rgb {
    const INK: Rgb = Rgb {
        r: 0x25,
        g: 0x22,
        b: 0x1c,
    };
    const MUTED: Rgb = Rgb {
        r: 0x6f,
        g: 0x67,
        b: 0x5c,
    };
    const RULE: Rgb = Rgb {
        r: 0xd8,
        g: 0xd1,
        b: 0xc2,
    };
    const PANEL: Rgb = Rgb {
        r: 0xf3,
        g: 0xef,
        b: 0xe6,
    };
    const HIGHLIGHT: Rgb = Rgb {
        r: 0xf7,
        g: 0xe5,
        b: 0xa8,
    };
    const ACCENT: Rgb = Rgb {
        r: 0x2f,
        g: 0x6b,
        b: 0x4f,
    };
    const WHITE: Rgb = Rgb {
        r: 0xff,
        g: 0xff,
        b: 0xff,
    };

    fn hex(source: &str) -> Rgb {
        let hex = source.trim().trim_start_matches('#');
        if hex.len() != 6 || !hex.is_ascii() {
            return Rgb::INK;
        }
        let parse = |range: std::ops::Range<usize>| u8::from_str_radix(&hex[range], 16).ok();
        match (parse(0..2), parse(2..4), parse(4..6)) {
            (Some(r), Some(g), Some(b)) => Rgb { r, g, b },
            _ => Rgb::INK,
        }
    }

    fn mix(self, other: Rgb, amount: f64) -> Rgb {
        let amount = amount.clamp(0.0, 1.0);
        let blend = |a: u8, b: u8| (a as f64 * (1.0 - amount) + b as f64 * amount).round() as u8;
        Rgb {
            r: blend(self.r, other.r),
            g: blend(self.g, other.g),
            b: blend(self.b, other.b),
        }
    }

    fn fill_command(self) -> String {
        format!(
            "{} {} {} rg",
            num(self.r as f64 / 255.0),
            num(self.g as f64 / 255.0),
            num(self.b as f64 / 255.0)
        )
    }

    fn stroke_command(self) -> String {
        format!(
            "{} {} {} RG",
            num(self.r as f64 / 255.0),
            num(self.g as f64 / 255.0),
            num(self.b as f64 / 255.0)
        )
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Face {
    Body,
    Bold,
    Italic,
    SansBold,
    Mono,
}

impl Face {
    fn resource(self) -> &'static str {
        match self {
            Face::Body => "F1",
            Face::Bold => "F2",
            Face::Italic => "F3",
            Face::SansBold => "F4",
            Face::Mono => "F5",
        }
    }

    fn base_font(self) -> &'static str {
        match self {
            Face::Body => "Times-Roman",
            Face::Bold => "Times-Bold",
            Face::Italic => "Times-Italic",
            Face::SansBold => "Helvetica-Bold",
            Face::Mono => "Courier",
        }
    }

    fn widths(self) -> &'static [u16; 95] {
        match self {
            Face::Body => &TIMES_ROMAN,
            Face::Bold => &TIMES_BOLD,
            Face::Italic => &TIMES_ITALIC,
            Face::SansBold => &HELVETICA_BOLD,
            Face::Mono => &COURIER_WIDTHS,
        }
    }
}

const TIMES_ROMAN: [u16; 95] = [
    250, 333, 408, 500, 500, 833, 778, 180, 333, 333, 500, 564, 250, 333, 250, 278, 500, 500, 500,
    500, 500, 500, 500, 500, 500, 500, 278, 278, 564, 564, 564, 444, 921, 722, 667, 667, 722, 611,
    556, 722, 722, 333, 389, 722, 611, 889, 722, 722, 556, 722, 667, 556, 611, 722, 722, 944, 722,
    722, 611, 333, 278, 333, 469, 500, 333, 444, 500, 444, 500, 444, 333, 500, 500, 278, 278, 500,
    278, 778, 500, 500, 500, 500, 333, 389, 278, 500, 500, 722, 500, 500, 444, 480, 200, 480, 541,
];

const TIMES_BOLD: [u16; 95] = [
    250, 333, 555, 500, 500, 1000, 833, 278, 333, 333, 500, 570, 250, 333, 250, 278, 500, 500, 500,
    500, 500, 500, 500, 500, 500, 500, 333, 333, 570, 570, 570, 500, 930, 722, 667, 722, 722, 667,
    611, 778, 778, 389, 500, 778, 667, 944, 722, 778, 611, 778, 722, 556, 667, 722, 722, 1000, 722,
    722, 667, 333, 278, 333, 581, 500, 333, 500, 556, 444, 556, 444, 333, 500, 556, 278, 333, 556,
    278, 833, 556, 500, 556, 556, 444, 389, 333, 556, 500, 722, 500, 500, 444, 394, 220, 394, 520,
];

const TIMES_ITALIC: [u16; 95] = [
    250, 333, 420, 500, 500, 833, 778, 214, 333, 333, 500, 675, 250, 333, 250, 278, 500, 500, 500,
    500, 500, 500, 500, 500, 500, 500, 333, 333, 675, 675, 675, 500, 920, 611, 611, 667, 722, 611,
    611, 722, 722, 333, 444, 667, 556, 833, 667, 722, 611, 722, 611, 500, 556, 722, 611, 833, 611,
    556, 556, 389, 278, 389, 422, 500, 333, 500, 500, 444, 500, 444, 278, 500, 500, 278, 278, 444,
    278, 722, 500, 500, 500, 500, 389, 389, 278, 500, 444, 667, 444, 444, 389, 400, 275, 400, 541,
];

const HELVETICA_BOLD: [u16; 95] = [
    278, 333, 474, 556, 556, 889, 722, 238, 333, 333, 389, 584, 278, 333, 278, 278, 556, 556, 556,
    556, 556, 556, 556, 556, 556, 556, 333, 333, 584, 584, 584, 611, 975, 722, 722, 722, 722, 667,
    611, 778, 722, 278, 556, 722, 611, 833, 722, 778, 667, 778, 722, 667, 611, 722, 667, 944, 667,
    667, 611, 333, 278, 333, 584, 556, 333, 556, 611, 556, 611, 556, 333, 611, 611, 278, 278, 556,
    278, 889, 611, 611, 611, 611, 389, 556, 333, 611, 556, 778, 556, 556, 500, 389, 280, 389, 584,
];

const COURIER_WIDTHS: [u16; 95] = [600; 95];

fn char_width(face: Face, byte: u8) -> u16 {
    if (32..=126).contains(&byte) {
        face.widths()[(byte - 32) as usize]
    } else {
        match face {
            Face::Mono => 600,
            Face::SansBold => 556,
            _ => 500,
        }
    }
}

fn text_width(face: Face, size: f64, text: &str) -> f64 {
    let bytes = encode_winansi(text);
    bytes
        .iter()
        .map(|byte| char_width(face, *byte) as f64)
        .sum::<f64>()
        * size
        / 1000.0
}

/// Encodes UTF-8 into WinAnsi bytes. Characters the encoding cannot represent
/// are spelled out in ASCII where a sensible name exists, and become `?`
/// otherwise.
fn encode_winansi(text: &str) -> Vec<u8> {
    let mut output = Vec::with_capacity(text.len());
    for character in text.chars() {
        if character.is_ascii() {
            output.push(character as u8);
            continue;
        }
        if let Some(byte) = winansi_byte(character) {
            output.push(byte);
            continue;
        }
        let fallback: &str = match character {
            'α' => "alpha",
            'β' => "beta",
            'γ' => "gamma",
            'δ' => "delta",
            'ε' => "epsilon",
            'ζ' => "zeta",
            'η' => "eta",
            'θ' => "theta",
            'λ' => "lambda",
            'μ' => "mu",
            'ν' => "nu",
            'ξ' => "xi",
            'π' => "pi",
            'ρ' => "rho",
            'σ' => "sigma",
            'τ' => "tau",
            'φ' => "phi",
            'χ' => "chi",
            'ψ' => "psi",
            'ω' => "omega",
            'Γ' => "Gamma",
            'Δ' => "Delta",
            'Θ' => "Theta",
            'Λ' => "Lambda",
            'Ξ' => "Xi",
            'Π' => "Pi",
            'Σ' => "Sigma",
            'Φ' => "Phi",
            'Ψ' => "Psi",
            'Ω' => "Omega",
            '≤' => "<=",
            '≥' => ">=",
            '≠' => "!=",
            '≈' => "~=",
            '∞' => "inf",
            '√' => "sqrt",
            '∑' => "sum",
            '∏' => "prod",
            '∫' => "integral",
            '∂' => "d",
            '→' => "->",
            '←' => "<-",
            '⇒' => "=>",
            '∈' => "in",
            '°' => "deg",
            '\u{00a0}' => " ",
            '\u{2009}' | '\u{200a}' | '\u{200b}' => " ",
            '\u{2011}' => "-",
            '\u{2212}' => "-",
            _ => "?",
        };
        output.extend_from_slice(fallback.as_bytes());
    }
    output
}

/// CP1252 code points that are not part of Latin-1.
fn winansi_byte(character: char) -> Option<u8> {
    let code = character as u32;
    if (0x00a0..=0x00ff).contains(&code) {
        return Some(code as u8);
    }
    let byte = match character {
        '€' => 0x80,
        '‚' => 0x82,
        'ƒ' => 0x83,
        '„' => 0x84,
        '…' => 0x85,
        '†' => 0x86,
        '‡' => 0x87,
        'ˆ' => 0x88,
        '‰' => 0x89,
        'Š' => 0x8a,
        '‹' => 0x8b,
        'Œ' => 0x8c,
        'Ž' => 0x8e,
        '‘' => 0x91,
        '’' => 0x92,
        '“' => 0x93,
        '”' => 0x94,
        '•' => 0x95,
        '–' => 0x96,
        '—' => 0x97,
        '˜' => 0x98,
        '™' => 0x99,
        'š' => 0x9a,
        '›' => 0x9b,
        'œ' => 0x9c,
        'ž' => 0x9e,
        'Ÿ' => 0x9f,
        _ => return None,
    };
    Some(byte)
}

fn pdf_literal(text: &str) -> Vec<u8> {
    pdf_literal_bytes(&encode_winansi(text))
}

fn pdf_literal_bytes(bytes: &[u8]) -> Vec<u8> {
    let mut output = Vec::with_capacity(bytes.len() + 2);
    output.push(b'(');
    for byte in bytes {
        match *byte {
            b'(' | b')' | b'\\' => {
                output.push(b'\\');
                output.push(*byte);
            }
            0x20..=0x7e => output.push(*byte),
            other => {
                output.extend_from_slice(format!("\\{other:03o}").as_bytes());
            }
        }
    }
    output.push(b')');
    output
}

fn num(value: f64) -> String {
    let rounded = (value * 100.0).round() / 100.0;
    if !rounded.is_finite() {
        return "0".into();
    }
    let mut text = format!("{rounded:.2}");
    while text.contains('.') && text.ends_with('0') {
        text.pop();
    }
    if text.ends_with('.') {
        text.pop();
    }
    if text == "-0" {
        "0".into()
    } else {
        text
    }
}

// ---------------------------------------------------------------------------
// Low-level page drawing
// ---------------------------------------------------------------------------

fn write_text(
    output: &mut String,
    page_height: f64,
    x: f64,
    top: f64,
    size: f64,
    face: Face,
    color: Rgb,
    text: &str,
) {
    if text.is_empty() {
        return;
    }
    let baseline = page_height - (top + size * 0.8);
    let _ = write!(
        output,
        "BT /{} {} Tf {} 1 0 0 1 {} {} Tm ",
        face.resource(),
        num(size),
        color.fill_command(),
        num(x),
        num(baseline)
    );
    output.push_str(&String::from_utf8_lossy(&pdf_literal(text)));
    output.push_str(" Tj ET\n");
}

fn write_rect(
    output: &mut String,
    page_height: f64,
    x: f64,
    top: f64,
    width: f64,
    height: f64,
    fill: Option<Rgb>,
    stroke: Option<(Rgb, f64)>,
) {
    if width <= 0.0 || height <= 0.0 {
        return;
    }
    let mut paint = String::new();
    if let Some(color) = fill {
        paint.push_str(&color.fill_command());
        paint.push(' ');
    }
    if let Some((color, line_width)) = stroke {
        paint.push_str(&color.stroke_command());
        paint.push(' ');
        paint.push_str(&num(line_width));
        paint.push_str(" w ");
    }
    let operator = match (fill, stroke) {
        (Some(_), Some(_)) => "B",
        (Some(_), None) => "f",
        (None, Some(_)) => "S",
        (None, None) => return,
    };
    let _ = write!(
        output,
        "q {paint}{} {} {} {} re {operator} Q\n",
        num(x),
        num(page_height - top - height),
        num(width),
        num(height)
    );
}

fn write_line(
    output: &mut String,
    page_height: f64,
    x1: f64,
    y1: f64,
    x2: f64,
    y2: f64,
    color: Rgb,
    line_width: f64,
) {
    let _ = write!(
        output,
        "q {} {} w 1 J {} {} m {} {} l S Q\n",
        color.stroke_command(),
        num(line_width),
        num(x1),
        num(page_height - y1),
        num(x2),
        num(page_height - y2)
    );
}

fn write_dashed_line(
    output: &mut String,
    page_height: f64,
    x1: f64,
    y1: f64,
    x2: f64,
    y2: f64,
    color: Rgb,
    line_width: f64,
) {
    let _ = write!(
        output,
        "q [4 2] 0 d {} {} w {} {} m {} {} l S Q\n",
        color.stroke_command(),
        num(line_width),
        num(x1),
        num(page_height - y1),
        num(x2),
        num(page_height - y2)
    );
}

fn write_polyline(
    output: &mut String,
    page_height: f64,
    points: &[(f64, f64)],
    color: Rgb,
    line_width: f64,
    alpha: Option<&str>,
) {
    if points.len() < 2 {
        return;
    }
    let _ = write!(output, "q ");
    if let Some(state) = alpha {
        let _ = write!(output, "/{state} gs ");
    }
    let _ = write!(
        output,
        "{} {} w 1 J 1 j ",
        color.stroke_command(),
        num(line_width)
    );
    for (index, (x, y)) in points.iter().enumerate() {
        let operator = if index == 0 { "m" } else { "l" };
        let _ = write!(output, "{} {} {operator} ", num(*x), num(page_height - y));
    }
    output.push_str("S Q\n");
}

fn write_polygon(
    output: &mut String,
    page_height: f64,
    points: &[(f64, f64)],
    fill: Rgb,
    alpha: Option<&str>,
) {
    if points.len() < 3 {
        return;
    }
    let _ = write!(output, "q ");
    if let Some(state) = alpha {
        let _ = write!(output, "/{state} gs ");
    }
    let _ = write!(output, "{} ", fill.fill_command());
    for (index, (x, y)) in points.iter().enumerate() {
        let operator = if index == 0 { "m" } else { "l" };
        let _ = write!(output, "{} {} {operator} ", num(*x), num(page_height - y));
    }
    output.push_str("h f Q\n");
}

fn write_ellipse(
    output: &mut String,
    page_height: f64,
    cx: f64,
    cy: f64,
    rx: f64,
    ry: f64,
    fill: Option<Rgb>,
    stroke: Option<(Rgb, f64)>,
) {
    if rx <= 0.0 || ry <= 0.0 {
        return;
    }
    let mut paint = String::new();
    if let Some(color) = fill {
        paint.push_str(&color.fill_command());
        paint.push(' ');
    }
    if let Some((color, line_width)) = stroke {
        paint.push_str(&color.stroke_command());
        paint.push(' ');
        paint.push_str(&num(line_width));
        paint.push_str(" w ");
    }
    let operator = match (fill, stroke) {
        (Some(_), Some(_)) => "B",
        (Some(_), None) => "f",
        (None, Some(_)) => "S",
        (None, None) => return,
    };
    let k = 0.552_284_749_831;
    let y = page_height - cy;
    let _ = write!(
        output,
        "q {paint}{} {} m {} {} {} {} {} {} c {} {} {} {} {} {} c {} {} {} {} {} {} c {} {} {} {} {} {} c {operator} Q\n",
        num(cx + rx), num(y),
        num(cx + rx), num(y + k * ry), num(cx + k * rx), num(y + ry), num(cx), num(y + ry),
        num(cx - k * rx), num(y + ry), num(cx - rx), num(y + k * ry), num(cx - rx), num(y),
        num(cx - rx), num(y - k * ry), num(cx - k * rx), num(y - ry), num(cx), num(y - ry),
        num(cx + k * rx), num(y - ry), num(cx + rx), num(y - k * ry), num(cx + rx), num(y)
    );
}

// ---------------------------------------------------------------------------
// Text runs
// ---------------------------------------------------------------------------

#[derive(Clone, Debug)]
struct Run {
    text: String,
    face: Face,
    size: f64,
    color: Rgb,
    underline: bool,
    strike: bool,
    background: Option<Rgb>,
}

impl Run {
    fn plain(text: impl Into<String>) -> Run {
        Run {
            text: text.into(),
            face: Face::Body,
            size: 11.5,
            color: Rgb::INK,
            underline: false,
            strike: false,
            background: None,
        }
    }

    fn styled(mut self, face: Face, color: Rgb) -> Run {
        self.face = face;
        self.color = color;
        self
    }
}

#[derive(Clone, Debug)]
struct Word {
    text: String,
    space: bool,
    line_break: bool,
    face: Face,
    size: f64,
    color: Rgb,
    underline: bool,
    strike: bool,
    background: Option<Rgb>,
}

impl Word {
    fn width(&self) -> f64 {
        if self.line_break {
            0.0
        } else if self.space {
            text_width(self.face, self.size, " ")
        } else {
            text_width(self.face, self.size, &self.text)
        }
    }
}

fn words_from_runs(runs: &[Run]) -> Vec<Word> {
    let mut words = Vec::new();
    for run in runs {
        let mut current = String::new();
        let flush = |current: &mut String, words: &mut Vec<Word>| {
            if current.is_empty() {
                return;
            }
            words.push(Word {
                text: std::mem::take(current),
                space: false,
                line_break: false,
                face: run.face,
                size: run.size,
                color: run.color,
                underline: run.underline,
                strike: run.strike,
                background: run.background,
            });
        };
        for character in run.text.chars() {
            match character {
                '\n' => {
                    flush(&mut current, &mut words);
                    words.push(Word {
                        text: String::new(),
                        space: false,
                        line_break: true,
                        face: run.face,
                        size: run.size,
                        color: run.color,
                        underline: false,
                        strike: false,
                        background: None,
                    });
                }
                ' ' | '\t' => {
                    flush(&mut current, &mut words);
                    words.push(Word {
                        text: " ".into(),
                        space: true,
                        line_break: false,
                        face: run.face,
                        size: run.size,
                        color: run.color,
                        underline: false,
                        strike: false,
                        background: None,
                    });
                }
                other => current.push(other),
            }
        }
        flush(&mut current, &mut words);
    }
    words
}

/// Wraps styled words to `width`, splitting words that are wider than the
/// column so long URLs and unbroken code never overflow the page.
fn wrap_words(words: &[Word], width: f64) -> Vec<Vec<Word>> {
    let mut lines: Vec<Vec<Word>> = Vec::new();
    let mut line: Vec<Word> = Vec::new();
    let mut line_width = 0.0;

    let push_line = |line: &mut Vec<Word>, lines: &mut Vec<Vec<Word>>, line_width: &mut f64| {
        while let Some(last) = line.last() {
            if last.space {
                line.pop();
            } else {
                break;
            }
        }
        if !line.is_empty() {
            lines.push(std::mem::take(line));
        }
        *line_width = 0.0;
    };

    for word in words {
        if word.line_break {
            push_line(&mut line, &mut lines, &mut line_width);
            continue;
        }
        let mut word = word.clone();
        let word_width = word.width();
        if !word.space && word_width > width && width > 0.0 {
            // Split an oversized word into chunks that fit.
            if !line.is_empty() {
                push_line(&mut line, &mut lines, &mut line_width);
            }
            let mut chunk = String::new();
            let mut chunk_width = 0.0;
            for character in word.text.chars() {
                let character_width = text_width(word.face, word.size, &character.to_string());
                if !chunk.is_empty() && chunk_width + character_width > width {
                    let mut piece = word.clone();
                    piece.text = std::mem::take(&mut chunk);
                    lines.push(vec![piece]);
                    chunk_width = 0.0;
                }
                chunk.push(character);
                chunk_width += character_width;
            }
            if !chunk.is_empty() {
                word.text = chunk;
                line.push(word.clone());
                line_width = chunk_width;
            }
            continue;
        }
        if !word.space && !line.is_empty() && line_width + word_width > width {
            push_line(&mut line, &mut lines, &mut line_width);
        }
        if word.space && line.is_empty() {
            continue;
        }
        line_width += word_width;
        line.push(word);
    }
    push_line(&mut line, &mut lines, &mut line_width);
    if lines.is_empty() {
        lines.push(Vec::new());
    }
    lines
}

fn runs_from_inline(tokens: &[Inline], size: f64, color: Rgb) -> Vec<Run> {
    let mut runs = Vec::new();
    append_inline(tokens, size, color, Face::Body, false, None, &mut runs);
    runs
}

fn append_inline(
    tokens: &[Inline],
    size: f64,
    color: Rgb,
    face: Face,
    underline: bool,
    background: Option<Rgb>,
    runs: &mut Vec<Run>,
) {
    for token in tokens {
        match token {
            Inline::Text(text) => runs.push(Run {
                text: text.clone(),
                face,
                size,
                color,
                underline,
                strike: false,
                background,
            }),
            Inline::Emphasis(children) => {
                let italic = match face {
                    Face::Body | Face::Bold => Face::Italic,
                    other => other,
                };
                append_inline(children, size, color, italic, underline, background, runs);
            }
            Inline::Strong(children) => {
                let bold = match face {
                    Face::Body | Face::Italic => Face::Bold,
                    other => other,
                };
                append_inline(children, size, color, bold, underline, background, runs);
            }
            Inline::Strike(children) => {
                let mut inner = Vec::new();
                append_inline(
                    children, size, color, face, underline, background, &mut inner,
                );
                for mut run in inner {
                    run.strike = true;
                    runs.push(run);
                }
            }
            Inline::Highlight(children) => {
                append_inline(
                    children,
                    size,
                    color,
                    face,
                    underline,
                    Some(Rgb::HIGHLIGHT),
                    runs,
                );
            }
            Inline::Code(text) => runs.push(Run {
                text: text.clone(),
                face: Face::Mono,
                size: size * 0.9,
                color: Rgb::INK,
                underline: false,
                strike: false,
                background: Some(Rgb::PANEL),
            }),
            Inline::Math(text) => runs.push(Run {
                text: math_text(text),
                face: Face::Italic,
                size: size * 0.96,
                color,
                underline: false,
                strike: false,
                background: None,
            }),
            Inline::Link { text, destination } => {
                let label = if text.is_empty() {
                    vec![Inline::Text(destination.clone())]
                } else {
                    text.clone()
                };
                append_inline(&label, size, Rgb::ACCENT, face, true, background, runs);
            }
            Inline::Wiki { target, alias } => {
                let text = alias.clone().unwrap_or_else(|| target.clone());
                append_inline(
                    &[Inline::Text(text)],
                    size,
                    Rgb::ACCENT,
                    face,
                    true,
                    background,
                    runs,
                );
            }
            Inline::Image { alt, source } => {
                let label = if alt.trim().is_empty() {
                    format!("[image: {}]", image_name(source))
                } else {
                    format!("[image: {alt}]")
                };
                append_inline(
                    &[Inline::Text(label)],
                    size,
                    Rgb::MUTED,
                    face,
                    false,
                    background,
                    runs,
                );
            }
            Inline::FootnoteRef(id) => append_inline(
                &[Inline::Text(format!("^{id}"))],
                size * 0.75,
                Rgb::MUTED,
                face,
                false,
                background,
                runs,
            ),
        }
    }
}

/// The last path component of an `![](…)` or `![[…]]` reference.
pub fn image_name(source: &str) -> String {
    let mut name = source.trim();
    if let Some(rest) = name.strip_prefix("![[") {
        name = rest.trim_end_matches("]]");
        if let Some((file, _size)) = name.split_once('|') {
            name = file;
        }
    } else if let Some(rest) = name.strip_prefix("![") {
        if let Some(start) = rest.find("](") {
            name = rest[start + 2..].trim_end_matches(')');
        }
    }
    name = name.trim_matches(|c| c == '<' || c == '>');
    name.rsplit(['/', '\\'])
        .next()
        .unwrap_or(name)
        .trim()
        .to_string()
}

// ---------------------------------------------------------------------------
// Layout
// ---------------------------------------------------------------------------

struct Layout<'a> {
    width: f64,
    height: f64,
    margin: f64,
    y: f64,
    content: String,
    pages: Vec<String>,
    images: &'a PdfImages,
    title: String,
}

impl<'a> Layout<'a> {
    fn new(width: f64, height: f64, margin: f64, title: String, images: &'a PdfImages) -> Self {
        Self {
            width,
            height,
            margin,
            y: margin,
            content: String::new(),
            pages: Vec::new(),
            images,
            title,
        }
    }

    fn left(&self) -> f64 {
        self.margin
    }

    fn content_width(&self) -> f64 {
        self.width - self.margin * 2.0
    }

    fn bottom(&self) -> f64 {
        self.height - self.margin - 16.0
    }

    fn ensure(&mut self, height: f64) {
        if self.y > self.margin + 0.5 && self.y + height > self.bottom() {
            self.break_page();
        }
    }

    fn break_page(&mut self) {
        if !self.content.is_empty() || self.pages.is_empty() {
            let content = std::mem::take(&mut self.content);
            self.pages.push(content);
        }
        self.y = self.margin;
    }

    fn finish(mut self) -> Vec<String> {
        if !self.content.is_empty() || self.pages.is_empty() {
            let content = std::mem::take(&mut self.content);
            self.pages.push(content);
        }
        let total = self.pages.len();
        for (index, page) in self.pages.iter_mut().enumerate() {
            let top = self.height - self.margin + 4.0;
            let _ = write!(
                page,
                "q 0.75 w {} {} {} m {} {} l S Q\n",
                Rgb::RULE.stroke_command(),
                num(self.margin),
                num(self.height - top),
                num(self.width - self.margin),
                num(self.height - top)
            );
            let label = if self.title.trim().is_empty() {
                "Inkdown"
            } else {
                self.title.trim()
            };
            write_text(
                page,
                self.height,
                self.margin,
                top + 2.0,
                8.0,
                Face::Body,
                Rgb::MUTED,
                label,
            );
            write_text(
                page,
                self.height,
                self.width - self.margin - 40.0,
                top + 2.0,
                8.0,
                Face::Body,
                Rgb::MUTED,
                &format!("{} / {}", index + 1, total),
            );
        }
        self.pages
    }

    // -- primitives --------------------------------------------------------

    fn rect(
        &mut self,
        x: f64,
        top: f64,
        width: f64,
        height: f64,
        fill: Option<Rgb>,
        stroke: Option<(Rgb, f64)>,
    ) {
        write_rect(
            &mut self.content,
            self.height,
            x,
            top,
            width,
            height,
            fill,
            stroke,
        );
    }

    fn line(&mut self, x1: f64, y1: f64, x2: f64, y2: f64, color: Rgb, line_width: f64) {
        write_line(
            &mut self.content,
            self.height,
            x1,
            y1,
            x2,
            y2,
            color,
            line_width,
        );
    }

    fn dashed_line(&mut self, x1: f64, y1: f64, x2: f64, y2: f64, color: Rgb, line_width: f64) {
        write_dashed_line(
            &mut self.content,
            self.height,
            x1,
            y1,
            x2,
            y2,
            color,
            line_width,
        );
    }

    fn polyline(&mut self, points: &[(f64, f64)], color: Rgb, line_width: f64) {
        write_polyline(
            &mut self.content,
            self.height,
            points,
            color,
            line_width,
            None,
        );
    }

    fn polyline_alpha(&mut self, points: &[(f64, f64)], color: Rgb, line_width: f64, state: &str) {
        write_polyline(
            &mut self.content,
            self.height,
            points,
            color,
            line_width,
            Some(state),
        );
    }

    fn polygon(&mut self, points: &[(f64, f64)], fill: Rgb, state: Option<&str>) {
        write_polygon(&mut self.content, self.height, points, fill, state);
    }

    fn ellipse(
        &mut self,
        cx: f64,
        cy: f64,
        rx: f64,
        ry: f64,
        fill: Option<Rgb>,
        stroke: Option<(Rgb, f64)>,
    ) {
        write_ellipse(&mut self.content, self.height, cx, cy, rx, ry, fill, stroke);
    }

    fn text(&mut self, x: f64, top: f64, size: f64, face: Face, color: Rgb, text: &str) {
        write_text(
            &mut self.content,
            self.height,
            x,
            top,
            size,
            face,
            color,
            text,
        );
    }

    fn text_right(&mut self, right: f64, top: f64, size: f64, face: Face, color: Rgb, text: &str) {
        let x = right - text_width(face, size, text);
        self.text(x, top, size, face, color, text);
    }

    fn text_center(
        &mut self,
        center: f64,
        top: f64,
        size: f64,
        face: Face,
        color: Rgb,
        text: &str,
    ) {
        let x = center - text_width(face, size, text) / 2.0;
        self.text(x, top, size, face, color, text);
    }

    // -- document chrome ---------------------------------------------------

    fn title_block(&mut self, document: &CanvasDocument) {
        let title = if document.title.trim().is_empty() {
            "Untitled"
        } else {
            document.title.trim()
        };
        let runs = vec![Run {
            text: title.into(),
            face: Face::SansBold,
            size: 24.0,
            color: Rgb::INK,
            underline: false,
            strike: false,
            background: None,
        }];
        self.paragraph_runs(&runs, 30.0);
        self.y += 2.0;

        let updated = document.updated_at.format("%Y-%m-%d %H:%M").to_string();
        self.text(
            self.left(),
            self.y,
            9.0,
            Face::Body,
            Rgb::MUTED,
            &format!("Updated {updated}"),
        );
        self.y += 16.0;

        if let Some(frontmatter) = &document.frontmatter {
            if !frontmatter.is_empty() {
                for (key, value) in frontmatter {
                    self.text(
                        self.left(),
                        self.y,
                        9.0,
                        Face::Bold,
                        Rgb::MUTED,
                        &format!("{key}:"),
                    );
                    let key_width = text_width(Face::Bold, 9.0, &format!("{key}:")) + 6.0;
                    self.text(
                        self.left() + key_width,
                        self.y,
                        9.0,
                        Face::Body,
                        Rgb::MUTED,
                        value,
                    );
                    self.y += 12.0;
                }
                self.y += 4.0;
            }
        }

        self.line(
            self.left(),
            self.y,
            self.left() + self.content_width(),
            self.y,
            Rgb::RULE,
            1.0,
        );
        self.y += 16.0;
    }

    // -- Markdown ----------------------------------------------------------

    fn render_markdown(&mut self, source: &str, scale: f64) {
        for block in markdown::parse(source) {
            self.render_block(&block, scale);
        }
    }

    fn render_block(&mut self, block: &Block, scale: f64) {
        match block {
            Block::Heading { level, text } => {
                let size = match level {
                    1 => 24.0,
                    2 => 19.0,
                    3 => 16.0,
                    4 => 14.0,
                    5 => 12.5,
                    _ => 11.5,
                } * scale;
                let runs = vec![Run {
                    text: inline_plain(text),
                    face: Face::SansBold,
                    size,
                    color: Rgb::INK,
                    underline: false,
                    strike: false,
                    background: None,
                }];
                let space_before = if size >= 20.0 { 12.0 } else { 8.0 };
                self.y += space_before;
                self.ensure(size + 10.0);
                self.paragraph_runs(&runs, size * 1.35);
                self.y += 4.0;
            }
            Block::Paragraph(text) => {
                let runs = runs_from_inline(&markdown::parse_inline(text), 11.5 * scale, Rgb::INK);
                self.paragraph_runs(&runs, 17.0 * scale);
                self.y += 7.0;
            }
            Block::BulletList(items) | Block::OrderedList(items) => {
                let ordered = matches!(block, Block::OrderedList(_));
                for (index, item) in items.iter().enumerate() {
                    let indent = 6.0 + item.level as f64 * 16.0;
                    let marker = if let Some(checked) = item.checked {
                        if checked { "[x]" } else { "[ ]" }.to_string()
                    } else if ordered {
                        format!("{}.", item.number.unwrap_or(index + 1))
                    } else {
                        "•".into()
                    };
                    let marker_width = text_width(Face::Body, 11.5 * scale, &marker) + 6.0;
                    let runs = runs_from_inline(
                        &markdown::parse_inline(&item.text),
                        11.5 * scale,
                        Rgb::INK,
                    );
                    self.list_item(indent, marker_width, &marker, &runs, 17.0 * scale);
                    self.y += 3.0;
                }
                self.y += 4.0;
            }
            Block::Quote(text) => {
                let runs =
                    runs_from_inline(&markdown::parse_inline(text), 11.0 * scale, Rgb::MUTED);
                let lines = wrap_words(&words_from_runs(&runs), self.content_width() - 24.0);
                let line_height = 16.5 * scale;
                self.ensure(line_height * 2.0);
                let pages_before = self.pages.len();
                let start = self.y;
                let x = self.left() + 10.0;
                for line in &lines {
                    self.ensure(line_height);
                    self.draw_words(line, x, self.y, 11.0 * scale);
                    self.y += line_height;
                }
                if self.pages.len() == pages_before {
                    self.line(
                        self.left() + 2.0,
                        start + 2.0,
                        self.left() + 2.0,
                        self.y - 2.0,
                        Rgb::RULE,
                        2.5,
                    );
                }
                self.y += 8.0;
            }
            Block::Callout {
                kind, title, text, ..
            } => {
                let heading = if title.trim().is_empty() { kind } else { title };
                let heading_runs = vec![Run {
                    text: heading.clone(),
                    face: Face::Bold,
                    size: 10.5,
                    color: Rgb::ACCENT,
                    underline: false,
                    strike: false,
                    background: None,
                }];
                let body_runs = runs_from_inline(&markdown::parse_inline(text), 11.0, Rgb::INK);
                let body_lines =
                    wrap_words(&words_from_runs(&body_runs), self.content_width() - 28.0);
                let line_height = 16.0;
                let total = 20.0 + body_lines.len() as f64 * line_height + 10.0;
                if total > 240.0 {
                    // Very long callouts flow as an indented block instead of a
                    // single panel that would not fit on a page.
                    self.paragraph_runs(&heading_runs, 15.0);
                    self.paragraph_runs(&body_runs, line_height);
                    self.y += 8.0;
                    return;
                }
                self.ensure(total);
                let top = self.y;
                self.rect(
                    self.left(),
                    top,
                    self.content_width(),
                    total,
                    Some(Rgb::PANEL),
                    None,
                );
                self.text(
                    self.left() + 12.0,
                    top + 8.0,
                    10.5,
                    Face::Bold,
                    Rgb::ACCENT,
                    &heading,
                );
                let mut y = top + 26.0;
                for line in &body_lines {
                    self.draw_words(line, self.left() + 14.0, y, 11.0);
                    y += line_height;
                }
                self.y = top + total + 10.0;
            }
            Block::Code { content, .. } => self.code_block(content),
            Block::Rule => {
                self.ensure(12.0);
                self.line(
                    self.left(),
                    self.y + 4.0,
                    self.left() + self.content_width(),
                    self.y + 4.0,
                    Rgb::RULE,
                    1.0,
                );
                self.y += 14.0;
            }
            Block::Math(source) => {
                let text = math_text(source).replace('\n', " ");
                let runs = vec![Run {
                    text,
                    face: Face::Italic,
                    size: 12.5,
                    color: Rgb::INK,
                    underline: false,
                    strike: false,
                    background: None,
                }];
                let lines = wrap_words(&words_from_runs(&runs), self.content_width() - 40.0);
                self.ensure(lines.len() as f64 * 20.0 + 10.0);
                let top = self.y + 6.0;
                let mut y = top;
                for line in &lines {
                    let width: f64 = line.iter().map(Word::width).sum();
                    self.draw_words(
                        line,
                        self.left() + (self.content_width() - width) / 2.0,
                        y,
                        12.5,
                    );
                    y += 20.0;
                }
                self.y = y + 8.0;
            }
            Block::Table {
                headers,
                alignments,
                rows,
                ..
            } => {
                self.table(headers, alignments, rows);
            }
            Block::Image { alt, source } => {
                self.figure_image(&image_name(source), alt);
            }
            Block::Embed(name) => {
                let lower = name.to_lowercase();
                let is_image = crate::repository::IMAGE_EXTENSIONS
                    .iter()
                    .any(|extension| lower.ends_with(&format!(".{extension}")));
                if is_image {
                    self.figure_image(&image_name(name), "");
                } else {
                    let label = if lower.ends_with(".pdf") {
                        format!("PDF attachment: {name}")
                    } else {
                        format!("Attachment: {name}")
                    };
                    self.note_box(&label, self.content_width());
                }
            }
            Block::Mermaid(source) => {
                if !self.mermaid_diagram(source) {
                    self.note_box(
                        "Mermaid source (this diagram kind is not laid out natively)",
                        self.content_width(),
                    );
                    self.code_block(source);
                }
            }
            Block::Html(source) => {
                let text = plain_html(source);
                if !text.trim().is_empty() {
                    let runs = vec![Run::plain(text).styled(Face::Body, Rgb::MUTED)];
                    self.paragraph_runs(&runs, 16.0);
                    self.y += 6.0;
                }
            }
            Block::Footnote { id, text } => {
                let runs = vec![Run::plain(format!("^{id} {text}"))
                    .styled(Face::Body, Rgb::MUTED)];
                self.paragraph_runs(&runs, 12.0);
                self.y += 6.0;
            }
        }
    }

    fn list_item(
        &mut self,
        indent: f64,
        marker_width: f64,
        marker: &str,
        runs: &[Run],
        line_height: f64,
    ) {
        let x = self.left() + indent;
        let width = self.content_width() - indent - marker_width;
        let lines = wrap_words(&words_from_runs(runs), width);
        for (index, line) in lines.iter().enumerate() {
            self.ensure(line_height);
            let top = self.y;
            if index == 0 {
                self.text(
                    x,
                    top,
                    runs.first().map(|r| r.size).unwrap_or(11.5),
                    Face::Body,
                    Rgb::MUTED,
                    marker,
                );
            }
            self.draw_words(
                line,
                x + marker_width,
                top,
                runs.first().map(|r| r.size).unwrap_or(11.5),
            );
            self.y += line_height;
        }
    }

    fn mermaid_diagram(&mut self, source: &str) -> bool {
        let Some(diagram) = crate::mermaid::layout(source) else {
            return false;
        };
        let available_height = (self.bottom() - self.margin - 24.0).max(120.0);
        let scale = (self.content_width() / diagram.width)
            .min(available_height / diagram.height)
            .min(1.0)
            .max(0.25);
        let height = diagram.height * scale;
        self.ensure(height + 18.0);
        let left = self.left();
        let top = self.y;
        let map = |x: f64, y: f64| (left + x * scale, top + y * scale);
        for edge in &diagram.edges {
            let Some(((from_x, from_y), (to_x, to_y))) = crate::mermaid::edge_points(&diagram, edge)
            else {
                continue;
            };
            let (x1, y1) = map(from_x, from_y);
            let (x2, y2) = map(to_x, to_y);
            if edge.dotted {
                self.dashed_line(x1, y1, x2, y2, Rgb::MUTED, 0.8);
            } else {
                self.line(x1, y1, x2, y2, Rgb::MUTED, if edge.thick { 1.4 } else { 0.7 });
            }
            let dx = x2 - x1;
            let dy = y2 - y1;
            let length = (dx * dx + dy * dy).sqrt().max(0.001);
            let (ux, uy) = (dx / length, dy / length);
            let base_x = x2 - ux * 7.0;
            let base_y = y2 - uy * 7.0;
            self.polygon(
                &[
                    (x2, y2),
                    (base_x - uy * 3.0, base_y + ux * 3.0),
                    (base_x + uy * 3.0, base_y - ux * 3.0),
                ],
                Rgb::MUTED,
                None,
            );
            if !edge.label.is_empty() {
                self.text_center(
                    (x1 + x2) / 2.0,
                    (y1 + y2) / 2.0 - 6.0,
                    (9.0 * scale).clamp(6.5, 9.0),
                    Face::Body,
                    Rgb::MUTED,
                    &edge.label,
                );
            }
        }
        for node in &diagram.nodes {
            let (x, y) = map(node.x, node.y);
            let width = node.width * scale;
            let height = node.height * scale;
            match node.shape {
                crate::mermaid::NodeShape::Diamond => {
                    let cx = x + width / 2.0;
                    let cy = y + height / 2.0;
                    let points = [
                        (cx, y),
                        (x + width, cy),
                        (cx, y + height),
                        (x, cy),
                    ];
                    self.polygon(&points, Rgb::WHITE, None);
                    for index in 0..4 {
                        let (x1, y1) = points[index];
                        let (x2, y2) = points[(index + 1) % 4];
                        self.line(x1, y1, x2, y2, Rgb::MUTED, 0.7);
                    }
                }
                _ => {
                    self.rect(
                        x,
                        y,
                        width,
                        height,
                        Some(Rgb::WHITE),
                        Some((Rgb::MUTED, 0.7)),
                    );
                }
            }
            self.text_center(
                x + width / 2.0,
                y + height / 2.0 - (9.0 * scale).clamp(6.0, 9.0) * 0.35,
                (9.5 * scale).clamp(6.0, 9.5),
                Face::Body,
                Rgb::INK,
                &node.label,
            );
        }
        self.y = top + height + 14.0;
        true
    }

    fn code_block(&mut self, source: &str) {
        let size = 9.0;
        let line_height = 12.5;
        let padding = 9.0;
        let available = self.content_width() - padding * 2.0;
        let lines = wrap_mono(source, available, size);
        if lines.is_empty() {
            return;
        }
        let mut index = 0;
        while index < lines.len() {
            self.ensure(line_height * 2.0 + padding);
            let capacity = ((self.bottom() - self.y - padding * 2.0) / line_height)
                .floor()
                .max(1.0) as usize;
            let take = capacity.min(lines.len() - index);
            let panel_height = take as f64 * line_height + padding * 2.0;
            let top = self.y;
            self.rect(
                self.left(),
                top,
                self.content_width(),
                panel_height,
                Some(Rgb::PANEL),
                None,
            );
            let mut y = top + padding;
            for line in &lines[index..index + take] {
                self.text(self.left() + padding, y, size, Face::Mono, Rgb::INK, line);
                y += line_height;
            }
            self.y = top + panel_height + 8.0;
            index += take;
            if index < lines.len() {
                self.break_page();
            }
        }
    }

    fn note_box(&mut self, text: &str, width: f64) {
        let runs = vec![Run::plain(text).styled(Face::Italic, Rgb::MUTED)];
        let lines = wrap_words(&words_from_runs(&runs), width - 20.0);
        let height = lines.len() as f64 * 15.0 + 14.0;
        self.ensure(height);
        let top = self.y;
        self.rect(self.left(), top, width, height, Some(Rgb::PANEL), None);
        self.line(
            self.left(),
            top,
            self.left(),
            top + height,
            Rgb::ACCENT,
            2.0,
        );
        let mut y = top + 7.0;
        for line in &lines {
            self.draw_words(line, self.left() + 10.0, y, 10.5);
            y += 15.0;
        }
        self.y = top + height + 10.0;
    }

    /// Draws styled runs as wrapped body text. `line_height` is the distance
    /// between baselines; the font size is taken from the first run.
    fn paragraph_runs(&mut self, runs: &[Run], line_height: f64) {
        let size = runs.first().map(|run| run.size).unwrap_or(11.5);
        let lines = wrap_words(&words_from_runs(runs), self.content_width());
        for line in &lines {
            self.ensure(line_height);
            let top = self.y;
            self.draw_words(line, self.left(), top, size);
            self.y += line_height;
        }
    }

    fn draw_words(&mut self, words: &[Word], x: f64, top: f64, size: f64) {
        let mut cursor = x;
        for word in words {
            let width = word.width();
            if let Some(background) = word.background {
                self.rect(
                    cursor - 1.0,
                    top + 1.0,
                    width + 2.0,
                    size * 1.15,
                    Some(background),
                    None,
                );
            }
            if !word.space {
                self.text(cursor, top, word.size, word.face, word.color, &word.text);
                if word.underline {
                    let baseline = top + word.size * 0.98;
                    self.line(cursor, baseline, cursor + width, baseline, word.color, 0.6);
                }
                if word.strike {
                    let middle = top + word.size * 0.62;
                    self.line(cursor, middle, cursor + width, middle, word.color, 0.6);
                }
            }
            cursor += width;
        }
    }

    // -- Tables ------------------------------------------------------------

    fn table(&mut self, headers: &[String], alignments: &[Alignment], rows: &[Vec<String>]) {
        let columns = headers
            .len()
            .max(rows.iter().map(Vec::len).max().unwrap_or(0));
        if columns == 0 {
            return;
        }
        let size = 9.5;
        let cell_padding = 5.0;
        let natural: Vec<f64> = (0..columns)
            .map(|column| {
                let mut widest = text_width(
                    Face::Bold,
                    size,
                    headers.get(column).map(String::as_str).unwrap_or(""),
                );
                for row in rows {
                    if let Some(cell) = row.get(column) {
                        let runs = runs_from_inline(&markdown::parse_inline(cell), size, Rgb::INK);
                        widest = widest.max(
                            runs.iter()
                                .map(|run| text_width(run.face, run.size, &run.text))
                                .sum::<f64>(),
                        );
                    }
                }
                widest + cell_padding * 2.0
            })
            .collect();
        let available = self.content_width();
        let total: f64 = natural.iter().sum();
        let mut widths = natural.clone();
        if total > available {
            let scale = available / total;
            widths = natural
                .iter()
                .map(|width| (width * scale).max(34.0))
                .collect();
            let sum: f64 = widths.iter().sum();
            if sum > available {
                let scale = available / sum;
                widths = widths.iter().map(|width| width * scale).collect();
            }
        } else if total < available * 0.75 {
            let scale = available * 0.75 / total;
            widths = natural.iter().map(|width| width * scale).collect();
        }

        let line_height = 12.0;
        let header_height = line_height + cell_padding * 2.0;
        let mut index = 0;
        loop {
            // Each page starts with the header row so a table that spans a
            // page break stays readable.
            self.ensure(header_height + line_height);
            self.table_row(headers, &widths, size, cell_padding, line_height, true);
            let mut drew_row = false;
            while index < rows.len() {
                let cells: Vec<Vec<Vec<Word>>> = (0..columns)
                    .map(|column| {
                        let runs = runs_from_inline(
                            &markdown::parse_inline(
                                rows[index].get(column).map(String::as_str).unwrap_or(""),
                            ),
                            size,
                            Rgb::INK,
                        );
                        wrap_words(&words_from_runs(&runs), widths[column] - cell_padding * 2.0)
                    })
                    .collect();
                let row_height = cells.iter().map(Vec::len).max().unwrap_or(1) as f64 * line_height
                    + cell_padding * 2.0;
                let fits = self.y + row_height <= self.bottom();
                if !fits && drew_row {
                    break;
                }
                let top = self.y;
                let mut x = self.left();
                for (column, lines) in cells.iter().enumerate() {
                    self.rect(
                        x,
                        top,
                        widths[column],
                        row_height,
                        None,
                        Some((Rgb::RULE, 0.6)),
                    );
                    let mut y = top + cell_padding;
                    for line in lines {
                        let line_width: f64 = line.iter().map(Word::width).sum();
                        let align_x =
                            match alignments.get(column).copied().unwrap_or(Alignment::Left) {
                                Alignment::Left => x + cell_padding,
                                Alignment::Center => x + (widths[column] - line_width) / 2.0,
                                Alignment::Right => x + widths[column] - cell_padding - line_width,
                            };
                        self.draw_words(line, align_x, y, size);
                        y += line_height;
                    }
                    x += widths[column];
                }
                self.y = top + row_height;
                index += 1;
                drew_row = true;
                if !fits {
                    // A row taller than the page: keep it whole and continue
                    // on a fresh page rather than looping forever.
                    break;
                }
            }
            if index >= rows.len() {
                break;
            }
            self.break_page();
        }
        self.y += 8.0;
    }

    fn table_row(
        &mut self,
        headers: &[String],
        widths: &[f64],
        size: f64,
        padding: f64,
        line_height: f64,
        header: bool,
    ) {
        let cells: Vec<Vec<Vec<Word>>> = headers
            .iter()
            .enumerate()
            .map(|(column, header_text)| {
                let runs = vec![Run {
                    text: inline_plain(header_text),
                    face: Face::Bold,
                    size,
                    color: Rgb::INK,
                    underline: false,
                    strike: false,
                    background: None,
                }];
                wrap_words(
                    &words_from_runs(&runs),
                    widths.get(column).copied().unwrap_or(80.0) - padding * 2.0,
                )
            })
            .collect();
        let height =
            cells.iter().map(Vec::len).max().unwrap_or(1) as f64 * line_height + padding * 2.0;
        self.ensure(height);
        let top = self.y;
        let mut x = self.left();
        for (column, lines) in cells.iter().enumerate() {
            self.rect(
                x,
                top,
                widths.get(column).copied().unwrap_or(80.0),
                height,
                if header { Some(Rgb::PANEL) } else { None },
                Some((Rgb::RULE, 0.6)),
            );
            let mut y = top + padding;
            for line in lines {
                self.draw_words(line, x + padding, y, size);
                y += line_height;
            }
            x += widths.get(column).copied().unwrap_or(80.0);
        }
        self.y = top + height;
    }

    // -- Figures -----------------------------------------------------------

    fn figure_chart(&mut self, chart: &ChartData) {
        let mut chart = chart.clone();
        chart.normalize();
        let title = if chart.title.trim().is_empty() {
            "Untitled chart"
        } else {
            chart.title.trim()
        };
        const FIGURE_HEIGHT: f64 = 232.0;
        self.ensure(FIGURE_HEIGHT + 12.0);
        let top = self.y;
        let left = self.left();
        let width = self.content_width();
        self.text(left, top, 11.5, Face::SansBold, Rgb::INK, title);
        self.text_right(
            left + width,
            top + 2.0,
            8.5,
            Face::Body,
            Rgb::MUTED,
            chart.kind.display_name(),
        );
        let plot = Rect {
            x: left + 42.0,
            y: top + 26.0,
            width: width - 58.0,
            height: 158.0,
        };
        match chart.kind {
            ChartKind::Pie | ChartKind::Donut => {
                self.pie_chart(&chart, plot, chart.kind == ChartKind::Donut)
            }
            ChartKind::HorizontalBar => self.horizontal_bar_chart(&chart, plot),
            ChartKind::BoxPlot => self.box_chart(&chart, plot),
            _ => self.cartesian_chart(&chart, plot),
        }
        self.chart_legend(&chart, left, top + 196.0, width);
        self.y = top + FIGURE_HEIGHT;
    }

    fn cartesian_chart(&mut self, chart: &ChartData, plot: Rect) {
        let n = chart.labels.len().max(1);
        let (mut minimum, mut maximum) = (0.0f64, 0.0f64);
        for series in &chart.series {
            for value in &series.values {
                if value.is_finite() {
                    minimum = minimum.min(*value);
                    maximum = maximum.max(*value);
                }
            }
        }
        if let Some(bars) = &chart.error_bars {
            for bar in bars {
                for index in 0..n {
                    minimum = minimum.min(bar.lower_value(index));
                    maximum = maximum.max(bar.upper_value(index));
                }
            }
        }
        if maximum - minimum < 1e-9 {
            maximum = minimum + 1.0;
        }
        let mut logarithmic = chart.uses_logarithmic_y() && minimum > 0.0;
        if chart.uses_logarithmic_y() && minimum <= 0.0 {
            // Keep a usable log axis by ignoring the non-positive floor when
            // all other data is positive.
            let positive = chart
                .series
                .iter()
                .flat_map(|series| series.values.iter())
                .filter(|value| value.is_finite() && **value > 0.0)
                .fold(f64::INFINITY, |acc, value| acc.min(*value));
            if positive.is_finite() {
                minimum = positive;
                logarithmic = true;
            }
        }
        let transform = |value: f64| {
            if logarithmic {
                value.max(1e-9).log10()
            } else {
                value
            }
        };
        let (low, high) = (transform(minimum), transform(maximum));
        let high = if high - low < 1e-9 { low + 1.0 } else { high };
        let value_y =
            |value: f64| plot.top() + (high - transform(value)) / (high - low) * plot.height;
        let baseline = value_y(0.0).clamp(plot.top(), plot.top() + plot.height);
        let slot = plot.width / n as f64;
        let x_of = |index: usize| plot.x + slot * (index as f64 + 0.5);

        self.chart_grid(plot, low, high, logarithmic, |value| value_y(value));

        let series_count = chart.series.len().max(1);
        match chart.kind {
            ChartKind::Bar | ChartKind::Histogram => {
                let group = slot * 0.68;
                let bar_width = (group / series_count as f64).max(2.0);
                for (series_index, series) in chart.series.iter().enumerate() {
                    let color = series_color(chart, series_index);
                    for index in 0..n {
                        let value = series.values.get(index).copied().unwrap_or(0.0);
                        let x = plot.x
                            + slot * index as f64
                            + (slot - group) / 2.0
                            + bar_width * series_index as f64;
                        let y = value_y(value);
                        self.rect(
                            x,
                            y.min(baseline),
                            bar_width * 0.9,
                            (y - baseline).abs().max(0.5),
                            Some(color),
                            None,
                        );
                    }
                }
            }
            ChartKind::StackedBar => {
                let group = slot * 0.62;
                for index in 0..n {
                    let mut positive = 0.0;
                    let mut negative = 0.0;
                    for (series_index, series) in chart.series.iter().enumerate() {
                        let value = series.values.get(index).copied().unwrap_or(0.0);
                        let color = series_color(chart, series_index);
                        let (from, to) = if value >= 0.0 {
                            let from = positive;
                            positive += value;
                            (from, positive)
                        } else {
                            let from = negative;
                            negative += value;
                            (negative, from)
                        };
                        let top_y = value_y(to);
                        let bottom_y = value_y(from);
                        self.rect(
                            plot.x + slot * index as f64 + (slot - group) / 2.0,
                            top_y.min(bottom_y),
                            group,
                            (top_y - bottom_y).abs().max(0.5),
                            Some(color),
                            None,
                        );
                    }
                }
            }
            ChartKind::Line
            | ChartKind::SmoothLine
            | ChartKind::StepLine
            | ChartKind::Area
            | ChartKind::StackedArea
            | ChartKind::Scatter
            | ChartKind::DotPlot => {
                let mut cumulative = vec![0.0f64; n];
                for (series_index, series) in chart.series.iter().enumerate() {
                    let color = series_color(chart, series_index);
                    let mut points: Vec<(f64, f64)> = Vec::with_capacity(n);
                    for index in 0..n {
                        let value = series.values.get(index).copied().unwrap_or(0.0);
                        let plotted = match chart.kind {
                            ChartKind::StackedArea => {
                                cumulative[index] += value;
                                cumulative[index]
                            }
                            _ => value,
                        };
                        points.push((x_of(index), value_y(plotted)));
                    }
                    if matches!(chart.kind, ChartKind::Area | ChartKind::StackedArea) {
                        let mut polygon = vec![(points[0].0, baseline)];
                        polygon.extend(points.iter().copied());
                        polygon.push((points[points.len() - 1].0, baseline));
                        self.polygon(&polygon, color, Some("GS1"));
                    }
                    match chart.kind {
                        ChartKind::SmoothLine => {
                            self.polyline(&smooth_points(&points), color, 1.8);
                        }
                        ChartKind::StepLine => {
                            let mut stepped = Vec::new();
                            for pair in points.windows(2) {
                                stepped.push(pair[0]);
                                stepped.push((pair[1].0, pair[0].1));
                                stepped.push(pair[1]);
                            }
                            self.polyline(&stepped, color, 1.8);
                        }
                        ChartKind::Scatter | ChartKind::DotPlot => {
                            for (index, (x, y)) in points.iter().enumerate() {
                                let radius = if chart.kind == ChartKind::DotPlot {
                                    3.0
                                } else {
                                    2.4
                                };
                                if chart.kind == ChartKind::DotPlot {
                                    self.line(
                                        *x,
                                        plot.top(),
                                        *x,
                                        plot.top() + plot.height,
                                        Rgb::RULE,
                                        0.5,
                                    );
                                }
                                self.ellipse(*x, *y, radius, radius, Some(color), None);
                                let _ = index;
                            }
                        }
                        _ => self.polyline(&points, color, 1.8),
                    }

                    if chart.kind != ChartKind::StackedArea {
                        if let Some(bars) = &chart.error_bars {
                            if let Some(bar) = bars.iter().find(|bar| bar.series_id == series.id) {
                                for index in 0..n {
                                    let value = series.values.get(index).copied().unwrap_or(0.0);
                                    let upper = value + bar.upper_value(index);
                                    let lower = value - bar.lower_value(index);
                                    let x = x_of(index);
                                    self.line(x, value_y(lower), x, value_y(upper), color, 1.0);
                                    self.line(
                                        x - 3.0,
                                        value_y(lower),
                                        x + 3.0,
                                        value_y(lower),
                                        color,
                                        1.0,
                                    );
                                    self.line(
                                        x - 3.0,
                                        value_y(upper),
                                        x + 3.0,
                                        value_y(upper),
                                        color,
                                        1.0,
                                    );
                                }
                            }
                        }
                    }
                }
                if let Some(trend) = chart.trend_line {
                    let values = chart.trend_values(&trend);
                    if values.len() > 1 {
                        let points: Vec<(f64, f64)> = values
                            .iter()
                            .enumerate()
                            .map(|(index, value)| (x_of(index), value_y(*value)))
                            .collect();
                        for pair in points.windows(2) {
                            self.dashed_line(
                                pair[0].0,
                                pair[0].1,
                                pair[1].0,
                                pair[1].1,
                                Rgb::MUTED,
                                1.2,
                            );
                        }
                    }
                }
            }
            _ => {}
        }

        self.chart_labels(chart, plot, slot, x_of);
        if let Some(label) = chart
            .y_axis_label
            .as_deref()
            .filter(|label| !label.trim().is_empty())
        {
            self.text(
                plot.x - 8.0,
                plot.top() - 12.0,
                8.0,
                Face::Body,
                Rgb::MUTED,
                label,
            );
        }
    }

    fn chart_grid<F>(&mut self, plot: Rect, low: f64, high: f64, logarithmic: bool, value_y: F)
    where
        F: Fn(f64) -> f64,
    {
        let ticks = if logarithmic {
            let mut ticks = Vec::new();
            let mut exponent = low.floor();
            while exponent <= high.ceil() && ticks.len() < 12 {
                ticks.push(10f64.powf(exponent));
                exponent += 1.0;
            }
            ticks
        } else {
            graph::nice_ticks(low, high, 5)
        };
        for tick in ticks {
            let transformed = if logarithmic {
                tick.max(1e-9).log10()
            } else {
                tick
            };
            if transformed < low - 1e-9 || transformed > high + 1e-9 {
                continue;
            }
            let y = value_y(tick);
            self.line(plot.x, y, plot.x + plot.width, y, Rgb::RULE, 0.6);
            let label = crate::math::format_number(tick);
            self.text_right(plot.x - 5.0, y - 4.0, 7.5, Face::Body, Rgb::MUTED, &label);
        }
        self.line(
            plot.x,
            plot.top(),
            plot.x,
            plot.top() + plot.height,
            Rgb::MUTED,
            0.8,
        );
        self.line(
            plot.x,
            plot.top() + plot.height,
            plot.x + plot.width,
            plot.top() + plot.height,
            Rgb::MUTED,
            0.8,
        );
    }

    fn chart_labels<F>(&mut self, chart: &ChartData, plot: Rect, slot: f64, x_of: F)
    where
        F: Fn(usize) -> f64,
    {
        let n = chart.labels.len().max(1);
        let step = ((n as f64 / 8.0).ceil() as usize).max(1);
        for (index, label) in chart.labels.iter().enumerate() {
            if index % step != 0 {
                continue;
            }
            let text = truncate(label, 14);
            self.text_center(
                x_of(index),
                plot.top() + plot.height + 4.0,
                7.5,
                Face::Body,
                Rgb::MUTED,
                &text,
            );
        }
        let _ = (slot, n);
        if let Some(label) = chart
            .x_axis_label
            .as_deref()
            .filter(|label| !label.trim().is_empty())
        {
            self.text_center(
                plot.x + plot.width / 2.0,
                plot.top() + plot.height + 16.0,
                8.0,
                Face::Body,
                Rgb::MUTED,
                label,
            );
        }
    }

    fn horizontal_bar_chart(&mut self, chart: &ChartData, plot: Rect) {
        let n = chart.labels.len().max(1);
        let (mut minimum, mut maximum) = (0.0f64, 0.0f64);
        for series in &chart.series {
            for value in &series.values {
                if value.is_finite() {
                    minimum = minimum.min(*value);
                    maximum = maximum.max(*value);
                }
            }
        }
        if maximum - minimum < 1e-9 {
            maximum = minimum + 1.0;
        }
        let value_x = |value: f64| plot.x + (value - minimum) / (maximum - minimum) * plot.width;
        let slot = plot.height / n as f64;
        let series_count = chart.series.len().max(1);
        let bar_height = slot * 0.7 / series_count as f64;
        for (series_index, series) in chart.series.iter().enumerate() {
            let color = series_color(chart, series_index);
            for index in 0..n {
                let value = series.values.get(index).copied().unwrap_or(0.0);
                let x = value_x(value).min(value_x(0.0));
                let y = plot.top()
                    + slot * index as f64
                    + (slot - bar_height * series_count as f64) / 2.0
                    + bar_height * series_index as f64;
                self.rect(
                    x,
                    y,
                    (value_x(value) - value_x(0.0)).abs().max(0.5),
                    bar_height * 0.9,
                    Some(color),
                    None,
                );
            }
        }
        for (index, label) in chart.labels.iter().enumerate() {
            let text = truncate(label, 12);
            self.text_right(
                plot.x - 5.0,
                plot.top() + slot * index as f64 + slot / 2.0 - 4.0,
                7.5,
                Face::Body,
                Rgb::MUTED,
                &text,
            );
        }
        let ticks = graph::nice_ticks(minimum, maximum, 4);
        for tick in ticks {
            let x = value_x(tick);
            self.line(x, plot.top(), x, plot.top() + plot.height, Rgb::RULE, 0.6);
            self.text_center(
                x,
                plot.top() + plot.height + 4.0,
                7.5,
                Face::Body,
                Rgb::MUTED,
                &crate::math::format_number(tick),
            );
        }
    }

    fn pie_chart(&mut self, chart: &ChartData, plot: Rect, donut: bool) {
        let values: Vec<f64> = chart
            .series
            .first()
            .map(|series| {
                series
                    .values
                    .iter()
                    .copied()
                    .map(|value| value.max(0.0))
                    .collect()
            })
            .unwrap_or_default();
        let total: f64 = values.iter().sum();
        let radius = (plot.height / 2.0 - 6.0).min(plot.width * 0.32);
        let center_x = plot.x + radius + 4.0;
        let center_y = plot.top() + plot.height / 2.0;
        if total <= 0.0 {
            self.ellipse(
                center_x,
                center_y,
                radius,
                radius,
                Some(Rgb::PANEL),
                Some((Rgb::RULE, 1.0)),
            );
            return;
        }
        let mut angle = -std::f64::consts::FRAC_PI_2;
        for (index, value) in values.iter().enumerate() {
            let sweep = value / total * std::f64::consts::TAU;
            let color = series_color(chart, index);
            let steps = ((sweep / std::f64::consts::TAU) * 72.0).ceil().max(2.0) as usize;
            let mut points = Vec::with_capacity(steps + 2);
            for step in 0..=steps {
                let theta = angle + sweep * step as f64 / steps as f64;
                points.push((
                    center_x + radius * theta.cos(),
                    center_y + radius * theta.sin(),
                ));
            }
            if donut {
                points.push((
                    center_x + radius * 0.55 * (angle + sweep).cos(),
                    center_y + radius * 0.55 * (angle + sweep).sin(),
                ));
                for step in (0..=steps).rev() {
                    let theta = angle + sweep * step as f64 / steps as f64;
                    points.push((
                        center_x + radius * 0.55 * theta.cos(),
                        center_y + radius * 0.55 * theta.sin(),
                    ));
                }
            } else {
                points.push((center_x, center_y));
            }
            self.polygon(&points, color, None);
            angle += sweep;
            let _ = index;
        }
        if donut {
            self.ellipse(
                center_x,
                center_y,
                radius * 0.55,
                radius * 0.55,
                Some(Rgb::WHITE),
                None,
            );
        }
    }

    fn box_chart(&mut self, chart: &ChartData, plot: Rect) {
        let series_count = chart.series.len().max(1);
        let slot = plot.width / series_count as f64;
        let mut all: Vec<f64> = chart
            .series
            .iter()
            .flat_map(|series| series.values.iter().copied())
            .collect();
        all.retain(|value| value.is_finite());
        all.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
        let (minimum, maximum) = if all.is_empty() {
            (0.0, 1.0)
        } else {
            (all[0], *all.last().unwrap())
        };
        let span = if maximum - minimum < 1e-9 {
            1.0
        } else {
            maximum - minimum
        };
        let value_y = |value: f64| plot.top() + (maximum - value) / span * plot.height;
        for tick in graph::nice_ticks(minimum, maximum, 5) {
            let y = value_y(tick);
            self.line(plot.x, y, plot.x + plot.width, y, Rgb::RULE, 0.6);
            self.text_right(
                plot.x - 5.0,
                y - 4.0,
                7.5,
                Face::Body,
                Rgb::MUTED,
                &crate::math::format_number(tick),
            );
        }
        for (index, series) in chart.series.iter().enumerate() {
            let mut values: Vec<f64> = series
                .values
                .iter()
                .copied()
                .filter(|value| value.is_finite())
                .collect();
            if values.is_empty() {
                continue;
            }
            values.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
            let percentile = |p: f64| -> f64 {
                let position = (values.len() as f64 - 1.0) * p;
                let lower = position.floor() as usize;
                let upper = position.ceil() as usize;
                let weight = position - position.floor();
                values[lower] * (1.0 - weight) + values[upper.min(values.len() - 1)] * weight
            };
            let (q1, median, q3) = (percentile(0.25), percentile(0.5), percentile(0.75));
            let color = series_color(chart, index);
            let center = plot.x + slot * (index as f64 + 0.5);
            let box_width = (slot * 0.36).clamp(8.0, 40.0);
            self.line(
                center,
                value_y(values[0]),
                center,
                value_y(values[values.len() - 1]),
                Rgb::MUTED,
                1.0,
            );
            for value in [values[0], values[values.len() - 1]] {
                self.line(
                    center - box_width / 2.0,
                    value_y(value),
                    center + box_width / 2.0,
                    value_y(value),
                    Rgb::MUTED,
                    1.0,
                );
            }
            self.rect(
                center - box_width / 2.0,
                value_y(q3),
                box_width,
                (value_y(q1) - value_y(q3)).max(1.0),
                Some(color.mix(Rgb::WHITE, 0.7)),
                Some((color, 1.0)),
            );
            self.line(
                center - box_width / 2.0,
                value_y(median),
                center + box_width / 2.0,
                value_y(median),
                color,
                1.6,
            );
            self.text_center(
                center,
                plot.top() + plot.height + 4.0,
                7.5,
                Face::Body,
                Rgb::MUTED,
                &truncate(&series.name, 12),
            );
        }
    }

    fn chart_legend(&mut self, chart: &ChartData, x: f64, top: f64, width: f64) {
        if chart.series.is_empty() {
            return;
        }
        let mut cursor = x;
        let mut y = top;
        for (index, series) in chart.series.iter().enumerate() {
            let name = if series.name.trim().is_empty() {
                format!("Series {}", index + 1)
            } else {
                truncate(&series.name, 22)
            };
            let entry_width = 13.0 + text_width(Face::Body, 8.5, &name) + 14.0;
            if cursor + entry_width > x + width {
                cursor = x;
                y += 13.0;
            }
            let color = series_color(chart, index);
            self.rect(cursor, y + 1.5, 7.0, 7.0, Some(color), None);
            self.text(cursor + 11.0, y, 8.5, Face::Body, Rgb::MUTED, &name);
            cursor += entry_width;
        }
    }

    fn figure_graph(&mut self, data: &GraphData) {
        let mut data = data.clone();
        data.normalize();
        const FIGURE_HEIGHT: f64 = 262.0;
        self.ensure(FIGURE_HEIGHT + 12.0);
        let top = self.y;
        let left = self.left();
        let width = self.content_width();
        let title = if data.title.trim().is_empty() {
            "Function graph"
        } else {
            data.title.trim()
        };
        self.text(left, top, 11.5, Face::SansBold, Rgb::INK, title);
        let plot = Rect {
            x: left + 36.0,
            y: top + 24.0,
            width: width - 48.0,
            height: 176.0,
        };
        let viewport = data.viewport.normalized();
        let x_span = viewport.x_span().max(1e-9);
        let y_span = viewport.y_span().max(1e-9);
        let px = |x: f64| plot.x + (x - viewport.x_min) / x_span * plot.width;
        let py = |y: f64| plot.top() + (viewport.y_max - y) / y_span * plot.height;

        if data.shows_grid {
            for tick in graph::nice_ticks(viewport.x_min, viewport.x_max, 6) {
                let x = px(tick);
                self.line(x, plot.top(), x, plot.top() + plot.height, Rgb::RULE, 0.6);
                self.text_center(
                    x,
                    plot.top() + plot.height + 3.0,
                    7.0,
                    Face::Body,
                    Rgb::MUTED,
                    &crate::math::format_number(tick),
                );
            }
            for tick in graph::nice_ticks(viewport.y_min, viewport.y_max, 5) {
                let y = py(tick);
                self.line(plot.x, y, plot.x + plot.width, y, Rgb::RULE, 0.6);
                self.text_right(
                    plot.x - 5.0,
                    y - 4.0,
                    7.0,
                    Face::Body,
                    Rgb::MUTED,
                    &crate::math::format_number(tick),
                );
            }
        }
        if data.shows_axes {
            if viewport.y_min <= 0.0 && viewport.y_max >= 0.0 {
                self.line(
                    plot.x,
                    py(0.0),
                    plot.x + plot.width,
                    py(0.0),
                    Rgb::MUTED,
                    1.0,
                );
            }
            if viewport.x_min <= 0.0 && viewport.x_max >= 0.0 {
                self.line(
                    px(0.0),
                    plot.top(),
                    px(0.0),
                    plot.top() + plot.height,
                    Rgb::MUTED,
                    1.0,
                );
            }
        }

        let parameters = data.parameter_values();
        let clip = |point: Vec2| -> Option<(f64, f64)> {
            if !point.x.is_finite() || !point.y.is_finite() {
                return None;
            }
            if point.x < viewport.x_min - x_span || point.x > viewport.x_max + x_span {
                return None;
            }
            if point.y < viewport.y_min - y_span || point.y > viewport.y_max + y_span {
                return None;
            }
            Some((px(point.x), py(point.y)))
        };
        for (index, function) in data.functions.iter().enumerate() {
            if !function.is_visible {
                continue;
            }
            let color = Rgb::hex(&function.color_hex);
            for segment in graph::sample_function(
                &function.expression,
                &parameters,
                viewport.x_min,
                viewport.x_max,
                520,
            ) {
                let points: Vec<(f64, f64)> =
                    segment.iter().filter_map(|point| clip(*point)).collect();
                self.polyline(&points, color, 1.6);
            }
            if function.shows_derivative {
                for segment in graph::sample_derivative(
                    &function.expression,
                    &parameters,
                    viewport.x_min,
                    viewport.x_max,
                    400,
                ) {
                    let points: Vec<(f64, f64)> =
                        segment.iter().filter_map(|point| clip(*point)).collect();
                    for pair in points.windows(2) {
                        self.dashed_line(
                            pair[0].0,
                            pair[0].1,
                            pair[1].0,
                            pair[1].1,
                            color.mix(Rgb::WHITE, 0.35),
                            1.1,
                        );
                    }
                }
            }
            let _ = index;
        }
        for relation in data.implicit_relations.iter().flatten() {
            if !relation.is_visible {
                continue;
            }
            let color = Rgb::hex(&relation.color_hex);
            for segment in graph::implicit_segments(&relation.equation, &parameters, viewport, 80) {
                if let (Some(a), Some(b)) = (clip(segment[0]), clip(segment[1])) {
                    self.line(a.0, a.1, b.0, b.1, color, 1.4);
                }
            }
        }
        for curve in data.parametric_curves.iter().flatten() {
            if !curve.is_visible {
                continue;
            }
            let color = Rgb::hex(&curve.color_hex);
            for segment in graph::sample_parametric(
                &curve.x_expression,
                &curve.y_expression,
                &parameters,
                curve.t_min,
                curve.t_max,
                400,
            ) {
                let points: Vec<(f64, f64)> =
                    segment.iter().filter_map(|point| clip(*point)).collect();
                self.polyline(&points, color, 1.5);
            }
        }
        for curve in data.polar_curves.iter().flatten() {
            if !curve.is_visible {
                continue;
            }
            let color = Rgb::hex(&curve.color_hex);
            for segment in graph::sample_polar(
                &curve.expression,
                &parameters,
                curve.theta_min,
                curve.theta_max,
                400,
            ) {
                let points: Vec<(f64, f64)> =
                    segment.iter().filter_map(|point| clip(*point)).collect();
                self.polyline(&points, color, 1.5);
            }
        }
        if data.shows_key_points {
            for point in graph::key_points(&data) {
                if let Some((x, y)) = clip(point.point) {
                    self.ellipse(x, y, 2.2, 2.2, Some(Rgb::ACCENT), None);
                }
            }
        }
        for annotation in data.annotations.iter().flatten() {
            if let Some((x, y)) = clip(Vec2::new(annotation.x, annotation.y)) {
                self.ellipse(x, y, 2.0, 2.0, Some(Rgb::hex(&annotation.color_hex)), None);
                if !annotation.text.trim().is_empty() {
                    self.text(
                        x + 4.0,
                        y - 9.0,
                        8.0,
                        Face::Body,
                        Rgb::hex(&annotation.color_hex),
                        annotation.text.trim(),
                    );
                }
            }
        }

        // Legend: function labels and equations, in reading order.
        let legend_items: Vec<(String, Rgb)> = data
            .functions
            .iter()
            .filter(|function| function.is_visible)
            .map(|function| {
                (
                    format!("{}(x) = {}", function.display_label(), function.expression),
                    Rgb::hex(&function.color_hex),
                )
            })
            .chain(
                data.implicit_relations
                    .iter()
                    .flatten()
                    .filter(|r| r.is_visible)
                    .map(|r| (r.equation.clone(), Rgb::hex(&r.color_hex))),
            )
            .chain(
                data.parametric_curves
                    .iter()
                    .flatten()
                    .filter(|c| c.is_visible)
                    .map(|c| {
                        (
                            format!("{}: ({}, {})", c.label, c.x_expression, c.y_expression),
                            Rgb::hex(&c.color_hex),
                        )
                    }),
            )
            .chain(
                data.polar_curves
                    .iter()
                    .flatten()
                    .filter(|c| c.is_visible)
                    .map(|c| {
                        (
                            format!("{} = {}", c.label, c.expression),
                            Rgb::hex(&c.color_hex),
                        )
                    }),
            )
            .collect();
        let mut cursor = left;
        let mut y = top + 210.0;
        let mut lines = 0;
        for (text, color) in legend_items {
            let text = truncate(&text, 46);
            let entry = 13.0 + text_width(Face::Body, 8.0, &text) + 12.0;
            if cursor + entry > left + width {
                cursor = left;
                y += 12.0;
                lines += 1;
                if lines >= 3 {
                    break;
                }
            }
            self.rect(cursor, y + 1.5, 7.0, 7.0, Some(color), None);
            self.text(cursor + 11.0, y, 8.0, Face::Body, Rgb::MUTED, &text);
            cursor += entry;
        }
        self.y = top + FIGURE_HEIGHT;
    }

    fn figure_drawing(&mut self, drawing: &DrawingData) {
        let (bx, by, width, height) = drawing.bounds();
        if width < 0.5 && height < 0.5 {
            return;
        }
        let scale = (self.content_width() / width.max(8.0))
            .min(300.0 / height.max(8.0))
            .min(1.6);
        let paint_height = (height * scale).max(4.0);
        self.ensure(paint_height + 12.0);
        let top = self.y;
        let left = self.left();
        let map = |point: Vec2| (left + (point.x - bx) * scale, top + (point.y - by) * scale);
        let color = Rgb::hex(&drawing.color_hex);
        let line_width = (drawing.line_width * scale).clamp(0.5, 8.0);
        match drawing.tool {
            DrawingTool::Pen | DrawingTool::Highlighter => {
                let points: Vec<(f64, f64)> =
                    drawing.points.iter().map(|point| map(*point)).collect();
                let highlight = drawing.tool == DrawingTool::Highlighter;
                let width = if highlight {
                    line_width * 3.5
                } else {
                    line_width
                };
                self.polyline_alpha(&points, color, width, if highlight { "GS2" } else { "GS1" });
            }
            DrawingTool::Line | DrawingTool::Arrow => {
                let start = map(drawing.start);
                let end = map(drawing.end);
                self.line(start.0, start.1, end.0, end.1, color, line_width);
                if drawing.tool == DrawingTool::Arrow {
                    let angle = (end.1 - start.1).atan2(end.0 - start.0);
                    let head = (line_width * 4.0).max(7.0);
                    for offset in [angle + 2.6, angle - 2.6] {
                        self.line(
                            end.0,
                            end.1,
                            end.0 + head * offset.cos(),
                            end.1 + head * offset.sin(),
                            color,
                            line_width,
                        );
                    }
                }
            }
            DrawingTool::Rectangle => {
                let start = map(drawing.start);
                let end = map(drawing.end);
                let x = start.0.min(end.0);
                let y = start.1.min(end.1);
                let fill = if drawing.filled {
                    Some(color.mix(Rgb::WHITE, 0.6))
                } else {
                    None
                };
                self.rect(
                    x,
                    y,
                    (start.0 - end.0).abs(),
                    (start.1 - end.1).abs(),
                    fill,
                    Some((color, line_width)),
                );
            }
            DrawingTool::Ellipse => {
                let start = map(drawing.start);
                let end = map(drawing.end);
                let fill = if drawing.filled {
                    Some(color.mix(Rgb::WHITE, 0.6))
                } else {
                    None
                };
                self.ellipse(
                    (start.0 + end.0) / 2.0,
                    (start.1 + end.1) / 2.0,
                    (start.0 - end.0).abs() / 2.0,
                    (start.1 - end.1).abs() / 2.0,
                    fill,
                    Some((color, line_width)),
                );
            }
            DrawingTool::Diamond => {
                let start = map(drawing.start);
                let end = map(drawing.end);
                let cx = (start.0 + end.0) / 2.0;
                let cy = (start.1 + end.1) / 2.0;
                let points = [
                    (cx, start.1.min(end.1)),
                    (start.0.max(end.0), cy),
                    (cx, start.1.max(end.1)),
                    (start.0.min(end.0), cy),
                ];
                if drawing.filled {
                    self.polygon(&points, color.mix(Rgb::WHITE, 0.6), None);
                }
                for index in 0..4 {
                    let a = points[index];
                    let b = points[(index + 1) % 4];
                    self.line(a.0, a.1, b.0, b.1, color, line_width);
                }
            }
        }
        self.y = top + paint_height + 10.0;
    }

    fn figure_text_box(&mut self, text: &str, font_size: f64) {
        if text.trim().is_empty() {
            return;
        }
        let size = (font_size * 0.85).clamp(8.0, 16.0);
        let runs = vec![Run {
            text: text.into(),
            face: Face::Body,
            size,
            color: Rgb::INK,
            underline: false,
            strike: false,
            background: None,
        }];
        let lines = wrap_words(&words_from_runs(&runs), self.content_width() - 30.0);
        let line_height = size * 1.45;
        let height = lines.len() as f64 * line_height + 16.0;
        self.ensure(height.min(300.0));
        let top = self.y;
        self.rect(
            self.left(),
            top,
            self.content_width(),
            height,
            Some(Rgb::PANEL),
            None,
        );
        self.line(
            self.left(),
            top,
            self.left(),
            top + height,
            Rgb::ACCENT,
            2.5,
        );
        let mut y = top + 8.0;
        for line in &lines {
            self.draw_words(line, self.left() + 14.0, y, size);
            y += line_height;
        }
        self.y = top + height + 10.0;
    }

    fn figure_image(&mut self, name: &str, alt: &str) {
        let image = self.images.get(name).filter(|image| image.is_valid());
        let max_width = self.content_width().min(400.0);
        let (paint_width, paint_height) = match image {
            Some(image) => {
                let aspect = image.width as f64 / image.height.max(1) as f64;
                let mut width = max_width;
                let mut height = width / aspect.max(0.01);
                if height > 340.0 {
                    height = 340.0;
                    width = height * aspect;
                }
                (width, height)
            }
            None => (max_width, 150.0),
        };
        self.ensure(paint_height + 26.0);
        let top = self.y;
        let left = self.left();
        if image.is_some() {
            if let Some(resource) = self.image_resource(name) {
                let _ = write!(
                    self.content,
                    "q {} 0 0 {} {} {} cm /{} Do Q\n",
                    num(paint_width),
                    num(paint_height),
                    num(left),
                    num(self.height - top - paint_height),
                    resource
                );
            }
        } else {
            self.rect(
                left,
                top,
                paint_width,
                paint_height,
                Some(Rgb::PANEL),
                Some((Rgb::RULE, 0.8)),
            );
            let label = if alt.trim().is_empty() { name } else { alt };
            self.text_center(
                left + paint_width / 2.0,
                top + paint_height / 2.0 - 5.0,
                9.0,
                Face::Body,
                Rgb::MUTED,
                &format!("Image: {label}"),
            );
        }
        let caption = if alt.trim().is_empty() { name } else { alt };
        if !caption.trim().is_empty() {
            self.text_center(
                left + paint_width / 2.0,
                top + paint_height + 4.0,
                8.5,
                Face::Body,
                Rgb::MUTED,
                caption,
            );
        }
        self.y = top + paint_height + 44.0;
    }

    fn image_resource(&self, name: &str) -> Option<String> {
        self.images
            .keys()
            .position(|key| key == name)
            .map(|index| format!("Im{}", index + 1))
    }
}

#[derive(Clone, Copy)]
struct Rect {
    x: f64,
    y: f64,
    width: f64,
    height: f64,
}

impl Rect {
    fn top(&self) -> f64 {
        self.y
    }
}

fn series_color(chart: &ChartData, index: usize) -> Rgb {
    chart
        .series
        .get(index)
        .map(|series| Rgb::hex(&series.color_hex))
        .unwrap_or_else(|| Rgb::hex(ChartData::PALETTE[index % ChartData::PALETTE.len()]))
}

fn truncate(text: &str, limit: usize) -> String {
    let mut output: String = text.chars().take(limit).collect();
    if text.chars().count() > limit {
        output.push('…');
    }
    output
}

fn smooth_points(points: &[(f64, f64)]) -> Vec<(f64, f64)> {
    if points.len() < 3 {
        return points.to_vec();
    }
    let mut output = Vec::with_capacity(points.len() * 8);
    for index in 0..points.len() - 1 {
        let p0 = points[index.saturating_sub(1)];
        let p1 = points[index];
        let p2 = points[index + 1];
        let p3 = points[(index + 2).min(points.len() - 1)];
        for step in 0..8 {
            let t = step as f64 / 8.0;
            let t2 = t * t;
            let t3 = t2 * t;
            let x = 0.5
                * ((2.0 * p1.0)
                    + (-p0.0 + p2.0) * t
                    + (2.0 * p0.0 - 5.0 * p1.0 + 4.0 * p2.0 - p3.0) * t2
                    + (-p0.0 + 3.0 * p1.0 - 3.0 * p2.0 + p3.0) * t3);
            let y = 0.5
                * ((2.0 * p1.1)
                    + (-p0.1 + p2.1) * t
                    + (2.0 * p0.1 - 5.0 * p1.1 + 4.0 * p2.1 - p3.1) * t2
                    + (-p0.1 + 3.0 * p1.1 - 3.0 * p2.1 + p3.1) * t3);
            output.push((x, y));
        }
    }
    output.push(*points.last().unwrap());
    output
}

fn wrap_mono(source: &str, width: f64, size: f64) -> Vec<String> {
    let characters = (width / (0.6 * size)).floor().max(8.0) as usize;
    let mut lines = Vec::new();
    for line in source.replace('\t', "    ").lines() {
        if line.is_empty() {
            lines.push(String::new());
            continue;
        }
        let chars: Vec<char> = line.chars().collect();
        let mut start = 0;
        while start < chars.len() {
            let end = (start + characters).min(chars.len());
            lines.push(chars[start..end].iter().collect());
            start = end;
        }
    }
    if lines.is_empty() {
        lines.push(String::new());
    }
    lines
}

/// Strips tags from a raw HTML block so it can be shown as text.
fn plain_html(source: &str) -> String {
    let sanitized = crate::export::sanitize_html(source);
    let mut output = String::new();
    let mut in_tag = false;
    for character in sanitized.chars() {
        match character {
            '<' => in_tag = true,
            '>' => {
                in_tag = false;
                output.push(' ');
            }
            other if !in_tag => output.push(other),
            _ => {}
        }
    }
    output
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&amp;", "&")
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

fn inline_plain(source: &str) -> String {
    let tokens = markdown::parse_inline(source);
    markdown::plain_inline(&tokens)
}

/// Turns a small, common subset of LaTeX into readable linear text for PDF
/// pages. The app's native page shows typeset mathematics; a printed export
/// cannot share that layout, so fractions, roots, sub/superscripts and common
/// symbols are written in an unambiguous plain form instead of raw TeX.
fn math_text(source: &str) -> String {
    let characters: Vec<char> = source.chars().collect();
    let (text, _) = math_range(&characters, 0, None);
    let mut output = String::new();
    let mut last_space = false;
    for character in text.chars() {
        if character.is_whitespace() {
            if !last_space && !output.is_empty() {
                output.push(' ');
            }
            last_space = true;
        } else {
            output.push(character);
            last_space = false;
        }
    }
    output.trim().to_string()
}

fn math_range(characters: &[char], mut index: usize, stop: Option<char>) -> (String, usize) {
    let mut output = String::new();
    while index < characters.len() {
        let character = characters[index];
        if Some(character) == stop {
            return (output, index + 1);
        }
        match character {
            '\\' => {
                let start = index + 1;
                let mut end = start;
                while end < characters.len() && characters[end].is_ascii_alphabetic() {
                    end += 1;
                }
                let name: String = characters[start..end].iter().collect();
                index = end;
                if name.is_empty() {
                    if index < characters.len() {
                        output.push(characters[index]);
                        index += 1;
                    }
                    continue;
                }
                index = append_math_command(&name, characters, index, &mut output);
            }
            '^' | '_' => {
                index += 1;
                if index < characters.len() && characters[index] == '{' {
                    let (inner, next) = math_range(characters, index + 1, Some('}'));
                    output.push(character);
                    output.push('(');
                    output.push_str(&inner);
                    output.push(')');
                    index = next;
                } else {
                    output.push(character);
                }
            }
            '{' => {
                let (inner, next) = math_range(characters, index + 1, Some('}'));
                output.push_str(&inner);
                index = next;
            }
            '}' => index += 1,
            '&' => {
                output.push(' ');
                index += 1;
            }
            '\n' => {
                output.push(' ');
                index += 1;
            }
            other => {
                output.push(other);
                index += 1;
            }
        }
    }
    (output, index)
}

fn append_math_command(
    name: &str,
    characters: &[char],
    index: usize,
    output: &mut String,
) -> usize {
    match name {
        "frac" => {
            let (numerator, next) = math_group(characters, index);
            let (denominator, next) = math_group(characters, next);
            output.push('(');
            output.push_str(&numerator);
            output.push_str(")/(");
            output.push_str(&denominator);
            output.push(')');
            next
        }
        "sqrt" => {
            let (inner, next) = math_group(characters, index);
            output.push_str("sqrt(");
            output.push_str(&inner);
            output.push(')');
            next
        }
        "text" | "mathrm" | "mathbf" | "mathit" | "operatorname" => {
            let (inner, next) = math_group(characters, index);
            output.push_str(&inner);
            next
        }
        "left" | "right" => {
            // Drop the delimiter itself; the following character is handled
            // normally, except for invisible delimiters.
            if index < characters.len() && characters[index] == '.' {
                index + 1
            } else {
                index
            }
        }
        "quad" | "qquad" | "," | ";" | "!" => {
            output.push(' ');
            index
        }
        "int" => {
            output.push_str("integral");
            index
        }
        "iint" => {
            output.push_str("double integral");
            index
        }
        "sum" => {
            output.push_str("sum");
            index
        }
        "prod" => {
            output.push_str("prod");
            index
        }
        "infty" => {
            output.push_str("inf");
            index
        }
        "partial" => {
            output.push('d');
            index
        }
        "cdot" => {
            output.push('\u{00b7}');
            index
        }
        "times" => {
            output.push('\u{00d7}');
            index
        }
        "div" => {
            output.push('\u{00f7}');
            index
        }
        "pm" => {
            output.push('\u{00b1}');
            index
        }
        "le" | "leq" => {
            output.push_str("<=");
            index
        }
        "ge" | "geq" => {
            output.push_str(">=");
            index
        }
        "ne" | "neq" => {
            output.push_str("!=");
            index
        }
        "approx" => {
            output.push_str("~=");
            index
        }
        "to" | "rightarrow" => {
            output.push_str("->");
            index
        }
        "alpha" => greek(output, "alpha", index),
        "beta" => greek(output, "beta", index),
        "gamma" => greek(output, "gamma", index),
        "delta" => greek(output, "delta", index),
        "epsilon" => greek(output, "epsilon", index),
        "theta" => greek(output, "theta", index),
        "lambda" => greek(output, "lambda", index),
        "mu" => greek(output, "mu", index),
        "pi" => greek(output, "pi", index),
        "rho" => greek(output, "rho", index),
        "sigma" => greek(output, "sigma", index),
        "tau" => greek(output, "tau", index),
        "phi" => greek(output, "phi", index),
        "omega" => greek(output, "omega", index),
        "Delta" => greek(output, "Delta", index),
        "Omega" => greek(output, "Omega", index),
        "begin" | "end" => math_group(characters, index).1,
        other => {
            output.push_str(other);
            index
        }
    }
}

fn greek(output: &mut String, name: &str, index: usize) -> usize {
    output.push_str(name);
    index
}

fn math_group(characters: &[char], index: usize) -> (String, usize) {
    let mut cursor = index;
    while cursor < characters.len() && characters[cursor].is_whitespace() {
        cursor += 1;
    }
    if cursor < characters.len() && characters[cursor] == '{' {
        let (inner, next) = math_range(characters, cursor + 1, Some('}'));
        return (inner, next);
    }
    if cursor < characters.len() && characters[cursor] != '}' {
        return (characters[cursor].to_string(), cursor + 1);
    }
    (String::new(), cursor)
}

// ---------------------------------------------------------------------------
// PDF object assembly
// ---------------------------------------------------------------------------

struct Writer {
    objects: Vec<Vec<u8>>,
}

impl Writer {
    fn new() -> Self {
        Self {
            objects: Vec::new(),
        }
    }

    fn add(&mut self, body: Vec<u8>) -> usize {
        self.objects.push(body);
        self.objects.len()
    }

    fn reserve(&mut self) -> usize {
        self.add(Vec::new())
    }

    fn put(&mut self, id: usize, body: Vec<u8>) {
        self.objects[id - 1] = body;
    }

    fn finish(self, root: usize) -> Vec<u8> {
        let mut output = b"%PDF-1.7\n% Inkdown PDF export\n".to_vec();
        let mut offsets = vec![0usize; self.objects.len() + 1];
        for (index, object) in self.objects.iter().enumerate() {
            offsets[index + 1] = output.len();
            output.extend_from_slice(format!("{} 0 obj\n", index + 1).as_bytes());
            output.extend_from_slice(object);
            output.extend_from_slice(b"\nendobj\n");
        }
        let xref = output.len();
        output.extend_from_slice(
            format!("xref\n0 {}\n0000000000 65535 f \n", self.objects.len() + 1).as_bytes(),
        );
        for offset in &offsets[1..] {
            output.extend_from_slice(format!("{offset:010} 00000 n \n").as_bytes());
        }
        output.extend_from_slice(
            format!(
                "trailer\n<< /Size {} /Root {} 0 R >>\nstartxref\n{xref}\n%%EOF\n",
                self.objects.len() + 1,
                root
            )
            .as_bytes(),
        );
        output
    }
}

fn compress(data: &[u8]) -> Vec<u8> {
    use flate2::write::ZlibEncoder;
    use flate2::Compression;
    use std::io::Write;
    let mut encoder = ZlibEncoder::new(Vec::new(), Compression::default());
    if encoder.write_all(data).is_err() {
        return data.to_vec();
    }
    encoder.finish().unwrap_or_else(|_| data.to_vec())
}

fn assemble(
    width: f64,
    height: f64,
    pages: &[String],
    images: &PdfImages,
    _title: &str,
) -> Vec<u8> {
    let mut writer = Writer::new();
    let catalog = writer.reserve();
    let page_tree = writer.reserve();
    let fonts: Vec<usize> = [
        Face::Body,
        Face::Bold,
        Face::Italic,
        Face::SansBold,
        Face::Mono,
    ]
    .iter()
    .map(|face| {
        writer.add(
            format!(
                "<< /Type /Font /Subtype /Type1 /BaseFont /{} /Encoding /WinAnsiEncoding >>",
                face.base_font()
            )
            .into_bytes(),
        )
    })
    .collect();
    let graphics =
        writer.add(b"<< /GS1 << /ca 0.30 /CA 0.30 >> /GS2 << /ca 0.45 /CA 0.45 >> >>".to_vec());

    let mut image_ids: Vec<(String, usize)> = Vec::new();
    for (name, image) in images.iter().filter(|(_, image)| image.is_valid()) {
        let payload = compress(&image.rgb);
        let mut body = format!(
            "<< /Type /XObject /Subtype /Image /Width {} /Height {} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode /Length {} >>\nstream\n",
            image.width,
            image.height,
            payload.len()
        )
        .into_bytes();
        body.extend_from_slice(&payload);
        body.extend_from_slice(b"\nendstream");
        let id = writer.add(body);
        image_ids.push((name.clone(), id));
    }

    let mut page_ids = Vec::new();
    let mut xobjects = String::new();
    for (index, (_, id)) in image_ids.iter().enumerate() {
        let _ = write!(xobjects, "/Im{} {} 0 R ", index + 1, id);
    }
    for page in pages {
        let content = writer.add_stream(page.as_bytes());
        let mut resources = String::new();
        let _ = write!(resources, "/Font << ");
        for (index, face) in [
            Face::Body,
            Face::Bold,
            Face::Italic,
            Face::SansBold,
            Face::Mono,
        ]
        .iter()
        .enumerate()
        {
            let _ = write!(resources, "/{} {} 0 R ", face.resource(), fonts[index]);
        }
        let _ = write!(resources, ">> /ExtGState << /GS1 {graphics} 0 R >> ");
        if !xobjects.is_empty() {
            let _ = write!(resources, "/XObject << {xobjects}>>");
        }
        let page_id = writer.add(
            format!(
                "<< /Type /Page /Parent {page_tree} 0 R /MediaBox [0 0 {} {}] /Resources << {resources}>> /Contents {content} 0 R >>",
                num(width),
                num(height)
            )
            .into_bytes(),
        );
        page_ids.push(page_id);
    }

    let kids: String = page_ids.iter().map(|id| format!("{id} 0 R ")).collect();
    writer.put(
        page_tree,
        format!(
            "<< /Type /Pages /Kids [{}] /Count {} >>",
            kids.trim(),
            page_ids.len()
        )
        .into_bytes(),
    );
    writer.put(
        catalog,
        format!("<< /Type /Catalog /Pages {page_tree} 0 R >>").into_bytes(),
    );
    writer.finish(catalog)
}

impl Writer {
    fn add_stream(&mut self, data: &[u8]) -> usize {
        let mut body = format!("<< /Length {} >>\nstream\n", data.len()).into_bytes();
        body.extend_from_slice(data);
        body.extend_from_slice(b"\nendstream");
        self.add(body)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::{CanvasItem, ChartSeries, ImageData, ItemKind, ParagraphData};
    use uuid::Uuid;

    fn document() -> CanvasDocument {
        CanvasDocument {
            id: Uuid::new_v4(),
            title: "PDF export".into(),
            ..Default::default()
        }
    }

    fn with_paragraph(markdown: &str) -> CanvasDocument {
        let mut document = document();
        document.items.push(CanvasItem {
            id: Uuid::new_v4(),
            x: 0.0,
            y: 0.0,
            width: 600.0,
            height: 100.0,
            kind: ItemKind::paragraph(ParagraphData::new(markdown)),
            anchor: None,
            group_id: None,
            locked: None,
            layer: None,
        });
        document
    }

    fn text(bytes: &[u8]) -> String {
        String::from_utf8_lossy(bytes).into_owned()
    }

    fn page_count(bytes: &[u8]) -> usize {
        text(bytes).matches("/Type /Page /Parent").count()
    }

    #[test]
    fn malformed_colours_fall_back_without_panicking() {
        assert_eq!(
            Rgb::hex("#2f6b4f"),
            Rgb {
                r: 0x2f,
                g: 0x6b,
                b: 0x4f
            }
        );
        assert_eq!(Rgb::hex("aαβc"), Rgb::INK);
        assert_eq!(Rgb::hex("ααα"), Rgb::INK);
        assert_eq!(Rgb::hex("nope"), Rgb::INK);
    }

    #[test]
    fn produces_a_complete_pdf_document() {
        let bytes = document_with_images(
            &with_paragraph("# Heading\n\nBody text."),
            &PdfImages::new(),
        );
        let content = text(&bytes);
        assert!(content.starts_with("%PDF-1.7"));
        assert!(content.contains("/Type /Catalog"));
        assert!(content.contains("/Type /Pages"));
        assert!(content.contains("/Type /Page /Parent"));
        assert!(content.contains("xref"));
        assert!(content.trim_end().ends_with("%%EOF"));
        assert_eq!(page_count(&bytes), 1);
    }

    #[test]
    fn xref_offsets_point_at_their_objects() {
        let bytes = document_with_images(
            &with_paragraph(
                "# Heading\n\nText with a table.\n\n| A | B |\n| --- | --- |\n| 1 | 2 |",
            ),
            &PdfImages::new(),
        );
        let content = String::from_utf8_lossy(&bytes);
        let start = content.rfind("startxref").expect("startxref");
        let offset: usize = content[start + "startxref".len()..]
            .lines()
            .nth(1)
            .expect("offset line")
            .trim()
            .parse()
            .expect("numeric offset");
        assert!(content[offset..].starts_with("xref"));
        let mut lines = content[offset..].lines();
        assert_eq!(lines.next(), Some("xref"));
        let count: usize = lines
            .next()
            .and_then(|header| header.split_whitespace().nth(1))
            .and_then(|count| count.parse().ok())
            .expect("xref count");
        assert!(lines.next().unwrap_or_default().ends_with("65535 f "));
        for id in 1..count {
            let entry = lines.next().expect("xref entry");
            let object_offset: usize = entry[..10].parse().expect("object offset");
            assert!(
                content[object_offset..].starts_with(&format!("{id} 0 obj")),
                "xref entry {id} points at the wrong object"
            );
        }
    }

    #[test]
    fn long_notes_paginate() {
        let mut markdown = String::new();
        for index in 0..120 {
            markdown.push_str(&format!("Paragraph {index} with enough words to wrap onto more than one line in the export column.\n\n"));
        }
        let bytes = document_with_images(&with_paragraph(&markdown), &PdfImages::new());
        assert!(page_count(&bytes) >= 2, "expected multiple pages");
        let content = text(&bytes);
        assert!(content.contains(" / "), "pages carry a footer count");
    }

    #[test]
    fn uses_print_page_sizes_and_margins() {
        let mut document = document();
        document.page_size = Some(CanvasPageSize::Letter);
        let content = text(&document_with_images(&document, &PdfImages::new()));
        assert!(content.contains("/MediaBox [0 0 612 792]"));
    }

    #[test]
    fn escapes_text_and_keeps_heading_hashes() {
        let content = text(&document_with_images(
            &with_paragraph("### C# basics (and \\\\)"),
            &PdfImages::new(),
        ));
        assert!(content.contains("(C#) Tj"));
        assert!(content.contains("(basics) Tj"));
        assert!(content.contains("(\\(and) Tj"), "parentheses are escaped");
        assert_eq!(
            String::from_utf8(pdf_literal("(and \\)")).unwrap(),
            "(\\(and \\\\\\))"
        );
    }

    #[test]
    fn charts_and_ink_are_drawn_as_vectors() {
        let mut document = document();
        let mut chart = ChartData::starter(ChartKind::Bar);
        chart.title = "Revenue".into();
        chart.labels = vec!["Q1".into(), "Q2".into(), "Q3".into()];
        chart.series = vec![ChartSeries::new("Sales", vec![3.0, 7.0, 5.0], "#2F6B4F")];
        document.items.push(CanvasItem {
            id: Uuid::new_v4(),
            x: 0.0,
            y: 200.0,
            width: 500.0,
            height: 250.0,
            kind: ItemKind::chart(chart),
            anchor: None,
            group_id: None,
            locked: None,
            layer: None,
        });
        document.items.push(CanvasItem::drawing(DrawingData {
            tool: DrawingTool::Pen,
            points: vec![
                Vec2::new(100.0, 300.0),
                Vec2::new(140.0, 320.0),
                Vec2::new(180.0, 300.0),
            ],
            color_hex: "#A3543F".into(),
            ..Default::default()
        }));
        let bytes = document_with_images(&document, &PdfImages::new());
        let content = text(&bytes);
        assert!(content.contains("(Revenue) Tj"));
        assert!(content.contains(" re "), "bars are rectangles");
        assert!(content.contains(" l "), "ink is stroked as a polyline");
        assert!(!content.contains("/Subtype /Image"));
    }

    #[test]
    fn raster_images_embed_as_image_xobjects() {
        let mut document = document();
        document.items.push(CanvasItem {
            id: Uuid::new_v4(),
            x: 0.0,
            y: 0.0,
            width: 200.0,
            height: 100.0,
            kind: ItemKind::image(ImageData {
                file_name: "photo.png".into(),
                alt_text: "Photo".into(),
            }),
            anchor: None,
            group_id: None,
            locked: None,
            layer: None,
        });
        let mut images = PdfImages::new();
        images.insert(
            "photo.png".into(),
            PdfImage {
                width: 2,
                height: 2,
                rgb: vec![255, 0, 0, 0, 255, 0, 0, 0, 255, 255, 255, 255],
            },
        );
        let content = text(&document_with_images(&document, &images));
        assert!(content.contains("/Subtype /Image"));
        assert!(content.contains("/Width 2"));
        assert!(content.contains("/Im1 Do"));
        assert!(content.contains("/Filter /FlateDecode"));
    }

    #[test]
    fn wiki_image_embeds_use_the_image_xobject() {
        let document = with_paragraph("![[photo.png]]");
        let mut images = PdfImages::new();
        images.insert(
            "photo.png".into(),
            PdfImage {
                width: 1,
                height: 1,
                rgb: vec![10, 20, 30],
            },
        );
        let content = text(&document_with_images(&document, &images));
        assert!(content.contains("/Im1 Do"));
        assert!(!content.contains("Attachment:"));
    }

    #[test]
    fn missing_images_render_a_placeholder() {
        let mut document = document();
        document.items.push(CanvasItem {
            id: Uuid::new_v4(),
            x: 0.0,
            y: 0.0,
            width: 200.0,
            height: 100.0,
            kind: ItemKind::image(ImageData {
                file_name: "missing.png".into(),
                alt_text: String::new(),
            }),
            anchor: None,
            group_id: None,
            locked: None,
            layer: None,
        });
        let content = text(&document_with_images(&document, &PdfImages::new()));
        assert!(content.contains("Image: missing.png"));
        assert!(!content.contains("/Subtype /Image"));
    }

    #[test]
    fn empty_notes_still_produce_one_page() {
        let bytes = document_with_images(&document(), &PdfImages::new());
        assert_eq!(page_count(&bytes), 1);
        assert!(text(&bytes).contains("(empty.) Tj"));
    }

    #[test]
    fn image_names_strip_paths_and_sizes() {
        assert_eq!(image_name("images/photo.png"), "photo.png");
        assert_eq!(
            image_name("![[attachments/drawing one.png|320]]"),
            "drawing one.png"
        );
        assert_eq!(image_name("![alt](images/map.png)"), "map.png");
    }

    #[test]
    fn unicode_falls_back_to_readable_ascii() {
        assert_eq!(encode_winansi("π ≤ 3"), b"pi <= 3".to_vec());
        assert_eq!(encode_winansi("—"), vec![0x97]);
        assert_eq!(encode_winansi("中文"), b"??".to_vec());
    }

    #[test]
    fn math_is_written_as_readable_linear_text() {
        assert_eq!(math_text("\\frac{\\sqrt{\\pi}}{2}"), "(sqrt(pi))/(2)");
        assert_eq!(
            math_text("\\int_0^\\infty e^{-x^2} dx"),
            "integral_0^inf e^(-x^2) dx"
        );
        assert_eq!(math_text("a \\le b \\times c"), "a <= b \u{00d7} c");
    }

    #[test]
    fn mermaid_flowcharts_draw_boxes_arrows_and_labels() {
        let content = text(&document_with_images(
            &with_paragraph("```mermaid\ngraph TD\nA[Start] --> B[Done]\n```"),
            &PdfImages::new(),
        ));
        assert!(content.contains("(Start) Tj"));
        assert!(content.contains("(Done) Tj"));
        assert!(content.contains(" re B") || content.contains(" re S"));
        assert!(content.contains(" l "), "edges are stroked");
    }

    #[test]
    fn tables_draw_grid_and_content() {
        let content = text(&document_with_images(
            &with_paragraph("| A | B |\n| --- | --- |\n| 1 | 2 |"),
            &PdfImages::new(),
        ));
        assert!(content.contains("(A) Tj"));
        assert!(content.contains("(1) Tj"));
        assert!(
            content.contains(" re S") || content.contains(" re B"),
            "cells have stroked borders"
        );
    }
}

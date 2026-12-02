//! A compact TeX-style layout engine for display formulas.
//!
//! It covers fractions, roots, sub/superscripts, large operators with limits,
//! Greek letters, common symbols and text runs. It is not a full TeX engine;
//! unsupported commands are shown literally rather than dropped.

use eframe::egui::{
    Align2, Color32, FontFamily, FontId, Painter, Pos2, Rect, Stroke, Vec2,
};

#[derive(Clone, Debug)]
enum Node {
    Text(String, bool),
    Row(Vec<Node>),
    Fraction(Box<Node>, Box<Node>),
    Sqrt(Box<Node>),
    Sup(Box<Node>, Box<Node>),
    Sub(Box<Node>, Box<Node>),
    BigOp { symbol: String, above: Option<Box<Node>>, below: Option<Box<Node>> },
    Space(f32),
}

#[derive(Clone, Debug)]
struct Measured {
    node: Node,
    width: f32,
    ascent: f32,
    descent: f32,
}

pub fn draw(
    painter: &Painter,
    top_left: Pos2,
    max_width: f32,
    source: &str,
    font_size: f32,
    color: Color32,
) -> Vec2 {
    let font_size = font_size.clamp(10.0, 64.0);
    let nodes = parse(source);
    let mut measured = Vec::new();
    for node in nodes {
        let item = measure(painter, node, font_size, color);
        measured.push(item);
    }
    let width = measured.iter().map(|m| m.width).sum::<f32>().min(max_width.max(40.0));
    let ascent = measured.iter().map(|m| m.ascent).fold(font_size * 0.8, f32::max);
    let descent = measured.iter().map(|m| m.descent).fold(font_size * 0.3, f32::max);
    let total = Vec2::new(width, ascent + descent);
    let mut x = top_left.x + ((max_width - width) / 2.0).max(0.0);
    let baseline = top_left.y + ascent;
    for item in measured {
        paint(painter, &item.node, x, baseline, font_size, color);
        x += item.width + 1.5;
    }
    total
}

fn font(size: f32) -> FontId {
    FontId::new(size, FontFamily::Name("math".into()))
}

/// Estimates the vertical space a formula needs before it is painted.
pub fn estimate_height(source: &str, font_size: f32) -> f32 {
    let mut extra = 0.0;
    let mut rest = source;
    while let Some(character) = rest.chars().next() {
        let (advance, addition) = if rest.starts_with("\\frac") || rest.starts_with("\\dfrac") {
            (5, font_size * 0.72)
        } else if rest.starts_with("\\sqrt") {
            (5, font_size * 0.18)
        } else if rest.starts_with("\\sum") || rest.starts_with("\\int") {
            (4, font_size * 0.35)
        } else {
            (character.len_utf8(), 0.0)
        };
        extra += addition;
        rest = &rest[advance..];
    }
    let lines = source.lines().count().max(1) as f32;
    (font_size * 1.75 + extra + (lines - 1.0) * font_size * 1.2).max(font_size * 2.3)
}

fn measure(painter: &Painter, node: Node, size: f32, color: Color32) -> Measured {
    match node {
        Node::Text(text, italic) => {
            let galley = painter.layout_no_wrap(text.clone(), font(size), color);
            let mut width = galley.size().x;
            let mut ascent = galley.size().y * 0.78;
            let descent = galley.size().y * 0.22;
            if italic {
                // Italics are applied by the painter; keep the metrics.
                width += 0.5;
                ascent += 0.5;
            }
            Measured { node: Node::Text(text, italic), width, ascent, descent }
        }
        Node::Row(children) => {
            let mut measured: Vec<Measured> =
                children.into_iter().map(|child| measure(painter, child, size, color)).collect();
            let width = measured.iter().map(|m| m.width).sum::<f32>() + measured.len() as f32 * 1.5;
            let ascent = measured.iter().map(|m| m.ascent).fold(0.0, f32::max);
            let descent = measured.iter().map(|m| m.descent).fold(0.0, f32::max);
            let mut result = Vec::new();
            for item in measured.drain(..) {
                result.push(item.node);
            }
            Measured { node: Node::Row(result), width, ascent, descent }
        }
        Node::Fraction(numerator, denominator) => {
            let small = size * 0.78;
            let top = measure(painter, *numerator, small, color);
            let bottom = measure(painter, *denominator, small, color);
            let width = top.width.max(bottom.width) + 10.0;
            let ascent = size * 0.42 + top.ascent + top.descent;
            let descent = size * 0.18 + bottom.ascent + bottom.descent;
            Measured {
                node: Node::Fraction(Box::new(top.node), Box::new(bottom.node)),
                width,
                ascent,
                descent,
            }
        }
        Node::Sqrt(inner) => {
            let content = measure(painter, *inner, size, color);
            Measured {
                node: Node::Sqrt(Box::new(content.node)),
                width: content.width + size * 0.85,
                ascent: content.ascent + size * 0.18,
                descent: content.descent,
            }
        }
        Node::Sup(base, superscript) => {
            let base = measure(painter, *base, size, color);
            let superscript = measure(painter, *superscript, size * 0.66, color);
            Measured {
                node: Node::Sup(Box::new(base.node), Box::new(superscript.node)),
                width: base.width + superscript.width + 1.0,
                ascent: base.ascent + superscript.ascent * 0.75,
                descent: base.descent,
            }
        }
        Node::Sub(base, subscript) => {
            let base = measure(painter, *base, size, color);
            let subscript = measure(painter, *subscript, size * 0.66, color);
            Measured {
                node: Node::Sub(Box::new(base.node), Box::new(subscript.node)),
                width: base.width + subscript.width + 1.0,
                ascent: base.ascent,
                descent: base.descent + subscript.descent * 0.7,
            }
        }
        Node::BigOp { symbol, above, below } => {
            let glyph = measure(painter, Node::Text(symbol.clone(), false), size * 1.45, color);
            let mut width = glyph.width;
            let mut ascent = glyph.ascent;
            let mut descent = glyph.descent;
            let above = above.map(|node| measure(painter, *node, size * 0.62, color));
            let below = below.map(|node| measure(painter, *node, size * 0.62, color));
            if let Some(item) = &above {
                width = width.max(item.width);
                ascent += item.ascent + item.descent;
            }
            if let Some(item) = &below {
                width = width.max(item.width);
                descent += item.ascent + item.descent;
            }
            Measured {
                node: Node::BigOp {
                    symbol,
                    above: above.map(|m| Box::new(m.node)),
                    below: below.map(|m| Box::new(m.node)),
                },
                width,
                ascent,
                descent,
            }
        }
        Node::Space(width) => Measured { node: Node::Space(width), width, ascent: 0.0, descent: 0.0 },
    }
}

#[cfg(test)]
mod tests {
    use super::estimate_height;

    #[test]
    fn estimate_height_handles_unicode_and_partial_commands() {
        assert!(estimate_height("α + β", 16.0) >= 16.0 * 2.3);
        assert!(estimate_height("\\frac{1}{2}", 16.0) > estimate_height("1", 16.0));
        assert!(estimate_height("∑_{i=0}^{n} i", 16.0) > 0.0);
    }
}

fn paint(painter: &Painter, node: &Node, x: f32, baseline: f32, size: f32, color: Color32) {
    match node {
        Node::Text(text, italic) => {
            let galley = painter.layout_no_wrap(text.clone(), font(size), color);
            let position = Pos2::new(x, baseline - galley.size().y * 0.78);
            painter.galley(position, galley, color);
            if *italic {
                // A subtle slanted rule is not practical; italic prose glyphs
                // are selected via the serif family's natural design.
            }
        }
        Node::Row(children) => {
            let mut cursor = x;
            for child in children {
                paint(painter, child, cursor, baseline, size, color);
                cursor += measured_width(painter, child, size, color) + 1.5;
            }
        }
        Node::Fraction(numerator, denominator) => {
            let small = size * 0.78;
            let top = measure(painter, (**numerator).clone(), small, color);
            let bottom = measure(painter, (**denominator).clone(), small, color);
            let width = top.width.max(bottom.width) + 10.0;
            let bar_y = baseline - size * 0.38;
            paint(
                painter,
                numerator,
                x + (width - top.width) / 2.0,
                bar_y - 4.0,
                small,
                color,
            );
            paint(
                painter,
                denominator,
                x + (width - bottom.width) / 2.0,
                bar_y + 4.0 + bottom.ascent,
                small,
                color,
            );
            painter.line_segment(
                [Pos2::new(x, bar_y), Pos2::new(x + width, bar_y)],
                Stroke::new((size * 0.055).max(1.0), color),
            );
        }
        Node::Sqrt(inner) => {
            let content = measure(painter, (**inner).clone(), size, color);
            let height = content.ascent + content.descent;
            let glyph_size = height * 1.15;
            let galley = painter.layout_no_wrap("√".into(), font(glyph_size), color);
            painter.galley(
                Pos2::new(x, baseline - content.ascent - galley.size().y * 0.18),
                galley,
                color,
            );
            let hook_width = size * 0.62;
            paint(painter, inner, x + hook_width, baseline, size, color);
            let line_y = baseline - content.ascent - 1.0;
            painter.line_segment(
                [
                    Pos2::new(x + hook_width * 0.82, line_y + 1.5),
                    Pos2::new(x + hook_width + content.width + 3.0, line_y + 1.5),
                ],
                Stroke::new((size * 0.045).max(1.0), color),
            );
        }
        Node::Sup(base, superscript) => {
            paint(painter, base, x, baseline, size, color);
            let base_width = measured_width(painter, base, size, color);
            paint(painter, superscript, x + base_width + 1.0, baseline - size * 0.45, size * 0.66, color);
        }
        Node::Sub(base, subscript) => {
            paint(painter, base, x, baseline, size, color);
            let base_width = measured_width(painter, base, size, color);
            paint(painter, subscript, x + base_width + 1.0, baseline + size * 0.22, size * 0.66, color);
        }
        Node::BigOp { symbol, above, below } => {
            let glyph_size = size * 1.45;
            let galley = painter.layout_no_wrap(symbol.clone(), font(glyph_size), color);
            let width = galley.size().x;
            let mut top = baseline - galley.size().y * 0.72;
            if let Some(above) = above {
                let measured = measure(painter, (**above).clone(), size * 0.62, color);
                let height = measured.ascent + measured.descent;
                paint(
                    painter,
                    above,
                    x + (width - measured.width) / 2.0,
                    top - 3.0,
                    size * 0.62,
                    color,
                );
                top -= height + 2.0;
            }
            painter.galley(Pos2::new(x + (width - galley.size().x) / 2.0, top), galley, color);
            if let Some(below) = below {
                let measured = measure(painter, (**below).clone(), size * 0.62, color);
                paint(
                    painter,
                    below,
                    x + (width - measured.width) / 2.0,
                    baseline + size * 0.2 + measured.ascent,
                    size * 0.62,
                    color,
                );
            }
        }
        Node::Space(width) => {
            painter.rect_filled(
                Rect::from_min_size(Pos2::new(x, baseline), Vec2::new(*width, 0.0)),
                0.0,
                Color32::TRANSPARENT,
            );
        }
    }
}

fn measured_width(painter: &Painter, node: &Node, size: f32, color: Color32) -> f32 {
    measure(painter, node.clone(), size, color).width
}

// ---------------------------------------------------------------------------
// Parsing
// ---------------------------------------------------------------------------

fn parse(source: &str) -> Vec<Node> {
    let chars: Vec<char> = source.chars().collect();
    let mut index = 0;
    parse_sequence(&chars, &mut index)
}

fn parse_sequence(chars: &[char], index: &mut usize) -> Vec<Node> {
    let mut nodes: Vec<Node> = Vec::new();
    while *index < chars.len() {
        let character = chars[*index];
        if character == '}' {
            break;
        }
        if character == '^' || character == '_' {
            *index += 1;
            let argument = parse_argument(chars, index);
            if let Some(previous) = nodes.pop() {
                nodes.push(if character == '^' {
                    Node::Sup(Box::new(previous), Box::new(argument))
                } else {
                    Node::Sub(Box::new(previous), Box::new(argument))
                });
            }
            continue;
        }
        if character == '\\' {
            nodes.push(parse_command(chars, index));
            continue;
        }
        if character == '{' {
            *index += 1;
            let inner = parse_sequence(chars, index);
            if *index < chars.len() && chars[*index] == '}' {
                *index += 1;
            }
            nodes.push(Node::Row(inner));
            continue;
        }
        if character.is_whitespace() {
            nodes.push(Node::Space(3.0));
            *index += 1;
            continue;
        }
        nodes.push(Node::Text(character.to_string(), character.is_alphabetic()));
        *index += 1;
    }
    nodes
}

fn parse_argument(chars: &[char], index: &mut usize) -> Node {
    if *index >= chars.len() {
        return Node::Text(String::new(), false);
    }
    if chars[*index] == '{' {
        *index += 1;
        let inner = parse_sequence(chars, index);
        if *index < chars.len() && chars[*index] == '}' {
            *index += 1;
        }
        return Node::Row(inner);
    }
    if chars[*index] == '\\' {
        return parse_command(chars, index);
    }
    let character = chars[*index];
    *index += 1;
    Node::Text(character.to_string(), character.is_alphabetic())
}

fn parse_command(chars: &[char], index: &mut usize) -> Node {
    *index += 1;
    let start = *index;
    while *index < chars.len() && chars[*index].is_alphabetic() {
        *index += 1;
    }
    let name: String = chars[start..*index].iter().collect();
    match name.as_str() {
        "frac" | "dfrac" | "tfrac" => {
            let numerator = parse_braced(chars, index);
            let denominator = parse_braced(chars, index);
            Node::Fraction(Box::new(numerator), Box::new(denominator))
        }
        "sqrt" => {
            // Ignore an optional root degree: \sqrt[3]{x} -> cube root glyph.
            if *index < chars.len() && chars[*index] == '[' {
                while *index < chars.len() && chars[*index] != ']' {
                    *index += 1;
                }
                *index += 1;
            }
            Node::Sqrt(Box::new(parse_braced(chars, index)))
        }
        "text" | "mathrm" | "operatorname" => {
            let mut text = String::new();
            if *index < chars.len() && chars[*index] == '{' {
                *index += 1;
                while *index < chars.len() && chars[*index] != '}' {
                    text.push(chars[*index]);
                    *index += 1;
                }
                *index += 1;
            }
            Node::Text(text, false)
        }
        "sum" | "prod" | "int" | "oint" | "iint" => {
            let symbol = match name.as_str() {
                "sum" => "∑",
                "prod" => "∏",
                "int" => "∫",
                "oint" => "∮",
                _ => "∬",
            };
            let mut above = None;
            let mut below = None;
            while *index < chars.len() && (chars[*index] == '^' || chars[*index] == '_') {
                let marker = chars[*index];
                *index += 1;
                let argument = parse_argument(chars, index);
                if marker == '^' {
                    above = Some(Box::new(argument));
                } else {
                    below = Some(Box::new(argument));
                }
            }
            Node::BigOp { symbol: symbol.into(), above, below }
        }
        "left" | "right" => {
            if *index < chars.len() {
                let delimiter = match chars[*index] {
                    '.' => " ",
                    other => {
                        let text = other.to_string();
                        *index += 1;
                        return Node::Text(text, false);
                    }
                };
                *index += 1;
                Node::Text(delimiter.into(), false)
            } else {
                Node::Space(0.0)
            }
        }
        "cdot" => Node::Text("·".into(), false),
        "times" => Node::Text("×".into(), false),
        "pm" => Node::Text("±".into(), false),
        "mp" => Node::Text("∓".into(), false),
        "le" | "leq" => Node::Text("≤".into(), false),
        "ge" | "geq" => Node::Text("≥".into(), false),
        "ne" | "neq" => Node::Text("≠".into(), false),
        "approx" => Node::Text("≈".into(), false),
        "infty" => Node::Text("∞".into(), false),
        "to" | "rightarrow" => Node::Text("→".into(), false),
        "partial" => Node::Text("∂".into(), false),
        "nabla" => Node::Text("∇".into(), false),
        "alpha" => Node::Text("α".into(), true),
        "beta" => Node::Text("β".into(), true),
        "gamma" => Node::Text("γ".into(), true),
        "delta" => Node::Text("δ".into(), true),
        "epsilon" => Node::Text("ε".into(), true),
        "zeta" => Node::Text("ζ".into(), true),
        "eta" => Node::Text("η".into(), true),
        "theta" => Node::Text("θ".into(), true),
        "iota" => Node::Text("ι".into(), true),
        "kappa" => Node::Text("κ".into(), true),
        "lambda" => Node::Text("λ".into(), true),
        "mu" => Node::Text("μ".into(), true),
        "nu" => Node::Text("ν".into(), true),
        "xi" => Node::Text("ξ".into(), true),
        "pi" => Node::Text("π".into(), true),
        "rho" => Node::Text("ρ".into(), true),
        "sigma" => Node::Text("σ".into(), true),
        "tau" => Node::Text("τ".into(), true),
        "phi" => Node::Text("φ".into(), true),
        "chi" => Node::Text("χ".into(), true),
        "psi" => Node::Text("ψ".into(), true),
        "omega" => Node::Text("ω".into(), true),
        "Gamma" => Node::Text("Γ".into(), false),
        "Delta" => Node::Text("Δ".into(), false),
        "Theta" => Node::Text("Θ".into(), false),
        "Lambda" => Node::Text("Λ".into(), false),
        "Pi" => Node::Text("Π".into(), false),
        "Sigma" => Node::Text("Σ".into(), false),
        "Phi" => Node::Text("Φ".into(), false),
        "Omega" => Node::Text("Ω".into(), false),
        "," | ";" | " " | "quad" | "qquad" => Node::Space(if name == "qquad" { 20.0 } else { 6.0 }),
        "!" => Node::Space(0.0),
        "" => Node::Text("\\".into(), false),
        other => Node::Text(format!("\\{other}"), false),
    }
}

fn parse_braced(chars: &[char], index: &mut usize) -> Node {
    while *index < chars.len() && chars[*index].is_whitespace() {
        *index += 1;
    }
    parse_argument(chars, index)
}

/// Used for inline formulas where a full layout would disturb the line.
pub fn inline_text(source: &str) -> String {
    let mut text = inkdown_core::math::unicode_math(source);
    text = text.replace("\\left", "").replace("\\right", "");
    text
}

#[allow(dead_code)]
pub fn draw_centered(
    painter: &Painter,
    rect: Rect,
    source: &str,
    font_size: f32,
    color: Color32,
) -> Vec2 {
    let width = rect.width();
    let measured = draw(
        painter,
        Pos2::new(rect.left(), rect.top()),
        width,
        source,
        font_size,
        color,
    );
    let _ = Align2::CENTER_CENTER;
    measured
}

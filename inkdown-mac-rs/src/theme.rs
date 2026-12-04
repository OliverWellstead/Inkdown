//! Warm paper palette shared by the Slint chrome and the page renderer.

use tiny_skia::Color;

#[derive(Clone, Copy, Debug)]
pub struct Palette {
    pub dark: bool,
    pub bg: &'static str,
    pub paper: &'static str,
    pub panel: &'static str,
    pub sidebar: &'static str,
    pub ink: &'static str,
    pub muted: &'static str,
    pub faint: &'static str,
    pub accent: &'static str,
    pub accent_soft: &'static str,
    pub border: &'static str,
    pub highlight: &'static str,
    pub danger: &'static str,
    pub series: [&'static str; 8],
}

pub const LIGHT: Palette = Palette {
    dark: false,
    bg: "#EEEAE0",
    paper: "#FFFDF8",
    panel: "#F6F2E9",
    sidebar: "#F1EDE4",
    ink: "#25221C",
    muted: "#776F63",
    faint: "#A69C8B",
    accent: "#2F6B4F",
    accent_soft: "#E4EDE6",
    border: "#DED7C9",
    highlight: "#F4E7A8",
    danger: "#A3543F",
    series: [
        "#2F6B4F", "#3D6B8C", "#A3543F", "#7D5A6B", "#8A7A32", "#2C7A7B", "#6B5CA5", "#9A5B32",
    ],
};

pub const DARK: Palette = Palette {
    dark: true,
    bg: "#14130F",
    paper: "#1C1B17",
    panel: "#24221D",
    sidebar: "#191814",
    ink: "#EDE6D8",
    muted: "#A69C8B",
    faint: "#6E6557",
    accent: "#6FA987",
    accent_soft: "#24352B",
    border: "#37332B",
    highlight: "#5B5127",
    danger: "#D08A73",
    series: [
        "#6FA987", "#7FA8C6", "#D08A73", "#B58BA0", "#C0AE5C", "#67B3B4", "#9C8ED0", "#C98C5E",
    ],
};

pub fn palette(dark: bool) -> Palette {
    if dark {
        DARK
    } else {
        LIGHT
    }
}

/// Parses `#RRGGBB` or `#RRGGBBAA`. Invalid values fall back to ink.
pub fn color(value: &str) -> Color {
    parse(value).unwrap_or_else(|| parse("#25221C").unwrap())
}

pub fn parse(value: &str) -> Option<Color> {
    let value = value.trim().trim_start_matches('#');
    let (r, g, b, a) = match value.len() {
        6 => (
            u8::from_str_radix(&value[0..2], 16).ok()?,
            u8::from_str_radix(&value[2..4], 16).ok()?,
            u8::from_str_radix(&value[4..6], 16).ok()?,
            255,
        ),
        8 => (
            u8::from_str_radix(&value[0..2], 16).ok()?,
            u8::from_str_radix(&value[2..4], 16).ok()?,
            u8::from_str_radix(&value[4..6], 16).ok()?,
            u8::from_str_radix(&value[6..8], 16).ok()?,
        ),
        _ => return None,
    };
    Some(Color::from_rgba8(r, g, b, a))
}

pub fn alpha(value: &str, factor: f32) -> Color {
    let mut color = color(value);
    color.set_alpha((color.alpha() * factor.clamp(0.0, 1.0)).clamp(0.0, 1.0));
    color
}

pub fn series_color(palette: &Palette, index: usize) -> Color {
    color(palette.series[index % palette.series.len()])
}

//! Visual design: warm paper, serif prose, restrained green accents.

use eframe::egui::{
    self, Color32, FontData, FontDefinitions, FontFamily, FontId, Stroke, TextStyle, Visuals,
};
use std::sync::Arc;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default, serde::Serialize, serde::Deserialize)]
pub enum ColorVision {
    #[default]
    Standard,
    Protanopia,
    Deuteranopia,
    Tritanopia,
    Monochrome,
}

impl ColorVision {
    pub const ALL: [Self; 5] = [
        Self::Standard,
        Self::Protanopia,
        Self::Deuteranopia,
        Self::Tritanopia,
        Self::Monochrome,
    ];

    pub fn display_name(self) -> &'static str {
        match self {
            Self::Standard => "Standard",
            Self::Protanopia => "Protanopia",
            Self::Deuteranopia => "Deuteranopia",
            Self::Tritanopia => "Tritanopia",
            Self::Monochrome => "Monochrome",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default, serde::Serialize, serde::Deserialize)]
pub enum ReadingAid {
    #[default]
    Standard,
    Comfortable,
    Spacious,
}

impl ReadingAid {
    pub const ALL: [Self; 3] = [Self::Standard, Self::Comfortable, Self::Spacious];

    pub fn display_name(self) -> &'static str {
        match self {
            Self::Standard => "Standard",
            Self::Comfortable => "Dyslexia comfort",
            Self::Spacious => "Dyslexia spacious",
        }
    }

    pub fn summary(self) -> &'static str {
        match self {
            Self::Standard => "System serif, standard spacing, and plain paper.",
            Self::Comfortable => "Rounded sans-serif, extra letter and line spacing, a shorter measure, and warm paper.",
            Self::Spacious => "Comfort settings with larger type and even wider spacing for slower reading.",
        }
    }

    pub fn size_scale(self) -> f32 {
        match self {
            Self::Standard => 1.0,
            Self::Comfortable => 1.08,
            Self::Spacious => 1.16,
        }
    }

    pub fn line_scale(self) -> f32 {
        match self {
            Self::Standard => 1.0,
            Self::Comfortable => 1.35,
            Self::Spacious => 1.6,
        }
    }

    pub fn spacing_scale(self) -> f32 {
        match self {
            Self::Standard => 1.0,
            Self::Comfortable => 1.35,
            Self::Spacious => 1.6,
        }
    }

    pub fn tracking(self) -> f32 {
        match self {
            Self::Standard => 0.0,
            Self::Comfortable => 0.014,
            Self::Spacious => 0.022,
        }
    }

    pub fn measure_scale(self) -> f32 {
        match self {
            Self::Standard => 1.0,
            Self::Comfortable => 0.92,
            Self::Spacious => 0.84,
        }
    }

    pub fn is_enabled(self) -> bool {
        self != Self::Standard
    }
}

#[derive(Clone, Debug)]
pub struct Palette {
    pub dark: bool,
    pub bg: Color32,
    pub paper: Color32,
    pub panel: Color32,
    pub sidebar: Color32,
    pub ink: Color32,
    pub muted: Color32,
    pub faint: Color32,
    pub accent: Color32,
    pub accent_soft: Color32,
    pub border: Color32,
    pub highlight: Color32,
    pub danger: Color32,
    pub series: [Color32; 8],
    pub reading_aid: ReadingAid,
    pub high_contrast: bool,
    pub reduce_transparency: bool,
}

impl Palette {
    pub fn for_mode(dark: bool, vision: ColorVision, reading_aid: ReadingAid) -> Self {
        let (bg, paper, panel, sidebar, ink, muted, faint, border) = if dark {
            (
                hex("#14130F"),
                hex("#1C1B17"),
                hex("#24221D"),
                hex("#191814"),
                hex("#EDE6D8"),
                hex("#A69C8B"),
                hex("#6E6557"),
                hex("#37332B"),
            )
        } else {
            (
                hex("#EEEAE0"),
                hex("#FFFDF8"),
                hex("#F6F2E9"),
                hex("#F1EDE4"),
                hex("#25221C"),
                hex("#776F63"),
                hex("#A9A092"),
                hex("#DED7C8"),
            )
        };

        let okabe_ito = if dark {
            [
                hex("#F0A83A"), hex("#63C7F0"), hex("#3EC79B"), hex("#E8D653"),
                hex("#4A9AD6"), hex("#EE8A5F"), hex("#E39CBE"), hex("#C9C2B5"),
            ]
        } else {
            [
                hex("#D48500"), hex("#0072B2"), hex("#009E73"), hex("#8C7A00"),
                hex("#2F6B99"), hex("#C24E00"), hex("#A85C86"), hex("#5C564C"),
            ]
        };
        let normal = [
            hex("#2F6B4F"), hex("#3D6B8C"), hex("#A3543F"), hex("#7D5A6B"),
            hex("#8A7A32"), hex("#2C7A7B"), hex("#6B5CA5"), hex("#9A5B32"),
        ];
        let (series, accent) = match vision {
            ColorVision::Standard => (normal, hex("#2F6B4F")),
            ColorVision::Protanopia | ColorVision::Deuteranopia => {
                (okabe_ito, if dark { hex("#63C7F0") } else { hex("#0072B2") })
            }
            ColorVision::Tritanopia => (
                [
                    hex("#D55E00"), hex("#CC79A7"), hex("#009E73"), hex("#E69F00"),
                    hex("#56B4E9"), hex("#8C6D31"), hex("#7B3294"), hex("#5C564C"),
                ],
                hex("#8C6D31"),
            ),
            ColorVision::Monochrome => {
                let ramp = if dark {
                    ["#F2EDE2", "#D5CEC0", "#B8B0A2", "#9B9386", "#7E776B", "#625C52", "#48433B", "#2E2A25"]
                } else {
                    ["#33302A", "#4A463F", "#625D54", "#7A7469", "#948D80", "#ADA697", "#C6BFAF", "#DED7C8"]
                };
                let mut palette = [normal[0]; 8];
                for (index, value) in ramp.iter().enumerate() {
                    palette[index] = hex(value);
                }
                (palette, hex("#4A463F"))
            }
        };

        Self {
            dark,
            bg,
            paper,
            panel,
            sidebar,
            ink,
            muted,
            faint,
            accent,
            accent_soft: accent.gamma_multiply(0.16),
            border,
            highlight: if dark { hex("#4A4130") } else { hex("#F2E3B8") },
            danger: hex("#B4473C"),
            series,
            reading_aid,
            high_contrast: false,
            reduce_transparency: false,
        }
    }

    pub fn with_accessibility(mut self, high_contrast: bool, reduce_transparency: bool) -> Self {
        self.high_contrast = high_contrast;
        self.reduce_transparency = reduce_transparency;
        if high_contrast {
            self.muted = self.ink.gamma_multiply(0.72);
            self.faint = self.ink.gamma_multiply(0.55);
            self.border = self.ink.gamma_multiply(0.45);
        }
        self
    }

    /// The note paper only. Windows and panels keep the normal UI paper so a
    /// reading aid never tints the whole application.
    pub fn note_paper(&self) -> Color32 {
        match (self.reading_aid, self.dark) {
            (ReadingAid::Standard, _) => self.paper,
            (ReadingAid::Comfortable, false) => hex("#FBF7EC"),
            (ReadingAid::Spacious, false) => hex("#F9F3E2"),
            (ReadingAid::Comfortable, true) => hex("#15130E"),
            (ReadingAid::Spacious, true) => hex("#12100B"),
        }
    }

    pub fn series(&self, index: usize) -> Color32 {
        self.series[index % self.series.len()]
    }

    pub fn prose_font(&self, size: f32) -> FontId {
        if self.reading_aid.is_enabled() {
            // The system sans is the closest available rounded, open face.
            FontId::new(size, FontFamily::Proportional)
        } else {
            FontId::new(size, FontFamily::Name("serif".into()))
        }
    }

    pub fn math_font(&self, size: f32) -> FontId {
        FontId::new(size, FontFamily::Name("math".into()))
    }
}

pub fn hex(value: &str) -> Color32 {
    let clean = value.trim_start_matches('#');
    let parse = |slice: &str| u8::from_str_radix(slice, 16).unwrap_or(0);
    match clean.len() {
        3 => {
            let r = parse(&clean[0..1]);
            let g = parse(&clean[1..2]);
            let b = parse(&clean[2..3]);
            Color32::from_rgb(r * 17, g * 17, b * 17)
        }
        6 => Color32::from_rgb(parse(&clean[0..2]), parse(&clean[2..4]), parse(&clean[4..6])),
        8 => Color32::from_rgba_unmultiplied(
            parse(&clean[0..2]),
            parse(&clean[2..4]),
            parse(&clean[4..6]),
            parse(&clean[6..8]),
        ),
        _ => Color32::GRAY,
    }
}

pub fn to_hex(color: Color32) -> String {
    format!("#{:02X}{:02X}{:02X}", color.r(), color.g(), color.b())
}

fn find_weight(
    database: &fontdb::Database,
    families: &[&str],
    weight: fontdb::Weight,
) -> Option<Vec<u8>> {
    for family in families {
        let query = fontdb::Query {
            families: &[fontdb::Family::Name(family)],
            weight,
            stretch: fontdb::Stretch::Normal,
            style: fontdb::Style::Normal,
        };
        if let Some(id) = database.query(&query) {
            let mut bytes = None;
            database.with_face_data(id, |data, _index| bytes = Some(data.to_vec()));
            if let Some(bytes) = bytes {
                return Some(bytes);
            }
        }
    }
    None
}

/// Registers a system serif/sans/mono when one exists, so Greek and maths
/// glyphs render on distributions without the bundled font covering them.
pub fn install_fonts(ctx: &egui::Context) {
    let mut definitions = FontDefinitions::default();
    let mut database = fontdb::Database::new();
    database.load_system_fonts();

    let find = |families: &[&str]| {
        for family in families {
            let query = fontdb::Query {
                families: &[fontdb::Family::Name(family)],
                weight: fontdb::Weight::NORMAL,
                stretch: fontdb::Stretch::Normal,
                style: fontdb::Style::Normal,
            };
            if let Some(id) = database.query(&query) {
                let mut bytes = None;
                database.with_face_data(id, |data, _index| bytes = Some(data.to_vec()));
                if let Some(bytes) = bytes {
                    return Some(bytes);
                }
            }
        }
        None
    };

    let sans = find(&[
        "DejaVu Sans", "Noto Sans", "Liberation Sans", "Cantarell", "FreeSans",
        "Ubuntu", "Inter", "Arial", "Helvetica",
    ]);
    // CJK coverage is registered as an extra fallback rather than replacing
    // the Latin face, so Chinese, Japanese and Korean notes render instead of
    // showing tofu boxes on distributions that ship Noto CJK.
    let cjk = find(&[
        "Noto Sans CJK SC",
        "Noto Sans CJK JP",
        "Noto Sans CJK KR",
        "Source Han Sans SC",
        "Source Han Sans",
        "WenQuanYi Micro Hei",
        "WenQuanYi Zen Hei",
        "Droid Sans Fallback",
    ]);
    let serif = find(&[
        "DejaVu Serif", "Noto Serif", "Liberation Serif", "Source Serif Pro",
        "Times New Roman", "Georgia", "FreeSerif",
    ]);
    let serif_bold = find_weight(
        &database,
        &["DejaVu Serif", "Noto Serif", "Liberation Serif", "FreeSerif"],
        fontdb::Weight::BOLD,
    );
    let mono = find(&[
        "DejaVu Sans Mono", "Noto Sans Mono", "Liberation Mono", "JetBrains Mono",
        "Source Code Pro", "Hack", "FreeMono",
    ]);

    let mut register = |name: &str, bytes: Option<Vec<u8>>| {
        if let Some(bytes) = bytes {
            definitions
                .font_data
                .insert(name.into(), Arc::new(FontData::from_owned(bytes)));
            for family in [FontFamily::Proportional, FontFamily::Monospace] {
                definitions
                    .families
                    .entry(family)
                    .or_default()
                    .push(name.into());
            }
            definitions
                .families
                .entry(FontFamily::Name("serif".into()))
                .or_default()
                .insert(0, name.into());
            definitions
                .families
                .entry(FontFamily::Name("math".into()))
                .or_default()
                .insert(0, name.into());
        }
    };
    register("SystemSans", sans);
    register("SystemSerif", serif);
    register("SystemMono", mono);
    register("SystemCjk", cjk);
    for family in [
        FontFamily::Name("serif".into()),
        FontFamily::Name("math".into()),
    ] {
        if let Some(names) = definitions.families.get_mut(&family) {
            names.retain(|name| name != "SystemCjk");
            names.push("SystemCjk".into());
        }
    }
    if let Some(bytes) = serif_bold {
        definitions
            .font_data
            .insert("SystemSerifBold".into(), Arc::new(FontData::from_owned(bytes)));
        definitions
            .families
            .entry(FontFamily::Name("serif-bold".into()))
            .or_default()
            .insert(0, "SystemSerifBold".into());
        definitions
            .families
            .entry(FontFamily::Name("serif-bold".into()))
            .or_default()
            .push("Ubuntu-Light".into());
    } else {
        definitions
            .families
            .entry(FontFamily::Name("serif-bold".into()))
            .or_default()
            .push("Ubuntu-Light".into());
    }

    // The bundled family remains a fallback for a bare system.
    for family in [
        FontFamily::Proportional,
        FontFamily::Monospace,
        FontFamily::Name("serif".into()),
        FontFamily::Name("serif-bold".into()),
        FontFamily::Name("math".into()),
    ] {
        let entry = definitions.families.entry(family).or_default();
        for fallback in ["Ubuntu-Light", "NotoEmoji-Regular", "Hack"] {
            if !entry.iter().any(|name| name == fallback) {
                entry.push(fallback.into());
            }
        }
    }
    ctx.set_fonts(definitions);
}

pub fn apply(ctx: &egui::Context, palette: &Palette, ui_scale: f32) {
    ctx.set_zoom_factor(ui_scale.clamp(0.7, 2.0));
    let mut visuals = if palette.dark { Visuals::dark() } else { Visuals::light() };
    visuals.override_text_color = Some(palette.ink);
    visuals.panel_fill = palette.bg;
    visuals.window_fill = palette.paper;
    visuals.extreme_bg_color = palette.panel;
    visuals.faint_bg_color = palette.panel;
    visuals.code_bg_color = palette.panel;
    visuals.selection.bg_fill = palette.accent.gamma_multiply(0.35);
    visuals.selection.stroke = Stroke::new(1.0_f32, palette.ink);
    let border_width = if palette.high_contrast { 1.6_f32 } else { 1.0_f32 };
    visuals.widgets.noninteractive.bg_fill = palette.paper;
    visuals.widgets.noninteractive.bg_stroke = Stroke::new(border_width, palette.border);
    visuals.widgets.inactive.bg_fill = palette.panel;
    visuals.widgets.inactive.weak_bg_fill = palette.panel;
    visuals.widgets.inactive.bg_stroke = Stroke::new(border_width, palette.border);
    visuals.widgets.inactive.fg_stroke = Stroke::new(1.0_f32, palette.muted);
    visuals.widgets.hovered.bg_fill = palette.panel;
    visuals.widgets.hovered.bg_stroke = Stroke::new(border_width + 0.4, palette.accent);
    visuals.widgets.hovered.fg_stroke = Stroke::new(1.0_f32, palette.ink);
    visuals.widgets.active.bg_fill = palette.accent_soft;
    visuals.widgets.active.bg_stroke = Stroke::new(border_width + 0.4, palette.accent);
    visuals.widgets.active.fg_stroke = Stroke::new(1.0_f32, palette.accent);
    visuals.widgets.open.bg_fill = palette.panel;
    visuals.window_corner_radius = 10.into();
    visuals.menu_corner_radius = 8.into();
    visuals.window_stroke = Stroke::new(border_width, palette.border);
    visuals.window_shadow = egui::epaint::Shadow {
        offset: [0, 6],
        blur: 24,
        spread: 0,
        color: if palette.reduce_transparency {
            Color32::TRANSPARENT
        } else {
            Color32::from_black_alpha(if palette.dark { 120 } else { 40 })
        },
    };
    if palette.high_contrast {
        visuals.selection.bg_fill = palette.accent.gamma_multiply(0.55);
        visuals.override_text_color = Some(palette.ink);
        visuals.widgets.inactive.weak_bg_fill = palette.paper;
    }
    ctx.set_visuals(visuals);

    let mut style = (*ctx.style()).clone();
    style.spacing.item_spacing = egui::vec2(8.0, 6.0);
    style.spacing.button_padding = egui::vec2(9.0, 5.0);
    style.spacing.interact_size.y = 28.0;
    style.spacing.scroll.bar_width = 8.0;
    style.text_styles = [
        (TextStyle::Heading, FontId::new(23.0, FontFamily::Name("serif".into()))),
        (TextStyle::Body, FontId::proportional(14.5)),
        (TextStyle::Monospace, FontId::monospace(13.5)),
        (TextStyle::Button, FontId::proportional(14.0)),
        (TextStyle::Small, FontId::proportional(12.0)),
    ]
    .into();
    ctx.set_style(style);
}

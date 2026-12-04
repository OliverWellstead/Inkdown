//! System font discovery and glyph rasterisation.
//!
//! The renderer needs serif prose, sans-serif chrome and monospace code at
//! several weights. `fontdb` finds the macOS faces; `fontdue` rasterises them.

use fontdb::{Family, Query, Stretch, Style, Weight};
use fontdue::{Font, FontSettings};
use std::cell::RefCell;
use std::collections::HashMap;
use std::rc::Rc;

#[derive(Clone, Copy, Debug, Hash, PartialEq, Eq)]
pub enum Role {
    Serif,
    Sans,
    Mono,
}

impl Role {
    pub fn label(self) -> &'static str {
        match self {
            Role::Serif => "serif",
            Role::Sans => "sans",
            Role::Mono => "mono",
        }
    }
}

#[derive(Clone, Copy, Debug, Hash, PartialEq, Eq)]
pub struct FaceKey {
    pub role: Role,
    pub bold: bool,
    pub italic: bool,
}

impl FaceKey {
    pub fn new(role: Role, bold: bool, italic: bool) -> Self {
        Self { role, bold, italic }
    }
}

#[derive(Clone, Copy, Debug, Hash, PartialEq, Eq)]
struct GlyphKey {
    face: FaceKey,
    character: char,
    size: u32,
}

pub type Glyph = Rc<(fontdue::Metrics, Vec<u8>)>;

pub struct FontBook {
    faces: HashMap<FaceKey, Rc<Font>>,
    glyphs: RefCell<HashMap<GlyphKey, Glyph>>,
}

impl FontBook {
    pub fn load() -> Self {
        let mut database = fontdb::Database::new();
        database.load_system_fonts();
        let mut faces = HashMap::new();
        for role in [Role::Serif, Role::Sans, Role::Mono] {
            for bold in [false, true] {
                for italic in [false, true] {
                    let key = FaceKey::new(role, bold, italic);
                    if let Some(font) = load_face(&database, key) {
                        faces.insert(key, Rc::new(font));
                    }
                }
            }
        }

        // A missing bold or italic face should not stop the app. Borrow the
        // closest available style for that family instead.
        for role in [Role::Serif, Role::Sans, Role::Mono] {
            let regular = FaceKey::new(role, false, false);
            let Some(fallback) = faces
                .get(&regular)
                .map(|_| regular)
                .or_else(|| faces.keys().find(|key| key.role == role).copied())
            else {
                continue;
            };
            for bold in [false, true] {
                for italic in [false, true] {
                    let key = FaceKey::new(role, bold, italic);
                    if !faces.contains_key(&key) {
                        let font = Rc::clone(&faces[&fallback]);
                        faces.insert(key, font);
                    }
                }
            }
        }

        if faces.is_empty() {
            panic!("No system fonts were found; Inkdown cannot typeset its page.");
        }
        Self {
            faces,
            glyphs: RefCell::new(HashMap::new()),
        }
    }

    pub fn get(&self, key: FaceKey) -> &Font {
        self.faces
            .get(&key)
            .or_else(|| self.faces.values().next())
            .map(|font| font.as_ref())
            .expect("at least one face is loaded")
    }

    pub fn width(&self, key: FaceKey, text: &str, size: f32) -> f32 {
        let font = self.get(key);
        text.chars()
            .map(|character| {
                if character == '\t' {
                    size * 2.0
                } else if character.is_whitespace() {
                    font.metrics(' ', size).advance_width
                } else {
                    font.metrics(character, size).advance_width
                }
            })
            .sum()
    }

    pub fn line_metrics(&self, key: FaceKey, size: f32) -> (f32, f32, f32) {
        let font = self.get(key);
        font.horizontal_line_metrics(size)
            .map(|metrics| (metrics.ascent, metrics.descent, metrics.new_line_size))
            .unwrap_or((size * 0.8, size * 0.22, size * 1.2))
    }

    pub fn glyph(&self, key: FaceKey, character: char, size: f32) -> Glyph {
        let glyph_key = GlyphKey {
            face: key,
            character,
            size: size.to_bits(),
        };
        if let Some(glyph) = self.glyphs.borrow().get(&glyph_key) {
            return glyph.clone();
        }
        let font = self.get(key);
        let glyph = Rc::new(font.rasterize(character, size));
        self.glyphs.borrow_mut().insert(glyph_key, glyph.clone());
        glyph
    }
}

fn load_face(database: &fontdb::Database, key: FaceKey) -> Option<Font> {
    let mut families: Vec<Family> = Vec::new();
    match key.role {
        Role::Serif => {
            families.push(Family::Name("Georgia"));
            families.push(Family::Name("Times New Roman"));
            families.push(Family::Serif);
        }
        Role::Sans => {
            families.push(Family::Name("Helvetica Neue"));
            families.push(Family::Name("Arial"));
            families.push(Family::SansSerif);
        }
        Role::Mono => {
            families.push(Family::Name("SF Mono"));
            families.push(Family::Name("Menlo"));
            families.push(Family::Monospace);
        }
    }
    let query = Query {
        families: &families,
        weight: if key.bold {
            Weight::BOLD
        } else {
            Weight::NORMAL
        },
        stretch: Stretch::Normal,
        style: if key.italic {
            Style::Italic
        } else {
            Style::Normal
        },
    };
    let id = database.query(&query)?;
    database.with_face_data(id, |data, index| {
        Font::from_bytes(
            data,
            FontSettings {
                collection_index: index,
                ..Default::default()
            },
        )
        .ok()
    })?
}

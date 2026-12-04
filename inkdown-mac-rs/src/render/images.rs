//! Decoded image cache shared by page and preview rendering.

use image::RgbaImage;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::rc::Rc;

#[derive(Default)]
pub struct ImageCache {
    entries: HashMap<PathBuf, Option<Rc<RgbaImage>>>,
}

impl ImageCache {
    pub fn get(&mut self, path: &Path) -> Option<Rc<RgbaImage>> {
        if let Some(entry) = self.entries.get(path) {
            return entry.clone();
        }
        let image = image::open(path)
            .ok()
            .map(|image| Rc::new(image.to_rgba8()));
        self.entries.insert(path.to_path_buf(), image.clone());
        image
    }

    pub fn clear(&mut self) {
        self.entries.clear();
    }
}

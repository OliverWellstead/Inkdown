//! The note vault: readable `.inkdown` files in one user-visible folder.
//!
//! Layout (identical to the macOS edition):
//! ```text
//! <vault>/*.inkdown          notes, subfolders allowed
//! <vault>/images/            pasted and imported images
//! <vault>/.trash/            deleted notes
//! <vault>/.backups/          timestamped copies (five kept per note)
//! <vault>/.templates/        saved templates
//! <vault>/.versions/<id>/    version history
//! <vault>/.inkdown-vault     stable vault identifier
//! ```

use crate::models::{CanvasDocument, ImageData};
use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;
use std::fmt;
use std::fs;
use std::io;
use std::path::{Component, Path, PathBuf};
use uuid::Uuid;

pub const FILE_EXTENSION: &str = "inkdown";
pub const IMAGES_FOLDER: &str = "images";
pub const TRASH_FOLDER: &str = ".trash";
pub const BACKUPS_FOLDER: &str = ".backups";
pub const TEMPLATES_FOLDER: &str = ".templates";
pub const VERSIONS_FOLDER: &str = ".versions";
pub const IMAGE_EXTENSIONS: [&str; 10] =
    ["png", "jpg", "jpeg", "gif", "heic", "tiff", "webp", "svg", "avif", "bmp"];

#[derive(Debug)]
pub struct RepoError(pub String);

impl fmt::Display for RepoError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        formatter.write_str(&self.0)
    }
}

impl std::error::Error for RepoError {}

impl From<io::Error> for RepoError {
    fn from(error: io::Error) -> Self {
        Self(error.to_string())
    }
}

impl From<serde_json::Error> for RepoError {
    fn from(error: serde_json::Error) -> Self {
        Self(error.to_string())
    }
}

pub type Result<T> = std::result::Result<T, RepoError>;

fn message<T>(text: impl Into<String>) -> Result<T> {
    Err(RepoError(text.into()))
}

#[derive(Clone, Debug)]
pub struct StoredDocument {
    pub document: CanvasDocument,
    pub url: PathBuf,
    /// Folder relative to the vault root; empty at the top level.
    pub folder: String,
}

#[derive(Clone, Debug, Default)]
pub struct LoadReport {
    pub documents: Vec<StoredDocument>,
    pub errors: Vec<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct VaultSettings {
    pub folder: String,
    pub recent_folders: Vec<String>,
}

#[derive(Clone, Debug)]
pub struct NotesRepository {
    pub folder: PathBuf,
}

impl NotesRepository {
    pub fn new(folder: impl Into<PathBuf>) -> Self {
        Self { folder: folder.into() }
    }

    /// `INKDOWN_VAULT` wins (useful for tests and portable installs), then
    /// `~/Documents/Inkdown` as on macOS, then the XDG data directory.
    pub fn default_folder() -> PathBuf {
        if let Ok(path) = std::env::var("INKDOWN_VAULT") {
            if !path.trim().is_empty() {
                return PathBuf::from(path);
            }
        }
        if let Some(home) = std::env::var_os("HOME") {
            let documents = PathBuf::from(&home).join("Documents");
            if documents.is_dir() {
                return documents.join("Inkdown");
            }
            let data = std::env::var_os("XDG_DATA_HOME")
                .map(PathBuf::from)
                .unwrap_or_else(|| PathBuf::from(&home).join(".local/share"));
            return data.join("inkdown/Notes");
        }
        PathBuf::from("Inkdown")
    }

    /// Settings live outside the vault so moving it keeps preferences.
    pub fn settings_path() -> PathBuf {
        if let Ok(path) = std::env::var("INKDOWN_SETTINGS") {
            if !path.trim().is_empty() {
                return PathBuf::from(path);
            }
        }
        let base = std::env::var_os("XDG_CONFIG_HOME")
            .map(PathBuf::from)
            .or_else(|| std::env::var_os("HOME").map(|home| PathBuf::from(home).join(".config")))
            .unwrap_or_else(|| PathBuf::from("."));
        base.join("inkdown/settings.json")
    }

    pub fn read_settings() -> VaultSettings {
        let path = Self::settings_path();
        fs::read_to_string(&path)
            .ok()
            .and_then(|text| serde_json::from_str::<VaultSettings>(&text).ok())
            .unwrap_or_else(|| VaultSettings {
                folder: Self::default_folder().display().to_string(),
                recent_folders: Vec::new(),
            })
    }

    pub fn write_settings(settings: &VaultSettings) -> Result<()> {
        let path = Self::settings_path();
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)?;
        }
        fs::write(path, serde_json::to_string_pretty(settings)?)?;
        Ok(())
    }

    pub fn images_dir(&self) -> PathBuf {
        self.folder.join(IMAGES_FOLDER)
    }

    pub fn trash_dir(&self) -> PathBuf {
        self.folder.join(TRASH_FOLDER)
    }

    pub fn backups_dir(&self) -> PathBuf {
        self.folder.join(BACKUPS_FOLDER)
    }

    pub fn templates_dir(&self) -> PathBuf {
        self.folder.join(TEMPLATES_FOLDER)
    }

    pub fn versions_dir(&self) -> PathBuf {
        self.folder.join(VERSIONS_FOLDER)
    }

    pub fn prepare(&self) -> Result<()> {
        fs::create_dir_all(&self.folder)?;
        fs::create_dir_all(self.images_dir())?;
        self.vault_identifier();
        Ok(())
    }

    pub fn vault_identifier(&self) -> String {
        let marker = self.folder.join(".inkdown-vault");
        if let Ok(existing) = fs::read_to_string(&marker) {
            let existing = existing.trim();
            if !existing.is_empty() {
                return existing.to_string();
            }
        }
        let identifier = Uuid::new_v4().to_string();
        let _ = fs::write(marker, &identifier);
        identifier
    }

    /// True when a folder has no user content (a stray desktop metadata file
    /// does not count, so a fresh folder can still be chosen for migration).
    pub fn is_folder_empty(url: &Path) -> bool {
        let Ok(entries) = fs::read_dir(url) else { return false };
        entries.flatten().all(|entry| {
            matches!(
                entry.file_name().to_string_lossy().as_ref(),
                ".DS_Store" | "Thumbs.db" | "desktop.ini"
            )
        })
    }

    /// Copies every visible item into an empty destination. The source is left
    /// untouched so the writer can verify before switching.
    pub fn copy_library(from: &Path, to: &Path) -> Result<usize> {
        let from = from.canonicalize().unwrap_or_else(|_| from.to_path_buf());
        let to_absolute = to.to_path_buf();
        if from == to_absolute {
            return Ok(0);
        }
        if to_absolute.starts_with(&from) {
            return message("The destination can’t be inside the current notes folder.");
        }
        if !Self::is_folder_empty(to) {
            return message("Choose an empty folder for the copy.");
        }
        fs::create_dir_all(to)?;
        let mut copied = 0;
        for entry in fs::read_dir(&from)? {
            let entry = entry?;
            let name = entry.file_name();
            if name == ".DS_Store" {
                continue;
            }
            let target = to.join(&name);
            copy_dir_all(&entry.path(), &target)?;
            copied += 1;
        }
        Ok(copied)
    }

    /// Converts a folder path relative to the vault into a safe absolute path.
    pub fn folder_url(&self, relative: &str) -> Result<PathBuf> {
        let relative = normalize_folder_path(relative);
        let mut path = self.folder.clone();
        for component in Path::new(&relative).components() {
            match component {
                Component::Normal(part) if part != ".trash" && part != ".backups" => {
                    path.push(part);
                }
                Component::CurDir => {}
                _ => return message("Invalid folder path."),
            }
        }
        Ok(path)
    }

    pub fn folder_path(&self, url: &Path) -> String {
        let Ok(root) = self.folder.canonicalize() else { return String::new() };
        let Ok(parent) = url.parent().unwrap_or(url).canonicalize() else { return String::new() };
        match parent.strip_prefix(&root) {
            Ok(relative) => relative.to_string_lossy().replace('\\', "/"),
            Err(_) => String::new(),
        }
    }

    pub fn load_all(&self) -> LoadReport {
        let mut report = LoadReport::default();
        if let Err(error) = self.prepare() {
            report.errors.push(format!("Couldn’t open {}: {error}", self.folder.display()));
            return report;
        }
        let mut stack = vec![self.folder.clone()];
        let mut visited = BTreeSet::new();
        while let Some(directory) = stack.pop() {
            let canonical = directory.canonicalize().unwrap_or_else(|_| directory.clone());
            if !visited.insert(canonical) {
                continue;
            }
            let Ok(entries) = fs::read_dir(&directory) else { continue };
            for entry in entries.flatten() {
                let path = entry.path();
                let name = entry.file_name().to_string_lossy().to_string();
                if name.starts_with('.') {
                    continue;
                }
                let Ok(file_type) = entry.file_type() else { continue };
                if file_type.is_dir() {
                    if name != IMAGES_FOLDER {
                        stack.push(path);
                    }
                    continue;
                }
                if path.extension().and_then(|s| s.to_str()) != Some(FILE_EXTENSION) {
                    continue;
                }
                match read_document(&path) {
                    Ok(document) => report.documents.push(StoredDocument {
                        folder: self.folder_path(&path),
                        url: path,
                        document,
                    }),
                    Err(error) => report
                        .errors
                        .push(format!("Couldn’t read {}: {error}", name)),
                }
            }
        }
        report.documents.sort_by(|a, b| b.document.updated_at.cmp(&a.document.updated_at));
        report
    }

    fn documents_in(&self, directory: &Path) -> Vec<StoredDocument> {
        let Ok(entries) = fs::read_dir(directory) else { return Vec::new() };
        let mut documents = Vec::new();
        for entry in entries.flatten() {
            let path = entry.path();
            if path.extension().and_then(|s| s.to_str()) != Some(FILE_EXTENSION) {
                continue;
            }
            if let Ok(document) = read_document(&path) {
                documents.push(StoredDocument { document, url: path, folder: String::new() });
            }
        }
        documents.sort_by(|a, b| b.document.updated_at.cmp(&a.document.updated_at));
        documents
    }

    pub fn document_at(&self, path: &Path) -> Result<CanvasDocument> {
        read_document(path)
    }

    pub fn save(
        &self,
        document: &CanvasDocument,
        existing: Option<&Path>,
        folder: &str,
    ) -> Result<PathBuf> {
        self.save_with(document, existing, folder, true)
    }

    pub fn save_with(
        &self,
        document: &CanvasDocument,
        existing: Option<&Path>,
        folder: &str,
        rename_file: bool,
    ) -> Result<PathBuf> {
        self.prepare()?;
        let directory = self.folder_url(folder)?;
        fs::create_dir_all(&directory)?;
        let desired_base = sanitized_filename(&document.title);
        let target = if let Some(existing) = existing {
            let existing_base = existing
                .file_stem()
                .map(|s| s.to_string_lossy().to_string())
                .unwrap_or_default();
            let same_folder = existing.parent() == Some(directory.as_path());
            let matches_title = existing_base == desired_base
                || existing_base.starts_with(&format!("{desired_base} ("));
            if same_folder && (matches_title || !rename_file) {
                existing.to_path_buf()
            } else {
                unique_url(&directory, &desired_base, Some(document.id))
            }
        } else {
            unique_url(&directory, &desired_base, Some(document.id))
        };

        let data = serde_json::to_vec_pretty(document)?;
        if target.exists() {
            let existing_data = fs::read(&target).unwrap_or_default();
            if existing_data != data {
                backup_file(&target, &self.backups_dir())?;
            }
        }
        let temporary = target.with_extension("inkdown.tmp");
        fs::write(&temporary, data)?;
        fs::rename(&temporary, &target)?;

        if let Some(existing) = existing {
            if existing.exists() && existing != target {
                let _ = fs::remove_file(existing);
            }
        }
        Ok(target)
    }

    pub fn delete(&self, url: &Path) -> Result<()> {
        let trash = self.trash_dir();
        fs::create_dir_all(&trash)?;
        let base = url
            .file_stem()
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or_else(|| "Untitled".into());
        let mut destination = trash.join(format!("{base}.{FILE_EXTENSION}"));
        let mut counter = 2;
        while destination.exists() {
            destination = trash.join(format!("{base}-{counter}.{FILE_EXTENSION}"));
            counter += 1;
        }
        fs::rename(url, destination)?;
        Ok(())
    }

    pub fn trashed_documents(&self) -> Vec<StoredDocument> {
        self.documents_in(&self.trash_dir())
    }

    pub fn restore_trash(&self, url: &Path) -> Result<PathBuf> {
        let trash = self.trash_dir().canonicalize().unwrap_or_else(|_| self.trash_dir());
        let parent = url.parent().map(|p| p.canonicalize().unwrap_or_else(|_| p.to_path_buf()));
        if parent != Some(trash) {
            return message("That note is not in the trash.");
        }
        let base = url
            .file_stem()
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or_else(|| "Untitled".into());
        let mut destination = self.folder.join(format!("{base}.{FILE_EXTENSION}"));
        let mut counter = 2;
        while destination.exists() {
            destination = self.folder.join(format!("{base}-{counter}.{FILE_EXTENSION}"));
            counter += 1;
        }
        fs::rename(url, &destination)?;
        Ok(destination)
    }

    pub fn delete_permanently(&self, url: &Path) -> Result<()> {
        let document_id = read_document(url).ok().map(|document| document.id);
        fs::remove_file(url)?;
        if let Some(id) = document_id {
            self.delete_backups_for(id);
            // A note deleted for good must not survive in version history.
            let _ = fs::remove_dir_all(self.versions_dir().join(id.to_string()));
        }
        Ok(())
    }

    pub fn backup_files(&self, document: &CanvasDocument, current: Option<&Path>) -> Vec<PathBuf> {
        let base = current
            .and_then(|path| path.file_stem())
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or_else(|| sanitized_filename(&document.title));
        self.backups_matching(&base, Some(document.id))
    }

    pub fn backup_files_for_title(&self, title: &str) -> Vec<PathBuf> {
        self.backups_matching(&sanitized_filename(title), None)
    }

    fn backups_matching(&self, base: &str, id: Option<Uuid>) -> Vec<PathBuf> {
        let Ok(entries) = fs::read_dir(self.backups_dir()) else { return Vec::new() };
        let mut urls: Vec<PathBuf> = entries
            .flatten()
            .map(|entry| entry.path())
            .filter(|path| {
                path.extension().and_then(|s| s.to_str()) == Some(FILE_EXTENSION)
                    && path
                        .file_stem()
                        .map(|s| s.to_string_lossy().starts_with(base))
                        .unwrap_or(false)
            })
            .filter(|path| {
                id.is_none_or(|id| read_document(path).map(|doc| doc.id == id).unwrap_or(false))
            })
            .collect();
        urls.sort_by(|a, b| b.file_name().cmp(&a.file_name()));
        urls
    }

    pub fn restore_latest_backup(
        &self,
        document: &CanvasDocument,
        current: Option<&Path>,
    ) -> Result<CanvasDocument> {
        for url in self.backup_files(document, current) {
            let Ok(restored) = read_document(&url) else { continue };
            if restored.id == document.id {
                return Ok(restored);
            }
        }
        message("No backup for this note yet.")
    }

    pub fn delete_backups_for(&self, document_id: Uuid) {
        let Ok(entries) = fs::read_dir(self.backups_dir()) else { return };
        for entry in entries.flatten() {
            let path = entry.path();
            if let Ok(document) = read_document(&path) {
                if document.id == document_id {
                    let _ = fs::remove_file(path);
                }
            }
        }
    }

    pub fn list_folders(&self) -> Vec<String> {
        let mut folders = BTreeSet::new();
        let mut stack = vec![self.folder.clone()];
        while let Some(directory) = stack.pop() {
            let Ok(entries) = fs::read_dir(&directory) else { continue };
            for entry in entries.flatten() {
                let name = entry.file_name().to_string_lossy().to_string();
                if name.starts_with('.') || name == IMAGES_FOLDER {
                    continue;
                }
                if entry.file_type().map(|t| t.is_dir()).unwrap_or(false) {
                    let path = entry.path();
                    if let Ok(relative) = path.strip_prefix(&self.folder) {
                        folders.insert(relative.to_string_lossy().replace('\\', "/"));
                    }
                    stack.push(path);
                }
            }
        }
        folders.into_iter().collect()
    }

    pub fn create_folder(&self, name: &str, parent: &str) -> Result<String> {
        let clean = sanitized_filename(name);
        let parent = normalize_folder_path(parent);
        let parent_url = self.folder_url(&parent)?;
        fs::create_dir_all(&parent_url)?;
        let mut url = parent_url.join(&clean);
        let mut counter = 2;
        while url.exists() {
            url = parent_url.join(format!("{clean} {counter}"));
            counter += 1;
        }
        fs::create_dir_all(&url)?;
        Ok(if parent.is_empty() {
            clean
        } else {
            format!("{parent}/{clean}")
        })
    }

    pub fn rename_folder(&self, path: &str, new_name: &str) -> Result<String> {
        let path = normalize_folder_path(path);
        if path.is_empty() {
            return message("The notes root can’t be renamed.");
        }
        let source = self.folder_url(&path)?;
        let parent = source.parent().unwrap_or(&self.folder);
        let clean = sanitized_filename(new_name);
        let mut destination = parent.join(&clean);
        let mut counter = 2;
        while destination.exists() && destination != source {
            destination = parent.join(format!("{clean} {counter}"));
            counter += 1;
        }
        // A case-only rename needs a two-step move on case-insensitive file
        // systems (APFS, NTFS, some ext4 mounts).
        if source != destination {
            if source.to_string_lossy().eq_ignore_ascii_case(&destination.to_string_lossy())
                && destination.exists()
            {
                let temporary = parent.join(format!(".rename-{}", Uuid::new_v4()));
                fs::rename(&source, &temporary)?;
                fs::rename(&temporary, &destination)?;
            } else {
                fs::rename(&source, &destination)?;
            }
        }
        Ok(self.folder_path(&destination))
    }

    pub fn remove_empty_folder(&self, path: &str) -> Result<()> {
        let path = normalize_folder_path(path);
        if path.is_empty() {
            return message("The notes root can’t be deleted.");
        }
        let url = self.folder_url(&path)?;
        let mut entries = fs::read_dir(&url)?;
        if entries.next().is_some() {
            return message("The folder still contains notes or folders. Move them out first.");
        }
        fs::remove_dir(url)?;
        Ok(())
    }

    pub fn save_template(&self, document: &CanvasDocument, name: &str) -> Result<()> {
        fs::create_dir_all(self.templates_dir())?;
        let mut copy = document.clone();
        copy.template_name = Some(name.to_string());
        copy.is_favorite = None;
        copy.is_pinned = None;
        let base = sanitized_filename(name);
        let data = serde_json::to_vec_pretty(&copy)?;
        let mut url = self.templates_dir().join(format!("{base}.{FILE_EXTENSION}"));
        if url.exists() {
            let existing_name = read_document(&url).ok().and_then(|doc| doc.template_name);
            if existing_name.as_deref() != Some(name) {
                let mut counter = 2;
                while url.exists() {
                    url = self
                        .templates_dir()
                        .join(format!("{base} {counter}.{FILE_EXTENSION}"));
                    counter += 1;
                }
            }
        }
        fs::write(url, data)?;
        Ok(())
    }

    pub fn templates(&self) -> Vec<(String, CanvasDocument)> {
        let Ok(entries) = fs::read_dir(self.templates_dir()) else { return Vec::new() };
        let mut templates = Vec::new();
        for entry in entries.flatten() {
            let path = entry.path();
            if path.extension().and_then(|s| s.to_str()) != Some(FILE_EXTENSION) {
                continue;
            }
            if let Ok(document) = read_document(&path) {
                let name = document
                    .template_name
                    .clone()
                    .or_else(|| path.file_stem().map(|s| s.to_string_lossy().to_string()))
                    .unwrap_or_else(|| "Template".into());
                templates.push((name, document));
            }
        }
        templates.sort_by(|a, b| a.0.to_lowercase().cmp(&b.0.to_lowercase()));
        templates
    }

    pub fn delete_template(&self, name: &str) -> Result<()> {
        let Ok(entries) = fs::read_dir(self.templates_dir()) else { return Ok(()) };
        for entry in entries.flatten() {
            let path = entry.path();
            if read_document(&path)
                .ok()
                .and_then(|doc| doc.template_name)
                .as_deref()
                == Some(name)
            {
                fs::remove_file(path)?;
                return Ok(());
            }
        }
        Ok(())
    }

    pub fn save_image(&self, file_name: &str, bytes: &[u8]) -> Result<String> {
        fs::create_dir_all(self.images_dir())?;
        let clean = sanitized_filename(file_name);
        let mut url = self.images_dir().join(&clean);
        let mut counter = 2;
        while url.exists() {
            let stem = Path::new(&clean)
                .file_stem()
                .map(|s| s.to_string_lossy().to_string())
                .unwrap_or_else(|| "image".into());
            let extension = Path::new(&clean)
                .extension()
                .map(|s| format!(".{}", s.to_string_lossy()))
                .unwrap_or_default();
            url = self.images_dir().join(format!("{stem}-{counter}{extension}"));
            counter += 1;
        }
        fs::write(&url, bytes)?;
        Ok(url.file_name().unwrap().to_string_lossy().to_string())
    }

    pub fn resolve_image(&self, name: &str) -> Option<PathBuf> {
        let clean = Path::new(name).file_name()?.to_string_lossy().to_string();
        if clean.is_empty() {
            return None;
        }
        let direct = self.images_dir().join(&clean);
        if direct.exists() {
            return Some(direct);
        }
        if clean.contains('.') {
            return None;
        }
        for extension in IMAGE_EXTENSIONS {
            let candidate = self.images_dir().join(format!("{clean}.{extension}"));
            if candidate.exists() {
                return Some(candidate);
            }
        }
        if let Ok(path) = Path::new(name).canonicalize() {
            if path.starts_with(&self.folder) {
                return Some(path);
            }
        }
        None
    }

    /// Removes images that no live, trashed, saved-template, backup or version
    /// document uses. Returns the names that were moved to `.images-trash`.
    ///
    /// Cleanup refuses to run when a note cannot be read: an unreadable note
    /// may reference any image, so moving files then could break it.
    pub fn cleanup_unreferenced_images(&self) -> Result<Vec<String>> {
        let report = self.load_all();
        if let Some(error) = report.errors.first() {
            return message(format!(
                "Some notes couldn’t be read, so no images were removed ({error})."
            ));
        }
        let mut documents = report.documents;
        documents.extend(self.trashed_documents());
        documents.extend(self.templates().into_iter().map(|(_, document)| StoredDocument {
            document,
            url: PathBuf::new(),
            folder: String::new(),
        }));
        documents.extend(self.backed_up_documents());
        documents.extend(self.version_documents());

        let mut referenced = BTreeSet::new();
        for stored in &documents {
            for item in &stored.document.items {
                if let Some(image) = item.image_data() {
                    record_image_reference(&image.file_name, &mut referenced);
                }
                if let Some(paragraph) = item.paragraph_data() {
                    record_inline_image_references(&paragraph.markdown, &mut referenced);
                }
                if let Some(text_box) = item.text_box_data() {
                    record_inline_image_references(&text_box.text, &mut referenced);
                }
            }
        }
        let trash = self.folder.join(".images-trash");
        let Ok(entries) = fs::read_dir(self.images_dir()) else { return Ok(Vec::new()) };
        let mut removed = Vec::new();
        for entry in entries.flatten() {
            let name = entry.file_name().to_string_lossy().to_string();
            let stem = Path::new(&name)
                .file_stem()
                .map(|s| s.to_string_lossy().to_string())
                .unwrap_or_default();
            if referenced.contains(&name) || referenced.contains(&stem) {
                continue;
            }
            let _ = fs::create_dir_all(&trash);
            if fs::rename(entry.path(), trash.join(&name)).is_ok() {
                removed.push(name);
            }
        }
        Ok(removed)
    }

    fn backed_up_documents(&self) -> Vec<StoredDocument> {
        self.documents_in(&self.backups_dir())
    }

    fn version_documents(&self) -> Vec<StoredDocument> {
        let Ok(entries) = fs::read_dir(self.versions_dir()) else { return Vec::new() };
        let mut documents = Vec::new();
        for entry in entries.flatten() {
            if entry.file_type().map(|kind| kind.is_dir()).unwrap_or(false) {
                documents.extend(self.documents_in(&entry.path()));
            }
        }
        documents
    }

    pub fn import_image(&self, source: &Path) -> Result<ImageData> {
        let name = source
            .file_name()
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or_else(|| "image.png".into());
        let bytes = fs::read(source)?;
        let saved = self.save_image(&name, &bytes)?;
        Ok(ImageData { file_name: saved, alt_text: String::new() })
    }

    pub fn recent_notes(&self, limit: usize) -> Vec<StoredDocument> {
        self.load_all().documents.into_iter().take(limit).collect()
    }
}

fn record_inline_image_references(source: &str, referenced: &mut BTreeSet<String>) {
    for token in crate::markdown::parse_inline(source) {
        record_inline_image_token(&token, referenced);
    }
}

fn record_inline_image_token(
    token: &crate::markdown::Inline,
    referenced: &mut BTreeSet<String>,
) {
    use crate::markdown::Inline;
    match token {
        Inline::Image { source, .. } => record_image_reference(source, referenced),
        Inline::Emphasis(children)
        | Inline::Strong(children)
        | Inline::Strike(children)
        | Inline::Highlight(children) => {
            for child in children {
                record_inline_image_token(child, referenced);
            }
        }
        Inline::Link { text, .. } => {
            for child in text {
                record_inline_image_token(child, referenced);
            }
        }
        _ => {}
    }
}

fn record_image_reference(raw: &str, referenced: &mut BTreeSet<String>) {
    let value = raw.trim();
    if value.is_empty() {
        return;
    }
    referenced.insert(value.to_string());
    if let Some(name) = Path::new(value).file_name().and_then(|name| name.to_str()) {
        referenced.insert(name.to_string());
        if let Some(stem) = Path::new(name).file_stem().and_then(|stem| stem.to_str()) {
            referenced.insert(stem.to_string());
        }
    }
}

fn read_document(path: &Path) -> Result<CanvasDocument> {
    let data = fs::read(path)?;
    match serde_json::from_slice::<CanvasDocument>(&data) {
        Ok(document) => Ok(document),
        Err(error) => {
            // Recover the readable fields of a partly-corrupt document.
            let value: serde_json::Value = serde_json::from_slice(&data)?;
            let object = value
                .as_object()
                .ok_or_else(|| RepoError(format!("{error}")))?;
            let mut document = CanvasDocument::default();
            if let Some(title) = object.get("title").and_then(|v| v.as_str()) {
                document.title = title.to_string();
            }
            if let Some(id) = object
                .get("id")
                .and_then(|v| v.as_str())
                .and_then(|v| Uuid::parse_str(v).ok())
            {
                document.id = id;
            }
            if let Some(items) = object.get("items").and_then(|v| v.as_array()) {
                for item in items {
                    if let Ok(item) = serde_json::from_value::<crate::models::CanvasItem>(item.clone()) {
                        document.items.push(item);
                    }
                }
            }
            if document.items.is_empty() && document.title == "Untitled" {
                return Err(RepoError(error.to_string()));
            }
            Ok(document)
        }
    }
}

pub fn sanitized_filename(name: &str) -> String {
    let mut clean: String = name
        .chars()
        .map(|character| match character {
            '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|' | '\n' | '\r' | '\t' => '-',
            character if character.is_control() => '-',
            other => other,
        })
        .collect();
    while clean.contains("--") {
        clean = clean.replace("--", "-");
    }
    let clean = clean
        .trim()
        .trim_matches('.')
        .trim_end_matches(['-', ' '])
        .to_string();
    let clean = clean.chars().take(64).collect::<String>();
    if clean.is_empty() {
        "Untitled".into()
    } else {
        clean
    }
}

pub fn normalize_folder_path(path: &str) -> String {
    path.split('/')
        .filter(|part| !part.is_empty() && *part != "." && *part != "..")
        .collect::<Vec<_>>()
        .join("/")
}

fn unique_url(directory: &Path, base: &str, id: Option<Uuid>) -> PathBuf {
    let candidate = directory.join(format!("{base}.{FILE_EXTENSION}"));
    if !candidate.exists() {
        return candidate;
    }
    if let Some(id) = id {
        if read_document(&candidate).map(|doc| doc.id == id).unwrap_or(false) {
            return candidate;
        }
    }
    let mut counter = 2;
    loop {
        let candidate = directory.join(format!("{base} ({counter}).{FILE_EXTENSION}"));
        if !candidate.exists() {
            return candidate;
        }
        if let Some(id) = id {
            if read_document(&candidate).map(|doc| doc.id == id).unwrap_or(false) {
                return candidate;
            }
        }
        counter += 1;
        if counter > 9999 {
            return directory.join(format!("{base}-{}.{FILE_EXTENSION}", Uuid::new_v4()));
        }
    }
}

fn backup_file(url: &Path, directory: &Path) -> Result<()> {
    let base = url
        .file_stem()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "Untitled".into());
    fs::create_dir_all(directory)?;
    let now: DateTime<Utc> = Utc::now();
    let name = format!("{base}-{}.{}", now.format("%Y%m%d-%H%M%S-%3f"), FILE_EXTENSION);
    fs::copy(url, directory.join(name))?;

    // Keep the five newest backups for this note.
    let Ok(entries) = fs::read_dir(&directory) else { return Ok(()) };
    let mut backups: Vec<PathBuf> = entries
        .flatten()
        .map(|entry| entry.path())
        .filter(|path| {
            path.file_name()
                .map(|name| name.to_string_lossy().starts_with(&format!("{base}-")))
                .unwrap_or(false)
                && path.extension().and_then(|s| s.to_str()) == Some(FILE_EXTENSION)
        })
        .collect();
    backups.sort_by(|a, b| b.file_name().cmp(&a.file_name()));
    for old in backups.into_iter().skip(5) {
        let _ = fs::remove_file(old);
    }
    Ok(())
}

fn copy_dir_all(from: &Path, to: &Path) -> Result<()> {
    if from.is_dir() {
        fs::create_dir_all(to)?;
        for entry in fs::read_dir(from)? {
            let entry = entry?;
            copy_dir_all(&entry.path(), &to.join(entry.file_name()))?;
        }
    } else {
        fs::copy(from, to)?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::{CanvasItem, ParagraphData};

    fn repository() -> (tempfile::TempDir, NotesRepository) {
        let directory = tempfile::tempdir().unwrap();
        let repository = NotesRepository::new(directory.path().join("vault"));
        repository.prepare().unwrap();
        (directory, repository)
    }

    fn note(title: &str) -> CanvasDocument {
        let mut document = CanvasDocument::blank();
        document.title = title.into();
        document.items.push(CanvasItem {
            kind: crate::models::ItemKind::paragraph(ParagraphData::new("# Hello")),
            ..CanvasItem::paragraph("", 0.0, 0.0, 600.0)
        });
        document
    }

    #[test]
    fn round_trips_a_document() {
        let (_directory, repository) = repository();
        let document = note("Round trip");
        let url = repository.save(&document, None, "").unwrap();
        let loaded = repository.load_all();
        assert!(loaded.errors.is_empty());
        assert_eq!(loaded.documents.len(), 1);
        assert_eq!(loaded.documents[0].document.id, document.id);
        assert_eq!(loaded.documents[0].url, url);
    }

    #[test]
    fn same_title_gets_unique_file() {
        let (_directory, repository) = repository();
        let first = note("Same");
        let second = note("Same");
        let first_url = repository.save(&first, None, "").unwrap();
        let second_url = repository.save(&second, None, "").unwrap();
        assert_ne!(first_url, second_url);
        assert_eq!(repository.load_all().documents.len(), 2);
    }

    #[test]
    fn saving_backs_up_and_deletes_are_restorable() {
        let (_directory, repository) = repository();
        let mut document = note("Backup me");
        let url = repository.save(&document, None, "").unwrap();
        document.items[0].paragraph_data_mut().unwrap().markdown = "# Changed".into();
        document.updated_at = Utc::now();
        repository.save(&document, Some(&url), "").unwrap();
        assert_eq!(repository.backup_files(&document, Some(&url)).len(), 1);
        let restored = repository.restore_latest_backup(&document, Some(&url)).unwrap();
        assert_eq!(restored.id, document.id);

        repository.delete(&url).unwrap();
        assert_eq!(repository.trashed_documents().len(), 1);
        let restored_url = repository.restore_trash(&repository.trashed_documents()[0].url).unwrap();
        assert!(restored_url.exists());
    }

    #[test]
    fn folders_are_safe_and_listed() {
        let (_directory, repository) = repository();
        let path = repository.create_folder("Research", "").unwrap();
        assert_eq!(path, "Research");
        assert!(repository.folder_url("../../etc").unwrap().starts_with(&repository.folder));
        let document = note("Nested");
        repository.save(&document, None, &path).unwrap();
        assert_eq!(repository.list_folders(), vec!["Research"]);
        assert_eq!(repository.load_all().documents[0].folder, "Research");
        assert!(repository.remove_empty_folder(&path).is_err());
    }

    #[test]
    fn templates_and_images_work() {
        let (_directory, repository) = repository();
        repository.save_template(&note("Daily"), "Daily Template").unwrap();
        assert_eq!(repository.templates()[0].0, "Daily Template");
        let image = repository.save_image("photo.png", &[1, 2, 3]).unwrap();
        assert_eq!(repository.resolve_image(&image).unwrap().exists(), true);
        assert_eq!(repository.resolve_image("photo").unwrap().file_name().unwrap(), "photo.png");
    }

    #[test]
    fn sanitizes_titles() {
        assert_eq!(sanitized_filename("A/B: C"), "A-B- C");
        assert_eq!(sanitized_filename("   "), "Untitled");
    }

    #[test]
    fn image_cleanup_keeps_referenced_files() {
        let (_directory, repository) = repository();
        let kept = repository.save_image("keep.png", &[1]).unwrap();
        let removed = repository.save_image("gone.png", &[2]).unwrap();
        let mut document = note("Images");
        document.items.push(CanvasItem::image(
            ImageData { file_name: kept.clone(), alt_text: String::new() },
            0.0,
            0.0,
            100.0,
            100.0,
        ));
        repository.save(&document, None, "").unwrap();
        let removed_names = repository.cleanup_unreferenced_images().unwrap();
        assert!(removed_names.contains(&removed));
        assert!(repository.resolve_image(&kept).is_some());
        assert!(repository.resolve_image(&removed).is_none());
    }

    #[test]
    fn image_cleanup_keeps_inline_and_prefixed_references() {
        let (_directory, repository) = repository();
        let kept = repository.save_image("keep.png", &[1]).unwrap();
        let embedded = repository.save_image("prefixed.png", &[2]).unwrap();
        let mut document = note("Inline images");
        document.items.push(CanvasItem::paragraph(
            "See ![photo](images/keep.png) and ![[prefixed.png|300]].",
            0.0,
            0.0,
            600.0,
        ));
        repository.save(&document, None, "").unwrap();
        let removed = repository.cleanup_unreferenced_images().unwrap();
        assert!(!removed.contains(&kept));
        assert!(!removed.contains(&embedded));
        assert!(repository.resolve_image(&kept).is_some());
        assert!(repository.resolve_image(&embedded).is_some());
    }

    #[test]
    fn image_cleanup_keeps_images_used_by_versions() {
        let (_directory, repository) = repository();
        let kept = repository.save_image("versioned.png", &[1]).unwrap();
        let mut document = note("Versioned images");
        document.items.push(CanvasItem::image(
            ImageData { file_name: kept.clone(), alt_text: String::new() },
            0.0,
            0.0,
            100.0,
            100.0,
        ));
        let url = repository.save(&document, None, "").unwrap();
        let store = crate::versions::VersionStore::new(repository.versions_dir());
        assert!(store.capture(&document, Some("with image")).unwrap().is_some());

        document.items.retain(|item| item.image_data().is_none());
        repository.save(&document, Some(&url), "").unwrap();
        let removed = repository.cleanup_unreferenced_images().unwrap();
        assert!(!removed.contains(&kept));
        assert!(repository.resolve_image(&kept).is_some());
    }

    #[test]
    fn image_cleanup_stops_when_a_note_is_unreadable() {
        let (_directory, repository) = repository();
        let image = repository.save_image("keep.png", &[1]).unwrap();
        fs::write(repository.folder.join("broken.inkdown"), b"not json").unwrap();
        assert!(repository.cleanup_unreferenced_images().is_err());
        assert!(repository.resolve_image(&image).is_some());
    }

    #[test]
    fn permanent_delete_removes_version_history() {
        let (_directory, repository) = repository();
        let document = note("Versioned");
        let url = repository.save(&document, None, "").unwrap();
        let store = crate::versions::VersionStore::new(repository.versions_dir());
        assert!(store.capture(&document, Some("kept")).unwrap().is_some());
        repository.delete(&url).unwrap();
        let trashed = repository.trashed_documents();
        repository.delete_permanently(&trashed[0].url).unwrap();
        assert!(store.snapshots(document.id).is_empty());
    }
}

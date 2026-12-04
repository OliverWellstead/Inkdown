//! The vault engine used by the SwiftUI app.
//!
//! Documents are handled as JSON text rather than typed models. The Swift app
//! owns the document model for rendering, and passing its encoded JSON through
//! unchanged means fields added by a newer build survive a save even if this
//! backend does not know about them.

use chrono::{Local, TimeZone};
use serde_json::{json, Value};
use std::collections::BTreeSet;
use std::fmt;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime};
use uuid::Uuid;

pub const FILE_EXTENSION: &str = "inkdown";
const IMAGES_FOLDER: &str = "images";
const TRASH_FOLDER: &str = ".trash";
const BACKUPS_FOLDER: &str = ".backups";
const TEMPLATES_FOLDER: &str = ".templates";
const IMAGE_EXTENSIONS: [&str; 10] = [
    "png", "jpg", "jpeg", "gif", "heic", "tiff", "webp", "svg", "avif", "bmp",
];
const BACKUP_INTERVAL: Duration = Duration::from_secs(5 * 60);
const MAX_BACKUPS: usize = 5;
const MAX_FILENAME_CHARS: usize = 64;

#[derive(Debug)]
pub struct BackendError(pub String);

impl fmt::Display for BackendError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        formatter.write_str(&self.0)
    }
}

impl std::error::Error for BackendError {}

impl From<io::Error> for BackendError {
    fn from(error: io::Error) -> Self {
        Self(error.to_string())
    }
}

impl From<serde_json::Error> for BackendError {
    fn from(error: serde_json::Error) -> Self {
        Self(error.to_string())
    }
}

pub type Result<T> = std::result::Result<T, BackendError>;

fn fail<T>(message: impl Into<String>) -> Result<T> {
    Err(BackendError(message.into()))
}

struct TextDocument {
    text: String,
    url: PathBuf,
}

struct DocumentMeta {
    id: Uuid,
    title: String,
}

pub struct Vault {
    root: PathBuf,
}

impl Vault {
    pub fn new(path: impl Into<PathBuf>) -> Self {
        Self { root: path.into() }
    }

    fn images_dir(&self) -> PathBuf {
        self.root.join(IMAGES_FOLDER)
    }

    fn trash_dir(&self) -> PathBuf {
        self.root.join(TRASH_FOLDER)
    }

    fn backups_dir(&self) -> PathBuf {
        self.root.join(BACKUPS_FOLDER)
    }

    fn templates_dir(&self) -> PathBuf {
        self.root.join(TEMPLATES_FOLDER)
    }

    /// Creates the vault and its image store, and returns the stable marker.
    pub fn prepare(&self) -> Result<String> {
        fs::create_dir_all(&self.root)?;
        fs::create_dir_all(self.images_dir())?;
        let marker = self.root.join(".inkdown-vault");
        if let Ok(existing) = fs::read_to_string(&marker) {
            let existing = existing.trim();
            if !existing.is_empty() {
                return Ok(existing.to_string());
            }
        }
        let identifier = Uuid::new_v4().to_string();
        fs::write(&marker, &identifier)?;
        Ok(identifier)
    }

    pub fn folder_url(&self, folder: &str) -> Result<PathBuf> {
        let clean = normalize_folder_path(folder);
        let mut path = self.root.clone();
        for part in clean.split('/') {
            if !part.is_empty() {
                path.push(part);
            }
        }
        Ok(path)
    }

    /// Folder path relative to the vault root; empty at the top level.
    /// `url` is the note file, so its parent directory is the folder.
    pub fn folder_path(&self, url: &Path) -> String {
        let parent = url.parent().unwrap_or(url);
        self.relative_directory_path(parent)
    }

    /// Relative path of a directory below the vault root; empty at the top.
    fn folder_path_for_directory(&self, url: &Path) -> String {
        self.relative_directory_path(url)
    }

    fn relative_directory_path(&self, url: &Path) -> String {
        let root = fs::canonicalize(&self.root).unwrap_or_else(|_| self.root.clone());
        let directory = fs::canonicalize(url).unwrap_or_else(|_| url.to_path_buf());
        match directory.strip_prefix(&root) {
            Ok(relative) => relative.to_string_lossy().replace('\\', "/"),
            Err(_) => String::new(),
        }
    }

    pub fn load_all(&self) -> Result<Value> {
        self.prepare()?;
        let mut paths = Vec::new();
        let mut errors = Vec::new();
        self.collect_notes(&self.root, true, &mut paths, &mut errors);
        paths.sort();
        let documents = paths
            .iter()
            .filter_map(|path| match fs::read_to_string(path) {
                Ok(text) => Some(json!({
                    "text": text,
                    "url": path.to_string_lossy(),
                    "folder": self.folder_path(path),
                })),
                Err(error) => {
                    errors.push(format!(
                        "Couldn’t read {}: {error}",
                        path.file_name()
                            .map(|name| name.to_string_lossy().to_string())
                            .unwrap_or_default()
                    ));
                    None
                }
            })
            .collect::<Vec<_>>();
        Ok(json!({ "documents": documents, "errors": errors }))
    }

    fn collect_notes(
        &self,
        directory: &Path,
        is_root: bool,
        paths: &mut Vec<PathBuf>,
        errors: &mut Vec<String>,
    ) {
        let Ok(entries) = fs::read_dir(directory) else {
            if !is_root {
                errors.push(format!(
                    "Couldn’t read {}.",
                    directory.to_string_lossy()
                ));
            }
            return;
        };
        for entry in entries.flatten() {
            let name = entry.file_name().to_string_lossy().to_string();
            if name.starts_with('.') {
                continue;
            }
            let Ok(kind) = entry.file_type() else {
                continue;
            };
            if kind.is_symlink() {
                continue;
            }
            if kind.is_dir() {
                if is_root && name == IMAGES_FOLDER {
                    continue;
                }
                self.collect_notes(&entry.path(), false, paths, errors);
            } else if kind.is_file() && has_note_extension(&entry.path()) {
                paths.push(entry.path());
            }
        }
    }

    pub fn save(
        &self,
        text: &str,
        existing: Option<&Path>,
        folder: &str,
        rename_file: bool,
    ) -> Result<Value> {
        self.prepare()?;
        let meta = document_meta(text)?;
        let directory = self.folder_url(folder)?;
        fs::create_dir_all(&directory)?;

        let existing = existing.map(Path::to_path_buf);
        if let Some(path) = &existing {
            if !path.is_absolute() {
                return fail("The note path is not absolute.");
            }
            let root = fs::canonicalize(&self.root)?;
            let parent = path.parent().unwrap_or(path);
            let resolved = fs::canonicalize(parent).unwrap_or_else(|_| parent.to_path_buf());
            if !resolved.starts_with(&root) {
                return fail("The note is outside the notes folder.");
            }
        }

        let desired_base = sanitized_filename(&meta.title);
        let same_folder = existing
            .as_ref()
            .and_then(|path| path.parent())
            .map(|parent| same_path(parent, &directory))
            .unwrap_or(false);
        let target = if let Some(path) = &existing {
            let existing_base = path
                .file_stem()
                .map(|stem| stem.to_string_lossy().to_string())
                .unwrap_or_default();
            let matches_title = existing_base == desired_base
                || existing_base.starts_with(&format!("{desired_base} ("));
            if same_folder && (matches_title || !rename_file) {
                path.clone()
            } else {
                unique_url(&directory, &desired_base, meta.id)
            }
        } else {
            unique_url(&directory, &desired_base, meta.id)
        };

        if target.exists() {
            let current = fs::read(&target)?;
            if existing.as_ref() == Some(&target) && current == text.as_bytes() {
                return Ok(json!({
                    "url": target.to_string_lossy(),
                    "skipped": true,
                }));
            }
            self.backup_file(&target)?;
        }

        write_atomic(&target, text.as_bytes())?;
        if let Some(old) = &existing {
            if old != &target && old.exists() {
                let _ = fs::remove_file(old);
            }
        }
        Ok(json!({
            "url": target.to_string_lossy(),
            "skipped": false,
        }))
    }

    pub fn delete(&self, url: &Path) -> Result<Value> {
        let trash = self.trash_dir();
        // Keep the note's folder relative to the vault root so restoring it
        // recreates the library structure instead of dumping it at the top.
        let relative_parent = url
            .parent()
            .and_then(|parent| parent.strip_prefix(&self.root).ok())
            .map(Path::to_path_buf)
            .unwrap_or_default();
        let directory = trash.join(relative_parent);
        fs::create_dir_all(&directory)?;
        let base = file_stem(url);
        let mut destination = directory.join(format!("{base}.{FILE_EXTENSION}"));
        let mut counter = 2;
        while destination.exists() {
            destination = directory.join(format!("{base}-{counter}.{FILE_EXTENSION}"));
            counter += 1;
        }
        fs::rename(url, &destination)?;
        Ok(json!({ "url": destination.to_string_lossy() }))
    }

    pub fn delete_permanently(&self, url: &Path) -> Result<Value> {
        let id = fs::read_to_string(url)
            .ok()
            .and_then(|text| document_id(&text));
        fs::remove_file(url)?;
        if let Some(id) = id {
            self.delete_backups_for(id);
        }
        Ok(Value::Null)
    }

    pub fn delete_backups_for_id(&self, id: Uuid) -> Result<Value> {
        self.delete_backups_for(id);
        Ok(Value::Null)
    }

    fn delete_backups_for(&self, id: Uuid) {
        let Ok(entries) = fs::read_dir(self.backups_dir()) else {
            return;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            if !has_note_extension(&path) {
                continue;
            }
            let Ok(text) = fs::read_to_string(&path) else {
                continue;
            };
            if document_id(&text) == Some(id) {
                let _ = fs::remove_file(path);
            }
        }
    }

    pub fn trashed_documents(&self) -> Value {
        let trash = self.trash_dir();
        let documents = self
            .read_text_documents(&trash)
            .into_iter()
            .map(|document| {
                let folder = document
                    .url
                    .parent()
                    .and_then(|parent| parent.strip_prefix(&trash).ok())
                    .map(|path| path.to_string_lossy().to_string())
                    .unwrap_or_default();
                json!({
                    "text": document.text,
                    "url": document.url.to_string_lossy(),
                    "folder": folder,
                })
            })
            .collect::<Vec<_>>();
        json!({ "documents": documents })
    }

    pub fn backed_up_documents(&self) -> Value {
        let documents = self
            .read_text_documents(&self.backups_dir())
            .into_iter()
            .map(|document| {
                json!({
                    "text": document.text,
                    "url": document.url.to_string_lossy(),
                    "folder": "",
                })
            })
            .collect::<Vec<_>>();
        json!({ "documents": documents })
    }

    fn read_text_documents(&self, directory: &Path) -> Vec<TextDocument> {
        let mut documents = Vec::new();
        self.collect_text_documents(directory, &mut documents);
        documents.sort_by(|a, b| a.url.cmp(&b.url));
        documents
    }

    fn collect_text_documents(&self, directory: &Path, documents: &mut Vec<TextDocument>) {
        let Ok(entries) = fs::read_dir(directory) else {
            return;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            if entry.file_name().to_string_lossy().starts_with('.') {
                continue;
            }
            if entry.file_type().map(|kind| kind.is_dir()).unwrap_or(false) {
                self.collect_text_documents(&path, documents);
                continue;
            }
            if !has_note_extension(&path) {
                continue;
            }
            if let Ok(text) = fs::read_to_string(&path) {
                documents.push(TextDocument { text, url: path });
            }
        }
    }

    pub fn restore_trash(&self, url: &Path) -> Result<Value> {
        let trash = fs::canonicalize(self.trash_dir()).unwrap_or_else(|_| self.trash_dir());
        let source = fs::canonicalize(url).unwrap_or_else(|_| url.to_path_buf());
        let relative = match source.strip_prefix(&trash) {
            Ok(relative) if has_note_extension(relative) => relative.to_path_buf(),
            _ => return fail("That note is not in the trash."),
        };
        // The relative path under .trash mirrors the note's original folder.
        let destination = self.root.join(&relative);
        let directory = destination
            .parent()
            .map(Path::to_path_buf)
            .unwrap_or_else(|| self.root.clone());
        fs::create_dir_all(&directory)?;
        let base = file_stem(&destination);
        let mut target = destination;
        let mut counter = 2;
        while target.exists() {
            target = directory.join(format!("{base}-{counter}.{FILE_EXTENSION}"));
            counter += 1;
        }
        fs::rename(&source, &target)?;
        Ok(json!({ "url": target.to_string_lossy() }))
    }

    pub fn restore_all_trash(&self) -> Result<Value> {
        let mut restored = Vec::new();
        for document in self.read_text_documents(&self.trash_dir()) {
            let value = self.restore_trash(&document.url)?;
            if let Some(url) = value.get("url").and_then(Value::as_str) {
                restored.push(url.to_string());
            }
        }
        Ok(json!({ "urls": restored }))
    }

    pub fn empty_trash(&self) -> Result<Value> {
        let documents = self.read_text_documents(&self.trash_dir());
        let mut ids = Vec::new();
        for document in &documents {
            if let Some(id) = document_id(&document.text) {
                ids.push(id);
            }
        }
        for document in &documents {
            fs::remove_file(&document.url)?;
        }
        for id in ids {
            self.delete_backups_for(id);
        }
        Ok(json!({ "removed": documents.len() }))
    }

    pub fn backup_files(&self, title: &str, current: Option<&Path>) -> Value {
        let mut bases = vec![sanitized_filename(title)];
        if let Some(current) = current {
            let base = file_stem(current);
            if !bases.contains(&base) {
                bases.push(base);
            }
        }
        let mut matches: Vec<(PathBuf, SystemTime)> = Vec::new();
        let Ok(entries) = fs::read_dir(self.backups_dir()) else {
            return json!({ "urls": Vec::<String>::new() });
        };
        for entry in entries.flatten() {
            let path = entry.path();
            if !has_note_extension(&path) {
                continue;
            }
            let stem = file_stem(&path);
            let belongs = bases.iter().any(|base| {
                stem.strip_prefix(&format!("{base}-"))
                    .map(is_timestamp_suffix)
                    .unwrap_or(false)
            });
            if !belongs {
                continue;
            }
            let modified = fs::metadata(&path)
                .and_then(|meta| meta.modified())
                .unwrap_or(SystemTime::UNIX_EPOCH);
            matches.push((path, modified));
        }
        matches.sort_by(|a, b| {
            b.1.cmp(&a.1)
                .then_with(|| b.0.file_name().cmp(&a.0.file_name()))
        });
        json!({
            "urls": matches
                .into_iter()
                .map(|(path, _)| path.to_string_lossy().to_string())
                .collect::<Vec<_>>(),
        })
    }

    fn backup_file(&self, url: &Path) -> Result<()> {
        let base = file_stem(url);
        let existing = self.backup_files_for_base(&base);
        if let Some(newest) = existing.first() {
            if let Ok(modified) = fs::metadata(newest).and_then(|meta| meta.modified()) {
                if SystemTime::now()
                    .duration_since(modified)
                    .unwrap_or_default()
                    < BACKUP_INTERVAL
                {
                    return Ok(());
                }
            }
        }

        fs::create_dir_all(self.backups_dir())?;
        let stamp = Local::now().format("%Y%m%d-%H%M%S-%3f").to_string();
        let mut destination = self
            .backups_dir()
            .join(format!("{base}-{stamp}.{FILE_EXTENSION}"));
        let mut counter = 2;
        while destination.exists() {
            destination = self
                .backups_dir()
                .join(format!("{base}-{stamp}-{counter}.{FILE_EXTENSION}"));
            counter += 1;
        }
        fs::copy(url, &destination)?;
        for old in self.backup_files_for_base(&base).into_iter().skip(MAX_BACKUPS) {
            let _ = fs::remove_file(old);
        }
        Ok(())
    }

    fn backup_files_for_base(&self, base: &str) -> Vec<PathBuf> {
        let Ok(entries) = fs::read_dir(self.backups_dir()) else {
            return Vec::new();
        };
        let mut files: Vec<(PathBuf, SystemTime)> = Vec::new();
        for entry in entries.flatten() {
            let path = entry.path();
            if !has_note_extension(&path) {
                continue;
            }
            let stem = file_stem(&path);
            let belongs = stem
                .strip_prefix(&format!("{base}-"))
                .map(is_timestamp_suffix)
                .unwrap_or(false);
            if !belongs {
                continue;
            }
            let modified = fs::metadata(&path)
                .and_then(|meta| meta.modified())
                .unwrap_or(SystemTime::UNIX_EPOCH);
            files.push((path, modified));
        }
        files.sort_by(|a, b| {
            b.1.cmp(&a.1)
                .then_with(|| b.0.file_name().cmp(&a.0.file_name()))
        });
        files.into_iter().map(|(path, _)| path).collect()
    }

    pub fn list_folders(&self) -> Result<Value> {
        self.prepare()?;
        let mut folders = BTreeSet::new();
        let mut stack = vec![self.root.clone()];
        while let Some(directory) = stack.pop() {
            let Ok(entries) = fs::read_dir(&directory) else {
                continue;
            };
            for entry in entries.flatten() {
                let name = entry.file_name().to_string_lossy().to_string();
                if name.starts_with('.') {
                    continue;
                }
                let Ok(kind) = entry.file_type() else {
                    continue;
                };
                if kind.is_symlink() {
                    continue;
                }
                if kind.is_dir() {
                    if directory == self.root && name == IMAGES_FOLDER {
                        continue;
                    }
                    let path = entry.path();
                    if let Ok(relative) = path.strip_prefix(&self.root) {
                        folders.insert(relative.to_string_lossy().replace('\\', "/"));
                    }
                    stack.push(path);
                }
            }
        }
        let mut folders: Vec<String> = folders.into_iter().collect();
        folders.sort_by(|a, b| {
            a.to_lowercase()
                .cmp(&b.to_lowercase())
                .then_with(|| a.cmp(b))
        });
        Ok(json!({ "folders": folders }))
    }

    pub fn create_folder(&self, name: &str, parent: &str) -> Result<Value> {
        self.prepare()?;
        let component = sanitized_filename(name);
        let parent_path = normalize_folder_path(parent);
        let parent_url = self.folder_url(&parent_path)?;
        fs::create_dir_all(&parent_url)?;
        let mut url = parent_url.join(&component);
        let mut counter = 2;
        while url.exists() {
            url = parent_url.join(format!("{component} {counter}"));
            counter += 1;
        }
        fs::create_dir_all(&url)?;
        Ok(json!({ "path": self.folder_path_for_directory(&url) }))
    }

    pub fn move_folder(&self, path: &str, parent: &str) -> Result<Value> {
        self.prepare()?;
        let source_path = normalize_folder_path(path);
        let parent_path = normalize_folder_path(parent);
        if source_path.is_empty() {
            return fail("The notes root can’t be moved.");
        }
        if parent_path == source_path || parent_path.starts_with(&format!("{source_path}/")) {
            return fail("A folder can’t be moved inside itself.");
        }
        let source = self.folder_url(&source_path)?;
        if !source.is_dir() {
            return fail("The folder no longer exists.");
        }
        let destination_parent = self.folder_url(&parent_path)?;
        if same_path(
            source.parent().unwrap_or(&self.root),
            &destination_parent,
        ) {
            return Ok(json!({ "path": source_path }));
        }
        fs::create_dir_all(&destination_parent)?;
        let name = source
            .file_name()
            .map(|name| name.to_string_lossy().to_string())
            .unwrap_or_else(|| "Folder".into());
        let safe_name = if parent_path.is_empty() && name == IMAGES_FOLDER {
            format!("{name} 2")
        } else {
            name
        };
        let mut destination = destination_parent.join(&safe_name);
        let mut counter = 2;
        while destination.exists() {
            destination = destination_parent.join(format!("{safe_name} {counter}"));
            counter += 1;
        }
        fs::rename(&source, &destination)?;
        Ok(json!({ "path": self.folder_path_for_directory(&destination) }))
    }

    pub fn rename_folder(&self, path: &str, name: &str) -> Result<Value> {
        self.prepare()?;
        let source_path = normalize_folder_path(path);
        if source_path.is_empty() {
            return fail("The notes root can’t be renamed.");
        }
        if name.trim().is_empty() {
            return fail("A folder needs a name.");
        }
        let source = self.folder_url(&source_path)?;
        if !source.is_dir() {
            return fail("The folder no longer exists.");
        }
        let component = sanitized_filename(name);
        let current_name = source
            .file_name()
            .map(|name| name.to_string_lossy().to_string())
            .unwrap_or_default();
        if current_name == component {
            return Ok(json!({ "path": source_path }));
        }
        let parent_path = normalize_folder_path(
            source
                .parent()
                .and_then(|parent| parent.strip_prefix(&self.root).ok())
                .map(|parent| parent.to_string_lossy().replace('\\', "/"))
                .unwrap_or_default()
                .as_str(),
        );
        let destination_parent = self.folder_url(&parent_path)?;

        if current_name.eq_ignore_ascii_case(&component) {
            let temporary = destination_parent.join(format!(".rename-{}", Uuid::new_v4()));
            fs::rename(&source, &temporary)?;
            match fs::rename(&temporary, destination_parent.join(&component)) {
                Ok(()) => {
                    return Ok(json!({
                        "path": self.folder_path_for_directory(
                            &destination_parent.join(&component),
                        ),
                    }))
                }
                Err(_) => {
                    let _ = fs::rename(&temporary, &source);
                }
            }
        }

        let mut destination = destination_parent.join(&component);
        let mut counter = 2;
        while destination.exists() {
            destination = destination_parent.join(format!("{component} {counter}"));
            counter += 1;
        }
        fs::rename(&source, &destination)?;
        Ok(json!({ "path": self.folder_path_for_directory(&destination) }))
    }

    pub fn remove_empty_folder(&self, path: &str) -> Result<Value> {
        self.prepare()?;
        let clean = normalize_folder_path(path);
        if clean.is_empty() {
            return fail("The notes root can’t be deleted.");
        }
        let url = self.folder_url(&clean)?;
        if fs::read_dir(&url)?.next().is_some() {
            return fail("The folder still contains notes or folders. Move them out first.");
        }
        fs::remove_dir(url)?;
        Ok(Value::Null)
    }

    pub fn save_template(&self, text: &str, name: &str) -> Result<Value> {
        self.prepare()?;
        fs::create_dir_all(self.templates_dir())?;
        let base = sanitized_filename(name);
        let mut url = self
            .templates_dir()
            .join(format!("{base}.{FILE_EXTENSION}"));
        if url.exists() {
            let existing_name = fs::read_to_string(&url)
                .ok()
                .and_then(|text| template_name(&text));
            if existing_name.as_deref() != Some(name) {
                let mut counter = 2;
                loop {
                    url = self
                        .templates_dir()
                        .join(format!("{base} {counter}.{FILE_EXTENSION}"));
                    if !url.exists() {
                        break;
                    }
                    counter += 1;
                }
            }
        }
        write_atomic(&url, text.as_bytes())?;
        Ok(json!({ "url": url.to_string_lossy() }))
    }

    pub fn templates(&self) -> Value {
        let Ok(entries) = fs::read_dir(self.templates_dir()) else {
            return json!({ "templates": Vec::<Value>::new() });
        };
        let mut templates: Vec<(String, Value)> = Vec::new();
        for entry in entries.flatten() {
            let path = entry.path();
            if !has_note_extension(&path) {
                continue;
            }
            let Ok(text) = fs::read_to_string(&path) else {
                continue;
            };
            let name = template_name(&text).unwrap_or_else(|| file_stem(&path));
            templates.push((
                name.clone(),
                json!({
                    "name": name,
                    "text": text,
                    "url": path.to_string_lossy(),
                }),
            ));
        }
        templates.sort_by(|a, b| {
            a.0.to_lowercase()
                .cmp(&b.0.to_lowercase())
                .then_with(|| a.0.cmp(&b.0))
        });
        json!({
            "templates": templates
                .into_iter()
                .map(|(_, value)| value)
                .collect::<Vec<_>>(),
        })
    }

    pub fn image_files(&self) -> Result<Value> {
        self.prepare()?;
        let Ok(entries) = fs::read_dir(self.images_dir()) else {
            return Ok(json!({ "urls": Vec::<String>::new() }));
        };
        let mut urls: Vec<String> = entries
            .flatten()
            .filter(|entry| entry.file_type().map(|kind| kind.is_file()).unwrap_or(false))
            .map(|entry| entry.path().to_string_lossy().to_string())
            .collect();
        urls.sort();
        Ok(json!({ "urls": urls }))
    }

    pub fn remove_unreferenced_images(&self, referenced: &BTreeSet<String>) -> Result<Value> {
        self.prepare()?;
        let Ok(entries) = fs::read_dir(self.images_dir()) else {
            return Ok(json!({ "removed": Vec::<String>::new() }));
        };
        let mut removed = Vec::new();
        for entry in entries.flatten() {
            let path = entry.path();
            if !entry.file_type().map(|kind| kind.is_file()).unwrap_or(false) {
                continue;
            }
            let extension = path
                .extension()
                .map(|extension| extension.to_string_lossy().to_lowercase())
                .unwrap_or_default();
            if !IMAGE_EXTENSIONS.contains(&extension.as_str()) {
                continue;
            }
            let full = entry.file_name().to_string_lossy().to_string();
            let base = path
                .file_stem()
                .map(|stem| stem.to_string_lossy().to_string())
                .unwrap_or_default();
            if referenced.contains(&base) || referenced.contains(&full) {
                continue;
            }
            fs::remove_file(&path)?;
            removed.push(full);
        }
        Ok(json!({ "removed": removed }))
    }

    pub fn store_image(&self, bytes: &[u8], extension: &str, timestamp: f64) -> Result<Value> {
        self.prepare()?;
        let cleaned: String = extension
            .to_lowercase()
            .chars()
            .filter(|character| character.is_ascii_alphanumeric())
            .collect();
        let extension = if cleaned.is_empty() {
            "png".to_string()
        } else {
            cleaned
        };
        let seconds = timestamp.floor() as i64;
        let nanos = ((timestamp.fract().abs()) * 1_000_000_000.0) as u32;
        let date = Local
            .timestamp_opt(seconds, nanos)
            .single()
            .unwrap_or_else(Local::now);
        let base = format!("image-{}", date.format("%Y%m%d-%H%M%S"));
        let mut name = base.clone();
        let mut counter = 2;
        let mut url = self.images_dir().join(format!("{name}.{extension}"));
        while url.exists() {
            name = format!("{base}-{counter}");
            counter += 1;
            url = self.images_dir().join(format!("{name}.{extension}"));
        }
        write_atomic(&url, bytes)?;
        Ok(json!({ "name": name }))
    }
}

fn normalize_folder_path(path: &str) -> String {
    path.split('/')
        .filter(|part| !part.is_empty() && *part != "." && *part != "..")
        .collect::<Vec<_>>()
        .join("/")
}

fn has_note_extension(path: &Path) -> bool {
    path.extension()
        .and_then(|extension| extension.to_str())
        .map(|extension| extension.eq_ignore_ascii_case(FILE_EXTENSION))
        .unwrap_or(false)
}

fn file_stem(path: &Path) -> String {
    path.file_stem()
        .map(|stem| stem.to_string_lossy().to_string())
        .unwrap_or_else(|| "Untitled".into())
}

fn same_path(left: &Path, right: &Path) -> bool {
    match (fs::canonicalize(left), fs::canonicalize(right)) {
        (Ok(left), Ok(right)) => left == right,
        _ => left == right,
    }
}

fn unique_url(directory: &Path, base: &str, id: Uuid) -> PathBuf {
    let plain = directory.join(format!("{base}.{FILE_EXTENSION}"));
    if !plain.exists() {
        return plain;
    }
    let suffix: String = id
        .to_string()
        .to_uppercase()
        .chars()
        .take(4)
        .collect();
    let mut candidate = directory.join(format!("{base} ({suffix}).{FILE_EXTENSION}"));
    let mut counter = 2;
    while candidate.exists() {
        candidate = directory.join(format!("{base} ({suffix}) {counter}.{FILE_EXTENSION}"));
        counter += 1;
    }
    candidate
}

fn write_atomic(path: &Path, bytes: &[u8]) -> Result<()> {
    let parent = path
        .parent()
        .ok_or_else(|| BackendError("The destination has no parent folder.".into()))?;
    let name = path
        .file_name()
        .map(|name| name.to_string_lossy().to_string())
        .unwrap_or_else(|| "note".into());
    let temporary = parent.join(format!(".{name}.{}.tmp", Uuid::new_v4()));
    fs::write(&temporary, bytes)?;
    if let Err(error) = fs::rename(&temporary, path) {
        let _ = fs::remove_file(&temporary);
        return Err(error.into());
    }
    Ok(())
}

fn document_meta(text: &str) -> Result<DocumentMeta> {
    let value: Value = serde_json::from_str(text)?;
    let object = value
        .as_object()
        .ok_or_else(|| BackendError("The note is not a JSON object.".into()))?;
    let id = object
        .get("id")
        .and_then(Value::as_str)
        .and_then(|value| Uuid::parse_str(value).ok())
        .ok_or_else(|| BackendError("The note is missing a valid document identifier.".into()))?;
    let title = object
        .get("title")
        .and_then(Value::as_str)
        .unwrap_or("Untitled")
        .to_string();
    Ok(DocumentMeta { id, title })
}

fn document_id(text: &str) -> Option<Uuid> {
    serde_json::from_str::<Value>(text)
        .ok()?
        .get("id")?
        .as_str()
        .and_then(|value| Uuid::parse_str(value).ok())
}

fn template_name(text: &str) -> Option<String> {
    serde_json::from_str::<Value>(text)
        .ok()?
        .get("templateName")?
        .as_str()
        .map(|value| value.to_string())
        .filter(|value| !value.trim().is_empty())
}

fn sanitized_filename(name: &str) -> String {
    let mut cleaned: String = name
        .chars()
        .map(|character| {
            if matches!(
                character,
                '/' | '\\' | ':' | '?' | '%' | '*' | '|' | '"' | '<' | '>' | '\n' | '\r' | '\t'
            ) {
                '-'
            } else {
                character
            }
        })
        .collect();
    cleaned = cleaned.trim().to_string();
    while cleaned.contains("  ") {
        cleaned = cleaned.replace("  ", " ");
    }
    while cleaned.starts_with('.') {
        cleaned.remove(0);
    }
    if cleaned.chars().count() > MAX_FILENAME_CHARS {
        cleaned = cleaned
            .chars()
            .take(MAX_FILENAME_CHARS)
            .collect::<String>()
            .trim()
            .to_string();
    }
    if cleaned.is_empty() {
        "Untitled".into()
    } else {
        cleaned
    }
}

/// `YYYYMMDD-HHMMSS-MMM`, the suffix used by timestamped backups.
fn is_timestamp_suffix(suffix: &str) -> bool {
    let characters: Vec<char> = suffix.chars().collect();
    characters.len() == 19
        && characters
            .iter()
            .enumerate()
            .all(|(index, character)| {
                if index == 8 || index == 15 {
                    *character == '-'
                } else {
                    character.is_ascii_digit()
                }
            })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_root(label: &str) -> PathBuf {
        let root = std::env::temp_dir().join(format!("inkdown-vault-{label}-{}", Uuid::new_v4()));
        fs::create_dir_all(&root).unwrap();
        root
    }

    #[test]
    fn creates_a_folder_and_reports_its_relative_path() {
        let root = temp_root("folder");
        let vault = Vault::new(&root);
        let created = vault.create_folder("Archive", "").unwrap();
        assert_eq!(created["path"], "Archive");
        assert_eq!(vault.list_folders().unwrap()["folders"][0], "Archive");
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn trash_round_trip_keeps_the_nested_folder() {
        let root = temp_root("trash");
        let vault = Vault::new(&root);
        vault.prepare().unwrap();
        let created = vault.create_folder("Client X", "Projects").unwrap();
        assert_eq!(created["path"], "Projects/Client X");
        let note = root.join("Projects/Client X/Nested.inkdown");
        fs::write(&note, "{}").unwrap();

        vault.delete(&note).unwrap();
        let trashed = root.join(".trash/Projects/Client X/Nested.inkdown");
        assert!(trashed.exists());

        let restored = vault.restore_trash(&trashed).unwrap()["url"]
            .as_str()
            .unwrap()
            .to_string();
        assert_eq!(Path::new(&restored), note.as_path());
        assert!(note.exists());
        let _ = fs::remove_dir_all(root);
    }
}

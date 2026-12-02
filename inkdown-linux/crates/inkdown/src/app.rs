//! Application shell: menus, vault sidebar, tabs, autosave and dialogs.

use eframe::egui::{
    self, Align, Color32, CornerRadius, Id, Layout, RichText, ScrollArea, Sense, Stroke, Ui, Vec2,
};
use inkdown_core::diff::{self, DiffKind};
use inkdown_core::models::{
    CanvasDocument, CanvasItem, CanvasPageSize, ChartKind, GraphData, ItemKind, TextBoxData,
};
use inkdown_core::note_graph::{self, NoteGraph};
use inkdown_core::repository::NotesRepository;
use inkdown_core::search::{self, SearchHit};
use inkdown_core::versions::VersionStore;
use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::time::{Duration, Instant};
use uuid::Uuid;

use crate::document_view::{self, DocAction, EditorState, InkState, InkTool, TextureCache};
use crate::panels::{self, ChartDraft};
use crate::theme::{self, ColorVision, Palette, ReadingAid};

#[derive(Clone, Debug, Default, serde::Serialize, serde::Deserialize)]
#[serde(default)]
pub struct SessionState {
    pub tabs: Vec<Uuid>,
    pub active: Option<Uuid>,
}

#[derive(Clone, Debug, serde::Serialize, serde::Deserialize)]
#[serde(default)]
pub struct Settings {
    pub dark: bool,
    pub color_vision: ColorVision,
    pub ui_scale: f32,
    pub prose_zoom: f32,
    pub show_sidebar: bool,
    pub autosave_ms: u64,
    pub reading_aid: ReadingAid,
    pub high_contrast: bool,
    pub reduce_transparency: bool,
    pub sessions: HashMap<String, SessionState>,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            dark: false,
            color_vision: ColorVision::Standard,
            ui_scale: 1.0,
            prose_zoom: 1.0,
            show_sidebar: true,
            autosave_ms: 700,
            reading_aid: ReadingAid::Standard,
            high_contrast: false,
            reduce_transparency: false,
            sessions: HashMap::new(),
        }
    }
}

impl Settings {
    fn path() -> PathBuf {
        NotesRepository::settings_path()
            .parent()
            .unwrap_or_else(|| std::path::Path::new("."))
            .join("app.json")
    }

    fn load() -> Self {
        std::fs::read_to_string(Self::path())
            .ok()
            .and_then(|text| serde_json::from_str(&text).ok())
            .unwrap_or_default()
    }

    fn save(&self) {
        let path = Self::path();
        if let Some(parent) = path.parent() {
            let _ = std::fs::create_dir_all(parent);
        }
        if let Ok(text) = serde_json::to_string_pretty(self) {
            let _ = std::fs::write(path, text);
        }
    }
}

struct LoadedNote {
    document: CanvasDocument,
    url: PathBuf,
    folder: String,
}

#[derive(Clone, Debug)]
enum Command {
    New,
    NewFromTemplate(String),
    DailyNote,
    Save,
    SaveTemplate,
    ExportMarkdown,
    ExportHtml,
    ExportPdf,
    ImportImage,
    DeleteNote,
    DuplicateNote,
    ChangeVault,
    OpenVault(PathBuf),
    CopyLibrary,
    Settings,
    Search,
    Versions,
    Outline,
    Properties,
    Backlinks,
    NoteGraph,
    Trash,
    InsertText,
    InsertMath,
    InsertTable,
    InsertChart(ChartKind),
    InsertGraph,
    InsertTextBox,
        InsertInk,
    InsertImage,
    ZoomIn,
    ZoomOut,
    ZoomReset,
    About,
    Shortcuts,
}

#[derive(Clone, Debug)]
enum SidebarAction {
    Open(Uuid),
    New,
    Rename(Uuid),
    Delete(Uuid),
    Duplicate(Uuid),
    ToggleFavorite(Uuid),
    TogglePin(Uuid),
    Move(Uuid, String),
    NewFolder,
    ShowSearch,
    ShowTrash,
    ShowVersions,
    ShowOutline,
    ShowGraph,
    ShowSettings,
}

pub struct InkdownApp {
    repo: NotesRepository,
    notes: Vec<LoadedNote>,
    active: Option<Uuid>,
    tabs: Vec<Uuid>,
    settings: Settings,
    palette: Palette,
    editor: EditorState,
    textures: TextureCache,
    ink: InkState,
    undo: HashMap<Uuid, Vec<CanvasDocument>>,
    redo: HashMap<Uuid, Vec<CanvasDocument>>,
    dirty: HashSet<Uuid>,
    save_deadline: Option<Instant>,
    last_version: HashMap<Uuid, Instant>,
    status: Option<(String, Instant, bool)>,
    sidebar_query: String,
    tag_filter: Option<String>,
    folder_filter: Option<String>,
    favorites_only: bool,
    show_settings: bool,
    show_search: bool,
    show_trash: bool,
    show_versions: bool,
    show_outline: bool,
    show_backlinks: bool,
    show_note_graph: bool,
    show_about: bool,
    show_shortcuts: bool,
    show_clean_images: bool,
    search_query: String,
    search_hits: Vec<SearchHit>,
    replace_text: String,
    note_graph: NoteGraph,
    graph_layout_size: (f32, f32),
    chart_draft: Option<ChartDraft>,
    graph_draft: Option<(Uuid, GraphData)>,
    text_box_draft: Option<(Uuid, String, f64)>,
    new_folder_name: Option<String>,
    rename_target: Option<(Uuid, String)>,
    version_label: String,
    version_diff: Option<PathBuf>,
    recent_vaults: Vec<String>,
    scroll_target: Option<Uuid>,
    show_properties: bool,
    property_rows: Vec<(String, String)>,
    property_new_key: String,
    property_new_value: String,
    property_page_size: inkdown_core::models::CanvasPageSize,
    theme_dirty: bool,
}

impl InkdownApp {
    pub fn new(cc: &eframe::CreationContext<'_>) -> Self {
        crate::theme::install_fonts(&cc.egui_ctx);
        let settings = Settings::load();
        let palette = Palette::for_mode(
            settings.dark,
            settings.color_vision,
            settings.reading_aid,
        )
        .with_accessibility(settings.high_contrast, settings.reduce_transparency);
        theme::apply(&cc.egui_ctx, &palette, settings.ui_scale);

        let vault_settings = NotesRepository::read_settings();
        let recent_vaults = vault_settings.recent_folders.clone();
        let startup = startup_location();
        let folder = startup
            .as_ref()
            .and_then(|path| {
                if path.is_dir() {
                    Some(path.clone())
                } else {
                    Some(
                        path.parent()
                            .filter(|parent| !parent.as_os_str().is_empty())
                            .map(PathBuf::from)
                            .unwrap_or_else(|| PathBuf::from(".")),
                    )
                }
            })
            .or_else(|| {
                (!vault_settings.folder.trim().is_empty())
                    .then(|| PathBuf::from(&vault_settings.folder))
            })
            .unwrap_or_else(NotesRepository::default_folder);
        let repo = NotesRepository::new(folder);
        let _ = repo.prepare();
        let report = repo.load_all();
        let mut notes: Vec<LoadedNote> = report
            .documents
            .into_iter()
            .map(|stored| LoadedNote {
                document: stored.document,
                url: stored.url,
                folder: stored.folder,
            })
            .collect();

        if notes.is_empty() {
            let document = inkdown_core::models::welcome_document();
            let mut url = None;
            let mut folder = String::new();
            if let Ok(saved) = repo.save(&document, None, "") {
                url = Some(saved);
            }
            notes.push(LoadedNote {
                document,
                url: url.unwrap_or_default(),
                folder: std::mem::take(&mut folder),
            });
        }

        notes.sort_by(|a, b| b.document.updated_at.cmp(&a.document.updated_at));
        let startup_active = startup
            .as_ref()
            .filter(|path| path.is_file())
            .and_then(|path| {
                notes
                    .iter()
                    .find(|note| same_path(&note.url, path))
                    .map(|note| note.document.id)
            });
        let session = startup_active
            .is_none()
            .then(|| settings.sessions.get(&repo.folder.display().to_string()).cloned())
            .flatten();
        let mut tabs: Vec<Uuid> = session
            .as_ref()
            .map(|session| {
                session
                    .tabs
                    .iter()
                    .copied()
                    .filter(|id| notes.iter().any(|note| note.document.id == *id))
                    .collect()
            })
            .unwrap_or_default();
        let active = startup_active
            .or_else(|| {
                session
                    .as_ref()
                    .and_then(|session| session.active)
                    .filter(|id| notes.iter().any(|note| note.document.id == *id))
            })
            .or_else(|| notes.first().map(|note| note.document.id));
        if let Some(active) = active {
            if !tabs.contains(&active) {
                tabs.push(active);
            }
        }
        let mut app = Self {
            repo,
            notes,
            active,
            tabs,
            settings,
            palette,
            editor: EditorState::default(),
            textures: TextureCache::default(),
            ink: InkState::default(),
            undo: HashMap::new(),
            redo: HashMap::new(),
            dirty: HashSet::new(),
            save_deadline: None,
            last_version: HashMap::new(),
            status: None,
            sidebar_query: String::new(),
            tag_filter: None,
            folder_filter: None,
            favorites_only: false,
            show_settings: false,
            show_search: false,
            show_trash: false,
            show_versions: false,
            show_outline: false,
            show_backlinks: false,
            show_note_graph: false,
            show_about: false,
            show_shortcuts: false,
            show_clean_images: false,
            search_query: String::new(),
            search_hits: Vec::new(),
            replace_text: String::new(),
            note_graph: NoteGraph::default(),
            graph_layout_size: (0.0, 0.0),
            chart_draft: None,
            graph_draft: None,
            text_box_draft: None,
            new_folder_name: None,
            rename_target: None,
            version_label: String::new(),
            version_diff: None,
            recent_vaults,
            scroll_target: None,
            show_properties: false,
            property_rows: Vec::new(),
            property_new_key: String::new(),
            property_new_value: String::new(),
            property_page_size: CanvasPageSize::A4,
            theme_dirty: false,
        };
        for error in report.errors {
            app.set_status(error, true);
        }
        app
    }

    fn set_status(&mut self, message: impl Into<String>, error: bool) {
        self.status = Some((message.into(), Instant::now(), error));
    }

    fn active_note(&self) -> Option<&LoadedNote> {
        let id = self.active?;
        self.notes.iter().find(|note| note.document.id == id)
    }

    fn active_note_mut(&mut self) -> Option<&mut LoadedNote> {
        let id = self.active?;
        self.notes.iter_mut().find(|note| note.document.id == id)
    }

    /// Apply any in-place paragraph edit before another action replaces the
    /// editor buffer (switching notes, opening a dialog or saving).
    fn commit_active_edit(&mut self) {
        let Some(id) = self.active else { return };
        if self.editor.editing.is_none() {
            return;
        }
        let changed = if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
            document_view::commit_edit(&mut note.document, &mut self.editor)
        } else {
            false
        };
        if changed {
            self.mark_dirty(id);
        }
    }

    fn mark_dirty(&mut self, id: Uuid) {
        self.dirty.insert(id);
        self.save_deadline = Some(Instant::now() + Duration::from_millis(self.settings.autosave_ms));
    }

    fn push_undo(&mut self, id: Uuid) {
        let Some(note) = self.notes.iter().find(|note| note.document.id == id) else { return };
        let stack = self.undo.entry(id).or_default();
        stack.push(note.document.clone());
        if stack.len() > 40 {
            stack.remove(0);
        }
        self.redo.entry(id).or_default().clear();
    }

    fn undo(&mut self) {
        let Some(id) = self.active else { return };
        let Some(previous) = self.undo.get_mut(&id).and_then(|stack| stack.pop()) else {
            self.set_status("Nothing to undo", false);
            return;
        };
        if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
            let current = std::mem::replace(&mut note.document, previous);
            self.redo.entry(id).or_default().push(current);
            self.mark_dirty(id);
        }
    }

    fn redo(&mut self) {
        let Some(id) = self.active else { return };
        let Some(next) = self.redo.get_mut(&id).and_then(|stack| stack.pop()) else {
            self.set_status("Nothing to redo", false);
            return;
        };
        if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
            let current = std::mem::replace(&mut note.document, next);
            self.undo.entry(id).or_default().push(current);
            self.mark_dirty(id);
        }
    }

    fn save_note(&mut self, id: Uuid) {
        let Some(index) = self.notes.iter().position(|note| note.document.id == id) else { return };
        let note = &self.notes[index];
        if note.url.as_os_str().is_empty() {
            return;
        }
        let result = self.repo.save(&note.document, Some(&note.url), &note.folder);
        match result {
            Ok(url) => {
                self.notes[index].url = url;
                self.dirty.remove(&id);
                let document = &self.notes[index].document;
                let last = self.last_version.get(&id).copied();
                if last.is_none_or(|last| last.elapsed() > Duration::from_secs(60)) {
                    let store = VersionStore::new(self.repo.versions_dir());
                    let _ = store.capture(document, None);
                    self.last_version.insert(id, Instant::now());
                }
                if self.dirty.is_empty() {
                    self.set_status("Saved", false);
                }
            }
            Err(error) => self.set_status(format!("Couldn’t save: {error}"), true),
        }
    }

    fn save_all(&mut self) {
        let dirty: Vec<Uuid> = self.dirty.iter().copied().collect();
        for id in dirty {
            self.save_note(id);
        }
        self.save_deadline = if self.dirty.is_empty() {
            None
        } else {
            // Keep retrying a failed or partially completed save instead of
            // silently clearing the deadline.
            Some(Instant::now() + Duration::from_secs(5))
        };
    }

    fn open(&mut self, id: Uuid) {
        if !self.notes.iter().any(|note| note.document.id == id) {
            return;
        }
        let switching = self.active != Some(id);
        if switching {
            self.commit_active_edit();
        }
        self.active = Some(id);
        if !self.tabs.contains(&id) {
            self.tabs.push(id);
        }
        if switching {
            self.editor = EditorState::default();
            self.ink.current = None;
        }
        if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
            note.document.last_opened_at = Some(chrono::Utc::now());
        }
        self.save_session();
    }

    fn save_session(&mut self) {
        let key = self.repo.folder.display().to_string();
        self.settings.sessions.insert(
            key,
            SessionState { tabs: self.tabs.clone(), active: self.active },
        );
        self.settings.save();
    }

    fn open_by_title(&mut self, title: &str) {
        let normalized = title.split('#').next().unwrap_or(title).trim().to_lowercase();
        // Accept an explicit filename (`Note.inkdown`) as well as a title.
        let normalized = normalized.trim_end_matches(".inkdown").to_string();
        if let Some(note) = self.notes.iter().find(|note| {
            note.document.title.to_lowercase() == normalized
                || note
                    .url
                    .file_stem()
                    .map(|stem| stem.to_string_lossy().to_lowercase() == normalized)
                    .unwrap_or(false)
        }) {
            let id = note.document.id;
            self.open(id);
        } else {
            self.set_status(format!("No note named “{title}”"), true);
        }
    }

    fn close_tab(&mut self, id: Uuid) {
        let mut changed = false;
        self.version_diff = None;
        if self.editor.editing.is_some() && self.active == Some(id) {
            if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
                changed = document_view::commit_edit(&mut note.document, &mut self.editor);
            }
        }
        if changed {
            self.mark_dirty(id);
        }
        self.tabs.retain(|tab| *tab != id);
        if self.active == Some(id) {
            self.active = self.tabs.last().copied();
            self.editor = EditorState::default();
        }
        self.save_session();
        if self.dirty.contains(&id) {
            self.save_note(id);
        }
    }

    fn new_note(&mut self, template: Option<CanvasDocument>) {
        let mut document = template.unwrap_or_else(CanvasDocument::blank);
        document.id = Uuid::new_v4();
        document.created_at = chrono::Utc::now();
        document.updated_at = chrono::Utc::now();
        document.title = if document.title.trim().is_empty() { "Untitled".into() } else { document.title };
        document.is_favorite = None;
        document.is_pinned = None;
        document.template_name = None;
        document.last_opened_at = None;
        if document.items.is_empty() {
            document.items.push(CanvasItem::paragraph("", 96.0, 96.0, 602.0));
        }
        let folder = self.folder_filter.clone().unwrap_or_default();
        match self.repo.save(&document, None, &folder) {
            Ok(url) => {
                let id = document.id;
                self.notes.push(LoadedNote { document, url, folder });
                self.open(id);
                self.mark_dirty(id);
                self.push_undo(id);
                if let Some(note) = self.notes.iter().find(|note| note.document.id == id) {
                    let paragraph = note.document.paragraphs().first().map(|item| item.id);
                    if let Some(paragraph) = paragraph {
                        self.editor.editing = Some(paragraph);
                        self.editor.buffer = note
                            .document
                            .item(paragraph)
                            .and_then(|item| item.paragraph_data())
                            .map(|p| p.markdown.clone())
                            .unwrap_or_default();
                        self.editor.focus_request = true;
                    }
                }
            }
            Err(error) => self.set_status(format!("Couldn’t create note: {error}"), true),
        }
    }

    fn open_daily_note(&mut self) {
        let title = chrono::Local::now().format("%Y-%m-%d").to_string();
        let folder = self.folder_filter.clone().unwrap_or_default();
        if let Some(existing) = self
            .notes
            .iter()
            .find(|note| note.document.title == title && note.folder == folder)
        {
            let id = existing.document.id;
            self.open(id);
            return;
        }
        self.new_note(None);
        let Some(id) = self.active else { return };
        let mut paragraph_id = None;
        if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
            note.document.title = title.clone();
            if let Some(item) = note
                .document
                .items
                .iter_mut()
                .find(|item| item.paragraph_data().is_some())
            {
                if let Some(paragraph) = item.paragraph_data_mut() {
                    paragraph.markdown = format!("# {title}\n\n");
                }
                paragraph_id = Some(item.id);
            }
        }
        if let Some(paragraph_id) = paragraph_id {
            self.editor.editing = Some(paragraph_id);
            self.editor.buffer = format!("# {title}\n\n");
            self.editor.focus_request = true;
        }
        self.save_note(id);
        self.set_status(format!("Daily note for {title}"), false);
    }

    fn duplicate_note(&mut self, id: Uuid) {
        let Some(note) = self.notes.iter().find(|note| note.document.id == id) else { return };
        let mut copy = note.document.clone();
        copy.id = Uuid::new_v4();
        copy.title = format!("{} copy", note.document.title);
        copy.created_at = chrono::Utc::now();
        copy.updated_at = chrono::Utc::now();
        copy.is_favorite = None;
        copy.is_pinned = None;
        let folder = note.folder.clone();
        match self.repo.save(&copy, None, &folder) {
            Ok(url) => {
                self.notes.push(LoadedNote { document: copy, url, folder });
                let id = self.notes.last().unwrap().document.id;
                self.open(id);
                self.set_status("Note duplicated", false);
            }
            Err(error) => self.set_status(format!("Couldn’t duplicate: {error}"), true),
        }
    }

    fn delete_note(&mut self, id: Uuid) {
        let Some(note) = self.notes.iter().find(|note| note.document.id == id) else { return };
        let url = note.url.clone();
        let title = note.document.title.clone();
        match self.repo.delete(&url) {
            Ok(()) => {
                self.notes.retain(|note| note.document.id != id);
                self.tabs.retain(|tab| *tab != id);
                self.undo.remove(&id);
                self.dirty.remove(&id);
                if self.active == Some(id) {
                    self.active = self.tabs.last().copied().or_else(|| self.notes.first().map(|n| n.document.id));
                    self.editor = EditorState::default();
                }
                self.set_status(format!("“{title}” moved to Trash"), false);
            }
            Err(error) => self.set_status(format!("Couldn’t delete: {error}"), true),
        }
    }

    fn toggle_favorite(&mut self, id: Uuid) {
        if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
            note.document.is_favorite = match note.document.is_favorite {
                Some(true) => None,
                _ => Some(true),
            };
            note.document.updated_at = chrono::Utc::now();
            self.mark_dirty(id);
        }
    }

    fn toggle_pin(&mut self, id: Uuid) {
        if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
            note.document.is_pinned = match note.document.is_pinned {
                Some(true) => None,
                _ => Some(true),
            };
            self.mark_dirty(id);
        }
    }

    fn move_note(&mut self, id: Uuid, folder: String) {
        let Some(index) = self.notes.iter().position(|note| note.document.id == id) else { return };
        let note = &self.notes[index];
        let result = self.repo.save(&note.document, Some(&note.url), &folder);
        match result {
            Ok(url) => {
                self.notes[index].url = url;
                self.notes[index].folder = folder;
                self.dirty.remove(&id);
                self.set_status("Note moved", false);
            }
            Err(error) => self.set_status(format!("Couldn’t move note: {error}"), true),
        }
    }

    fn rename_note(&mut self, id: Uuid) {
        if let Some(note) = self.notes.iter().find(|note| note.document.id == id) {
            self.rename_target = Some((id, note.document.title.clone()));
        }
    }

    fn commit_rename(&mut self) {
        let Some((id, title)) = self.rename_target.take() else { return };
        let title = title.trim().to_string();
        if title.is_empty() {
            return;
        }
        let Some(index) = self.notes.iter().position(|note| note.document.id == id) else { return };
        self.notes[index].document.title = title;
        self.notes[index].document.updated_at = chrono::Utc::now();
        let note = &self.notes[index];
        if let Ok(url) = self.repo.save(&note.document, Some(&note.url), &note.folder) {
            self.notes[index].url = url;
        }
        self.mark_dirty(id);
    }

    fn insert_item(&mut self, kind: ItemKind, width: f64, height: f64) {
        let Some(id) = self.active else { return };
        self.push_undo(id);
        let layout = self.notes.iter_mut().find(|note| note.document.id == id).map(|note| {
            let paragraph_id = note
                .document
                .paragraphs_sorted()
                .last()
                .map(|item| item.id)
                .unwrap_or_else(|| note.document.ensure_paragraph());
            let y = note
                .document
                .paragraphs_sorted()
                .last()
                .map(|item| item.max_y() + 20.0)
                .unwrap_or(160.0);
            (paragraph_id, y.max(140.0))
        });
        let Some((paragraph_id, y)) = layout else { return };
        let item = CanvasItem {
            id: Uuid::new_v4(),
            x: 96.0,
            y,
            width,
            height,
            kind,
            anchor: Some(inkdown_core::models::CanvasAnchor { paragraph_id, offset_y: 0.0 }),
            group_id: None,
            locked: None,
            layer: None,
        };
        if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
            note.document.items.push(item);
            note.document.updated_at = chrono::Utc::now();
        }
        self.mark_dirty(id);
        self.editor.editing = None;
    }

    fn insert_text_block(&mut self) {
        let Some(id) = self.active else { return };
        self.push_undo(id);
        let y = self
            .notes
            .iter()
            .find(|note| note.document.id == id)
            .map(|note| note.document.max_content_y().max(120.0) + 24.0)
            .unwrap_or(140.0);
        let item = CanvasItem::paragraph("", 96.0, y, 602.0);
        let item_id = item.id;
        if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
            note.document.items.push(item);
            note.document.updated_at = chrono::Utc::now();
        }
        self.editor.editing = Some(item_id);
        self.editor.buffer.clear();
        self.editor.focus_request = true;
        self.mark_dirty(id);
    }

    fn insert_math_block(&mut self) {
        self.insert_text_block();
        let Some(item_id) = self.editor.editing else { return };
        let source = "$$\n\\int_{0}^{\\infty} e^{-x^2}\\,dx = \\frac{\\sqrt{\\pi}}{2}\n$$";
        self.editor.buffer = source.into();
        if let Some(note) = self.active_note_mut() {
            if let Some(item) = note.document.item_mut(item_id) {
                if let Some(paragraph) = item.paragraph_data_mut() {
                    paragraph.markdown = source.into();
                }
            }
        }
    }

    fn insert_image(&mut self) {
        let Some(path) = rfd::FileDialog::new()
            .add_filter("Images", &inkdown_core::repository::IMAGE_EXTENSIONS)
            .pick_file()
        else {
            return;
        };
        match self.repo.import_image(&path) {
            Ok(image) => {
                self.insert_item(ItemKind::image(image), 420.0, 300.0);
                self.textures = TextureCache::default();
            }
            Err(error) => self.set_status(format!("Couldn’t import image: {error}"), true),
        }
    }

    fn apply_doc_actions(&mut self, actions: Vec<DocAction>) {
        let Some(active) = self.active else { return };
        for action in actions {
            match action {
                DocAction::OpenNote(title) => self.open_by_title(&title),
                DocAction::OpenUrl(url) => {
                    if inkdown_core::export::safe_destination(&url) {
                        if open_external(&url) {
                            self.set_status(format!("Opening {url}"), false);
                        } else {
                            self.set_status(
                                format!("No browser or URL handler found for {url}"),
                                true,
                            );
                        }
                    } else {
                        self.set_status(format!("Blocked unsafe link: {url}"), true);
                    }
                }
                DocAction::BeginEdit(_) => {
                    // Snapshot the note before the first keystroke so that an
                    // edit session can be undone after it is committed.
                    self.push_undo(active);
                }
                DocAction::EditChart(id) => {
                    if let Some(note) = self.notes.iter().find(|note| note.document.id == active) {
                        if let Some(chart) = note.document.item(id).and_then(|item| item.chart_data()) {
                            self.chart_draft = Some(ChartDraft::new(id, chart.clone()));
                        }
                    }
                }
                DocAction::EditGraph(id) => {
                    if let Some(note) = self.notes.iter().find(|note| note.document.id == active) {
                        if let Some(graph) = note.document.item(id).and_then(|item| item.graph_data()) {
                            self.graph_draft = Some((id, graph.clone()));
                        }
                    }
                }
                DocAction::EditTextBox(id) => {
                    if let Some(note) = self.notes.iter().find(|note| note.document.id == active) {
                        if let Some(text_box) = note.document.item(id).and_then(|item| item.text_box_data()) {
                            self.text_box_draft =
                                Some((id, text_box.text.clone(), text_box.font_size));
                        }
                    }
                }
                DocAction::DeleteItem(id) => {
                    self.push_undo(active);
                    if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == active) {
                        note.document.remove_item(id);
                    }
                    self.mark_dirty(active);
                }
                DocAction::EraseStroke { id, point, tolerance } => {
                    self.push_undo(active);
                    let point = inkdown_core::models::Vec2::new(point.0, point.1);
                    if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == active) {
                        note.document.erase_drawing(id, point, tolerance);
                        note.document.updated_at = chrono::Utc::now();
                    }
                    self.mark_dirty(active);
                }
                DocAction::DuplicateItem(id) => {
                    let copy = self
                        .notes
                        .iter()
                        .find(|note| note.document.id == active)
                        .and_then(|note| note.document.item(id).cloned());
                    if let Some(mut copy) = copy {
                        copy.id = Uuid::new_v4();
                        copy.x += 24.0;
                        copy.y += 24.0;
                        copy.anchor = None;
                        if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == active) {
                            note.document.items.push(copy);
                        }
                        self.mark_dirty(active);
                    }
                }
                DocAction::Snapshot => { self.push_undo(active); }
                DocAction::AddInk(drawing) => {
                    self.push_undo(active);
                    let item = CanvasItem::drawing(drawing);
                    if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == active) {
                        note.document.items.push(item);
                        note.document.updated_at = chrono::Utc::now();
                    }
                    self.mark_dirty(active);
                }
            }
        }
    }

    fn export_markdown(&mut self) {
        let Some(note) = self.active_note() else { return };
        let default_name = format!("{}.md", inkdown_core::repository::sanitized_filename(&note.document.title));
        let Some(path) = rfd::FileDialog::new()
            .set_file_name(default_name)
            .add_filter("Markdown", &["md"])
            .save_file()
        else {
            return;
        };
        let content = inkdown_core::export::markdown(&note.document);
        match std::fs::write(&path, content) {
            Ok(()) => self.set_status(format!("Exported {}", path.display()), false),
            Err(error) => self.set_status(format!("Export failed: {error}"), true),
        }
    }

    fn export_html(&mut self) {
        let Some(note) = self.active_note() else { return };
        let default_name = format!("{}.html", inkdown_core::repository::sanitized_filename(&note.document.title));
        let Some(path) = rfd::FileDialog::new()
            .set_file_name(default_name)
            .add_filter("HTML", &["html"])
            .save_file()
        else {
            return;
        };
        let content = inkdown_core::export::html(&note.document, self.settings.dark);
        match std::fs::write(&path, content) {
            Ok(()) => self.set_status(format!("Exported {}", path.display()), false),
            Err(error) => self.set_status(format!("Export failed: {error}"), true),
        }
    }

    fn pdf_images_for(&self, document: &CanvasDocument) -> inkdown_core::pdf::PdfImages {
        let mut images = inkdown_core::pdf::PdfImages::new();
        for name in collect_pdf_image_names(document) {
            let Some(path) = self.repo.resolve_image(&name) else { continue };
            let Ok(decoded) = image::open(&path) else { continue };
            let rgba = decoded.to_rgba8();
            // Flatten transparency onto the white PDF paper rather than
            // letting transparent logos and diagrams turn black.
            let mut rgb = Vec::with_capacity(rgba.width() as usize * rgba.height() as usize * 3);
            for pixel in rgba.pixels() {
                let alpha = pixel[3] as f32 / 255.0;
                for channel in &pixel.0[..3] {
                    rgb.push((*channel as f32 * alpha + 255.0 * (1.0 - alpha)).round() as u8);
                }
            }
            images.insert(
                name,
                inkdown_core::pdf::PdfImage {
                    width: rgba.width(),
                    height: rgba.height(),
                    rgb,
                },
            );
        }
        images
    }

    fn export_pdf(&mut self) {
        let Some(note) = self.active_note() else { return };
        let default_name = format!(
            "{}.pdf",
            inkdown_core::repository::sanitized_filename(&note.document.title)
        );
        let Some(path) = rfd::FileDialog::new()
            .set_file_name(default_name)
            .add_filter("PDF", &["pdf"])
            .save_file()
        else {
            return;
        };
        let images = self.pdf_images_for(&note.document);
        let bytes = inkdown_core::pdf::document_with_images(&note.document, &images);
        match std::fs::write(&path, bytes) {
            Ok(()) => self.set_status(format!("Exported {}", path.display()), false),
            Err(error) => self.set_status(format!("Export failed: {error}"), true),
        }
    }

    fn change_vault(&mut self) {
        let Some(folder) = rfd::FileDialog::new().pick_folder() else { return };
        self.switch_vault(folder);
    }

    fn switch_vault(&mut self, folder: PathBuf) {
        let folder = folder.canonicalize().unwrap_or(folder);
        if same_path(&self.repo.folder, &folder) {
            return;
        }
        self.commit_active_edit();
        self.save_all();
        self.save_session();
        let mut settings = NotesRepository::read_settings();
        let previous = if settings.folder.trim().is_empty() {
            self.repo.folder.display().to_string()
        } else {
            settings.folder.clone()
        };
        settings.recent_folders.retain(|recent| recent != &previous);
        if !previous.trim().is_empty() {
            settings.recent_folders.push(previous);
        }
        settings.recent_folders.truncate(8);
        settings.folder = folder.display().to_string();
        let _ = NotesRepository::write_settings(&settings);
        self.recent_vaults = settings.recent_folders.clone();
        self.repo = NotesRepository::new(folder);
        let _ = self.repo.prepare();
        let report = self.repo.load_all();
        self.notes = report
            .documents
            .into_iter()
            .map(|stored| LoadedNote {
                document: stored.document,
                url: stored.url,
                folder: stored.folder,
            })
            .collect();
        if self.notes.is_empty() {
            let document = inkdown_core::models::welcome_document();
            if let Ok(url) = self.repo.save(&document, None, "") {
                self.notes.push(LoadedNote { document, url, folder: String::new() });
            }
        }
        let session_key = self.repo.folder.display().to_string();
        let session = self.settings.sessions.get(&session_key).cloned().unwrap_or_default();
        let mut tabs: Vec<Uuid> = session
            .tabs
            .into_iter()
            .filter(|id| self.notes.iter().any(|note| note.document.id == *id))
            .collect();
        self.active = session
            .active
            .filter(|id| self.notes.iter().any(|note| note.document.id == *id))
            .or_else(|| self.notes.first().map(|note| note.document.id));
        if let Some(active) = self.active {
            if !tabs.contains(&active) {
                tabs.push(active);
            }
        }
        self.tabs = tabs;
        self.editor = EditorState::default();
        self.ink = InkState::default();
        self.undo.clear();
        self.redo.clear();
        self.dirty.clear();
        self.version_diff = None;
        self.textures = TextureCache::default();
        self.rebuild_graph();
        for error in report.errors {
            self.set_status(error, true);
        }
        self.set_status("Vault opened", false);
    }

    fn selection_items(&self) -> Vec<Uuid> {
        self.editor.selected.clone()
    }

    fn group_selection(&mut self) {
        let Some(id) = self.active else { return };
        let selected = self.selection_items();
        if selected.len() < 2 {
            return;
        }
        self.push_undo(id);
        let group = Uuid::new_v4();
        if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
            for item in &mut note.document.items {
                if selected.contains(&item.id) {
                    item.group_id = Some(group);
                }
            }
        }
        self.mark_dirty(id);
    }

    fn ungroup_selection(&mut self) {
        let Some(id) = self.active else { return };
        let selected = self.selection_items();
        self.push_undo(id);
        if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
            let groups: Vec<Uuid> = note
                .document
                .items
                .iter()
                .filter(|item| selected.contains(&item.id))
                .filter_map(|item| item.group_id)
                .collect();
            for item in &mut note.document.items {
                if item.group_id.is_some_and(|group| groups.contains(&group)) {
                    item.group_id = None;
                }
            }
        }
        self.mark_dirty(id);
    }

    fn toggle_lock_selection(&mut self) {
        let Some(id) = self.active else { return };
        let selected = self.selection_items();
        let lock = self
            .active_note()
            .map(|note| {
                note.document
                    .items
                    .iter()
                    .filter(|item| selected.contains(&item.id))
                    .any(|item| !item.is_locked())
            })
            .unwrap_or(false);
        self.push_undo(id);
        if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
            for item in &mut note.document.items {
                if selected.contains(&item.id) {
                    item.locked = Some(lock);
                }
            }
        }
        self.mark_dirty(id);
    }

    fn delete_selection(&mut self) {
        let Some(id) = self.active else { return };
        let selected = self.selection_items();
        if selected.is_empty() {
            return;
        }
        self.push_undo(id);
        if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
            note.document
                .items
                .retain(|item| !selected.contains(&item.id) || item.is_locked());
        }
        self.editor.selected.clear();
        self.mark_dirty(id);
    }

    fn align_selection(&mut self, alignment: &str) {
        let Some(id) = self.active else { return };
        let selected = self.selection_items();
        let Some(note) = self.active_note() else { return };
        let items: Vec<_> = note
            .document
            .items
            .iter()
            .filter(|item| selected.contains(&item.id) && item.anchor.is_none())
            .map(|item| (item.x, item.y, item.width, item.height))
            .collect();
        if items.len() < 2 {
            return;
        }
        let min_x = items.iter().map(|item| item.0).fold(f64::INFINITY, f64::min);
        let max_x = items
            .iter()
            .map(|item| item.0 + item.2)
            .fold(f64::NEG_INFINITY, f64::max);
        let min_y = items.iter().map(|item| item.1).fold(f64::INFINITY, f64::min);
        let max_y = items
            .iter()
            .map(|item| item.1 + item.3)
            .fold(f64::NEG_INFINITY, f64::max);
        self.push_undo(id);
        if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
            for item in &mut note.document.items {
                if !selected.contains(&item.id) || item.anchor.is_some() {
                    continue;
                }
                match alignment {
                    "left" => item.x = min_x,
                    "center" => item.x = (min_x + max_x - item.width) / 2.0,
                    "right" => item.x = max_x - item.width,
                    "top" => item.y = min_y,
                    "middle" => item.y = (min_y + max_y - item.height) / 2.0,
                    "bottom" => item.y = max_y - item.height,
                    _ => {}
                }
            }
        }
        self.mark_dirty(id);
    }

    fn distribute_selection(&mut self, horizontal: bool) {
        let Some(id) = self.active else { return };
        let selected = self.selection_items();
        let Some(note) = self.active_note() else { return };
        let mut items: Vec<_> = note
            .document
            .items
            .iter()
            .filter(|item| selected.contains(&item.id) && item.anchor.is_none())
            .map(|item| (item.id, item.x, item.y, item.width, item.height))
            .collect();
        if items.len() < 3 {
            return;
        }
        if horizontal {
            items.sort_by(|a, b| a.1.partial_cmp(&b.1).unwrap_or(std::cmp::Ordering::Equal));
            let left = items.first().map(|item| item.1).unwrap_or(0.0);
            let right = items
                .iter()
                .map(|item| item.1 + item.3)
                .fold(f64::NEG_INFINITY, f64::max);
            let total_width: f64 = items.iter().map(|item| item.3).sum();
            let gap = (right - left - total_width) / (items.len() - 1) as f64;
            self.push_undo(id);
            if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
                let mut cursor = left;
                for (item_id, _, _, width, _) in &items {
                    if let Some(item) = note.document.item_mut(*item_id) {
                        item.x = cursor;
                    }
                    cursor += width + gap;
                }
            }
        } else {
            items.sort_by(|a, b| a.2.partial_cmp(&b.2).unwrap_or(std::cmp::Ordering::Equal));
            let top = items.first().map(|item| item.2).unwrap_or(0.0);
            let bottom = items
                .iter()
                .map(|item| item.2 + item.4)
                .fold(f64::NEG_INFINITY, f64::max);
            let total_height: f64 = items.iter().map(|item| item.4).sum();
            let gap = (bottom - top - total_height) / (items.len() - 1) as f64;
            self.push_undo(id);
            if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
                let mut cursor = top;
                for (item_id, _, _, _, height) in &items {
                    if let Some(item) = note.document.item_mut(*item_id) {
                        item.y = cursor;
                    }
                    cursor += height + gap;
                }
            }
        }
        self.mark_dirty(id);
    }

    fn handle_canvas_keys(&mut self, ctx: &egui::Context) {
        if self.editor.selected.is_empty()
            || self.editor.editing.is_some()
            || ctx.wants_keyboard_input()
        {
            return;
        }
        let Some(id) = self.active else { return };
        if ctx.input_mut(|i| i.consume_key(egui::Modifiers::NONE, egui::Key::Escape)) {
            self.editor.selected.clear();
            return;
        }
        if ctx.input_mut(|i| i.consume_key(egui::Modifiers::NONE, egui::Key::Delete))
            || ctx.input_mut(|i| i.consume_key(egui::Modifiers::NONE, egui::Key::Backspace))
        {
            self.delete_selection();
            return;
        }
        if ctx.input_mut(|i| i.consume_key(egui::Modifiers::COMMAND, egui::Key::G)) {
            self.group_selection();
            return;
        }
        if ctx.input_mut(|i| {
            i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::SHIFT, egui::Key::G)
        }) {
            self.ungroup_selection();
            return;
        }

        let alt = ctx.input(|i| i.modifiers.alt);
        let step = if ctx.input(|i| i.modifiers.shift) { 10.0 } else { 1.0 };
        let mut dx = 0.0;
        let mut dy = 0.0;
        if ctx.input_mut(|i| i.consume_key(egui::Modifiers::NONE, egui::Key::ArrowLeft))
            || ctx.input_mut(|i| i.consume_key(egui::Modifiers::ALT, egui::Key::ArrowLeft))
        {
            dx = -step;
        }
        if ctx.input_mut(|i| i.consume_key(egui::Modifiers::NONE, egui::Key::ArrowRight))
            || ctx.input_mut(|i| i.consume_key(egui::Modifiers::ALT, egui::Key::ArrowRight))
        {
            dx = step;
        }
        if ctx.input_mut(|i| i.consume_key(egui::Modifiers::NONE, egui::Key::ArrowUp))
            || ctx.input_mut(|i| i.consume_key(egui::Modifiers::ALT, egui::Key::ArrowUp))
        {
            dy = -step;
        }
        if ctx.input_mut(|i| i.consume_key(egui::Modifiers::NONE, egui::Key::ArrowDown))
            || ctx.input_mut(|i| i.consume_key(egui::Modifiers::ALT, egui::Key::ArrowDown))
        {
            dy = step;
        }
        if dx == 0.0 && dy == 0.0 {
            return;
        }
        let selected = self.selection_items();
        self.push_undo(id);
        if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
            for item in &mut note.document.items {
                if !selected.contains(&item.id) || item.is_locked() || item.anchor.is_some() {
                    continue;
                }
                if alt {
                    item.width = (item.width + dx).max(120.0);
                    item.height = (item.height + dy).max(80.0);
                } else {
                    item.x = (item.x + dx).max(0.0);
                    item.y = (item.y + dy).max(0.0);
                }
            }
        }
        self.mark_dirty(id);
    }

    fn selection_toolbar(&mut self, ui: &mut Ui) {
        let selected = self.selection_items();
        if selected.is_empty() {
            return;
        }
        let any_group = self
            .active_note()
            .map(|note| {
                note.document
                    .items
                    .iter()
                    .any(|item| selected.contains(&item.id) && item.group_id.is_some())
            })
            .unwrap_or(false);
        let all_locked = self
            .active_note()
            .map(|note| {
                let items: Vec<_> = note
                    .document
                    .items
                    .iter()
                    .filter(|item| selected.contains(&item.id))
                    .collect();
                !items.is_empty() && items.iter().all(|item| item.is_locked())
            })
            .unwrap_or(false);
        egui::Frame::NONE
            .fill(self.palette.panel)
            .inner_margin(egui::Margin::symmetric(10, 4))
            .show(ui, |ui| {
                ui.horizontal_wrapped(|ui| {
                    ui.label(
                        RichText::new(format!("{} selected", selected.len()))
                            .small()
                            .color(self.palette.muted),
                    );
                    if selected.len() > 1 && ui.small_button("Group").clicked() {
                        self.group_selection();
                    }
                    if any_group && ui.small_button("Ungroup").clicked() {
                        self.ungroup_selection();
                    }
                    if ui
                        .small_button(if all_locked { "Unlock" } else { "Lock" })
                        .clicked()
                    {
                        self.toggle_lock_selection();
                    }
                    ui.menu_button("Align", |ui| {
                        for (label, key) in [
                            ("Left", "left"),
                            ("Centre", "center"),
                            ("Right", "right"),
                            ("Top", "top"),
                            ("Middle", "middle"),
                            ("Bottom", "bottom"),
                        ] {
                            if ui.button(label).clicked() {
                                self.align_selection(key);
                                ui.close_menu();
                            }
                        }
                    });
                    ui.menu_button("Distribute", |ui| {
                        if ui.button("Horizontally").clicked() {
                            self.distribute_selection(true);
                            ui.close_menu();
                        }
                        if ui.button("Vertically").clicked() {
                            self.distribute_selection(false);
                            ui.close_menu();
                        }
                    });
                    if ui.small_button("Delete").clicked() {
                        self.delete_selection();
                    }
                    if ui.small_button("Clear").clicked() {
                        self.editor.selected.clear();
                    }
                });
            });
    }

    fn copy_library(&mut self) {
        let Some(destination) = rfd::FileDialog::new().pick_folder() else { return };
        self.commit_active_edit();
        self.save_all();
        match NotesRepository::copy_library(&self.repo.folder, &destination) {
            Ok(count) => {
                self.switch_vault(destination);
                self.set_status(
                    format!("Copied {count} item(s) into the new notes folder"),
                    false,
                );
            }
            Err(error) => self.set_status(format!("Couldn’t copy library: {error}"), true),
        }
    }

    fn clean_images(&mut self) {
        self.commit_active_edit();
        match self.repo.cleanup_unreferenced_images() {
            Ok(removed) => self.set_status(
                if removed.is_empty() {
                    "No unreferenced images".to_string()
                } else {
                    format!("Moved {} image(s) to .images-trash", removed.len())
                },
                false,
            ),
            Err(error) => self.set_status(format!("Couldn’t clean images: {error}"), true),
        }
        self.show_clean_images = false;
    }

    fn run_command(&mut self, command: Command) {
        self.commit_active_edit();
        match command {
            Command::New => self.new_note(None),
            Command::DailyNote => self.open_daily_note(),
            Command::NewFromTemplate(name) => {
                let template = self.repo.templates().into_iter().find(|(n, _)| n == &name);
                if let Some((_, document)) = template {
                    self.new_note(Some(document));
                }
            }
            Command::Save => self.save_all(),
            Command::SaveTemplate => {
                if let Some(note) = self.active_note() {
                    let name = note.document.title.clone();
                    match self.repo.save_template(&note.document, &name) {
                        Ok(()) => self.set_status(format!("Saved template “{name}”"), false),
                        Err(error) => self.set_status(format!("Couldn’t save template: {error}"), true),
                    }
                }
            }
            Command::ExportMarkdown => self.export_markdown(),
            Command::ExportHtml => self.export_html(),
            Command::ExportPdf => self.export_pdf(),
            Command::ImportImage => self.insert_image(),
            Command::DeleteNote => {
                if let Some(id) = self.active {
                    self.delete_note(id);
                }
            }
            Command::DuplicateNote => {
                if let Some(id) = self.active {
                    self.duplicate_note(id);
                }
            }
            Command::ChangeVault => self.change_vault(),
            Command::OpenVault(folder) => {
                if folder.is_dir() {
                    self.switch_vault(folder);
                } else {
                    self.set_status(
                        format!("That notes folder is no longer available: {}", folder.display()),
                        true,
                    );
                }
            }
            Command::CopyLibrary => self.copy_library(),
            Command::Settings => self.show_settings = true,
            Command::Search => {
                self.show_search = true;
                self.search_hits = search::search(&self.documents(), &self.search_query);
            }
            Command::Versions => self.show_versions = true,
            Command::Outline => self.show_outline = true,
            Command::Properties => self.open_properties(),
            Command::Backlinks => self.show_backlinks = true,
            Command::NoteGraph => {
                self.show_note_graph = true;
                self.rebuild_graph();
            }
            Command::Trash => self.show_trash = true,
            Command::InsertText => self.insert_text_block(),
            Command::InsertMath => self.insert_math_block(),
            Command::InsertTable => {
                self.insert_text_block();
                self.editor.buffer =
                    "| Quantity | Value |\n| --- | ---: |\n| Notes | 1 |\n| Charts | 14 |".into();
            }
            Command::InsertChart(kind) => {
                let chart = match kind {
                    ChartKind::Donut => inkdown_core::models::ChartData::composition_starter(),
                    other => inkdown_core::models::ChartData::starter(other),
                };
                self.insert_item(ItemKind::chart(chart), 602.0, 320.0);
            }
            Command::InsertGraph => {
                self.insert_item(ItemKind::graph(GraphData::starter()), 602.0, 380.0);
            }
            Command::InsertTextBox => {
                self.insert_item(
                    ItemKind::textBox(TextBoxData {
                        text: "Note".into(),
                        font_size: 16.0,
                    }),
                    260.0,
                    120.0,
                );
            }
            Command::InsertInk => {
                self.ink.tool = Some(InkTool::Pen);
            }
            Command::InsertImage => self.insert_image(),
            Command::ZoomIn => self.settings.prose_zoom = (self.settings.prose_zoom + 0.1).min(2.0),
            Command::ZoomOut => self.settings.prose_zoom = (self.settings.prose_zoom - 0.1).max(0.6),
            Command::ZoomReset => self.settings.prose_zoom = 1.0,
            Command::About => self.show_about = true,
            Command::Shortcuts => self.show_shortcuts = true,
        }
    }

    fn refresh_theme(&mut self) {
        self.palette = Palette::for_mode(
            self.settings.dark,
            self.settings.color_vision,
            self.settings.reading_aid,
        )
        .with_accessibility(self.settings.high_contrast, self.settings.reduce_transparency);
        self.theme_dirty = true;
    }

    fn documents(&self) -> Vec<CanvasDocument> {
        self.notes.iter().map(|note| note.document.clone()).collect()
    }

    fn rebuild_graph(&mut self) {
        let documents = self.documents();
        self.note_graph = note_graph::build(&documents);
        self.graph_layout_size = (0.0, 0.0);
    }

    fn apply_sidebar(&mut self, action: SidebarAction) {
        self.commit_active_edit();
        match action {
            SidebarAction::Open(id) => self.open(id),
            SidebarAction::New => self.new_note(None),
            SidebarAction::Rename(id) => self.rename_note(id),
            SidebarAction::Delete(id) => self.delete_note(id),
            SidebarAction::Duplicate(id) => self.duplicate_note(id),
            SidebarAction::ToggleFavorite(id) => self.toggle_favorite(id),
            SidebarAction::TogglePin(id) => self.toggle_pin(id),
            SidebarAction::Move(id, folder) => self.move_note(id, folder),
            SidebarAction::NewFolder => {
                self.new_folder_name = Some(String::new());
            }
            SidebarAction::ShowSearch => self.show_search = true,
            SidebarAction::ShowTrash => self.show_trash = true,
            SidebarAction::ShowVersions => self.show_versions = true,
            SidebarAction::ShowOutline => self.show_outline = true,
            SidebarAction::ShowGraph => {
                self.show_note_graph = true;
                self.rebuild_graph();
            }
            SidebarAction::ShowSettings => self.show_settings = true,
        }
    }

    // -----------------------------------------------------------------------
    // Menus
    // -----------------------------------------------------------------------

    fn menu_bar(&mut self, ui: &mut Ui) -> Option<Command> {
        let mut command = None;
        egui::menu::bar(ui, |ui| {
            ui.menu_button("Inkdown", |ui| {
                if ui.button("About Inkdown").clicked() {
                    command = Some(Command::About);
                    ui.close_menu();
                }
                if ui.button("Settings…").clicked() {
                    command = Some(Command::Settings);
                    ui.close_menu();
                }
                ui.separator();
                if ui.button("Quit").clicked() {
                    ui.ctx().send_viewport_cmd(egui::ViewportCommand::Close);
                }
            });
            ui.menu_button("File", |ui| {
                if ui.button("New note").clicked() {
                    command = Some(Command::New);
                    ui.close_menu();
                }
                if ui.button("Today’s daily note").clicked() {
                    command = Some(Command::DailyNote);
                    ui.close_menu();
                }
                let templates = self.repo.templates();
                if !templates.is_empty() {
                    ui.menu_button("New from template", |ui| {
                        for (name, _) in &templates {
                            if ui.button(name).clicked() {
                                command = Some(Command::NewFromTemplate(name.clone()));
                                ui.close_menu();
                            }
                        }
                    });
                }
                ui.separator();
                if ui.button("Save now").clicked() {
                    command = Some(Command::Save);
                    ui.close_menu();
                }
                if ui.button("Save as template").clicked() {
                    command = Some(Command::SaveTemplate);
                    ui.close_menu();
                }
                ui.menu_button("Export", |ui| {
                    if ui.button("Markdown…").clicked() {
                        command = Some(Command::ExportMarkdown);
                        ui.close_menu();
                    }
                    if ui.button("HTML…").clicked() {
                        command = Some(Command::ExportHtml);
                        ui.close_menu();
                    }
                    if ui.button("PDF…").clicked() {
                        command = Some(Command::ExportPdf);
                        ui.close_menu();
                    }
                });
                if ui.button("Import image…").clicked() {
                    command = Some(Command::ImportImage);
                    ui.close_menu();
                }
                ui.separator();
                if ui.button("Change notes folder…").clicked() {
                    command = Some(Command::ChangeVault);
                    ui.close_menu();
                }
                let recent = self.recent_vaults.clone();
                if !recent.is_empty() {
                    ui.menu_button("Open recent vault", |ui| {
                        for path in &recent {
                            if ui.button(path).clicked() {
                                command = Some(Command::OpenVault(PathBuf::from(path)));
                                ui.close_menu();
                            }
                        }
                    });
                }
                if ui.button("Copy library into empty folder…").clicked() {
                    command = Some(Command::CopyLibrary);
                    ui.close_menu();
                }
                if ui.button("Trash").clicked() {
                    command = Some(Command::Trash);
                    ui.close_menu();
                }
            });
            ui.menu_button("Edit", |ui| {
                if ui.button("Undo").clicked() {
                    self.commit_active_edit();
                    self.undo();
                    ui.close_menu();
                }
                if ui.button("Redo").clicked() {
                    self.commit_active_edit();
                    self.redo();
                    ui.close_menu();
                }
                ui.separator();
                if ui.button("Find…").clicked() {
                    command = Some(Command::Search);
                    ui.close_menu();
                }
                if ui.button("Duplicate note").clicked() {
                    command = Some(Command::DuplicateNote);
                    ui.close_menu();
                }
                if ui.button("Delete note").clicked() {
                    command = Some(Command::DeleteNote);
                    ui.close_menu();
                }
            });
            ui.menu_button("Insert", |ui| {
                if ui.button("Text block").clicked() {
                    command = Some(Command::InsertText);
                    ui.close_menu();
                }
                if ui.button("Display maths").clicked() {
                    command = Some(Command::InsertMath);
                    ui.close_menu();
                }
                if ui.button("Table").clicked() {
                    command = Some(Command::InsertTable);
                    ui.close_menu();
                }
                ui.menu_button("Chart", |ui| {
                    for kind in ChartKind::ALL {
                        if ui.button(kind.display_name()).clicked() {
                            command = Some(Command::InsertChart(kind));
                            ui.close_menu();
                        }
                    }
                });
                if ui.button("Function graph").clicked() {
                    command = Some(Command::InsertGraph);
                    ui.close_menu();
                }
                if ui.button("Text box").clicked() {
                    command = Some(Command::InsertTextBox);
                    ui.close_menu();
                }
                if ui.button("Image…").clicked() {
                    command = Some(Command::InsertImage);
                    ui.close_menu();
                }
                if ui.button("Ink").clicked() {
                    command = Some(Command::InsertInk);
                    ui.close_menu();
                }
            });
            ui.menu_button("View", |ui| {
                if ui
                    .checkbox(&mut self.settings.show_sidebar, "Notes sidebar")
                    .changed()
                {
                    ui.close_menu();
                }
                if ui.button("Outline").clicked() {
                    command = Some(Command::Outline);
                    ui.close_menu();
                }
                if ui.button("Note properties…").clicked() {
                    command = Some(Command::Properties);
                    ui.close_menu();
                }
                if ui.button("Backlinks").clicked() {
                    command = Some(Command::Backlinks);
                    ui.close_menu();
                }
                if ui.button("Version history").clicked() {
                    command = Some(Command::Versions);
                    ui.close_menu();
                }
                if ui.button("Note graph").clicked() {
                    command = Some(Command::NoteGraph);
                    ui.close_menu();
                }
                ui.separator();
                if ui.button("Zoom page in").clicked() {
                    command = Some(Command::ZoomIn);
                    ui.close_menu();
                }
                if ui.button("Zoom page out").clicked() {
                    command = Some(Command::ZoomOut);
                    ui.close_menu();
                }
                if ui.button("Actual size").clicked() {
                    command = Some(Command::ZoomReset);
                    ui.close_menu();
                }
                ui.separator();
                if ui
                    .checkbox(&mut self.settings.dark, "Dark paper")
                    .changed()
                {
                    self.refresh_theme();
                }
            });
            ui.menu_button("Help", |ui| {
                if ui.button("Keyboard shortcuts").clicked() {
                    command = Some(Command::Shortcuts);
                    ui.close_menu();
                }
                if ui.button("About Inkdown").clicked() {
                    command = Some(Command::About);
                    ui.close_menu();
                }
            });

            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                let note = self.active_note();
                let words = note.map(|note| note.document.word_count()).unwrap_or(0);
                ui.label(RichText::new(format!("{words} words")).small().color(self.palette.muted));
                if !self.dirty.is_empty() {
                    ui.label(RichText::new("Unsaved").small().color(self.palette.accent));
                }
            });
        });
        command
    }

    // -----------------------------------------------------------------------
    // Sidebar
    // -----------------------------------------------------------------------

    fn sidebar(&mut self, ui: &mut Ui) -> Option<SidebarAction> {
        let mut action = None;
        ui.add_space(10.0);
        ui.horizontal(|ui| {
            if ui
                .add_sized(
                    [ui.available_width() - 34.0, 30.0],
                    egui::Button::new(RichText::new("＋  New note").strong()),
                )
                .clicked()
            {
                action = Some(SidebarAction::New);
            }
            if ui.button("⌕").on_hover_text("Search all notes").clicked() {
                action = Some(SidebarAction::ShowSearch);
            }
        });
        ui.add_space(8.0);
        ui.add(
            egui::TextEdit::singleline(&mut self.sidebar_query)
                .hint_text("Filter notes…")
                .desired_width(f32::INFINITY),
        );
        ui.add_space(6.0);
        ui.horizontal(|ui| {
            if ui
                .selectable_label(self.favorites_only, RichText::new("★ Favourites").small())
                .clicked()
            {
                self.favorites_only = !self.favorites_only;
            }
            if ui
                .selectable_label(self.folder_filter.is_none(), RichText::new("All").small())
                .clicked()
            {
                self.folder_filter = None;
            }
        });
        ui.add_space(4.0);
        ui.separator();

        let query = self.sidebar_query.to_lowercase();
        let mut rows: Vec<(Uuid, String, String, bool, bool, String, String, usize)> = self
            .notes
            .iter()
            .filter(|note| {
                if self.favorites_only && !note.document.favorite() {
                    return false;
                }
                if let Some(folder) = &self.folder_filter {
                    if &note.folder != folder {
                        return false;
                    }
                }
                if let Some(tag) = &self.tag_filter {
                    if !note.document.tags().iter().any(|t| t == tag) {
                        return false;
                    }
                }
                if query.is_empty() {
                    return true;
                }
                note.document.title.to_lowercase().contains(&query)
                    || inkdown_core::markdown::plain_text(
                        &note
                            .document
                            .paragraphs()
                            .iter()
                            .filter_map(|item| item.paragraph_data())
                            .map(|p| p.markdown.clone())
                            .collect::<Vec<_>>()
                            .join("\n"),
                    )
                    .to_lowercase()
                    .contains(&query)
            })
            .map(|note| {
                let preview = note
                    .document
                    .paragraphs_sorted()
                    .iter()
                    .find_map(|item| item.paragraph_data())
                    .map(|p| {
                        let text = inkdown_core::markdown::plain_text(&p.markdown);
                        let mut preview: String = text.split_whitespace().collect::<Vec<_>>().join(" ");
                        if preview.chars().count() > 90 {
                            preview = preview.chars().take(90).collect();
                            preview.push('…');
                        }
                        preview
                    })
                    .unwrap_or_default();
                (
                    note.document.id,
                    note.document.title.clone(),
                    note.folder.clone(),
                    note.document.pinned(),
                    note.document.favorite(),
                    preview,
                    note.document.tags().first().cloned().unwrap_or_default(),
                    note.document.word_count(),
                )
            })
            .collect();
        rows.sort_by(|a, b| {
            b.3.cmp(&a.3).then_with(|| {
                let a_time = self
                    .notes
                    .iter()
                    .find(|n| n.document.id == a.0)
                    .map(|n| n.document.updated_at)
                    .unwrap_or_default();
                let b_time = self
                    .notes
                    .iter()
                    .find(|n| n.document.id == b.0)
                    .map(|n| n.document.updated_at)
                    .unwrap_or_default();
                b_time.cmp(&a_time)
            })
        });

        let folders = self.repo.list_folders();
        if !folders.is_empty() {
            ui.add_space(2.0);
            ui.label(RichText::new("FOLDERS").small().color(self.palette.faint));
            ScrollArea::vertical()
                .id_salt("folders")
                .max_height(110.0)
                .auto_shrink([false, true])
                .show(ui, |ui| {
                    if ui
                        .selectable_label(self.folder_filter.is_none(), "All notes")
                        .clicked()
                    {
                        self.folder_filter = None;
                    }
                    for folder in &folders {
                        let selected = self.folder_filter.as_deref() == Some(folder.as_str());
                        if ui.selectable_label(selected, folder).clicked() {
                            self.folder_filter = if selected { None } else { Some(folder.clone()) };
                        }
                    }
                });
            ui.separator();
        }
        if ui.small_button("＋ New folder").clicked() {
            action = Some(SidebarAction::NewFolder);
        }

        let mut tags: Vec<(String, usize)> = Vec::new();
        for note in &self.notes {
            for tag in note.document.tags() {
                if let Some(entry) = tags.iter_mut().find(|(name, _)| name == &tag) {
                    entry.1 += 1;
                } else {
                    tags.push((tag, 1));
                }
            }
        }
        tags.sort_by(|a, b| b.1.cmp(&a.1));
        if !tags.is_empty() {
            ScrollArea::vertical()
                .id_salt("tags")
                .max_height(64.0)
                .show(ui, |ui| {
                    ui.horizontal_wrapped(|ui| {
                        for (tag, count) in tags.iter().take(12) {
                            let selected = self.tag_filter.as_deref() == Some(tag.as_str());
                            if ui
                                .selectable_label(selected, RichText::new(format!("#{tag} {count}")).small())
                                .clicked()
                            {
                                self.tag_filter = if selected { None } else { Some(tag.clone()) };
                            }
                        }
                    });
                });
            ui.separator();
        }

        ScrollArea::vertical()
            .id_salt("notes")
            .auto_shrink([false, false])
            .show(ui, |ui| {
                if rows.is_empty() {
                    ui.add_space(24.0);
                    ui.vertical_centered(|ui| {
                        ui.label(RichText::new("No notes match").color(self.palette.muted));
                    });
                }
                for (id, title, folder, pinned, favorite, preview, tag, words) in &rows {
                    let selected = self.active == Some(*id);
                    let frame = egui::Frame::NONE
                        .fill(if selected { self.palette.accent_soft } else { Color32::TRANSPARENT })
                        .corner_radius(CornerRadius::same(6))
                        .inner_margin(egui::Margin::symmetric(8, 7));
                    let response = frame.show(ui, |ui| {
                        ui.set_width(ui.available_width());
                        ui.horizontal(|ui| {
                            if !tag.is_empty() {
                                ui.label(RichText::new("●").small().color(self.palette.accent));
                            }
                            let mut title_text = RichText::new(title.as_str()).size(14.0);
                            if selected {
                                title_text = title_text.strong();
                            }
                            ui.label(title_text);
                            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                                if *pinned {
                                    ui.label(RichText::new("▴").small().color(self.palette.muted));
                                }
                                if *favorite {
                                    ui.label(RichText::new("★").small().color(self.palette.series(4)));
                                }
                            });
                        });
                        if !preview.is_empty() {
                            ui.label(
                                RichText::new(preview.as_str())
                                    .small()
                                    .color(self.palette.muted),
                            );
                        }
                        ui.horizontal(|ui| {
                            if !folder.is_empty() {
                                ui.label(RichText::new(folder.as_str()).small().color(self.palette.faint));
                            }
                            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                                ui.label(
                                    RichText::new(format!("{words} words"))
                                        .small()
                                        .color(self.palette.faint),
                                );
                            });
                        });
                    });
                    let click = ui.interact(
                        response.response.rect,
                        Id::new(("note-row", id)),
                        Sense::click(),
                    );
                    if click.clicked() {
                        action = Some(SidebarAction::Open(*id));
                    }
                    click.context_menu(|ui| {
                        if ui.button("Rename…").clicked() {
                            action = Some(SidebarAction::Rename(*id));
                            ui.close_menu();
                        }
                        if ui.button("Duplicate").clicked() {
                            action = Some(SidebarAction::Duplicate(*id));
                            ui.close_menu();
                        }
                        if ui
                            .button(if *favorite { "Remove favourite" } else { "Favourite" })
                            .clicked()
                        {
                            action = Some(SidebarAction::ToggleFavorite(*id));
                            ui.close_menu();
                        }
                        if ui.button(if *pinned { "Unpin" } else { "Pin to top" }).clicked() {
                            action = Some(SidebarAction::TogglePin(*id));
                            ui.close_menu();
                        }
                        let folders = self.repo.list_folders();
                        if !folders.is_empty() {
                            ui.menu_button("Move to", |ui| {
                                for folder in &folders {
                                    if ui.button(folder).clicked() {
                                        action = Some(SidebarAction::Move(*id, folder.clone()));
                                        ui.close_menu();
                                    }
                                }
                                if ui.button("Top level").clicked() {
                                    action = Some(SidebarAction::Move(*id, String::new()));
                                    ui.close_menu();
                                }
                            });
                        }
                        ui.separator();
                        if ui.button("Move to Trash").clicked() {
                            action = Some(SidebarAction::Delete(*id));
                            ui.close_menu();
                        }
                    });
                    ui.add_space(1.0);
                }
            });

        ui.separator();
        ui.horizontal_wrapped(|ui| {
            if ui.small_button("History").clicked() {
                action = Some(SidebarAction::ShowVersions);
            }
            if ui.small_button("Outline").clicked() {
                action = Some(SidebarAction::ShowOutline);
            }
            if ui.small_button("Graph").clicked() {
                action = Some(SidebarAction::ShowGraph);
            }
            if ui.small_button("Trash").clicked() {
                action = Some(SidebarAction::ShowTrash);
            }
            if ui.small_button("⚙").on_hover_text("Settings").clicked() {
                action = Some(SidebarAction::ShowSettings);
            }
        });
        ui.add_space(6.0);
        action
    }

    // -----------------------------------------------------------------------
    // Tabs and document
    // -----------------------------------------------------------------------

    fn tab_bar(&mut self, ui: &mut Ui) {
        ui.horizontal(|ui| {
            let mut close = None;
            let mut activate = None;
            ScrollArea::horizontal()
                .id_salt("tabs")
                .auto_shrink([false, true])
                .show(ui, |ui| {
                    ui.horizontal(|ui| {
                        for id in &self.tabs {
                            let title = self
                                .notes
                                .iter()
                                .find(|note| note.document.id == *id)
                                .map(|note| note.document.title.clone())
                                .unwrap_or_else(|| "Untitled".into());
                            let selected = self.active == Some(*id);
                            let label = format!("{}  {}", if selected { "▸" } else { " " }, title);
                            if ui
                                .selectable_label(selected, RichText::new(label).size(13.0))
                                .clicked()
                                && self.active != Some(*id)
                            {
                                activate = Some(*id);
                            }
                            if ui.small_button("×").clicked() {
                                close = Some(*id);
                            }
                        }
                    });
                });
            if let Some(id) = close {
                self.close_tab(id);
            }
            if let Some(id) = activate {
                self.open(id);
            }
            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                if ui.small_button("＋").on_hover_text("New note").clicked() {
                    self.new_note(None);
                }
            });
        });
    }

    fn ink_bar(&mut self, ui: &mut Ui) {
        ui.horizontal_wrapped(|ui| {
            ui.label(RichText::new("Ink").strong());
            for tool in InkTool::ALL {
                if ui
                    .selectable_label(self.ink.tool == Some(tool.clone()), tool.display_name())
                    .clicked()
                {
                    self.ink.tool = if self.ink.tool == Some(tool.clone()) {
                        None
                    } else {
                        Some(tool)
                    };
                }
            }
            ui.separator();
            for color in ["#25221C", "#B4473C", "#2F6B4F", "#3D6B8C", "#A3542F", "#6B5CA5"] {
                let color = theme::hex(color);
                let (rect, response) =
                    ui.allocate_exact_size(Vec2::splat(18.0), Sense::click());
                ui.painter().circle_stroke(
                    rect.center(),
                    8.0,
                    Stroke::new(
                        if self.ink.color == color { 2.0 } else { 1.0_f32 },
                        if self.ink.color == color { self.palette.ink } else { self.palette.border },
                    ),
                );
                ui.painter().circle_filled(rect.center(), 6.0, color);
                if response.clicked() {
                    self.ink.color = color;
                }
            }
            ui.add(egui::Slider::new(&mut self.ink.width, 1.0..=12.0).text("width"));
            if ui.button("Done").clicked() {
                self.ink.tool = None;
            }
        });
    }

    // -----------------------------------------------------------------------
    // Dialogs
    // -----------------------------------------------------------------------

    fn settings_window(&mut self, ctx: &egui::Context) {
        let mut open = self.show_settings;
        egui::Window::new("Settings")
            .open(&mut open)
            .default_width(460.0)
            .resizable(true)
            .show(ctx, |ui| {
                ui.heading("Appearance");
                ui.horizontal(|ui| {
                    if ui.selectable_label(!self.settings.dark, "Light paper").clicked() {
                        self.settings.dark = false;
                        self.refresh_theme();
                        theme::apply(ctx, &self.palette, self.settings.ui_scale);
                    }
                    if ui.selectable_label(self.settings.dark, "Dark paper").clicked() {
                        self.settings.dark = true;
                        self.refresh_theme();
                        theme::apply(ctx, &self.palette, self.settings.ui_scale);
                    }
                });
                egui::Grid::new("appearance").num_columns(2).show(ui, |ui| {
                    ui.label("Interface scale");
                    if ui
                        .add(egui::Slider::new(&mut self.settings.ui_scale, 0.8..=1.6).fixed_decimals(2))
                        .changed()
                    {
                        theme::apply(ctx, &self.palette, self.settings.ui_scale);
                    }
                    ui.end_row();
                    ui.label("Page zoom");
                    ui.add(egui::Slider::new(&mut self.settings.prose_zoom, 0.6..=2.0).fixed_decimals(2));
                    ui.end_row();
                    ui.label("Colour vision");
                    egui::ComboBox::from_id_salt("vision")
                        .selected_text(self.settings.color_vision.display_name())
                        .show_ui(ui, |ui| {
                            for vision in ColorVision::ALL {
                                if ui
                                    .selectable_label(
                                        self.settings.color_vision == vision,
                                        vision.display_name(),
                                    )
                                    .clicked()
                                {
                                    self.settings.color_vision = vision;
                                    self.refresh_theme();
                                    theme::apply(ctx, &self.palette, self.settings.ui_scale);
                                }
                            }
                        });
                    ui.end_row();
                    ui.label("Reading aid");
                    egui::ComboBox::from_id_salt("reading-aid")
                        .selected_text(self.settings.reading_aid.display_name())
                        .show_ui(ui, |ui| {
                            for aid in ReadingAid::ALL {
                                if ui
                                    .selectable_label(
                                        self.settings.reading_aid == aid,
                                        aid.display_name(),
                                    )
                                    .on_hover_text(aid.summary())
                                    .clicked()
                                {
                                    self.settings.reading_aid = aid;
                                    self.refresh_theme();
                                    theme::apply(ctx, &self.palette, self.settings.ui_scale);
                                }
                            }
                        });
                    ui.end_row();
                    ui.label("Accessibility");
                    ui.vertical(|ui| {
                        if ui.checkbox(&mut self.settings.high_contrast, "Increase contrast").changed() {
                            self.refresh_theme();
                            theme::apply(ctx, &self.palette, self.settings.ui_scale);
                        }
                        if ui.checkbox(&mut self.settings.reduce_transparency, "Reduce transparency").changed() {
                            self.refresh_theme();
                            theme::apply(ctx, &self.palette, self.settings.ui_scale);
                        }
                    });
                    ui.end_row();
                    ui.label("Sidebar");
                    ui.checkbox(&mut self.settings.show_sidebar, "Show notes sidebar");
                    ui.end_row();
                    ui.label("Autosave");
                    ui.add(
                        egui::Slider::new(&mut self.settings.autosave_ms, 200..=3000)
                            .suffix(" ms"),
                    );
                    ui.end_row();
                });

                ui.add_space(12.0);
                ui.heading("Notes folder");
                ui.label(
                    RichText::new(self.repo.folder.display().to_string())
                        .monospace()
                        .small(),
                );
                if ui.button("Change notes folder…").clicked() {
                    self.change_vault();
                }
                if ui.button("Save all now").clicked() {
                    self.save_all();
                }
                ui.add_space(12.0);
                ui.heading("Maintenance");
                if ui.button("Clean up unreferenced images…").clicked() {
                    self.show_clean_images = true;
                }
                ui.label(
                    RichText::new(
                        "Images are moved to .images-trash, never deleted, after checking live notes, Trash and templates.",
                    )
                    .small()
                    .color(self.palette.muted),
                );

                ui.add_space(12.0);
                ui.heading("Keyboard");
                egui::Grid::new("keys").num_columns(2).striped(true).show(ui, |ui| {
                    for (shortcut, action) in [
                        ("Ctrl+N", "New note"),
                        ("Ctrl+S", "Save now"),
                        ("Ctrl+F", "Find across the library"),
                        ("Ctrl+Z / Ctrl+Shift+Z", "Undo / redo"),
                        ("Ctrl+= / Ctrl+-", "Zoom page"),
                        ("Ctrl+P", "Export the note as PDF"),
                        ("Ctrl+G / Ctrl+Shift+G", "Group or ungroup selected objects"),
                        ("Arrows / Alt+Arrows", "Nudge or resize selected objects"),
                        ("Delete", "Remove selected objects"),
                        ("Esc", "Finish editing a block, or clear the selection"),
                    ] {
                        ui.label(RichText::new(shortcut).monospace());
                        ui.label(action);
                        ui.end_row();
                    }
                });
            });
        self.show_settings = open;
        if !open {
            self.settings.save();
            theme::apply(ctx, &self.palette, self.settings.ui_scale);
        }
    }

    fn search_window(&mut self, ctx: &egui::Context) {
        let mut open = self.show_search;
        egui::Window::new("Find in notes")
            .open(&mut open)
            .default_width(560.0)
            .show(ctx, |ui| {
                let response = ui.add(
                    egui::TextEdit::singleline(&mut self.search_query)
                        .hint_text("Search every note…")
                        .desired_width(f32::INFINITY),
                );
                if response.changed() {
                    self.search_hits = search::search(&self.documents(), &self.search_query);
                }
                if self.search_hits.is_empty() && !self.search_query.trim().is_empty() {
                    ui.label(RichText::new("No matches").color(self.palette.muted));
                }
                ScrollArea::vertical().max_height(340.0).show(ui, |ui| {
                    let mut open_hit: Option<SearchHit> = None;
                    let hits = self.search_hits.clone();
                    for hit in &hits {
                        let frame = egui::Frame::NONE
                            .inner_margin(egui::Margin::symmetric(8, 6))
                            .corner_radius(CornerRadius::same(5));
                        frame.show(ui, |ui| {
                            if ui
                                .add(
                                    egui::Button::new(RichText::new(&hit.title).strong())
                                        .frame(false),
                                )
                                .clicked()
                            {
                                open_hit = Some(hit.clone());
                            }
                            ui.label(
                                RichText::new(format!("{} · {}", hit.field, hit.snippet))
                                    .small()
                                    .color(self.palette.muted),
                            );
                        });
                        ui.separator();
                    }
                    if let Some(hit) = open_hit {
                        self.open(hit.document_id);
                        if hit.field == "text" || hit.field == "text box" {
                            self.scroll_target = self
                                .active_note()
                                .and_then(|note| note.document.items.get(hit.paragraph_index))
                                .map(|item| item.id);
                        }
                        self.show_search = false;
                    }
                });
                ui.separator();
                ui.horizontal(|ui| {
                    ui.label("Replace all with");
                    ui.add(egui::TextEdit::singleline(&mut self.replace_text).desired_width(200.0));
                    if ui.button("Replace").clicked() {
                        self.commit_active_edit();
                        let query = self.search_query.clone();
                        let replacement = self.replace_text.clone();
                        let mut total = 0;
                        let mut changed = Vec::new();
                        for note in &mut self.notes {
                            let before = note.document.clone();
                            let replaced = search::replace_all(
                                &mut note.document,
                                &query,
                                &replacement,
                            );
                            if replaced > 0 {
                                total += replaced;
                                changed.push((note.document.id, before));
                            }
                        }
                        for (id, before) in changed {
                            let stack = self.undo.entry(id).or_default();
                            stack.push(before);
                            if stack.len() > 40 {
                                stack.remove(0);
                            }
                            self.redo.entry(id).or_default().clear();
                            self.mark_dirty(id);
                        }
                        self.search_hits = search::search(&self.documents(), &self.search_query);
                        self.set_status(format!("Replaced {total} occurrence(s)"), false);
                    }
                });
            });
        self.show_search = open;
    }

    fn versions_window(&mut self, ctx: &egui::Context) {
        let Some(id) = self.active else { return };
        let mut open = self.show_versions;
        let store = VersionStore::new(self.repo.versions_dir());
        let snapshots = store.snapshots(id);
        let current_text = self
            .notes
            .iter()
            .find(|note| note.document.id == id)
            .map(|note| note.document.markdown_export())
            .unwrap_or_default();
        let diff_lines = self
            .version_diff
            .as_ref()
            .and_then(|url| snapshots.iter().find(|snapshot| &snapshot.url == url))
            .map(|snapshot| diff::lines(&snapshot.document.markdown_export(), &current_text));
        egui::Window::new("Version history")
            .open(&mut open)
            .default_width(560.0)
            .show(ctx, |ui| {
                ui.horizontal(|ui| {
                    ui.add(
                        egui::TextEdit::singleline(&mut self.version_label)
                            .hint_text("Milestone name (optional)")
                            .desired_width(220.0),
                    );
                    if ui.button("Capture now").clicked() {
                        self.commit_active_edit();
                        if let Some(note) = self.notes.iter().find(|note| note.document.id == id) {
                            let label = self.version_label.trim().to_string();
                            let label = (!label.is_empty()).then_some(label.as_str());
                            match store.capture(&note.document, label) {
                                Ok(Some(_)) => self.set_status("Version captured", false),
                                Ok(None) => self.set_status("No changes since the last version", false),
                                Err(error) => self.set_status(format!("Couldn’t capture: {error}"), true),
                            }
                        }
                    }
                });
                ui.separator();
                if snapshots.is_empty() {
                    ui.label(RichText::new("No saved versions yet.").color(self.palette.muted));
                }
                ScrollArea::vertical().max_height(420.0).show(ui, |ui| {
                    let mut restore = None;
                    let mut delete = None;
                    for (index, snapshot) in snapshots.iter().enumerate() {
                        ui.horizontal(|ui| {
                            let label = snapshot.label.clone().unwrap_or_else(|| "Autosave".into());
                            ui.label(
                                RichText::new(label).strong(),
                            );
                            ui.label(
                                RichText::new(
                                    snapshot.created_at.format("%e %b %Y · %H:%M:%S").to_string(),
                                )
                                .small()
                                .color(self.palette.muted),
                            );
                            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                                if ui.small_button("Restore").clicked() {
                                    restore = Some(index);
                                }
                                if ui.small_button("×").clicked() {
                                    delete = Some(index);
                                }
                                let comparing = self.version_diff.as_ref() == Some(&snapshot.url);
                                if ui.small_button(if comparing { "Hide diff" } else { "Diff" }).clicked() {
                                    self.version_diff = if comparing {
                                        None
                                    } else {
                                        Some(snapshot.url.clone())
                                    };
                                }
                            });
                        });
                        ui.separator();
                    }
                    if let Some(index) = restore {
                        if let Some(snapshot) = snapshots.get(index) {
                            self.version_diff = None;
                            self.commit_active_edit();
                            if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
                                let _ = store.capture(&note.document, Some("Before restore"));
                                if let Ok(restored) = store.load(snapshot) {
                                    let mut restored = restored;
                                    restored.id = note.document.id;
                                    note.document = restored;
                                    self.mark_dirty(id);
                                    self.set_status("Version restored", false);
                                }
                            }
                        }
                    }
                    if let Some(index) = delete {
                        if let Some(snapshot) = snapshots.get(index) {
                            let _ = store.delete(snapshot);
                            self.version_diff = None;
                        }
                    }
                });
                if let Some(lines) = &diff_lines {
                    ui.separator();
                    let (added, removed) = diff::summary(lines);
                    ui.label(
                        RichText::new(format!(
                            "Compared with the current note · +{added} added · −{removed} removed"
                        ))
                        .strong(),
                    );
                    ScrollArea::vertical()
                        .id_salt("version-diff")
                        .max_height(300.0)
                        .show(ui, |ui| {
                            for line in lines {
                                let (prefix, color) = match line.kind {
                                    DiffKind::Equal => (" ", self.palette.muted),
                                    DiffKind::Added => ("+", self.palette.accent),
                                    DiffKind::Removed => ("−", self.palette.danger),
                                };
                                ui.label(
                                    RichText::new(format!("{prefix} {}", line.text))
                                        .monospace()
                                        .color(color),
                                );
                            }
                        });
                }
            });
        self.show_versions = open;
        if !open {
            self.version_diff = None;
        }
    }

    fn trash_window(&mut self, ctx: &egui::Context) {
        let mut open = self.show_trash;
        let trashed = self.repo.trashed_documents();
        egui::Window::new("Trash")
            .open(&mut open)
            .default_width(520.0)
            .show(ctx, |ui| {
                if trashed.is_empty() {
                    ui.label(RichText::new("Trash is empty.").color(self.palette.muted));
                }
                ScrollArea::vertical().max_height(380.0).show(ui, |ui| {
                    let mut restore: Option<(PathBuf, String)> = None;
                    let mut remove = None;
                    for stored in &trashed {
                        ui.horizontal(|ui| {
                            ui.label(&stored.document.title);
                            ui.label(
                                RichText::new(
                                    stored
                                        .document
                                        .updated_at
                                        .format("%e %b %Y")
                                        .to_string(),
                                )
                                .small()
                                .color(self.palette.muted),
                            );
                            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                                if ui.small_button("Restore").clicked() {
                                    restore = Some((stored.url.clone(), stored.folder.clone()));
                                }
                                if ui.small_button("Delete forever").clicked() {
                                    remove = Some(stored.url.clone());
                                }
                            });
                        });
                    }
                    if let Some((url, folder)) = restore {
                        match self.repo.restore_trash(&url) {
                            Ok(new_url) => {
                                if let Ok(document) = self.repo.document_at(&new_url) {
                                    self.notes.push(LoadedNote {
                                        document: document.clone(),
                                        url: new_url,
                                        folder,
                                    });
                                    self.open(document.id);
                                }
                                self.set_status("Note restored", false);
                            }
                            Err(error) => self.set_status(format!("Restore failed: {error}"), true),
                        }
                    }
                    if let Some(url) = remove {
                        match self.repo.delete_permanently(&url) {
                            Ok(()) => self.set_status("Note deleted permanently", false),
                            Err(error) => self.set_status(format!("Delete failed: {error}"), true),
                        }
                    }
                });
            });
        self.show_trash = open;
    }

    fn outline_window(&mut self, ctx: &egui::Context) {
        let Some(id) = self.active else { return };
        let mut open = self.show_outline;
        let headings = self
            .notes
            .iter()
            .find(|note| note.document.id == id)
            .map(|note| panels::outline(&note.document))
            .unwrap_or_default();
        let mut close = false;
        egui::Window::new("Outline")
            .open(&mut open)
            .default_width(380.0)
            .show(ctx, |ui| {
                if headings.is_empty() {
                    ui.label(RichText::new("No headings yet.").color(self.palette.muted));
                }
                for (level, text, paragraph_id) in &headings {
                    ui.horizontal(|ui| {
                        ui.add_space((*level as f32 - 1.0) * 12.0);
                        if ui.link(text).clicked() {
                            self.scroll_target = Some(*paragraph_id);
                            self.editor.editing = Some(*paragraph_id);
                            self.editor.buffer = self
                                .notes
                                .iter()
                                .find(|note| note.document.id == id)
                                .and_then(|note| note.document.item(*paragraph_id))
                                .and_then(|item| item.paragraph_data())
                                .map(|paragraph| paragraph.markdown.clone())
                                .unwrap_or_default();
                            self.editor.focus_request = true;
                            close = true;
                        }
                    });
                }
            });
        if close {
            open = false;
        }
        self.show_outline = open;
    }

    fn open_properties(&mut self) {
        let Some(note) = self.active_note() else { return };
        let rows = note
            .document
            .frontmatter
            .as_ref()
            .map(|properties| {
                properties
                    .iter()
                    .map(|(key, value)| (key.clone(), value.clone()))
                    .collect()
            })
            .unwrap_or_default();
        let page_size = note.document.resolved_page_size();
        self.property_rows = rows;
        self.property_new_key.clear();
        self.property_new_value.clear();
        self.property_page_size = page_size;
        self.show_properties = true;
    }

    fn properties_window(&mut self, ctx: &egui::Context) {
        if !self.show_properties {
            return;
        }
        let Some(id) = self.active else {
            self.show_properties = false;
            return;
        };
        let mut open = true;
        let mut apply = false;
        let mut cancel = false;
        egui::Window::new("Note properties")
            .open(&mut open)
            .default_width(480.0)
            .resizable(true)
            .show(ctx, |ui| {
                ui.label(RichText::new("PAGE").small().color(self.palette.faint));
                egui::Grid::new("page-properties")
                    .num_columns(2)
                    .spacing([10.0, 6.0])
                    .show(ui, |ui| {
                        ui.label("Page size");
                        egui::ComboBox::from_id_salt("note-page-size")
                            .selected_text(self.property_page_size.display_name())
                            .show_ui(ui, |ui| {
                                for size in [
                                    CanvasPageSize::A4,
                                    CanvasPageSize::Letter,
                                    CanvasPageSize::A3,
                                    CanvasPageSize::Infinite,
                                ] {
                                    ui.selectable_value(
                                        &mut self.property_page_size,
                                        size,
                                        size.display_name(),
                                    );
                                }
                            });
                        ui.end_row();
                    });
                ui.add_space(10.0);
                ui.label(RichText::new("FRONTMATTER").small().color(self.palette.faint));
                ui.label(
                    RichText::new(
                        "Properties are stored as YAML at the top of the Markdown export and are searchable.",
                    )
                    .small()
                    .color(self.palette.muted),
                );
                let mut remove = None;
                egui::Grid::new("frontmatter-rows")
                    .num_columns(3)
                    .spacing([8.0, 6.0])
                    .show(ui, |ui| {
                        for (index, (key, value)) in self.property_rows.iter_mut().enumerate() {
                            ui.add(
                                egui::TextEdit::singleline(key)
                                    .hint_text("Key")
                                    .desired_width(150.0),
                            );
                            ui.add(
                                egui::TextEdit::singleline(value)
                                    .hint_text("Value")
                                    .desired_width(230.0),
                            );
                            if ui.small_button("×").on_hover_text("Remove property").clicked() {
                                remove = Some(index);
                            }
                            ui.end_row();
                        }
                    });
                if let Some(index) = remove {
                    self.property_rows.remove(index);
                }
                ui.horizontal(|ui| {
                    ui.add(
                        egui::TextEdit::singleline(&mut self.property_new_key)
                            .hint_text("New key")
                            .desired_width(150.0),
                    );
                    ui.add(
                        egui::TextEdit::singleline(&mut self.property_new_value)
                            .hint_text("Value")
                            .desired_width(200.0),
                    );
                    if ui.button("Add").clicked() && !self.property_new_key.trim().is_empty() {
                        self.property_rows.push((
                            std::mem::take(&mut self.property_new_key),
                            std::mem::take(&mut self.property_new_value),
                        ));
                    }
                });
                ui.separator();
                ui.horizontal(|ui| {
                    if ui.button("Apply").clicked() {
                        apply = true;
                    }
                    if ui.button("Cancel").clicked() {
                        cancel = true;
                    }
                });
            });
        if apply {
            self.commit_active_edit();
            self.push_undo(id);
            let mut properties = std::collections::BTreeMap::new();
            for (key, value) in &self.property_rows {
                let key = key.trim();
                if !key.is_empty() {
                    properties.insert(key.to_string(), value.clone());
                }
            }
            if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
                note.document.frontmatter = if properties.is_empty() {
                    None
                } else {
                    Some(properties)
                };
                note.document.page_size = Some(self.property_page_size);
                note.document.updated_at = chrono::Utc::now();
            }
            self.mark_dirty(id);
            self.show_properties = false;
        } else if cancel {
            self.show_properties = false;
        } else if !open {
            self.show_properties = false;
        }
    }

    fn backlinks_window(&mut self, ctx: &egui::Context) {
        let Some(id) = self.active else { return };
        let mut open = self.show_backlinks;
        let links = search::backlinks(&self.documents(), id);
        egui::Window::new("Backlinks")
            .open(&mut open)
            .default_width(430.0)
            .show(ctx, |ui| {
                if links.is_empty() {
                    ui.label(
                        RichText::new("No other note links to or mentions this title yet.")
                            .color(self.palette.muted),
                    );
                    return;
                }
                let linked = links.iter().filter(|link| link.linked).count();
                ui.label(
                    RichText::new(format!("{linked} linked · {} unlinked", links.len() - linked))
                        .small()
                        .color(self.palette.faint),
                );
                ScrollArea::vertical().max_height(380.0).show(ui, |ui| {
                    let mut open_note = None;
                    for link in &links {
                        ui.horizontal(|ui| {
                            ui.label(if link.linked { "→" } else { "·" });
                            if ui
                                .add(egui::Button::new(RichText::new(&link.title).strong()).frame(false))
                                .clicked()
                            {
                                open_note = Some(link.document_id);
                            }
                        });
                        ui.label(
                            RichText::new(&link.snippet)
                                .small()
                                .color(self.palette.muted),
                        );
                        ui.separator();
                    }
                    if let Some(id) = open_note {
                        self.open(id);
                        self.show_backlinks = false;
                    }
                });
            });
        self.show_backlinks = open;
    }

    fn graph_window(&mut self, ctx: &egui::Context) {
        let mut open = self.show_note_graph;
        egui::Window::new("Note graph")
            .open(&mut open)
            .default_size([760.0, 560.0])
            .show(ctx, |ui| {
                let desired = ui.available_size();
                if (desired.x - self.graph_layout_size.0).abs() > 8.0
                    || (desired.y - self.graph_layout_size.1).abs() > 8.0
                {
                    note_graph::layout(&mut self.note_graph, desired.x as f64, desired.y as f64);
                    self.graph_layout_size = (desired.x, desired.y);
                }
                let clicked = panels::note_graph_view(ui, &self.note_graph, &self.palette, true);
                if let Some(index) = clicked {
                    if let Some(node) = self.note_graph.nodes.get(index) {
                        let id = node.id;
                        self.open(id);
                        self.show_note_graph = false;
                    }
                }
            });
        self.show_note_graph = open;
    }

    fn about_window(&mut self, ctx: &egui::Context) {
        let mut open = self.show_about;
        egui::Window::new("About Inkdown")
            .open(&mut open)
            .resizable(false)
            .show(ctx, |ui| {
                ui.heading("Inkdown for Linux");
                ui.label(format!("Version {}", env!("CARGO_PKG_VERSION")));
                ui.add_space(6.0);
                ui.label("A mathematical writing workspace: Markdown, LaTeX-style maths, live graphs, fourteen chart types and vector ink in one continuous page.");
                ui.add_space(6.0);
                ui.label(format!(
                    "Notes are readable .inkdown JSON in {}",
                    self.repo.folder.display()
                ));
                ui.add_space(6.0);
                ui.label("MIT License · Native Rust + egui · No web view, no telemetry");
                ui.separator();
                ui.label(egui::RichText::new("Document format compatible with the macOS edition.").small());
            });
        self.show_about = open;
    }

    fn shortcuts_window(&mut self, ctx: &egui::Context) {
        let mut open = self.show_shortcuts;
        egui::Window::new("Keyboard shortcuts")
            .open(&mut open)
            .resizable(false)
            .show(ctx, |ui| {
                egui::Grid::new("shortcut-grid").num_columns(2).striped(true).show(ui, |ui| {
                    for (key, action) in [
                        ("Ctrl+N", "New note"),
                        ("Ctrl+S", "Save now"),
                        ("Ctrl+F", "Find in notes"),
                        ("Ctrl+Shift+F", "Global search"),
                        ("Ctrl+Z", "Undo"),
                        ("Ctrl+Shift+Z", "Redo"),
                        ("Ctrl+W", "Close tab"),
                        ("Ctrl+= / -", "Zoom page"),
                        ("Ctrl+P", "Export PDF"),
                        ("Ctrl+G / Ctrl+Shift+G", "Group / ungroup selection"),
                        ("Arrows / Alt+Arrows", "Nudge / resize selection"),
                        ("Delete", "Delete selection"),
                        ("Esc", "Finish editing or clear selection"),
                        ("Ctrl+Enter", "Finish editing"),
                        ("Click a block", "Edit its Markdown"),
                        ("Right-click object", "Chart, graph and item actions"),
                    ] {
                        ui.label(RichText::new(key).monospace());
                        ui.label(action);
                        ui.end_row();
                    }
                });
            });
        self.show_shortcuts = open;
    }

    fn chart_window(&mut self, ctx: &egui::Context) {
        let Some(mut draft) = self.chart_draft.take() else { return };
        let mut open = true;
        let mut changed = false;
        egui::Window::new("Chart editor")
            .default_width(600.0)
            .resizable(true)
            .show(ctx, |ui| {
                changed |= panels::chart_editor(ui, &mut draft, &self.palette);
                ui.separator();
                ui.horizontal(|ui| {
                    if ui.button("Load CSV…").clicked() {
                        if let Some(path) = rfd::FileDialog::new()
                            .add_filter("CSV", &["csv", "tsv", "txt"])
                            .pick_file()
                        {
                            match std::fs::read(&path)
                                .map(|data| inkdown_core::chart::decode_csv(&data))
                                .ok()
                                .and_then(|text| {
                                    inkdown_core::chart::marks_from_csv(
                                        &text,
                                        &draft.chart.title,
                                    )
                                }) {
                                Some(chart) => {
                                    draft.set_chart(chart);
                                    changed = true;
                                    self.set_status(
                                        format!("Loaded {}", path.display()),
                                        false,
                                    );
                                }
                                None => self.set_status(
                                    "That CSV needs a header row and at least one numeric column",
                                    true,
                                ),
                            }
                        }
                    }
                    if ui.button("Done").clicked() {
                        open = false;
                    }
                    if ui.button("Close without applying").clicked() {
                        changed = false;
                        open = false;
                    }
                });
            });
        if changed {
            if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == self.active.unwrap_or_default()) {
                if let Some(item) = note.document.item_mut(draft.item_id) {
                    if let Some(chart) = item.chart_data_mut() {
                        *chart = draft.chart.clone();
                        note.document.updated_at = chrono::Utc::now();
                    }
                }
            }
            if let Some(id) = self.active {
                self.mark_dirty(id);
            }
        }
        if open {
            self.chart_draft = Some(draft);
        }
    }

    fn graph_editor_window(&mut self, ctx: &egui::Context) {
        let Some((item_id, mut graph)) = self.graph_draft.take() else { return };
        let mut open = true;
        let mut changed = false;
        egui::Window::new("Graph editor")
            .default_width(640.0)
            .resizable(true)
            .show(ctx, |ui| {
                changed |= panels::graph_editor(ui, &mut graph, &self.palette);
                ui.separator();
                ui.horizontal(|ui| {
                    if ui.button("Done").clicked() {
                        open = false;
                    }
                });
            });
        if changed {
            if let Some(id) = self.active {
                if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == id) {
                    if let Some(item) = note.document.item_mut(item_id) {
                        if let Some(target) = item.graph_data_mut() {
                            *target = graph.clone();
                            note.document.updated_at = chrono::Utc::now();
                        }
                    }
                }
                self.mark_dirty(id);
            }
        }
        if open {
            self.graph_draft = Some((item_id, graph));
        }
    }

    fn text_box_window(&mut self, ctx: &egui::Context) {
        let Some((item_id, mut text, mut font_size)) = self.text_box_draft.take() else { return };
        let mut open = true;
        let mut apply = false;
        egui::Window::new("Text box")
            .open(&mut open)
            .default_width(440.0)
            .resizable(true)
            .show(ctx, |ui| {
                ui.label("Text");
                ui.add(
                    egui::TextEdit::multiline(&mut text)
                        .desired_rows(5)
                        .desired_width(f32::INFINITY),
                );
                ui.horizontal(|ui| {
                    ui.label("Font size");
                    ui.add(egui::Slider::new(&mut font_size, 9.0..=48.0));
                });
                ui.separator();
                if ui.button("Apply").clicked() {
                    apply = true;
                }
            });
        if apply {
            if let Some(active) = self.active {
                let mut updated = false;
                if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == active) {
                    if let Some(item) = note.document.item_mut(item_id) {
                        if let Some(text_box) = item.text_box_data_mut() {
                            text_box.text = text.clone();
                            text_box.font_size = font_size;
                            note.document.updated_at = chrono::Utc::now();
                            updated = true;
                        }
                    }
                }
                if updated {
                    self.mark_dirty(active);
                    self.set_status("Text box updated", false);
                }
            }
            self.text_box_draft = None;
        } else if open {
            self.text_box_draft = Some((item_id, text, font_size));
        } else {
            self.text_box_draft = None;
        }
    }

    fn rename_window(&mut self, ctx: &egui::Context) {
        let Some((id, mut title)) = self.rename_target.take() else { return };
        let mut open = true;
        let mut apply = false;
        egui::Window::new("Rename note")
            .collapsible(false)
            .resizable(false)
            .show(ctx, |ui| {
                let response = ui.add(egui::TextEdit::singleline(&mut title).desired_width(320.0));
                response.request_focus();
                ui.horizontal(|ui| {
                    if ui.button("Rename").clicked() {
                        apply = true;
                    }
                    if ui.button("Cancel").clicked() {
                        open = false;
                    }
                });
            });
        if apply {
            self.rename_target = Some((id, title));
            self.commit_rename();
        } else if open {
            self.rename_target = Some((id, title));
        }
    }

    fn new_folder_window(&mut self, ctx: &egui::Context) {
        let Some(mut name) = self.new_folder_name.take() else { return };
        let mut open = true;
        let mut apply = false;
        egui::Window::new("New folder")
            .collapsible(false)
            .resizable(false)
            .show(ctx, |ui| {
                let response = ui.add(egui::TextEdit::singleline(&mut name).desired_width(260.0));
                response.request_focus();
                if ui.button("Create").clicked() {
                    apply = true;
                }
            });
        if apply && !name.trim().is_empty() {
            let parent = self.folder_filter.clone().unwrap_or_default();
            match self.repo.create_folder(&name, &parent) {
                Ok(path) => {
                    self.folder_filter = Some(path);
                    self.set_status("Folder created", false);
                    open = false;
                }
                Err(error) => self.set_status(format!("Couldn’t create folder: {error}"), true),
            }
        }
        if open {
            self.new_folder_name = Some(name);
        }
    }

    fn clean_images_window(&mut self, ctx: &egui::Context) {
        let mut open = self.show_clean_images;
        egui::Window::new("Clean up images")
            .open(&mut open)
            .collapsible(false)
            .show(ctx, |ui| {
                ui.label("Move images that no note, trashed note or template references to .images-trash?");
                ui.label(
                    RichText::new("Nothing is permanently deleted.")
                        .small()
                        .color(self.palette.muted),
                );
                ui.horizontal(|ui| {
                    if ui.button("Clean up").clicked() {
                        self.clean_images();
                    }
                    if ui.button("Cancel").clicked() {
                        self.show_clean_images = false;
                    }
                });
            });
        self.show_clean_images = open;
    }

    fn command_buttons(&mut self, ui: &mut Ui) {
        ui.horizontal_wrapped(|ui| {
            if ui.button("+ Text").clicked() {
                self.insert_text_block();
            }
            if ui.button("Chart").clicked() {
                self.insert_item(ItemKind::chart(inkdown_core::models::ChartData::starter(ChartKind::Line)), 602.0, 320.0);
            }
            if ui.button("Graph").clicked() {
                self.insert_item(ItemKind::graph(GraphData::starter()), 602.0, 380.0);
            }
            if ui.button("Ink").clicked() {
                self.ink.tool = Some(InkTool::Pen);
            }
            if ui.button("Image").clicked() {
                self.insert_image();
            }
            ui.separator();
            if ui.button("History").clicked() {
                self.show_versions = true;
            }
            if ui.button("Outline").clicked() {
                self.show_outline = true;
            }
        });
    }
}

impl eframe::App for InkdownApp {
    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        if std::mem::take(&mut self.theme_dirty) {
            theme::apply(ctx, &self.palette, self.settings.ui_scale);
        }
        self.handle_canvas_keys(ctx);
        // Global keyboard shortcuts.
        if ctx.input_mut(|i| i.consume_key(egui::Modifiers::COMMAND, egui::Key::N)) {
            self.new_note(None);
        }
        if ctx.input_mut(|i| i.consume_key(egui::Modifiers::COMMAND, egui::Key::S)) {
            self.commit_active_edit();
            self.save_all();
        }
        if ctx.input_mut(|i| {
            i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::SHIFT, egui::Key::F)
        }) {
            self.show_search = true;
        } else if ctx.input_mut(|i| i.consume_key(egui::Modifiers::COMMAND, egui::Key::F)) {
            self.show_search = true;
            self.search_hits = search::search(&self.documents(), &self.search_query);
        }
        if ctx.input_mut(|i| i.consume_key(egui::Modifiers::COMMAND, egui::Key::W)) {
            if let Some(id) = self.active {
                self.close_tab(id);
            }
        }
        if ctx.input_mut(|i| i.consume_key(egui::Modifiers::COMMAND, egui::Key::Equals)) {
            self.settings.prose_zoom = (self.settings.prose_zoom + 0.1).min(2.0);
        }
        if ctx.input_mut(|i| i.consume_key(egui::Modifiers::COMMAND, egui::Key::Minus)) {
            self.settings.prose_zoom = (self.settings.prose_zoom - 0.1).max(0.6);
        }
        if ctx.input_mut(|i| i.consume_key(egui::Modifiers::COMMAND, egui::Key::P)) {
            self.commit_active_edit();
            self.export_pdf();
        }
        if self.editor.editing.is_none() {
            if ctx.input_mut(|i| i.consume_key(egui::Modifiers::COMMAND, egui::Key::Z)) {
                self.undo();
            }
            if ctx.input_mut(|i| {
                i.consume_key(egui::Modifiers::COMMAND | egui::Modifiers::SHIFT, egui::Key::Z)
            }) {
                self.redo();
            }
        }

        let mut command = None;
        egui::TopBottomPanel::top("menu")
            .frame(egui::Frame::NONE.fill(self.palette.paper).inner_margin(egui::Margin::symmetric(8, 4)))
            .show(ctx, |ui| {
                command = self.menu_bar(ui);
            });
        if let Some(command) = command {
            self.run_command(command);
        }

        if self.ink.tool.is_some() {
            egui::TopBottomPanel::top("ink-bar")
                .frame(egui::Frame::NONE.fill(self.palette.panel).inner_margin(egui::Margin::symmetric(10, 6)))
                .show(ctx, |ui| self.ink_bar(ui));
        }

        if self.settings.show_sidebar {
            egui::SidePanel::left("sidebar")
                .resizable(true)
                .default_width(272.0)
                .min_width(220.0)
                .frame(
                    egui::Frame::NONE
                        .fill(self.palette.sidebar)
                        .inner_margin(egui::Margin::symmetric(10, 6)),
                )
                .show(ctx, |ui| {
                    if let Some(action) = self.sidebar(ui) {
                        self.apply_sidebar(action);
                    }
                });
        }

        egui::TopBottomPanel::bottom("status")
            .frame(egui::Frame::NONE.fill(self.palette.panel).inner_margin(egui::Margin::symmetric(12, 3)))
            .show(ctx, |ui| {
                ui.horizontal(|ui| {
                    let note = self.active_note();
                    if let Some(note) = note {
                        ui.label(
                            RichText::new(format!("{} · {}", note.document.title, note.folder))
                                .small()
                                .color(self.palette.muted),
                        );
                    } else {
                        ui.label(RichText::new("No note open").small().color(self.palette.muted));
                    }
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        if let Some((message, at, error)) = &self.status {
                            if at.elapsed() < Duration::from_secs(8) {
                                ui.label(
                                    RichText::new(message.as_str())
                                        .small()
                                        .color(if *error { self.palette.danger } else { self.palette.muted }),
                                );
                            }
                        } else {
                            ui.label(
                                RichText::new(if self.dirty.is_empty() { "All changes saved" } else { "Saving…" })
                                    .small()
                                    .color(self.palette.muted),
                            );
                        }
                    });
                });
            });

        egui::CentralPanel::default()
            .frame(egui::Frame::NONE.fill(self.palette.bg))
            .show(ctx, |ui| {
                egui::TopBottomPanel::top("tabs")
                    .frame(egui::Frame::NONE.fill(self.palette.paper).inner_margin(egui::Margin::symmetric(8, 4)))
                    .show_inside(ui, |ui| {
                        self.tab_bar(ui);
                    });
                self.selection_toolbar(ui);
                if self.active.is_some() {
                    ScrollArea::vertical()
                        .id_salt("document-scroll")
                        .auto_shrink([false, false])
                        .show(ui, |ui| {
                            let active = self.active.unwrap();
                            let mut doc_response = None;
                            if let Some(note) = self.notes.iter_mut().find(|note| note.document.id == active) {
                                let response = document_view::show(
                                    ui,
                                    &mut note.document,
                                    &mut self.editor,
                                    &mut self.textures,
                                    &self.repo,
                                    &self.palette,
                                    self.settings.prose_zoom,
                                    &mut self.ink,
                                    self.scroll_target.take(),
                                );
                                doc_response = Some(response);
                            }
                            if let Some(response) = doc_response {
                                if response.changed {
                                    self.mark_dirty(active);
                                }
                                if !response.actions.is_empty() {
                                    self.apply_doc_actions(response.actions);
                                }
                            }
                        });
                } else {
                    ui.centered_and_justified(|ui| {
                        ui.vertical_centered(|ui| {
                            ui.add_space(80.0);
                            ui.label(RichText::new("Inkdown").size(34.0).color(self.palette.ink));
                            ui.label(
                                RichText::new("Select a note, or create one to begin.")
                                    .color(self.palette.muted),
                            );
                            ui.add_space(12.0);
                            self.command_buttons(ui);
                        });
                    });
                }
            });

        self.settings_window(ctx);
        self.search_window(ctx);
        self.versions_window(ctx);
        self.trash_window(ctx);
        self.outline_window(ctx);
        self.properties_window(ctx);
        self.backlinks_window(ctx);
        self.graph_window(ctx);
        self.about_window(ctx);
        self.shortcuts_window(ctx);
        self.chart_window(ctx);
        self.graph_editor_window(ctx);
        self.text_box_window(ctx);
        self.rename_window(ctx);
        self.new_folder_window(ctx);
        self.clean_images_window(ctx);

        if let Some(deadline) = self.save_deadline {
            if Instant::now() >= deadline {
                self.save_all();
            }
        }
        if !self.dirty.is_empty() {
            ctx.request_repaint_after(Duration::from_millis(250));
        }
        if let Some((_, at, _)) = &self.status {
            if at.elapsed() < Duration::from_secs(8) {
                ctx.request_repaint_after(Duration::from_millis(500));
            }
        }
    }

    fn on_exit(&mut self, _gl: Option<&eframe::glow::Context>) {
        self.commit_active_edit();
        self.save_session();
        self.save_all();
    }
}

/// Every image file a note refers to, gathered from image items, Markdown
/// images, wiki embeds and text boxes. The PDF exporter embeds only these, so
/// a large vault does not decode images the note never shows.
fn collect_pdf_image_names(document: &CanvasDocument) -> Vec<String> {
    let mut names = Vec::new();
    for item in &document.items {
        if let Some(image) = item.image_data() {
            names.push(inkdown_core::pdf::image_name(&image.file_name));
        }
        if let Some(paragraph) = item.paragraph_data() {
            for block in inkdown_core::markdown::parse(&paragraph.markdown) {
                collect_block_image_names(&block, &mut names);
            }
        }
        if let Some(text_box) = item.text_box_data() {
            collect_inline_image_names(&text_box.text, &mut names);
        }
    }
    names.retain(|name| !name.trim().is_empty());
    names.sort();
    names.dedup();
    names
}

fn collect_block_image_names(block: &inkdown_core::markdown::Block, names: &mut Vec<String>) {
    use inkdown_core::markdown::Block;
    match block {
        Block::Image { source, .. } => names.push(inkdown_core::pdf::image_name(source)),
        Block::Embed(name) => names.push(inkdown_core::pdf::image_name(name)),
        Block::Heading { text, .. }
        | Block::Paragraph(text)
        | Block::Quote(text)
        | Block::Math(text)
        | Block::Mermaid(text)
        | Block::Html(text) => collect_inline_image_names(text, names),
        Block::BulletList(items) | Block::OrderedList(items) => {
            for item in items {
                collect_inline_image_names(&item.text, names);
            }
        }
        Block::Callout { text, .. } => collect_inline_image_names(text, names),
        Block::Footnote { text, .. } => collect_inline_image_names(text, names),
        Block::Table { headers, rows, .. } => {
            for cell in headers.iter().chain(rows.iter().flatten()) {
                collect_inline_image_names(cell, names);
            }
        }
        Block::Code { .. } | Block::Rule => {}
    }
}

fn collect_inline_image_names(source: &str, names: &mut Vec<String>) {
    use inkdown_core::markdown::Inline;
    for token in inkdown_core::markdown::parse_inline(source) {
        match token {
            Inline::Image { source, .. } => names.push(inkdown_core::pdf::image_name(&source)),
            Inline::Emphasis(children)
            | Inline::Strong(children)
            | Inline::Strike(children)
            | Inline::Highlight(children) => {
                for child in children {
                    collect_inline_token_image_names(&child, names);
                }
            }
            Inline::Link { text, .. } => {
                for child in text {
                    collect_inline_token_image_names(&child, names);
                }
            }
            _ => {}
        }
    }
}

fn collect_inline_token_image_names(token: &inkdown_core::markdown::Inline, names: &mut Vec<String>) {
    use inkdown_core::markdown::Inline;
    match token {
        Inline::Image { source, .. } => names.push(inkdown_core::pdf::image_name(source)),
        Inline::Emphasis(children)
        | Inline::Strong(children)
        | Inline::Strike(children)
        | Inline::Highlight(children) => {
            for child in children {
                collect_inline_token_image_names(child, names);
            }
        }
        Inline::Link { text, .. } => {
            for child in text {
                collect_inline_token_image_names(child, names);
            }
        }
        _ => {}
    }
}

/// Hand a link to the desktop's URL handler. Kept behind a small helper so the
/// link path never tries to open a file or an unapproved scheme.
/// The first non-flag command-line argument, used for `.inkdown` file
/// association and for launching the editor on an existing vault.
fn startup_location() -> Option<PathBuf> {
    std::env::args_os()
        .skip(1)
        .map(PathBuf::from)
        .find(|path| !path.to_string_lossy().starts_with('-'))
}

fn same_path(left: &std::path::Path, right: &std::path::Path) -> bool {
    match (left.canonicalize(), right.canonicalize()) {
        (Ok(left), Ok(right)) => left == right,
        _ => left == right,
    }
}

fn open_external(url: &str) -> bool {
    #[cfg(target_os = "linux")]
    {
        if std::process::Command::new("xdg-open").arg(url).spawn().is_ok() {
            return true;
        }
        if std::process::Command::new("gio")
            .args(["open", url])
            .spawn()
            .is_ok()
        {
            return true;
        }
        return false;
    }
    #[cfg(target_os = "macos")]
    {
        std::process::Command::new("open").arg(url).spawn().is_ok()
    }
    #[cfg(target_os = "windows")]
    {
        std::process::Command::new("cmd")
            .args(["/C", "start", "", url])
            .spawn()
            .is_ok()
    }
    #[cfg(not(any(target_os = "linux", target_os = "macos", target_os = "windows")))]
    {
        false
    }
}

//! Inkdown for Linux, Slint edition.
//!
//! The Slint interface owns presentation; `inkdown-core` owns the document
//! model, Markdown, mathematics, storage and export. This crate is the bridge
//! between the two, and the replacement for the egui UI over time.

slint::include_modules!();

use inkdown_core::markdown;
use inkdown_core::models::{CanvasDocument, CanvasItem, ItemKind};
use inkdown_core::repository::NotesRepository;
use slint::{ModelRc, VecModel};
use std::cell::RefCell;
use std::collections::{BTreeMap, HashSet};
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::time::{Duration, Instant};
use uuid::Uuid;

const AUTOSAVE: Duration = Duration::from_millis(700);
const STATUS_LIFETIME: Duration = Duration::from_secs(4);

struct LoadedNote {
    document: CanvasDocument,
    url: PathBuf,
    folder: String,
}

struct AppState {
    repo: NotesRepository,
    notes: Vec<LoadedNote>,
    active: Option<Uuid>,
    dirty: HashSet<Uuid>,
    save_deadline: Option<Instant>,
    status: String,
    status_until: Option<Instant>,
    search: String,
    folder_filter: Option<String>,
    tag_filter: Option<String>,
    favorites_only: bool,
    dark: bool,
    show_sidebar: bool,
    confirm_delete: Option<Uuid>,
}

impl AppState {
    fn new() -> Self {
        let vault_settings = NotesRepository::read_settings();
        let folder = if vault_settings.folder.trim().is_empty() {
            NotesRepository::default_folder()
        } else {
            PathBuf::from(&vault_settings.folder)
        };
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
            let url = repo.save(&document, None, "").unwrap_or_default();
            notes.push(LoadedNote {
                document,
                url,
                folder: String::new(),
            });
        }
        notes.sort_by(|a, b| b.document.updated_at.cmp(&a.document.updated_at));
        let active = notes.first().map(|note| note.document.id);
        let (dark, show_sidebar) = load_prefs();

        Self {
            repo,
            notes,
            active,
            dirty: HashSet::new(),
            save_deadline: None,
            status: String::new(),
            status_until: None,
            search: String::new(),
            folder_filter: None,
            tag_filter: None,
            favorites_only: false,
            dark,
            show_sidebar,
            confirm_delete: None,
        }
    }

    fn active_note(&self) -> Option<&LoadedNote> {
        let active = self.active?;
        self.notes.iter().find(|note| note.document.id == active)
    }

    fn note_by_id(&self, id: Uuid) -> Option<&LoadedNote> {
        self.notes.iter().find(|note| note.document.id == id)
    }

    fn note_by_id_mut(&mut self, id: Uuid) -> Option<&mut LoadedNote> {
        self.notes.iter_mut().find(|note| note.document.id == id)
    }

    fn mark_dirty(&mut self, id: Uuid) {
        self.dirty.insert(id);
        self.save_deadline = Some(Instant::now() + AUTOSAVE);
        if let Some(note) = self.note_by_id_mut(id) {
            note.document.updated_at = chrono::Utc::now();
        }
    }

    fn set_status(&mut self, text: impl Into<String>) {
        self.status = text.into();
        self.status_until = Some(Instant::now() + STATUS_LIFETIME);
    }

    fn filtered_notes(&self) -> Vec<&LoadedNote> {
        let query = self.search.trim().to_lowercase();
        let mut notes: Vec<&LoadedNote> = self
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
                    if !markdown::extract_tags(&document_text(&note.document)).contains(tag) {
                        return false;
                    }
                }
                if !query.is_empty() {
                    let title = note.document.title.to_lowercase();
                    if !title.contains(&query)
                        && !document_text(&note.document)
                            .to_lowercase()
                            .contains(&query)
                    {
                        return false;
                    }
                }
                true
            })
            .collect();
        notes.sort_by(|a, b| {
            b.document
                .pinned()
                .cmp(&a.document.pinned())
                .then_with(|| b.document.updated_at.cmp(&a.document.updated_at))
        });
        notes
    }

    fn filter_label(&self) -> String {
        if let Some(tag) = &self.tag_filter {
            return format!("#{tag}");
        }
        if let Some(folder) = &self.folder_filter {
            return folder.clone();
        }
        if self.favorites_only {
            return "Favorites".into();
        }
        "All notes".into()
    }

    fn save_dirty(&mut self) -> bool {
        let ids: Vec<Uuid> = self.dirty.iter().copied().collect();
        let mut saved = 0;
        for id in ids {
            let Some(index) = self.notes.iter().position(|note| note.document.id == id) else {
                continue;
            };
            let note = &self.notes[index];
            match self
                .repo
                .save(&note.document, Some(&note.url), &note.folder)
            {
                Ok(url) => {
                    self.notes[index].url = url;
                    self.dirty.remove(&id);
                    saved += 1;
                }
                Err(error) => {
                    self.set_status(format!("Save failed: {error}"));
                }
            }
        }
        self.save_deadline = None;
        if saved > 0 {
            self.set_status("Saved");
        }
        saved > 0
    }

    fn save_now(&mut self) {
        self.dirty.insert(self.active.unwrap_or(Uuid::nil()));
        self.dirty.remove(&Uuid::nil());
        if let Some(active) = self.active {
            self.dirty.insert(active);
        }
        self.save_dirty();
    }

    fn vault_label(&self) -> String {
        self.repo.folder.display().to_string()
    }
}

fn document_text(document: &CanvasDocument) -> String {
    let mut text = String::new();
    for item in document.paragraphs_sorted() {
        if let Some(paragraph) = item.paragraph_data() {
            text.push_str(&paragraph.markdown);
            text.push('\n');
        }
    }
    text
}

fn note_title(document: &CanvasDocument) -> String {
    if document.title.trim().is_empty() {
        "Untitled".into()
    } else {
        document.title.clone()
    }
}

fn relative_time(time: chrono::DateTime<chrono::Utc>) -> String {
    let elapsed = chrono::Utc::now().signed_duration_since(time);
    if elapsed.num_minutes() < 1 {
        "now".into()
    } else if elapsed.num_hours() < 1 {
        format!("{}m", elapsed.num_minutes())
    } else if elapsed.num_days() < 1 {
        format!("{}h", elapsed.num_hours())
    } else if elapsed.num_days() < 30 {
        format!("{}d", elapsed.num_days())
    } else {
        time.format("%Y-%m-%d").to_string()
    }
}

fn folder_label(path: &str) -> String {
    if path.is_empty() {
        return "Vault".into();
    }
    path.rsplit('/').next().unwrap_or(path).to_string()
}

fn note_row(note: &LoadedNote) -> NoteRow {
    NoteRow {
        id: note.document.id.to_string().into(),
        title: note_title(&note.document).into(),
        folder: folder_label(&note.folder).into(),
        updated: relative_time(note.document.updated_at).into(),
        favorite: note.document.favorite(),
        pinned: note.document.pinned(),
    }
}

fn paragraph_rows(document: &CanvasDocument) -> Vec<ParagraphRow> {
    document
        .paragraphs_sorted()
        .into_iter()
        .filter_map(|item| {
            let data = item.paragraph_data()?;
            Some(ParagraphRow {
                id: item.id.to_string().into(),
                text: data.markdown.clone().into(),
            })
        })
        .collect()
}

fn card_rows(document: &CanvasDocument) -> Vec<CardRow> {
    document
        .items
        .iter()
        .filter(|item| !item.is_paragraph())
        .map(|item| {
            let (kind, label) = match &item.kind {
                ItemKind::chart(data) => (
                    "Chart",
                    if data.title.trim().is_empty() {
                        format!("{:?}", data.kind)
                    } else {
                        data.title.clone()
                    },
                ),
                ItemKind::graph(data) => (
                    "Graph",
                    if data.title.trim().is_empty() {
                        "Function graph".into()
                    } else {
                        data.title.clone()
                    },
                ),
                ItemKind::image(data) => (
                    "Image",
                    if data.alt_text.trim().is_empty() {
                        data.file_name.clone()
                    } else {
                        data.alt_text.clone()
                    },
                ),
                ItemKind::drawing(data) => (
                    "Ink",
                    format!("{:?} drawing, {} points", data.tool, data.points.len()),
                ),
                ItemKind::textBox(data) => {
                    ("Text box", data.text.lines().next().unwrap_or("").into())
                }
                ItemKind::paragraph(_) => ("Text", String::new()),
            };
            CardRow {
                id: item.id.to_string().into(),
                kind: kind.into(),
                label: label.into(),
            }
        })
        .collect()
}

fn prefs_path() -> PathBuf {
    NotesRepository::settings_path()
        .parent()
        .unwrap_or_else(|| Path::new("."))
        .join("app.json")
}

fn load_prefs() -> (bool, bool) {
    let value: serde_json::Value = std::fs::read_to_string(prefs_path())
        .ok()
        .and_then(|text| serde_json::from_str(&text).ok())
        .unwrap_or_else(|| serde_json::json!({}));
    (
        value.get("dark").and_then(|v| v.as_bool()).unwrap_or(false),
        value
            .get("show_sidebar")
            .and_then(|v| v.as_bool())
            .unwrap_or(true),
    )
}

fn save_prefs(dark: bool, show_sidebar: bool) {
    let path = prefs_path();
    let mut value: serde_json::Value = std::fs::read_to_string(&path)
        .ok()
        .and_then(|text| serde_json::from_str(&text).ok())
        .unwrap_or_else(|| serde_json::json!({}));
    if !value.is_object() {
        value = serde_json::json!({});
    }
    value["dark"] = serde_json::json!(dark);
    value["show_sidebar"] = serde_json::json!(show_sidebar);
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    if let Ok(text) = serde_json::to_string_pretty(&value) {
        let _ = std::fs::write(path, text);
    }
}

fn refresh_notes(ui: &AppWindow, state: &AppState) {
    let rows: Vec<NoteRow> = state.filtered_notes().into_iter().map(note_row).collect();
    ui.set_notes(ModelRc::new(VecModel::from(rows)));

    let mut folders: BTreeMap<String, usize> = BTreeMap::new();
    let mut tags: BTreeMap<String, usize> = BTreeMap::new();
    for note in &state.notes {
        *folders.entry(note.folder.clone()).or_default() += 1;
        for tag in markdown::extract_tags(&document_text(&note.document)) {
            *tags.entry(tag).or_default() += 1;
        }
    }
    let folder_rows: Vec<FolderRow> = folders
        .into_iter()
        .map(|(path, count)| FolderRow {
            label: folder_label(&path).into(),
            path: path.into(),
            count: count as i32,
        })
        .collect();
    let tag_rows: Vec<TagRow> = tags
        .into_iter()
        .map(|(tag, count)| TagRow {
            tag: tag.into(),
            count: count as i32,
        })
        .collect();
    ui.set_folders(ModelRc::new(VecModel::from(folder_rows)));
    ui.set_tags(ModelRc::new(VecModel::from(tag_rows)));
    ui.set_filter_label(state.filter_label().into());
    ui.set_search_query(state.search.clone().into());
}

fn refresh_editor(ui: &AppWindow, state: &AppState) {
    if let Some(note) = state.active_note() {
        ui.set_active_id(note.document.id.to_string().into());
        ui.set_active_title(note.document.title.clone().into());
        ui.set_active_folder(folder_label(&note.folder).into());
        ui.set_active_favorite(note.document.favorite());
        ui.set_active_pinned(note.document.pinned());
        ui.set_paragraphs(ModelRc::new(VecModel::from(paragraph_rows(&note.document))));
        ui.set_cards(ModelRc::new(VecModel::from(card_rows(&note.document))));
    } else {
        ui.set_active_id("".into());
        ui.set_active_title("".into());
        ui.set_active_folder("".into());
        ui.set_active_favorite(false);
        ui.set_active_pinned(false);
        ui.set_paragraphs(ModelRc::new(VecModel::from(Vec::<ParagraphRow>::new())));
        ui.set_cards(ModelRc::new(VecModel::from(Vec::<CardRow>::new())));
    }
}

fn refresh_chrome(ui: &AppWindow, state: &AppState) {
    ui.set_dark(state.dark);
    ui.set_show_sidebar(state.show_sidebar);
    ui.set_status(state.status.clone().into());
    ui.set_vault_path(state.vault_label().into());
}

fn refresh_all(ui: &AppWindow, state: &AppState) {
    refresh_notes(ui, state);
    refresh_editor(ui, state);
    refresh_chrome(ui, state);
}

fn open_note(ui: &AppWindow, state: &mut AppState, id: Uuid) {
    if let Some(note) = state.note_by_id_mut(id) {
        note.document.last_opened_at = Some(chrono::Utc::now());
    }
    state.active = Some(id);
    refresh_all(ui, state);
}

fn new_note(ui: &AppWindow, state: &mut AppState) {
    let mut document = CanvasDocument::blank();
    document.title = "Untitled".into();
    match state.repo.save(&document, None, "") {
        Ok(url) => {
            let id = document.id;
            state.notes.push(LoadedNote {
                document,
                url,
                folder: String::new(),
            });
            state.active = Some(id);
            state.set_status("New note");
            refresh_all(ui, state);
        }
        Err(error) => {
            state.set_status(format!("Could not create note: {error}"));
            refresh_chrome(ui, state);
        }
    }
}

fn duplicate_note(ui: &AppWindow, state: &mut AppState) {
    let Some(note) = state.active_note() else {
        return;
    };
    let mut document = note.document.clone();
    document.id = inkdown_core::models::new_id();
    document.title = format!("{} copy", note.document.title);
    document.created_at = chrono::Utc::now();
    document.updated_at = document.created_at;
    let folder = note.folder.clone();
    match state.repo.save(&document, None, &folder) {
        Ok(url) => {
            let id = document.id;
            state.notes.push(LoadedNote {
                document,
                url,
                folder,
            });
            state.active = Some(id);
            state.set_status("Duplicated note");
            refresh_all(ui, state);
        }
        Err(error) => {
            state.set_status(format!("Could not duplicate: {error}"));
            refresh_chrome(ui, state);
        }
    }
}

fn delete_note(ui: &AppWindow, state: &mut AppState) {
    let Some(active) = state.active else { return };
    let Some(note) = state.note_by_id(active) else {
        return;
    };
    ui.set_confirm_title(note_title(&note.document).into());
    ui.set_show_delete_confirm(true);
    state.confirm_delete = Some(active);
}

fn confirm_delete(ui: &AppWindow, state: &mut AppState) {
    let Some(id) = state.confirm_delete.take() else {
        return;
    };
    ui.set_show_delete_confirm(false);
    let Some(index) = state.notes.iter().position(|note| note.document.id == id) else {
        return;
    };
    let note = state.notes.remove(index);
    match state.repo.delete(&note.url) {
        Ok(()) => state.set_status("Moved to trash"),
        Err(error) => state.set_status(format!("Trash failed: {error}")),
    }
    state.dirty.remove(&id);
    if state.active == Some(id) {
        state.active = state.notes.first().map(|note| note.document.id);
    }
    refresh_all(ui, state);
}

fn toggle_favorite(ui: &AppWindow, state: &mut AppState) {
    let Some(active) = state.active else { return };
    if let Some(note) = state.note_by_id_mut(active) {
        let favorite = !note.document.favorite();
        note.document.is_favorite = favorite.then_some(true);
    }
    state.mark_dirty(active);
    refresh_notes(ui, state);
    refresh_editor(ui, state);
}

fn toggle_pin(ui: &AppWindow, state: &mut AppState) {
    let Some(active) = state.active else { return };
    if let Some(note) = state.note_by_id_mut(active) {
        let pinned = !note.document.pinned();
        note.document.is_pinned = pinned.then_some(true);
    }
    state.mark_dirty(active);
    refresh_notes(ui, state);
    refresh_editor(ui, state);
}

fn add_paragraph(ui: &AppWindow, state: &mut AppState) {
    let Some(active) = state.active else { return };
    let Some(note) = state.note_by_id_mut(active) else {
        return;
    };
    let y = note.document.max_content_y() + 16.0;
    note.document.items.push(CanvasItem::paragraph(
        "",
        inkdown_core::models::PageMetrics::MARGIN,
        y,
        inkdown_core::models::PageMetrics::COLUMN_WIDTH,
    ));
    state.mark_dirty(active);
    refresh_editor(ui, state);
}

fn import_markdown(ui: &AppWindow, state: &mut AppState, path: &Path) {
    let Ok(text) = std::fs::read_to_string(path) else {
        state.set_status("Could not read that file");
        refresh_chrome(ui, state);
        return;
    };
    let blocks = markdown::parse(&text);
    let title = markdown::title_candidate(&text)
        .or_else(|| {
            path.file_stem()
                .map(|stem| stem.to_string_lossy().to_string())
        })
        .unwrap_or_else(|| "Imported note".into());
    let mut document = CanvasDocument::blank();
    document.title = title;
    document.items.clear();
    let mut y = 96.0;
    for block in blocks {
        let source = markdown::blocks_to_markdown(std::slice::from_ref(&block));
        let mut item = CanvasItem::paragraph(
            source,
            inkdown_core::models::PageMetrics::MARGIN,
            y,
            inkdown_core::models::PageMetrics::COLUMN_WIDTH,
        );
        item.height = 60.0;
        document.items.push(item);
        y += 60.0;
    }
    if document.items.is_empty() {
        document.items.push(CanvasItem::paragraph(
            "",
            inkdown_core::models::PageMetrics::MARGIN,
            96.0,
            inkdown_core::models::PageMetrics::COLUMN_WIDTH,
        ));
    }
    match state.repo.save(&document, None, "") {
        Ok(url) => {
            let id = document.id;
            state.notes.push(LoadedNote {
                document,
                url,
                folder: String::new(),
            });
            state.active = Some(id);
            state.set_status("Imported Markdown");
            refresh_all(ui, state);
        }
        Err(error) => {
            state.set_status(format!("Import failed: {error}"));
            refresh_chrome(ui, state);
        }
    }
}

fn change_vault(ui: &AppWindow, state: &mut AppState, folder: PathBuf) {
    state.save_dirty();
    state.repo = NotesRepository::new(folder.clone());
    let _ = state.repo.prepare();
    let report = state.repo.load_all();
    state.notes = report
        .documents
        .into_iter()
        .map(|stored| LoadedNote {
            document: stored.document,
            url: stored.url,
            folder: stored.folder,
        })
        .collect();
    state
        .notes
        .sort_by(|a, b| b.document.updated_at.cmp(&a.document.updated_at));
    state.active = state.notes.first().map(|note| note.document.id);
    state.folder_filter = None;
    state.tag_filter = None;
    state.favorites_only = false;
    let mut settings = NotesRepository::read_settings();
    settings.folder = folder.display().to_string();
    if !settings
        .recent_folders
        .iter()
        .any(|item| item == &settings.folder)
    {
        settings.recent_folders.push(settings.folder.clone());
    }
    let _ = NotesRepository::write_settings(&settings);
    state.set_status("Vault changed");
    refresh_all(ui, state);
}

enum ExportKind {
    Markdown,
    Html,
    Pdf,
}

fn export_active(ui: &AppWindow, state: &mut AppState, kind: ExportKind) {
    let Some(active) = state.active else { return };
    let Some(note) = state.note_by_id(active) else {
        return;
    };
    let folder = note
        .url
        .parent()
        .map(Path::to_path_buf)
        .unwrap_or_else(|| state.repo.folder.clone());
    let base = inkdown_core::repository::sanitized_filename(&note.document.title);
    let (extension, bytes) = match kind {
        ExportKind::Markdown => (
            "md",
            inkdown_core::export::markdown(&note.document).into_bytes(),
        ),
        ExportKind::Html => (
            "html",
            inkdown_core::export::html(&note.document, state.dark).into_bytes(),
        ),
        ExportKind::Pdf => ("pdf", inkdown_core::pdf::document(&note.document)),
    };
    let path = folder.join(format!("{base}.{extension}"));
    match std::fs::write(&path, bytes) {
        Ok(()) => state.set_status(format!("Exported {}", path.display())),
        Err(error) => state.set_status(format!("Export failed: {error}")),
    }
    refresh_chrome(ui, state);
}

fn wire(ui: &AppWindow, state: Rc<RefCell<AppState>>) {
    let weak = ui.as_weak();

    ui.on_open_note({
        let state = state.clone();
        let weak = weak.clone();
        move |id| {
            let Some(ui) = weak.upgrade() else { return };
            let Ok(id) = Uuid::parse_str(&id) else { return };
            open_note(&ui, &mut state.borrow_mut(), id);
        }
    });
    ui.on_new_note({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            new_note(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_duplicate_note({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            duplicate_note(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_delete_note({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            delete_note(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_confirm_delete({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            confirm_delete(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_cancel_delete({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            state.borrow_mut().confirm_delete = None;
            ui.set_show_delete_confirm(false);
        }
    });
    ui.on_toggle_favorite({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            toggle_favorite(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_toggle_pin({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            toggle_pin(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_add_paragraph({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            add_paragraph(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_paragraph_edited({
        let state = state.clone();
        move |id, text| {
            let Ok(id) = Uuid::parse_str(&id) else { return };
            let mut state = state.borrow_mut();
            let Some(active) = state.active else { return };
            let Some(note) = state.note_by_id_mut(active) else {
                return;
            };
            let Some(item) = note.document.item_mut(id) else {
                return;
            };
            let Some(paragraph) = item.paragraph_data_mut() else {
                return;
            };
            if paragraph.markdown == text.as_str() {
                return;
            }
            paragraph.markdown = text.to_string();
            state.mark_dirty(active);
        }
    });
    ui.on_title_edited({
        let state = state.clone();
        let weak = weak.clone();
        move |title| {
            let mut guard = state.borrow_mut();
            let Some(active) = guard.active else { return };
            let Some(note) = guard.note_by_id_mut(active) else {
                return;
            };
            if note.document.title == title.as_str() {
                return;
            }
            note.document.title = title.to_string();
            guard.mark_dirty(active);
            drop(guard);
            if let Some(ui) = weak.upgrade() {
                refresh_notes(&ui, &state.borrow());
            }
        }
    });
    ui.on_search_edited({
        let state = state.clone();
        let weak = weak.clone();
        move |query| {
            let mut guard = state.borrow_mut();
            guard.search = query.to_string();
            drop(guard);
            if let Some(ui) = weak.upgrade() {
                refresh_notes(&ui, &state.borrow());
            }
        }
    });
    ui.on_select_all_notes({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let mut guard = state.borrow_mut();
            guard.favorites_only = false;
            guard.folder_filter = None;
            guard.tag_filter = None;
            drop(guard);
            if let Some(ui) = weak.upgrade() {
                refresh_notes(&ui, &state.borrow());
            }
        }
    });
    ui.on_select_favorites({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let mut guard = state.borrow_mut();
            guard.favorites_only = true;
            guard.folder_filter = None;
            guard.tag_filter = None;
            drop(guard);
            if let Some(ui) = weak.upgrade() {
                refresh_notes(&ui, &state.borrow());
            }
        }
    });
    ui.on_select_folder({
        let state = state.clone();
        let weak = weak.clone();
        move |path| {
            let mut guard = state.borrow_mut();
            guard.favorites_only = false;
            guard.tag_filter = None;
            guard.folder_filter = Some(path.to_string());
            drop(guard);
            if let Some(ui) = weak.upgrade() {
                refresh_notes(&ui, &state.borrow());
            }
        }
    });
    ui.on_select_tag({
        let state = state.clone();
        let weak = weak.clone();
        move |tag| {
            let mut guard = state.borrow_mut();
            guard.favorites_only = false;
            guard.folder_filter = None;
            guard.tag_filter = Some(tag.to_string());
            drop(guard);
            if let Some(ui) = weak.upgrade() {
                refresh_notes(&ui, &state.borrow());
            }
        }
    });
    ui.on_save_now({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let mut guard = state.borrow_mut();
            guard.save_now();
            drop(guard);
            if let Some(ui) = weak.upgrade() {
                refresh_chrome(&ui, &state.borrow());
                refresh_notes(&ui, &state.borrow());
            }
        }
    });
    ui.on_export_markdown({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            export_active(&ui, &mut state.borrow_mut(), ExportKind::Markdown);
        }
    });
    ui.on_export_html({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            export_active(&ui, &mut state.borrow_mut(), ExportKind::Html);
        }
    });
    ui.on_export_pdf({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            export_active(&ui, &mut state.borrow_mut(), ExportKind::Pdf);
        }
    });
    ui.on_toggle_theme({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let mut guard = state.borrow_mut();
            guard.dark = !guard.dark;
            let dark = guard.dark;
            let sidebar = guard.show_sidebar;
            drop(guard);
            save_prefs(dark, sidebar);
            if let Some(ui) = weak.upgrade() {
                refresh_chrome(&ui, &state.borrow());
            }
        }
    });
    ui.on_toggle_sidebar({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let mut guard = state.borrow_mut();
            guard.show_sidebar = !guard.show_sidebar;
            let dark = guard.dark;
            let sidebar = guard.show_sidebar;
            drop(guard);
            save_prefs(dark, sidebar);
            if let Some(ui) = weak.upgrade() {
                refresh_chrome(&ui, &state.borrow());
            }
        }
    });
    ui.on_import_markdown({
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            ui.set_path_mode("import".into());
            ui.set_path_prompt_title("Import a Markdown file".into());
            ui.set_path_value("".into());
            ui.set_show_path_prompt(true);
        }
    });
    ui.on_change_vault({
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            ui.set_path_mode("vault".into());
            ui.set_path_prompt_title("Open a vault folder".into());
            ui.set_path_value("".into());
            ui.set_show_path_prompt(true);
        }
    });
    ui.on_path_cancelled({
        let weak = weak.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_show_path_prompt(false);
            }
        }
    });
    ui.on_path_submitted({
        let state = state.clone();
        let weak = weak.clone();
        move |path| {
            let Some(ui) = weak.upgrade() else { return };
            let mode = ui.get_path_mode();
            ui.set_show_path_prompt(false);
            let path = PathBuf::from(path.as_str());
            let mut state = state.borrow_mut();
            if mode == "import" {
                import_markdown(&ui, &mut state, &path);
            } else if mode == "vault" {
                change_vault(&ui, &mut state, path);
            }
        }
    });
}

fn main() -> Result<(), slint::PlatformError> {
    let ui = AppWindow::new()?;
    let state = Rc::new(RefCell::new(AppState::new()));
    wire(&ui, state.clone());
    refresh_all(&ui, &state.borrow());

    let timer = slint::Timer::default();
    {
        let state = state.clone();
        let weak = ui.as_weak();
        timer.start(
            slint::TimerMode::Repeated,
            Duration::from_millis(200),
            move || {
                let Some(ui) = weak.upgrade() else { return };
                let mut state = state.borrow_mut();
                let mut changed = false;
                if state
                    .save_deadline
                    .is_some_and(|deadline| Instant::now() >= deadline)
                {
                    changed = state.save_dirty();
                }
                if state
                    .status_until
                    .is_some_and(|deadline| Instant::now() >= deadline)
                {
                    state.status.clear();
                    state.status_until = None;
                    changed = true;
                }
                if changed {
                    refresh_chrome(&ui, &state);
                    refresh_notes(&ui, &state);
                }
            },
        );
    }

    ui.run()
}

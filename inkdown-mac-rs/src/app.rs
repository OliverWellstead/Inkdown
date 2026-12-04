//! Application state and the bridge to the Slint interface.

use crate::render::{self, fonts::FontBook, images::ImageCache, ItemRect};
use crate::theme::{self, Palette as ThemePalette};
use crate::{
    AppWindow, FolderRow, GraphFnRow, LinkRow, NoteRow, OutlineRow, ParamRow, SearchRow,
    SelectionRow, SeriesRow, TagRow, TrashRow, VersionRow,
};
use chrono::{DateTime, Local, Utc};
use inkdown_core::markdown::{self, Block};
use inkdown_core::models::{
    new_id, CanvasDocument, CanvasItem, ChartData, ChartKind, ChartSeries, DrawingData,
    DrawingTool, GraphData, GraphFunction, GraphParameter, GraphViewport, ItemKind, PageMetrics,
    TextBoxData, Vec2,
};
use inkdown_core::note_graph;
use inkdown_core::pdf::{self, PdfImage, PdfImages};
use inkdown_core::repository::{NotesRepository, StoredDocument};
use inkdown_core::search::{self, SearchHit};
use inkdown_core::versions::{VersionSnapshot, VersionStore};
use serde::{Deserialize, Serialize};
use slint::{
    ComponentHandle, Image, ModelRc, Rgba8Pixel, SharedPixelBuffer, SharedString, VecModel,
};
use std::cell::RefCell;
use std::collections::{BTreeMap, HashMap};
use std::path::{Path, PathBuf};
use std::rc::Rc;
use uuid::Uuid;

// ---------------------------------------------------------------------------
// Settings
// ---------------------------------------------------------------------------

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(default)]
struct Settings {
    dark: bool,
    reading_aid: i32,
    zoom: f32,
    show_sidebar: bool,
    inspector_open: bool,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            dark: false,
            reading_aid: 0,
            zoom: 1.0,
            show_sidebar: true,
            inspector_open: false,
        }
    }
}

impl Settings {
    fn path() -> PathBuf {
        NotesRepository::settings_path()
            .parent()
            .unwrap_or_else(|| Path::new("."))
            .join("slint.json")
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

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

struct LoadedNote {
    doc: CanvasDocument,
    url: PathBuf,
    folder: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Tool {
    Select,
    Pen,
    Highlighter,
    Line,
    Arrow,
    Rectangle,
    Ellipse,
    Diamond,
    Eraser,
    Lasso,
}

impl Tool {
    fn from_index(index: i32) -> Self {
        match index {
            1 => Tool::Pen,
            2 => Tool::Highlighter,
            3 => Tool::Line,
            4 => Tool::Arrow,
            5 => Tool::Rectangle,
            6 => Tool::Ellipse,
            7 => Tool::Diamond,
            8 => Tool::Eraser,
            9 => Tool::Lasso,
            _ => Tool::Select,
        }
    }

    fn drawing_tool(self) -> Option<DrawingTool> {
        match self {
            Tool::Pen => Some(DrawingTool::Pen),
            Tool::Highlighter => Some(DrawingTool::Highlighter),
            Tool::Line => Some(DrawingTool::Line),
            Tool::Arrow => Some(DrawingTool::Arrow),
            Tool::Rectangle => Some(DrawingTool::Rectangle),
            Tool::Ellipse => Some(DrawingTool::Ellipse),
            Tool::Diamond => Some(DrawingTool::Diamond),
            _ => None,
        }
    }
}

struct Editing {
    item_id: Uuid,
    buffer: String,
    original: String,
    before: CanvasDocument,
}

enum Drag {
    Move {
        last: (f32, f32),
        originals: Vec<(Uuid, CanvasItem)>,
        before: CanvasDocument,
        moved: bool,
    },
    Resize {
        id: Uuid,
        start: (f32, f32),
        original: (f64, f64),
        before: CanvasDocument,
        moved: bool,
    },
    Draw {
        id: Uuid,
        before: CanvasDocument,
    },
    Erase {
        before: CanvasDocument,
        changed: bool,
    },
    Lasso {
        start: (f32, f32),
    },
}

pub struct Backend {
    ui: slint::Weak<AppWindow>,
    repo: NotesRepository,
    notes: Vec<LoadedNote>,
    active: Option<Uuid>,
    settings: Settings,
    fonts: FontBook,
    images: ImageCache,
    rects: Vec<ItemRect>,
    page_width: f32,
    page_height: f32,
    selection: Vec<Uuid>,
    tool: Tool,
    ink_color: String,
    ink_width: f64,
    undo: HashMap<Uuid, Vec<CanvasDocument>>,
    redo: HashMap<Uuid, Vec<CanvasDocument>>,
    editing: Option<Editing>,
    drag: Option<Drag>,
    status: String,
    scope: i32,
    sidebar_query: String,
    folder_filter: String,
    tag_filter: String,
    search_query: String,
    search_hits: Vec<SearchHit>,
    trash: Vec<StoredDocument>,
    versions: Vec<VersionSnapshot>,
    chart_draft: Option<(Uuid, ChartData)>,
    graph_draft: Option<(Uuid, GraphData)>,
    last_pointer: Option<(f32, f32)>,
}

impl Backend {
    fn new(ui: slint::Weak<AppWindow>) -> Self {
        let settings = Settings::load();
        let vault = NotesRepository::read_settings();
        let folder = if !vault.folder.trim().is_empty() {
            PathBuf::from(&vault.folder)
        } else {
            NotesRepository::default_folder()
        };
        let repo = NotesRepository::new(folder);
        let _ = repo.prepare();
        let mut notes = load_notes(&repo);
        if notes.is_empty() {
            let mut document = inkdown_core::models::welcome_document();
            document.title = "Welcome to Inkdown".into();
            for item in &mut document.items {
                if let Some(paragraph) = item.paragraph_data_mut() {
                    paragraph.markdown = paragraph
                        .markdown
                        .replace("for Linux", "for macOS")
                        .replace("Ctrl+N", "⌘N")
                        .replace("Ctrl+S", "⌘S");
                }
            }
            let url = repo.save(&document, None, "").unwrap_or_default();
            notes.push(LoadedNote {
                doc: document,
                url,
                folder: String::new(),
            });
        }
        sort_notes(&mut notes);
        let active = notes.first().map(|note| note.doc.id);
        let trash = repo.trashed_documents();
        let mut backend = Self {
            ui,
            repo,
            notes,
            active,
            settings,
            fonts: FontBook::load(),
            images: ImageCache::default(),
            rects: Vec::new(),
            page_width: 794.0,
            page_height: 1123.0,
            selection: Vec::new(),
            tool: Tool::Select,
            ink_color: "#25221C".into(),
            ink_width: 2.5,
            undo: HashMap::new(),
            redo: HashMap::new(),
            editing: None,
            drag: None,
            status: "Ready".into(),
            scope: 0,
            sidebar_query: String::new(),
            folder_filter: String::new(),
            tag_filter: String::new(),
            search_query: String::new(),
            search_hits: Vec::new(),
            trash,
            versions: Vec::new(),
            chart_draft: None,
            graph_draft: None,
            last_pointer: None,
        };
        backend.refresh_all();
        backend
    }

    // ------------------------------------------------------------ helpers

    fn ui(&self) -> Option<AppWindow> {
        self.ui.upgrade()
    }

    fn active_doc(&self) -> Option<&CanvasDocument> {
        let id = self.active?;
        self.notes
            .iter()
            .find(|note| note.doc.id == id)
            .map(|note| &note.doc)
    }

    fn doc_mut(&mut self) -> Option<&mut CanvasDocument> {
        let id = self.active?;
        self.notes
            .iter_mut()
            .find(|note| note.doc.id == id)
            .map(|note| &mut note.doc)
    }

    fn note_index(&self, id: Uuid) -> Option<usize> {
        self.notes.iter().position(|note| note.doc.id == id)
    }

    fn item(&self, id: Uuid) -> Option<&CanvasItem> {
        self.active_doc()?.item(id)
    }

    fn set_status(&mut self, message: impl Into<String>) {
        self.status = message.into();
        if let Some(ui) = self.ui() {
            ui.set_status_text(self.status.clone().into());
        }
    }

    fn snapshot(&mut self) {
        let Some(id) = self.active else { return };
        let Some(doc) = self.active_doc().cloned() else {
            return;
        };
        let stack = self.undo.entry(id).or_default();
        stack.push(doc);
        if stack.len() > 50 {
            stack.remove(0);
        }
        self.redo.remove(&id);
    }

    fn push_history(&mut self, before: CanvasDocument) {
        let Some(id) = self.active else { return };
        let stack = self.undo.entry(id).or_default();
        stack.push(before);
        if stack.len() > 50 {
            stack.remove(0);
        }
        self.redo.remove(&id);
    }

    fn save_active(&mut self) {
        let Some(id) = self.active else { return };
        let Some(index) = self.note_index(id) else {
            return;
        };
        let repo = self.repo.clone();
        let (document, url, folder) = {
            let note = &self.notes[index];
            (note.doc.clone(), note.url.clone(), note.folder.clone())
        };
        match repo.save(&document, Some(&url), &folder) {
            Ok(saved) => self.notes[index].url = saved,
            Err(error) => self.set_status(format!("Could not save: {error}")),
        }
    }

    fn save_note(&mut self, id: Uuid) {
        let Some(index) = self.note_index(id) else {
            return;
        };
        let repo = self.repo.clone();
        let (document, url, folder) = {
            let note = &self.notes[index];
            (note.doc.clone(), note.url.clone(), note.folder.clone())
        };
        if let Ok(saved) = repo.save(&document, Some(&url), &folder) {
            self.notes[index].url = saved;
        }
    }

    fn mark_changed(&mut self) {
        if let Some(document) = self.doc_mut() {
            document.updated_at = Utc::now();
        }
        self.render_page();
        self.refresh_sidebar();
        self.refresh_meta();
    }

    // ------------------------------------------------------------ refresh

    fn refresh_all(&mut self) {
        if let Some(ui) = self.ui() {
            ui.set_dark_mode(self.settings.dark);
            ui.set_reading_aid(self.settings.reading_aid);
            ui.set_page_zoom(self.settings.zoom);
            ui.set_show_sidebar(self.settings.show_sidebar);
            ui.set_inspector_open(self.settings.inspector_open);
            ui.set_vault_path(self.repo.folder.display().to_string().into());
            ui.set_theme(ui_palette(theme::palette(self.settings.dark)));
            ui.set_tool(self.tool_index());
            ui.set_ink_width(self.ink_width as f32);
        }
        self.refresh_sidebar();
        self.refresh_meta();
        self.refresh_outline();
        self.refresh_backlinks();
        self.render_page();
        self.refresh_versions_if_open();
    }

    fn refresh_sidebar(&mut self) {
        let Some(ui) = self.ui() else { return };
        let rows = self.note_rows();
        ui.set_notes(ModelRc::new(VecModel::from(rows)));
        ui.set_scope(self.scope);
        ui.set_trash_mode(self.scope == 2);
        ui.set_active_folder(self.active_folder_filter().into());
        ui.set_active_tag(self.tag_filter.clone().into());

        let mut folder_counts: BTreeMap<String, usize> = BTreeMap::new();
        for note in &self.notes {
            if !note.folder.is_empty() {
                *folder_counts.entry(note.folder.clone()).or_default() += 1;
            }
        }
        let folders = self
            .repo
            .list_folders()
            .into_iter()
            .map(|path| FolderRow {
                name: path.rsplit('/').next().unwrap_or(&path).to_string().into(),
                count: *folder_counts.get(&path).unwrap_or(&0) as i32,
                path: path.into(),
            })
            .collect::<Vec<_>>();
        ui.set_folders(ModelRc::new(VecModel::from(folders)));

        let mut tags: BTreeMap<String, usize> = BTreeMap::new();
        for note in &self.notes {
            for tag in note.doc.tags() {
                *tags.entry(tag).or_default() += 1;
            }
        }
        let tags = tags
            .into_iter()
            .map(|(name, count)| TagRow {
                name: name.into(),
                count: count as i32,
            })
            .collect::<Vec<_>>();
        ui.set_tags(ModelRc::new(VecModel::from(tags)));

        let trash = self
            .trash
            .iter()
            .map(|stored| TrashRow {
                id: stored.document.id.to_string().into(),
                path: stored.url.display().to_string().into(),
                title: display_title(&stored.document).into(),
                date: format_date(stored.document.updated_at).into(),
            })
            .collect::<Vec<_>>();
        ui.set_trash(ModelRc::new(VecModel::from(trash)));
    }

    fn active_folder_filter(&self) -> String {
        if !self.folder_filter.is_empty() {
            self.folder_filter.clone()
        } else {
            self.active
                .and_then(|id| self.notes.iter().find(|note| note.doc.id == id))
                .map(|note| note.folder.clone())
                .unwrap_or_default()
        }
    }

    fn note_rows(&self) -> Vec<NoteRow> {
        let query = self.sidebar_query.trim().to_lowercase();
        let mut matched: Vec<&LoadedNote> = self
            .notes
            .iter()
            .filter(|note| {
                if self.scope == 1 && !note.doc.favorite() {
                    return false;
                }
                if !self.folder_filter.is_empty() && note.folder != self.folder_filter {
                    return false;
                }
                if !self.tag_filter.is_empty()
                    && !note.doc.tags().iter().any(|tag| tag == &self.tag_filter)
                {
                    return false;
                }
                if query.is_empty() {
                    return true;
                }
                if note.doc.title.to_lowercase().contains(&query) {
                    return true;
                }
                note.doc.tags().iter().any(|tag| tag.contains(&query))
                    || note.doc.items.iter().any(|item| {
                        item.paragraph_data().is_some_and(|paragraph| {
                            markdown::plain_text(&paragraph.markdown)
                                .to_lowercase()
                                .contains(&query)
                        }) || item
                            .text_box_data()
                            .is_some_and(|text_box| text_box.text.to_lowercase().contains(&query))
                    })
            })
            .collect();
        matched.sort_by(|left, right| {
            right
                .doc
                .pinned()
                .cmp(&left.doc.pinned())
                .then_with(|| right.doc.updated_at.cmp(&left.doc.updated_at))
        });
        matched
            .into_iter()
            .map(|note| NoteRow {
                id: note.doc.id.to_string().into(),
                title: display_title(&note.doc).into(),
                folder: note.folder.clone().into(),
                updated: format_date(note.doc.updated_at).into(),
                tags: note.doc.tags().join(" ").into(),
                favorite: note.doc.favorite(),
                pinned: note.doc.pinned(),
            })
            .collect()
    }

    fn refresh_meta(&mut self) {
        let Some(ui) = self.ui() else { return };
        let (title, meta, active_id) = match self.active_doc() {
            Some(document) => {
                let charts = document
                    .items
                    .iter()
                    .filter(|item| item.chart_data().is_some())
                    .count();
                let graphs = document
                    .items
                    .iter()
                    .filter(|item| item.graph_data().is_some())
                    .count();
                let mut meta = format!(
                    "{} words · {} blocks",
                    document.word_count(),
                    document.items.len()
                );
                if charts > 0 {
                    meta.push_str(&format!(" · {charts} charts"));
                }
                if graphs > 0 {
                    meta.push_str(&format!(" · {graphs} graphs"));
                }
                (
                    display_title(document).to_string(),
                    meta,
                    document.id.to_string(),
                )
            }
            None => ("No note".to_string(), String::new(), String::new()),
        };
        ui.set_active_id(active_id.into());
        ui.set_title_text(title.into());
        ui.set_meta_text(meta.into());
        ui.set_can_undo(
            self.active
                .is_some_and(|id| self.undo.get(&id).is_some_and(|stack| !stack.is_empty())),
        );
        ui.set_can_redo(
            self.active
                .is_some_and(|id| self.redo.get(&id).is_some_and(|stack| !stack.is_empty())),
        );
        ui.set_status_text(self.status.clone().into());
    }

    fn refresh_outline(&mut self) {
        let mut rows = Vec::new();
        if let Some(document) = self.active_doc() {
            for item in document.paragraphs_sorted() {
                let Some(paragraph) = item.paragraph_data() else {
                    continue;
                };
                for block in markdown::parse(&paragraph.markdown) {
                    if let Block::Heading { level, text } = block {
                        rows.push(OutlineRow {
                            id: item.id.to_string().into(),
                            title: markdown::inline_plain_text(&text).into(),
                            level: level as i32,
                        });
                    }
                }
            }
        }
        if let Some(ui) = self.ui() {
            ui.set_outline(ModelRc::new(VecModel::from(rows)));
        }
    }

    fn refresh_backlinks(&mut self) {
        let documents: Vec<CanvasDocument> =
            self.notes.iter().map(|note| note.doc.clone()).collect();
        let graph = note_graph::build(&documents);
        let Some(active) = self.active else {
            return;
        };
        let Some(index) = graph.nodes.iter().position(|node| node.id == active) else {
            return;
        };
        let mut rows: Vec<LinkRow> = Vec::new();
        for edge in &graph.edges {
            let other = if edge.from == index {
                edge.to
            } else if edge.to == index {
                edge.from
            } else {
                continue;
            };
            let Some(node) = graph.nodes.get(other) else {
                continue;
            };
            rows.push(LinkRow {
                id: node.id.to_string().into(),
                title: node.title.clone().into(),
                snippet: "Links to this note".into(),
            });
        }
        if let Some(ui) = self.ui() {
            ui.set_backlinks(ModelRc::new(VecModel::from(rows)));
        }
    }

    fn render_page(&mut self) {
        let Some(active) = self.active else {
            return;
        };
        let Some(index) = self.note_index(active) else {
            return;
        };
        let palette = theme::palette(self.settings.dark);
        let render = render::render_page(
            &self.repo,
            &self.fonts,
            &mut self.images,
            &self.notes[index].doc,
            &palette,
            2.0,
        );
        let render::PageRender {
            pixmap,
            width,
            height,
            rects,
        } = render;
        self.page_width = width;
        self.page_height = height;
        self.rects = rects;
        let image = pixmap_to_image(pixmap);
        if let Some(ui) = self.ui() {
            ui.set_page_image(image);
            ui.set_page_width(width);
            ui.set_page_height(height);
        }
        self.update_selection_ui();
    }

    fn update_selection_ui(&self) {
        let Some(ui) = self.ui() else { return };
        let zoom = self.settings.zoom;
        let mut rows = Vec::new();
        for id in &self.selection {
            let Some(rect) = self.rects.iter().find(|rect| rect.id == *id) else {
                continue;
            };
            rows.push(SelectionRow {
                x: rect.x * zoom,
                y: rect.y * zoom,
                width: rect.width * zoom,
                height: rect.height * zoom,
                label: rect.kind.into(),
            });
        }
        let has_selection = !rows.is_empty();
        let label = if rows.len() > 1 {
            format!("{} objects", rows.len())
        } else {
            rows.first()
                .map(|row| row.label.to_string())
                .unwrap_or_default()
        };
        ui.set_selections(ModelRc::new(VecModel::from(rows)));
        ui.set_has_selection(has_selection);
        ui.set_selection_label(label.into());
    }

    fn tool_index(&self) -> i32 {
        match self.tool {
            Tool::Select => 0,
            Tool::Pen => 1,
            Tool::Highlighter => 2,
            Tool::Line => 3,
            Tool::Arrow => 4,
            Tool::Rectangle => 5,
            Tool::Ellipse => 6,
            Tool::Diamond => 7,
            Tool::Eraser => 8,
            Tool::Lasso => 9,
        }
    }

    fn select_only(&mut self, id: Uuid) {
        self.selection = vec![id];
        self.update_selection_ui();
    }

    fn clear_selection(&mut self) {
        self.selection.clear();
        self.update_selection_ui();
    }

    fn select_note(&mut self, id: &str) {
        let Ok(id) = Uuid::parse_str(id) else { return };
        if self.active == Some(id) && self.editing.is_none() {
            return;
        }
        self.commit_title_from_ui();
        self.commit_editor();
        self.save_active();
        self.active = Some(id);
        self.selection.clear();
        self.drag = None;
        if let Some(ui) = self.ui() {
            ui.set_editor_active(false);
        }
        self.refresh_all();
        self.set_status("Note opened");
    }

    fn commit_title_from_ui(&mut self) {
        let Some(ui) = self.ui() else { return };
        let text = ui.get_title_text().trim().to_string();
        if text.is_empty() {
            return;
        }
        let Some(document) = self.doc_mut() else {
            return;
        };
        if document.title != text {
            document.title = text;
            document.updated_at = Utc::now();
        }
    }

    // ------------------------------------------------------------ editing

    fn begin_edit(&mut self, id: Uuid) {
        let Some(document) = self.active_doc() else {
            return;
        };
        let Some(item) = document.item(id) else {
            return;
        };
        let (text, is_paragraph) = if let Some(paragraph) = item.paragraph_data() {
            (paragraph.markdown.clone(), true)
        } else if let Some(text_box) = item.text_box_data() {
            (text_box.text.clone(), false)
        } else {
            return;
        };
        if item.is_locked() {
            self.set_status("That object is locked");
            return;
        }
        let before = document.clone();
        let rect = self.rects.iter().find(|rect| rect.id == id).cloned();
        let zoom = self.settings.zoom;
        let (x, y, width, height) = rect
            .map(|rect| {
                (
                    rect.x * zoom,
                    rect.y * zoom,
                    rect.width * zoom,
                    rect.height * zoom,
                )
            })
            .unwrap_or((item.x as f32 * zoom, item.y as f32 * zoom, 300.0, 160.0));
        let page_width = self.page_width * zoom;
        let page_height = self.page_height * zoom;
        let editor_width = width.max(300.0).min((page_width - x - 8.0).max(240.0));
        let editor_height = height.max(160.0).min((page_height - y - 8.0).max(120.0));
        let editor_x = x.max(6.0).min((page_width - editor_width - 6.0).max(6.0));
        let editor_y = y.max(6.0).min((page_height - editor_height - 6.0).max(6.0));
        self.editing = Some(Editing {
            item_id: id,
            buffer: text.clone(),
            original: text.clone(),
            before,
        });
        self.select_only(id);
        if let Some(ui) = self.ui() {
            ui.set_editor_active(true);
            ui.set_editor_x(editor_x);
            ui.set_editor_y(editor_y);
            ui.set_editor_width(editor_width);
            ui.set_editor_height(editor_height);
            ui.set_editor_text(text.into());
        }
        self.set_status(if is_paragraph {
            "Editing Markdown — Done commits, ✕ cancels"
        } else {
            "Editing text box"
        });
    }

    fn commit_editor(&mut self) {
        let Some(editing) = self.editing.take() else {
            return;
        };
        if let Some(ui) = self.ui() {
            ui.set_editor_active(false);
        }
        if editing.buffer == editing.original {
            return;
        }
        let Some(document) = self.doc_mut() else {
            return;
        };
        let Some(item) = document.item_mut(editing.item_id) else {
            return;
        };
        if let Some(paragraph) = item.paragraph_data_mut() {
            paragraph.markdown = editing.buffer;
        } else if let Some(text_box) = item.text_box_data_mut() {
            text_box.text = editing.buffer;
        } else {
            return;
        }
        document.updated_at = Utc::now();
        self.push_history(editing.before);
        self.save_active();
        self.refresh_sidebar();
        self.refresh_meta();
        self.refresh_outline();
        self.refresh_backlinks();
        self.render_page();
        self.set_status("Saved");
    }

    fn cancel_editor(&mut self) {
        self.editing = None;
        if let Some(ui) = self.ui() {
            ui.set_editor_active(false);
        }
        self.set_status("Edit cancelled");
    }

    // ------------------------------------------------------------ navigation & notes

    fn new_note(&mut self) {
        self.commit_editor();
        self.commit_title_from_ui();
        self.save_active();
        let mut document = CanvasDocument::blank();
        document.title = "Untitled".into();
        let folder = if !self.folder_filter.is_empty() {
            self.folder_filter.clone()
        } else {
            self.active
                .and_then(|id| self.notes.iter().find(|note| note.doc.id == id))
                .map(|note| note.folder.clone())
                .unwrap_or_default()
        };
        let repo = self.repo.clone();
        match repo.save(&document, None, &folder) {
            Ok(url) => {
                let id = document.id;
                self.notes.push(LoadedNote {
                    doc: document,
                    url,
                    folder,
                });
                sort_notes(&mut self.notes);
                self.active = Some(id);
                self.selection.clear();
                self.scope = 0;
                self.refresh_all();
                if let Some(paragraph) = self
                    .active_doc()
                    .and_then(|document| document.items.first().map(|item| item.id))
                {
                    self.begin_edit(paragraph);
                }
                self.set_status("New note");
            }
            Err(error) => self.set_status(format!("Could not create note: {error}")),
        }
    }

    fn duplicate_note(&mut self, id: &str) {
        let Ok(id) = Uuid::parse_str(id) else { return };
        let Some(index) = self.note_index(id) else {
            return;
        };
        let mut copy = self.notes[index].doc.clone();
        copy.id = new_id();
        copy.title = format!("{} copy", display_title(&self.notes[index].doc));
        copy.created_at = Utc::now();
        copy.updated_at = Utc::now();
        let folder = self.notes[index].folder.clone();
        let repo = self.repo.clone();
        if let Ok(url) = repo.save(&copy, None, &folder) {
            self.notes.push(LoadedNote {
                doc: copy.clone(),
                url,
                folder,
            });
            self.active = Some(copy.id);
            self.selection.clear();
            self.refresh_all();
            self.set_status("Note duplicated");
        }
    }

    fn delete_note(&mut self, id: &str) {
        let Ok(id) = Uuid::parse_str(id) else { return };
        let Some(index) = self.note_index(id) else {
            return;
        };
        let url = self.notes[index].url.clone();
        if let Err(error) = self.repo.delete(&url) {
            self.set_status(format!("Could not move to trash: {error}"));
            return;
        }
        self.notes.remove(index);
        if self.active == Some(id) {
            self.active = self
                .note_rows()
                .first()
                .and_then(|row| Uuid::parse_str(row.id.as_str()).ok())
                .or_else(|| self.notes.first().map(|note| note.doc.id));
            self.selection.clear();
        }
        self.trash = self.repo.trashed_documents();
        self.refresh_all();
        self.set_status("Moved to trash");
    }

    fn toggle_favorite(&mut self, id: &str) {
        let Ok(id) = Uuid::parse_str(id) else { return };
        let Some(index) = self.note_index(id) else {
            return;
        };
        let favorite = !self.notes[index].doc.favorite();
        self.notes[index].doc.is_favorite = favorite.then_some(true);
        self.save_note(id);
        self.refresh_sidebar();
        self.set_status(if favorite {
            "Added to favorites"
        } else {
            "Removed from favorites"
        });
    }

    fn reload_vault(&mut self, folder: PathBuf) {
        self.save_active();
        self.repo = NotesRepository::new(folder);
        let _ = self.repo.prepare();
        let mut notes = load_notes(&self.repo);
        if notes.is_empty() {
            let document = inkdown_core::models::welcome_document();
            let url = self.repo.save(&document, None, "").unwrap_or_default();
            notes.push(LoadedNote {
                doc: document,
                url,
                folder: String::new(),
            });
        }
        sort_notes(&mut notes);
        self.notes = notes;
        self.active = self.notes.first().map(|note| note.doc.id);
        self.selection.clear();
        self.undo.clear();
        self.redo.clear();
        self.trash = self.repo.trashed_documents();
        self.versions.clear();
        self.refresh_all();
        self.set_status("Vault switched");
    }

    // ------------------------------------------------------------ page interaction

    fn hit_test(&self, point: (f32, f32)) -> Option<Uuid> {
        self.rects
            .iter()
            .rev()
            .find(|rect| {
                point.0 >= rect.x
                    && point.0 <= rect.x + rect.width
                    && point.1 >= rect.y
                    && point.1 <= rect.y + rect.height
            })
            .map(|rect| rect.id)
    }

    fn page_pressed(&mut self, x: f32, y: f32) {
        self.last_pointer = Some((x, y));
        if self.editing.is_some() {
            self.commit_editor();
        }
        let point = (x, y);
        if let Some(tool) = self.tool.drawing_tool() {
            let data = DrawingData {
                tool,
                points: if tool.is_freehand() {
                    vec![Vec2::new(x as f64, y as f64)]
                } else {
                    Vec::new()
                },
                start: Vec2::new(x as f64, y as f64),
                end: Vec2::new(x as f64, y as f64),
                color_hex: self.ink_color.clone(),
                line_width: self.ink_width,
                filled: false,
            };
            let item = CanvasItem::drawing(data);
            let id = item.id;
            let before = self.active_doc().cloned().unwrap_or_default();
            if let Some(document) = self.doc_mut() {
                document.items.push(item);
            }
            self.drag = Some(Drag::Draw { id, before });
            self.selection = vec![id];
            self.render_page();
            return;
        }
        if self.tool == Tool::Eraser {
            let before = self.active_doc().cloned().unwrap_or_default();
            let changed = self.erase_at(point);
            self.drag = Some(Drag::Erase { before, changed });
            return;
        }
        if self.tool == Tool::Lasso {
            self.drag = Some(Drag::Lasso { start: point });
            if let Some(ui) = self.ui() {
                ui.set_marquee_active(true);
                ui.set_marquee_x(x);
                ui.set_marquee_y(y);
                ui.set_marquee_width(0.0);
                ui.set_marquee_height(0.0);
            }
            return;
        }

        if let Some(hit) = self.hit_test(point) {
            let is_paragraph = self.item(hit).is_some_and(|item| item.is_paragraph());
            if is_paragraph {
                self.select_only(hit);
                self.begin_edit(hit);
                return;
            }
            // A selected object's bottom-right corner starts a resize.
            if let Some(rect) = self.rects.iter().find(|rect| rect.id == hit) {
                if self.selection.contains(&hit)
                    && x >= rect.x + rect.width - 14.0
                    && y >= rect.y + rect.height - 14.0
                {
                    let before = self.active_doc().cloned().unwrap_or_default();
                    self.drag = Some(Drag::Resize {
                        id: hit,
                        start: point,
                        original: (rect.width as f64, rect.height as f64),
                        before,
                        moved: false,
                    });
                    return;
                }
            }
            if !self.selection.contains(&hit) {
                self.selection = vec![hit];
                self.update_selection_ui();
            }
            let before = self.active_doc().cloned().unwrap_or_default();
            let originals: Vec<(Uuid, CanvasItem)> = self
                .selection
                .iter()
                .filter_map(|id| self.item(*id).cloned().map(|item| (*id, item)))
                .collect();
            self.drag = Some(Drag::Move {
                last: point,
                originals,
                before,
                moved: false,
            });
            return;
        }
        self.clear_selection();
        if self.tool == Tool::Select {
            self.set_status("Nothing selected");
        }
    }

    fn page_moved(&mut self, x: f32, y: f32) {
        self.last_pointer = Some((x, y));
        let point = (x, y);
        let Some(mut drag) = self.drag.take() else {
            return;
        };
        match &mut drag {
            Drag::Move {
                last,
                originals,
                moved,
                ..
            } => {
                let dx = (x - last.0) as f64;
                let dy = (y - last.1) as f64;
                if dx.abs() < 0.01 && dy.abs() < 0.01 {
                    self.drag = Some(drag);
                    return;
                }
                *last = point;
                *moved = true;
                let originals = originals.clone();
                let (page_width, page_height) = (self.page_width, self.page_height);
                if let Some(document) = self.doc_mut() {
                    for (id, original) in originals {
                        let Some(item) = document.item_mut(id) else {
                            continue;
                        };
                        if item.is_locked() {
                            continue;
                        }
                        item.x = (original.x + dx).clamp(0.0, page_width as f64 - 20.0);
                        item.y = (original.y + dy).clamp(0.0, page_height as f64 - 20.0);
                        if let Some(drawing) = original.drawing_data() {
                            if let Some(target) = item.drawing_data_mut() {
                                *target = drawing.translated(dx, dy);
                            }
                        }
                    }
                }
                self.render_page();
            }
            Drag::Resize {
                id,
                start,
                original,
                moved,
                ..
            } => {
                let dx = (x - start.0) as f64;
                let dy = (y - start.1) as f64;
                *moved = true;
                let (width, height) = *original;
                let id = *id;
                if let Some(item) = self.doc_mut().and_then(|document| document.item_mut(id)) {
                    item.width = (width + dx).max(40.0);
                    item.height = (height + dy).max(30.0);
                }
                self.render_page();
            }
            Drag::Draw { id, .. } => {
                let id = *id;
                if let Some(item) = self.doc_mut().and_then(|document| document.item_mut(id)) {
                    if let Some(drawing) = item.drawing_data_mut() {
                        if drawing.tool.is_freehand() {
                            let last = drawing
                                .points
                                .last()
                                .copied()
                                .unwrap_or(Vec2::new(x as f64, y as f64));
                            if last.distance(Vec2::new(x as f64, y as f64)) > 1.2 {
                                drawing.points.push(Vec2::new(x as f64, y as f64));
                            }
                        } else {
                            drawing.end = Vec2::new(x as f64, y as f64);
                        }
                    }
                }
                self.render_page();
            }
            Drag::Erase { changed, .. } => {
                *changed |= self.erase_at(point);
            }
            Drag::Lasso { start } => {
                let start = *start;
                let left = start.0.min(x);
                let top = start.1.min(y);
                let width = (x - start.0).abs();
                let height = (y - start.1).abs();
                if let Some(ui) = self.ui() {
                    ui.set_marquee_x(left);
                    ui.set_marquee_y(top);
                    ui.set_marquee_width(width);
                    ui.set_marquee_height(height);
                }
            }
        }
        self.drag = Some(drag);
    }

    fn page_released(&mut self, x: f32, y: f32) {
        self.last_pointer = Some((x, y));
        let Some(drag) = self.drag.take() else { return };
        match drag {
            Drag::Move { before, moved, .. } | Drag::Resize { before, moved, .. } => {
                if moved {
                    self.push_history(before);
                    self.save_active();
                    self.refresh_sidebar();
                    self.refresh_meta();
                    self.render_page();
                    self.set_status("Object moved");
                }
            }
            Drag::Draw { id, before } => {
                if let Some(document) = self.doc_mut() {
                    if let Some(item) = document.item_mut(id) {
                        if let Some(drawing) = item.drawing_data() {
                            let (x, y, width, height) = drawing.bounds();
                            item.x = x;
                            item.y = y;
                            item.width = width;
                            item.height = height;
                        }
                    }
                }
                self.push_history(before);
                self.save_active();
                self.refresh_sidebar();
                self.refresh_meta();
                self.render_page();
                self.set_status("Ink added");
            }
            Drag::Erase { before, changed } => {
                if changed {
                    self.push_history(before);
                    self.save_active();
                    self.render_page();
                    self.set_status("Erased");
                }
            }
            Drag::Lasso { start } => {
                if let Some(ui) = self.ui() {
                    ui.set_marquee_active(false);
                }
                let end = self.last_pointer.unwrap_or((x, y));
                let left = start.0.min(end.0);
                let top = start.1.min(end.1);
                let right = start.0.max(end.0);
                let bottom = start.1.max(end.1);
                self.selection = self
                    .rects
                    .iter()
                    .filter(|rect| {
                        rect.x < right
                            && rect.x + rect.width > left
                            && rect.y < bottom
                            && rect.y + rect.height > top
                    })
                    .map(|rect| rect.id)
                    .collect();
                self.update_selection_ui();
                self.set_status(if self.selection.is_empty() {
                    "Lasso selected nothing"
                } else {
                    "Lasso selection"
                });
            }
        }
    }

    fn erase_at(&mut self, point: (f32, f32)) -> bool {
        let ids: Vec<Uuid> = self
            .active_doc()
            .map(|document| {
                document
                    .items
                    .iter()
                    .filter(|item| {
                        item.drawing_data().is_some_and(|drawing| {
                            drawing.hit_test(Vec2::new(point.0 as f64, point.1 as f64), 5.0)
                        })
                    })
                    .map(|item| item.id)
                    .collect()
            })
            .unwrap_or_default();
        if ids.is_empty() {
            return false;
        }
        let mut changed = false;
        if let Some(document) = self.doc_mut() {
            for id in ids {
                changed |=
                    document.erase_drawing(id, Vec2::new(point.0 as f64, point.1 as f64), 5.0);
            }
        }
        if changed {
            self.render_page();
        }
        changed
    }

    fn page_double_clicked(&mut self, x: f32, y: f32) {
        let Some(hit) = self.hit_test((x, y)) else {
            return;
        };
        let Some(item) = self.item(hit) else { return };
        if item.chart_data().is_some() {
            self.open_chart_editor(hit);
        } else if item.graph_data().is_some() {
            self.open_graph_editor(hit);
        } else if item.image_data().is_some() {
            self.replace_image(hit);
        } else if item.paragraph_data().is_some() || item.text_box_data().is_some() {
            self.begin_edit(hit);
        }
    }

    // ------------------------------------------------------------ inserts

    fn insertion_point(&self) -> (f64, f64) {
        if let Some(selected) = self.selection.first().and_then(|id| self.item(*id)) {
            return (
                PageMetrics::MARGIN,
                (selected.y + selected.height + 28.0).max(PageMetrics::CONTENT_TOP),
            );
        }
        let bottom = self
            .active_doc()
            .map(|document| document.max_content_y())
            .unwrap_or(PageMetrics::CONTENT_TOP);
        (
            PageMetrics::MARGIN,
            (bottom + 42.0).max(PageMetrics::CONTENT_TOP),
        )
    }

    fn add_paragraph(&mut self, markdown: String) {
        self.commit_editor();
        let (x, y) = self.insertion_point();
        let item = CanvasItem::paragraph(markdown, x, y, PageMetrics::COLUMN_WIDTH);
        let id = item.id;
        self.snapshot();
        if let Some(document) = self.doc_mut() {
            document.items.push(item);
        }
        self.save_active();
        self.refresh_sidebar();
        self.render_page();
        self.begin_edit(id);
    }

    fn add_text_box(&mut self, x: f64, y: f64) {
        self.commit_editor();
        let mut item = CanvasItem::text_box(TextBoxData::default(), x, y, 280.0, 130.0);
        item.kind = ItemKind::textBox(TextBoxData {
            text: "Text box".into(),
            font_size: 16.0,
        });
        let id = item.id;
        self.snapshot();
        if let Some(document) = self.doc_mut() {
            document.items.push(item);
        }
        self.save_active();
        self.refresh_sidebar();
        self.render_page();
        self.select_only(id);
        self.begin_edit(id);
    }

    fn add_chart(&mut self) -> Option<Uuid> {
        self.commit_editor();
        let (x, y) = self.insertion_point();
        let mut chart = ChartData::starter(ChartKind::Line);
        chart.title = "Weekly focus".into();
        let item = CanvasItem::chart(chart, x, y, 520.0, 330.0);
        let id = item.id;
        self.snapshot();
        if let Some(document) = self.doc_mut() {
            document.items.push(item);
        }
        self.save_active();
        self.refresh_sidebar();
        self.render_page();
        self.select_only(id);
        Some(id)
    }

    fn add_graph(&mut self) -> Option<Uuid> {
        self.commit_editor();
        let (x, y) = self.insertion_point();
        let item = CanvasItem::graph(GraphData::starter(), x, y, 520.0, 380.0);
        let id = item.id;
        self.snapshot();
        if let Some(document) = self.doc_mut() {
            document.items.push(item);
        }
        self.save_active();
        self.refresh_sidebar();
        self.render_page();
        self.select_only(id);
        Some(id)
    }

    fn insert_image(&mut self) {
        let Some(file) = rfd::FileDialog::new()
            .add_filter(
                "Images",
                &["png", "jpg", "jpeg", "gif", "webp", "bmp", "tiff"],
            )
            .pick_file()
        else {
            return;
        };
        let repo = self.repo.clone();
        let Ok(image) = repo.import_image(&file) else {
            self.set_status("Could not import that image");
            return;
        };
        let (pixel_width, pixel_height) = repo
            .resolve_image(&image.file_name)
            .and_then(|path| image::image_dimensions(path).ok())
            .unwrap_or((640, 400));
        let width = 360.0;
        let height = width * pixel_height as f64 / pixel_width.max(1) as f64;
        let (x, y) = self.insertion_point();
        let item = CanvasItem::image(image, x, y, width, height.min(520.0));
        let id = item.id;
        self.snapshot();
        if let Some(document) = self.doc_mut() {
            document.items.push(item);
        }
        self.save_active();
        self.refresh_sidebar();
        self.render_page();
        self.select_only(id);
        self.set_status("Image added");
    }

    fn replace_image(&mut self, id: Uuid) {
        let Some(file) = rfd::FileDialog::new()
            .add_filter(
                "Images",
                &["png", "jpg", "jpeg", "gif", "webp", "bmp", "tiff"],
            )
            .pick_file()
        else {
            return;
        };
        let repo = self.repo.clone();
        let Ok(image) = repo.import_image(&file) else {
            self.set_status("Could not import that image");
            return;
        };
        let before = self.active_doc().cloned().unwrap_or_default();
        if let Some(item) = self.doc_mut().and_then(|document| document.item_mut(id)) {
            item.kind = ItemKind::image(image);
        }
        self.push_history(before);
        self.save_active();
        self.render_page();
        self.refresh_sidebar();
        self.set_status("Image replaced");
    }

    fn duplicate_selection(&mut self) {
        if self.selection.is_empty() {
            return;
        }
        self.snapshot();
        let mut new_ids = Vec::new();
        let selected = self.selection.clone();
        if let Some(document) = self.doc_mut() {
            let items: Vec<CanvasItem> = selected
                .iter()
                .filter_map(|id| document.item(*id).cloned())
                .collect();
            for mut item in items {
                item.id = new_id();
                item.x += 18.0;
                item.y += 18.0;
                item.group_id = None;
                if let Some(drawing) = item.drawing_data_mut() {
                    *drawing = drawing.translated(18.0, 18.0);
                }
                new_ids.push(item.id);
                document.items.push(item);
            }
        }
        self.selection = new_ids;
        self.save_active();
        self.refresh_sidebar();
        self.render_page();
        self.set_status("Duplicated");
    }

    fn delete_selection(&mut self) {
        if self.selection.is_empty() {
            return;
        }
        self.snapshot();
        let selected = self.selection.clone();
        if let Some(document) = self.doc_mut() {
            document
                .items
                .retain(|item| !selected.contains(&item.id) || item.is_locked());
        }
        self.selection.clear();
        self.save_active();
        self.refresh_sidebar();
        self.refresh_meta();
        self.render_page();
        self.set_status("Deleted");
    }

    fn toggle_lock_selection(&mut self) {
        let Some(id) = self.selection.first().copied() else {
            return;
        };
        let mut locked = false;
        if let Some(item) = self.doc_mut().and_then(|document| document.item_mut(id)) {
            locked = !item.is_locked();
            item.locked = locked.then_some(true);
        }
        self.save_active();
        self.render_page();
        self.set_status(if locked {
            "Selection locked"
        } else {
            "Selection unlocked"
        });
    }

    fn bring_selection_front(&mut self) {
        if self.selection.is_empty() {
            return;
        }
        self.snapshot();
        let selected = self.selection.clone();
        if let Some(document) = self.doc_mut() {
            let moving: Vec<CanvasItem> = document
                .items
                .iter()
                .filter(|item| selected.contains(&item.id))
                .cloned()
                .collect();
            document.items.retain(|item| !selected.contains(&item.id));
            for (index, mut item) in moving.into_iter().enumerate() {
                item.layer = Some(10_000 + index as i32);
                document.items.push(item);
            }
        }
        self.save_active();
        self.render_page();
        self.set_status("Brought to front");
    }

    fn set_scope(&mut self, scope: i32) {
        self.scope = scope;
        self.folder_filter.clear();
        self.tag_filter.clear();
        self.refresh_sidebar();
        self.set_status(match scope {
            1 => "Showing favorites",
            2 => "Showing trash",
            _ => "Showing all notes",
        });
    }

    fn restore_trash(&mut self, path: &str) {
        match self.repo.restore_trash(Path::new(path)) {
            Ok(_) => {
                let folder = self.repo.folder.clone();
                self.reload_vault(folder);
                self.set_status("Restored from trash");
            }
            Err(error) => self.set_status(format!("Could not restore: {error}")),
        }
    }

    fn purge_trash(&mut self, path: &str) {
        match self.repo.delete_permanently(Path::new(path)) {
            Ok(()) => {
                self.trash = self.repo.trashed_documents();
                self.refresh_sidebar();
                self.set_status("Deleted permanently");
            }
            Err(error) => self.set_status(format!("Could not delete: {error}")),
        }
    }

    // ------------------------------------------------------------ undo

    fn undo(&mut self) {
        let Some(id) = self.active else { return };
        let Some(previous) = self.undo.get_mut(&id).and_then(|stack| stack.pop()) else {
            self.set_status("Nothing to undo");
            return;
        };
        let current = self.active_doc().cloned().unwrap_or_default();
        self.redo.entry(id).or_default().push(current);
        if let Some(document) = self.doc_mut() {
            *document = previous;
        }
        self.save_active();
        self.refresh_all();
        self.set_status("Undone");
    }

    fn redo(&mut self) {
        let Some(id) = self.active else { return };
        let Some(next) = self.redo.get_mut(&id).and_then(|stack| stack.pop()) else {
            self.set_status("Nothing to redo");
            return;
        };
        let current = self.active_doc().cloned().unwrap_or_default();
        self.undo.entry(id).or_default().push(current);
        if let Some(document) = self.doc_mut() {
            *document = next;
        }
        self.save_active();
        self.refresh_all();
        self.set_status("Redone");
    }

    // ------------------------------------------------------------ settings & vault

    fn apply_dark(&mut self, dark: bool) {
        self.settings.dark = dark;
        self.settings.save();
        if let Some(ui) = self.ui() {
            ui.set_dark_mode(dark);
            ui.set_theme(ui_palette(theme::palette(dark)));
        }
        self.render_page();
    }

    fn set_zoom(&mut self, zoom: f32) {
        let zoom = zoom.clamp(0.5, 2.6);
        self.settings.zoom = zoom;
        self.settings.save();
        if let Some(ui) = self.ui() {
            ui.set_page_zoom(zoom);
        }
        self.update_selection_ui();
        if let Some(editing) = &self.editing {
            let id = editing.item_id;
            if let Some(rect) = self.rects.iter().find(|rect| rect.id == id) {
                let page_width = self.page_width * zoom;
                let page_height = self.page_height * zoom;
                let x = rect.x * zoom;
                let y = rect.y * zoom;
                let width = (rect.width * zoom)
                    .max(300.0)
                    .min((page_width - x - 8.0).max(240.0));
                let height = (rect.height * zoom)
                    .max(160.0)
                    .min((page_height - y - 8.0).max(120.0));
                if let Some(ui) = self.ui() {
                    ui.set_editor_x(x.max(6.0).min((page_width - width - 6.0).max(6.0)));
                    ui.set_editor_y(y.max(6.0).min((page_height - height - 6.0).max(6.0)));
                    ui.set_editor_width(width);
                    ui.set_editor_height(height);
                }
            }
        }
    }

    fn pick_vault(&mut self) {
        let Some(folder) = rfd::FileDialog::new().pick_folder() else {
            return;
        };
        let mut settings = NotesRepository::read_settings();
        let path = folder.display().to_string();
        settings
            .recent_folders
            .retain(|candidate| candidate != &path);
        settings.recent_folders.insert(0, path.clone());
        settings.recent_folders.truncate(8);
        settings.folder = path;
        let _ = NotesRepository::write_settings(&settings);
        self.reload_vault(folder);
    }

    // ------------------------------------------------------------ search

    fn run_search(&mut self, query: &str) {
        self.search_query = query.to_string();
        let documents: Vec<CanvasDocument> =
            self.notes.iter().map(|note| note.doc.clone()).collect();
        self.search_hits = search::search(&documents, query);
        let rows = self
            .search_hits
            .iter()
            .map(|hit| SearchRow {
                id: hit.document_id.to_string().into(),
                title: hit.title.clone().into(),
                snippet: hit.snippet.clone().into(),
                field: hit.field.clone().into(),
            })
            .collect::<Vec<_>>();
        if let Some(ui) = self.ui() {
            ui.set_search_results(ModelRc::new(VecModel::from(rows)));
        }
    }

    // ------------------------------------------------------------ versions

    fn open_versions(&mut self) {
        self.commit_editor();
        self.save_active();
        self.refresh_versions();
        if let Some(ui) = self.ui() {
            ui.set_versions_open(true);
        }
    }

    fn refresh_versions(&mut self) {
        let Some(id) = self.active else { return };
        let store = VersionStore::new(self.repo.versions_dir());
        self.versions = store.snapshots(id);
        let rows = self
            .versions
            .iter()
            .enumerate()
            .map(|(index, snapshot)| VersionRow {
                index: index as i32,
                label: snapshot.label.clone().unwrap_or_default().into(),
                date: snapshot
                    .created_at
                    .with_timezone(&Local)
                    .format("%d %b %Y · %H:%M")
                    .to_string()
                    .into(),
                summary: format!(
                    "{} words · {} blocks",
                    snapshot.document.word_count(),
                    snapshot.document.items.len()
                )
                .into(),
            })
            .collect::<Vec<_>>();
        if let Some(ui) = self.ui() {
            ui.set_versions(ModelRc::new(VecModel::from(rows)));
        }
    }

    fn refresh_versions_if_open(&mut self) {
        let open = self.ui().is_some_and(|ui| ui.get_versions_open());
        if open {
            self.refresh_versions();
        }
    }

    fn capture_version(&mut self, label: &str) {
        self.commit_editor();
        self.save_active();
        let Some(document) = self.active_doc().cloned() else {
            return;
        };
        let store = VersionStore::new(self.repo.versions_dir());
        let label = label.trim();
        match store.capture(&document, (!label.is_empty()).then_some(label)) {
            Ok(Some(_)) => {
                self.refresh_versions();
                if let Some(ui) = self.ui() {
                    ui.set_version_label("".into());
                }
                self.set_status("Snapshot captured");
            }
            Ok(None) => self.set_status("No changes since the last snapshot"),
            Err(error) => self.set_status(format!("Could not capture snapshot: {error}")),
        }
    }

    fn restore_version(&mut self, index: i32) {
        let Some(snapshot) = self.versions.get(index as usize).cloned() else {
            return;
        };
        self.snapshot();
        let Some(document) = self.doc_mut() else {
            return;
        };
        let mut restored = snapshot.document;
        restored.id = document.id;
        restored.updated_at = Utc::now();
        *document = restored;
        self.save_active();
        self.refresh_all();
        self.set_status("Version restored");
    }

    // ------------------------------------------------------------ chart editor

    fn open_chart_editor(&mut self, id: Uuid) {
        let Some(chart) = self.item(id).and_then(|item| item.chart_data()).cloned() else {
            return;
        };
        self.chart_draft = Some((id, chart));
        self.chart_refresh(true);
        if let Some(ui) = self.ui() {
            ui.set_chart_open(true);
        }
    }

    fn chart_refresh(&mut self, rebuild_rows: bool) {
        let Some((_, draft)) = &self.chart_draft else {
            return;
        };
        let palette = theme::palette(self.settings.dark);
        let pixmap = render::render_chart_preview(&self.fonts, draft, 760.0, 290.0, &palette);
        let image = pixmap_to_image(pixmap);
        let rows = draft
            .series
            .iter()
            .map(|series| SeriesRow {
                name: series.name.clone().into(),
                values: series
                    .values
                    .iter()
                    .map(|value| format_value(*value))
                    .collect::<Vec<_>>()
                    .join(", ")
                    .into(),
                swatch: ui_color(&series.color_hex),
            })
            .collect::<Vec<_>>();
        let title = draft.title.clone();
        let labels = draft.labels.join(", ");
        let kind = ChartKind::ALL
            .iter()
            .position(|kind| *kind == draft.kind)
            .unwrap_or(0) as i32;
        let legend = draft.show_legend;
        if let Some(ui) = self.ui() {
            ui.set_chart_preview(image);
            ui.set_chart_title(title.into());
            ui.set_chart_labels(labels.into());
            ui.set_chart_kind_index(kind);
            ui.set_chart_show_legend(legend);
            if rebuild_rows {
                ui.set_chart_series(ModelRc::new(VecModel::from(rows)));
            }
        }
    }

    fn chart_draft_mut(&mut self) -> Option<&mut ChartData> {
        self.chart_draft.as_mut().map(|(_, draft)| draft)
    }

    fn apply_chart(&mut self) {
        let Some((id, mut draft)) = self.chart_draft.take() else {
            return;
        };
        draft.normalize();
        let before = self.active_doc().cloned().unwrap_or_default();
        if let Some(item) = self.doc_mut().and_then(|document| document.item_mut(id)) {
            item.kind = ItemKind::chart(draft);
        }
        self.push_history(before);
        self.save_active();
        self.refresh_sidebar();
        self.render_page();
        if let Some(ui) = self.ui() {
            ui.set_chart_open(false);
        }
        self.set_status("Chart applied");
    }

    fn close_chart(&mut self) {
        self.chart_draft = None;
        if let Some(ui) = self.ui() {
            ui.set_chart_open(false);
        }
    }

    // ------------------------------------------------------------ graph editor

    fn open_graph_editor(&mut self, id: Uuid) {
        let Some(graph) = self.item(id).and_then(|item| item.graph_data()).cloned() else {
            return;
        };
        self.graph_draft = Some((id, graph));
        self.graph_refresh(true);
        if let Some(ui) = self.ui() {
            ui.set_graph_open(true);
        }
    }

    fn graph_refresh(&mut self, rebuild_rows: bool) {
        let Some((_, draft)) = &self.graph_draft else {
            return;
        };
        let palette = theme::palette(self.settings.dark);
        let pixmap = render::render_graph_preview(&self.fonts, draft, 520.0, 340.0, &palette);
        let image = pixmap_to_image(pixmap);
        let functions = draft
            .functions
            .iter()
            .map(|function| GraphFnRow {
                label: function.label.clone().into(),
                expression: function.expression.clone().into(),
                swatch: ui_color(&function.color_hex),
                visible: function.is_visible,
                derivative: function.shows_derivative,
            })
            .collect::<Vec<_>>();
        let parameters = draft
            .parameters
            .iter()
            .map(|parameter| ParamRow {
                name: parameter.name.clone().into(),
                value: parameter.value as f32,
                minimum: parameter.minimum as f32,
                maximum: parameter.maximum as f32,
                step: parameter.step as f32,
            })
            .collect::<Vec<_>>();
        let title = draft.title.clone();
        let viewport = draft.viewport;
        if let Some(ui) = self.ui() {
            ui.set_graph_preview(image);
            ui.set_graph_title(title.into());
            if rebuild_rows {
                ui.set_graph_functions(ModelRc::new(VecModel::from(functions)));
                ui.set_graph_parameters(ModelRc::new(VecModel::from(parameters)));
                ui.set_graph_x_min(format_value(viewport.x_min).into());
                ui.set_graph_x_max(format_value(viewport.x_max).into());
                ui.set_graph_y_min(format_value(viewport.y_min).into());
                ui.set_graph_y_max(format_value(viewport.y_max).into());
            }
        }
    }

    fn graph_draft_mut(&mut self) -> Option<&mut GraphData> {
        self.graph_draft.as_mut().map(|(_, draft)| draft)
    }

    fn apply_graph(&mut self) {
        let Some((id, mut draft)) = self.graph_draft.take() else {
            return;
        };
        draft.normalize();
        let before = self.active_doc().cloned().unwrap_or_default();
        if let Some(item) = self.doc_mut().and_then(|document| document.item_mut(id)) {
            item.kind = ItemKind::graph(draft);
        }
        self.push_history(before);
        self.save_active();
        self.refresh_sidebar();
        self.render_page();
        if let Some(ui) = self.ui() {
            ui.set_graph_open(false);
        }
        self.set_status("Graph applied");
    }

    fn close_graph(&mut self) {
        self.graph_draft = None;
        if let Some(ui) = self.ui() {
            ui.set_graph_open(false);
        }
    }

    // ------------------------------------------------------------ export

    fn export(&mut self, kind: &str) {
        self.commit_title_from_ui();
        self.commit_editor();
        self.save_active();
        let Some(document) = self.active_doc().cloned() else {
            return;
        };
        let (extension, label) = match kind {
            "html" => ("html", "HTML document"),
            "pdf" => ("pdf", "PDF document"),
            _ => ("md", "Markdown document"),
        };
        let Some(path) = rfd::FileDialog::new()
            .add_filter(label, &[extension])
            .set_file_name(format!(
                "{}.{extension}",
                inkdown_core::repository::sanitized_filename(&document.title)
            ))
            .save_file()
        else {
            return;
        };
        let result = match kind {
            "html" => std::fs::write(
                &path,
                inkdown_core::export::html(&document, self.settings.dark),
            )
            .map_err(|error| error.to_string()),
            "pdf" => {
                let mut images = PdfImages::new();
                for item in &document.items {
                    let Some(image) = item.image_data() else {
                        continue;
                    };
                    let Some(image_path) = self.repo.resolve_image(&image.file_name) else {
                        continue;
                    };
                    if let Ok(decoded) = image::open(&image_path) {
                        let rgb = decoded.to_rgb8();
                        images.insert(
                            image.file_name.clone(),
                            PdfImage {
                                width: rgb.width(),
                                height: rgb.height(),
                                rgb: rgb.into_raw(),
                            },
                        );
                    }
                }
                std::fs::write(&path, pdf::document_with_images(&document, &images))
                    .map_err(|error| error.to_string())
            }
            _ => std::fs::write(&path, inkdown_core::export::markdown(&document))
                .map_err(|error| error.to_string()),
        };
        match result {
            Ok(()) => {
                if let Some(ui) = self.ui() {
                    ui.set_export_open(false);
                }
                self.set_status(format!("Exported to {}", path.display()));
            }
            Err(error) => self.set_status(format!("Export failed: {error}")),
        }
    }
}

// ---------------------------------------------------------------------------
// Slint bridge
// ---------------------------------------------------------------------------

/// Builds the backend, pushes its state into `ui`, and connects every callback.
pub fn start(ui: &AppWindow) -> Rc<RefCell<Backend>> {
    let state = Rc::new(RefCell::new(Backend::new(ui.as_weak())));
    wire(ui, &state);
    state
}

macro_rules! bind {
    ($ui:expr, $state:expr, $setter:ident ($($arg:ident : $ty:ty),* $(,)?) => $handler:expr) => {{
        let state = $state.clone();
        $ui.$setter(move |$($arg : $ty),*| {
            let Ok(mut backend) = state.try_borrow_mut() else {
                return;
            };
            let handler = $handler;
            handler(&mut backend);
        });
    }};
}

fn wire(ui: &AppWindow, state: &Rc<RefCell<Backend>>) {
    // ------------------------------------------------------------- sidebar
    bind!(ui, state, on_note_selected(id: SharedString) => |backend: &mut Backend| {
        backend.select_note(&id);
    });
    bind!(ui, state, on_new_note() => |backend: &mut Backend| {
        backend.new_note();
    });
    bind!(ui, state, on_toggle_favorite(id: SharedString) => |backend: &mut Backend| {
        backend.toggle_favorite(&id);
    });
    bind!(ui, state, on_duplicate_note(id: SharedString) => |backend: &mut Backend| {
        backend.duplicate_note(&id);
    });
    bind!(ui, state, on_delete_note(id: SharedString) => |backend: &mut Backend| {
        backend.delete_note(&id);
    });
    bind!(ui, state, on_restore_trash(path: SharedString) => |backend: &mut Backend| {
        backend.restore_trash(&path);
    });
    bind!(ui, state, on_purge_trash(path: SharedString) => |backend: &mut Backend| {
        backend.purge_trash(&path);
    });
    bind!(ui, state, on_scope_changed(scope: i32) => |backend: &mut Backend| {
        backend.set_scope(scope);
    });
    bind!(ui, state, on_folder_selected(path: SharedString) => |backend: &mut Backend| {
        if backend.folder_filter == path.as_str() {
            backend.folder_filter.clear();
        } else {
            backend.folder_filter = path.to_string();
            backend.scope = 0;
        }
        backend.refresh_sidebar();
    });
    bind!(ui, state, on_tag_selected(tag: SharedString) => |backend: &mut Backend| {
        if backend.tag_filter == tag.as_str() {
            backend.tag_filter.clear();
        } else {
            backend.tag_filter = tag.to_string();
            backend.scope = 0;
        }
        backend.refresh_sidebar();
    });
    bind!(ui, state, on_sidebar_query_changed(query: SharedString) => |backend: &mut Backend| {
        backend.sidebar_query = query.to_string();
        backend.refresh_sidebar();
    });
    bind!(ui, state, on_sidebar_toggle() => |backend: &mut Backend| {
        backend.settings.show_sidebar = !backend.settings.show_sidebar;
        backend.settings.save();
        let open = backend.settings.show_sidebar;
        if let Some(ui) = backend.ui() {
            ui.set_show_sidebar(open);
        }
    });
    bind!(ui, state, on_vault_picker() => |backend: &mut Backend| {
        backend.pick_vault();
    });

    // -------------------------------------------------------------- toolbar
    bind!(ui, state, on_tool_changed(index: i32) => |backend: &mut Backend| {
        backend.tool = Tool::from_index(index);
        backend.set_status(format!("{:?} tool", backend.tool));
    });
    bind!(ui, state, on_ink_color_changed(hex: SharedString) => |backend: &mut Backend| {
        backend.ink_color = hex.to_string();
        backend.set_status("Ink colour changed");
    });
    bind!(ui, state, on_ink_width_changed(width: f32) => |backend: &mut Backend| {
        backend.ink_width = width as f64;
    });
    bind!(ui, state, on_zoom_changed(zoom: f32) => |backend: &mut Backend| {
        backend.set_zoom(zoom);
    });
    bind!(ui, state, on_undo() => |backend: &mut Backend| {
        backend.undo();
    });
    bind!(ui, state, on_redo() => |backend: &mut Backend| {
        backend.redo();
    });
    bind!(ui, state, on_save_now() => |backend: &mut Backend| {
        backend.commit_title_from_ui();
        backend.commit_editor();
        backend.save_active();
        backend.refresh_sidebar();
        backend.refresh_meta();
        backend.set_status("Saved");
    });

    // -------------------------------------------------------------- inserts
    bind!(ui, state, on_insert_text() => |backend: &mut Backend| {
        backend.add_paragraph(String::new());
    });
    bind!(ui, state, on_insert_textbox() => |backend: &mut Backend| {
        let (x, y) = backend.insertion_point();
        backend.add_text_box(x, y);
    });
    bind!(ui, state, on_insert_table() => |backend: &mut Backend| {
        backend.add_paragraph("| Column | Column |\n| --- | --- |\n| Value | Value |\n".into());
    });
    bind!(ui, state, on_insert_callout(kind: SharedString) => |backend: &mut Backend| {
        backend.add_paragraph(format!("> [!{}]\n> ", kind));
    });
    bind!(ui, state, on_insert_chart() => |backend: &mut Backend| {
        if let Some(id) = backend.add_chart() {
            backend.open_chart_editor(id);
        }
    });
    bind!(ui, state, on_insert_graph() => |backend: &mut Backend| {
        if let Some(id) = backend.add_graph() {
            backend.open_graph_editor(id);
        }
    });
    bind!(ui, state, on_insert_image() => |backend: &mut Backend| {
        backend.insert_image();
    });
    bind!(ui, state, on_insert_ink() => |backend: &mut Backend| {
        backend.tool = Tool::Pen;
        if let Some(ui) = backend.ui() {
            ui.set_tool(1);
        }
        backend.set_status("Pen ready — draw on the page");
    });

    // --------------------------------------------------------------- dialogs
    bind!(ui, state, on_export_kind(kind: SharedString) => |backend: &mut Backend| {
        backend.export(&kind);
    });
    bind!(ui, state, on_open_settings() => |backend: &mut Backend| {
        if let Some(ui) = backend.ui() {
            ui.set_settings_open(true);
        }
    });
    bind!(ui, state, on_open_search() => |backend: &mut Backend| {
        if let Some(ui) = backend.ui() {
            ui.set_search_open(true);
        }
    });
    bind!(ui, state, on_open_versions() => |backend: &mut Backend| {
        backend.open_versions();
    });
    bind!(ui, state, on_open_export() => |backend: &mut Backend| {
        backend.commit_editor();
        backend.save_active();
        if let Some(ui) = backend.ui() {
            ui.set_export_open(true);
        }
    });
    bind!(ui, state, on_inspector_toggle() => |backend: &mut Backend| {
        backend.settings.inspector_open = !backend.settings.inspector_open;
        backend.settings.save();
        let open = backend.settings.inspector_open;
        if let Some(ui) = backend.ui() {
            ui.set_inspector_open(open);
        }
    });
    bind!(ui, state, on_inspector_tab_changed(tab: i32) => |backend: &mut Backend| {
        if let Some(ui) = backend.ui() {
            ui.set_inspector_tab(tab);
        }
    });

    // ---------------------------------------------------------------- canvas
    bind!(ui, state, on_page_pressed(x: f32, y: f32) => |backend: &mut Backend| {
        backend.page_pressed(x, y);
    });
    bind!(ui, state, on_page_moved(x: f32, y: f32) => |backend: &mut Backend| {
        backend.page_moved(x, y);
    });
    bind!(ui, state, on_page_released(x: f32, y: f32) => |backend: &mut Backend| {
        backend.page_released(x, y);
    });
    bind!(ui, state, on_page_double_clicked(x: f32, y: f32) => |backend: &mut Backend| {
        backend.page_double_clicked(x, y);
    });

    // -------------------------------------------------------------- editor
    bind!(ui, state, on_editor_changed(text: SharedString) => |backend: &mut Backend| {
        if let Some(editing) = &mut backend.editing {
            editing.buffer = text.to_string();
        }
    });
    bind!(ui, state, on_editor_commit() => |backend: &mut Backend| {
        backend.commit_editor();
    });
    bind!(ui, state, on_editor_cancel() => |backend: &mut Backend| {
        backend.cancel_editor();
    });
    bind!(ui, state, on_title_committed(title: SharedString) => |backend: &mut Backend| {
        if let Some(ui) = backend.ui() {
            ui.set_title_text(title);
        }
        backend.commit_title_from_ui();
        backend.save_active();
        backend.refresh_sidebar();
        backend.refresh_backlinks();
        backend.refresh_meta();
        backend.set_status("Title saved");
    });

    // ----------------------------------------------------------- selection
    bind!(ui, state, on_selection_edit() => |backend: &mut Backend| {
        if let Some(id) = backend.selection.first().copied() {
            backend.begin_edit(id);
        }
    });
    bind!(ui, state, on_selection_duplicate() => |backend: &mut Backend| {
        backend.duplicate_selection();
    });
    bind!(ui, state, on_selection_delete() => |backend: &mut Backend| {
        backend.delete_selection();
    });
    bind!(ui, state, on_selection_lock() => |backend: &mut Backend| {
        backend.toggle_lock_selection();
    });
    bind!(ui, state, on_selection_front() => |backend: &mut Backend| {
        backend.bring_selection_front();
    });

    // ------------------------------------------------------- outline & links
    bind!(ui, state, on_outline_selected(id: SharedString) => |backend: &mut Backend| {
        if let Ok(id) = Uuid::parse_str(&id) {
            backend.select_only(id);
            backend.begin_edit(id);
        }
    });
    bind!(ui, state, on_backlink_selected(id: SharedString) => |backend: &mut Backend| {
        backend.select_note(&id);
    });

    // --------------------------------------------------------------- search
    bind!(ui, state, on_search_query(query: SharedString) => |backend: &mut Backend| {
        backend.run_search(&query);
    });
    bind!(ui, state, on_search_hit(id: SharedString) => |backend: &mut Backend| {
        backend.select_note(&id);
        if let Some(ui) = backend.ui() {
            ui.set_search_open(false);
        }
    });
    bind!(ui, state, on_close_search() => |backend: &mut Backend| {
        if let Some(ui) = backend.ui() {
            ui.set_search_open(false);
        }
    });
    bind!(ui, state, on_close_settings() => |backend: &mut Backend| {
        if let Some(ui) = backend.ui() {
            ui.set_settings_open(false);
        }
    });
    bind!(ui, state, on_close_versions() => |backend: &mut Backend| {
        if let Some(ui) = backend.ui() {
            ui.set_versions_open(false);
        }
    });
    bind!(ui, state, on_close_chart() => |backend: &mut Backend| {
        backend.close_chart();
    });
    bind!(ui, state, on_close_graph() => |backend: &mut Backend| {
        backend.close_graph();
    });
    bind!(ui, state, on_close_export() => |backend: &mut Backend| {
        if let Some(ui) = backend.ui() {
            ui.set_export_open(false);
        }
    });

    // ------------------------------------------------------------- settings
    bind!(ui, state, on_dark_toggled(dark: bool) => |backend: &mut Backend| {
        backend.apply_dark(dark);
    });
    bind!(ui, state, on_reading_aid_changed(level: i32) => |backend: &mut Backend| {
        backend.settings.reading_aid = level;
        backend.settings.save();
        if let Some(ui) = backend.ui() {
            ui.set_reading_aid(level);
        }
    });

    // ------------------------------------------------------------- versions
    bind!(ui, state, on_version_capture(label: SharedString) => |backend: &mut Backend| {
        backend.capture_version(&label);
    });
    bind!(ui, state, on_version_restore(index: i32) => |backend: &mut Backend| {
        backend.restore_version(index);
    });

    // ---------------------------------------------------------------- chart
    bind!(ui, state, on_chart_title_changed(title: SharedString) => |backend: &mut Backend| {
        if let Some(draft) = backend.chart_draft_mut() {
            draft.title = title.to_string();
        }
        backend.chart_refresh(false);
    });
    bind!(ui, state, on_chart_kind_changed(index: i32) => |backend: &mut Backend| {
        if let Some(kind) = ChartKind::ALL.get(index as usize) {
            if let Some(draft) = backend.chart_draft_mut() {
                draft.kind = *kind;
            }
        }
        backend.chart_refresh(false);
    });
    bind!(ui, state, on_chart_labels_changed(labels: SharedString) => |backend: &mut Backend| {
        if let Some(draft) = backend.chart_draft_mut() {
            draft.labels = split_list(&labels);
        }
        backend.chart_refresh(false);
    });
    bind!(ui, state, on_chart_series_name_changed(index: i32, name: SharedString) => |backend: &mut Backend| {
        if let Some(series) = backend
            .chart_draft_mut()
            .and_then(|draft| draft.series.get_mut(index as usize))
        {
            series.name = name.to_string();
        }
        backend.chart_refresh(false);
    });
    bind!(ui, state, on_chart_series_values_changed(index: i32, values: SharedString) => |backend: &mut Backend| {
        let parsed: Vec<f64> = values
            .split(',')
            .map(str::trim)
            .filter(|value| !value.is_empty())
            .filter_map(|value| value.parse().ok())
            .collect();
        if let Some(series) = backend
            .chart_draft_mut()
            .and_then(|draft| draft.series.get_mut(index as usize))
        {
            series.values = parsed;
            series.expressions = None;
        }
        backend.chart_refresh(false);
    });
    bind!(ui, state, on_chart_add_series() => |backend: &mut Backend| {
        let palette = theme::palette(backend.settings.dark);
        let index = backend
            .chart_draft
            .as_ref()
            .map(|(_, draft)| draft.series.len())
            .unwrap_or(0);
        if let Some(draft) = backend.chart_draft_mut() {
            let len = draft.labels.len().max(1);
            draft.series.push(ChartSeries::new(
                format!("Series {}", index + 1),
                vec![0.0; len],
                palette.series[index % palette.series.len()],
            ));
        }
        backend.chart_refresh(true);
    });
    bind!(ui, state, on_chart_remove_series(index: i32) => |backend: &mut Backend| {
        if let Some(draft) = backend.chart_draft_mut() {
            if draft.series.len() > 1 && (index as usize) < draft.series.len() {
                draft.series.remove(index as usize);
            }
        }
        backend.chart_refresh(true);
    });
    bind!(ui, state, on_chart_legend_toggled(show: bool) => |backend: &mut Backend| {
        if let Some(draft) = backend.chart_draft_mut() {
            draft.show_legend = show;
        }
        backend.chart_refresh(false);
    });
    bind!(ui, state, on_chart_apply() => |backend: &mut Backend| {
        backend.apply_chart();
    });

    // ---------------------------------------------------------------- graph
    bind!(ui, state, on_graph_title_changed(title: SharedString) => |backend: &mut Backend| {
        if let Some(draft) = backend.graph_draft_mut() {
            draft.title = title.to_string();
        }
        backend.graph_refresh(false);
    });
    bind!(ui, state, on_graph_expression_changed(index: i32, expression: SharedString) => |backend: &mut Backend| {
        if let Some(function) = backend
            .graph_draft_mut()
            .and_then(|draft| draft.functions.get_mut(index as usize))
        {
            function.expression = expression.to_string();
        }
        backend.graph_refresh(false);
    });
    bind!(ui, state, on_graph_label_changed(index: i32, label: SharedString) => |backend: &mut Backend| {
        if let Some(function) = backend
            .graph_draft_mut()
            .and_then(|draft| draft.functions.get_mut(index as usize))
        {
            function.label = label.to_string();
        }
        backend.graph_refresh(false);
    });
    bind!(ui, state, on_graph_color_changed(index: i32, hex: SharedString) => |backend: &mut Backend| {
        if let Some(function) = backend
            .graph_draft_mut()
            .and_then(|draft| draft.functions.get_mut(index as usize))
        {
            function.color_hex = hex.to_string();
        }
        backend.graph_refresh(false);
    });
    bind!(ui, state, on_graph_visible_toggled(index: i32) => |backend: &mut Backend| {
        if let Some(function) = backend
            .graph_draft_mut()
            .and_then(|draft| draft.functions.get_mut(index as usize))
        {
            function.is_visible = !function.is_visible;
        }
        backend.graph_refresh(true);
    });
    bind!(ui, state, on_graph_derivative_toggled(index: i32) => |backend: &mut Backend| {
        if let Some(function) = backend
            .graph_draft_mut()
            .and_then(|draft| draft.functions.get_mut(index as usize))
        {
            function.shows_derivative = !function.shows_derivative;
        }
        backend.graph_refresh(true);
    });
    bind!(ui, state, on_graph_add_function() => |backend: &mut Backend| {
        let palette = theme::palette(backend.settings.dark);
        let index = backend
            .graph_draft
            .as_ref()
            .map(|(_, draft)| draft.functions.len())
            .unwrap_or(0);
        if let Some(draft) = backend.graph_draft_mut() {
            let mut function = GraphFunction::default();
            function.label = format!("f{}", index + 1);
            function.color_hex = palette.series[index % palette.series.len()].to_string();
            draft.functions.push(function);
        }
        backend.graph_refresh(true);
    });
    bind!(ui, state, on_graph_remove_function(index: i32) => |backend: &mut Backend| {
        if let Some(draft) = backend.graph_draft_mut() {
            if draft.functions.len() > 1 && (index as usize) < draft.functions.len() {
                draft.functions.remove(index as usize);
            }
        }
        backend.graph_refresh(true);
    });
    bind!(ui, state, on_graph_view_committed(x_min: SharedString, x_max: SharedString, y_min: SharedString, y_max: SharedString) => |backend: &mut Backend| {
        let (Ok(x_min), Ok(x_max), Ok(y_min), Ok(y_max)) = (
            x_min.trim().parse::<f64>(),
            x_max.trim().parse::<f64>(),
            y_min.trim().parse::<f64>(),
            y_max.trim().parse::<f64>(),
        ) else {
            backend.set_status("View values must be numbers");
            return;
        };
        if x_max <= x_min || y_max <= y_min {
            backend.set_status("View maximum must be larger than minimum");
            return;
        }
        if let Some(draft) = backend.graph_draft_mut() {
            draft.viewport = GraphViewport { x_min, x_max, y_min, y_max };
        }
        backend.graph_refresh(false);
    });
    bind!(ui, state, on_graph_reset_view() => |backend: &mut Backend| {
        if let Some(draft) = backend.graph_draft_mut() {
            draft.viewport = draft.home_viewport;
        }
        backend.graph_refresh(true);
    });
    bind!(ui, state, on_graph_add_parameter() => |backend: &mut Backend| {
        let index = backend
            .graph_draft
            .as_ref()
            .map(|(_, draft)| draft.parameters.len())
            .unwrap_or(0);
        if let Some(draft) = backend.graph_draft_mut() {
            let mut parameter = GraphParameter::default();
            parameter.name = format!("p{}", index + 1);
            draft.parameters.push(parameter);
        }
        backend.graph_refresh(true);
    });
    bind!(ui, state, on_graph_remove_parameter(index: i32) => |backend: &mut Backend| {
        if let Some(draft) = backend.graph_draft_mut() {
            if (index as usize) < draft.parameters.len() {
                draft.parameters.remove(index as usize);
            }
        }
        backend.graph_refresh(true);
    });
    bind!(ui, state, on_graph_parameter_changed(index: i32, value: f32) => |backend: &mut Backend| {
        if let Some(parameter) = backend
            .graph_draft_mut()
            .and_then(|draft| draft.parameters.get_mut(index as usize))
        {
            parameter.value = value as f64;
        }
        backend.graph_refresh(false);
    });
    bind!(ui, state, on_graph_apply() => |backend: &mut Backend| {
        backend.apply_graph();
    });
}

fn split_list(text: &str) -> Vec<String> {
    text.split(',')
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .map(str::to_string)
        .collect()
}

// ---------------------------------------------------------------------------
// Free helpers
// ---------------------------------------------------------------------------

fn load_notes(repo: &NotesRepository) -> Vec<LoadedNote> {
    repo.load_all()
        .documents
        .into_iter()
        .map(|stored| LoadedNote {
            doc: stored.document,
            url: stored.url,
            folder: stored.folder,
        })
        .collect()
}

fn sort_notes(notes: &mut [LoadedNote]) {
    notes.sort_by(|left, right| {
        right
            .doc
            .pinned()
            .cmp(&left.doc.pinned())
            .then_with(|| right.doc.updated_at.cmp(&left.doc.updated_at))
    });
}

fn display_title(document: &CanvasDocument) -> &str {
    let title = document.title.trim();
    if title.is_empty() {
        "Untitled"
    } else {
        title
    }
}

fn format_date(date: DateTime<Utc>) -> String {
    let local = date.with_timezone(&Local);
    if local.date_naive() == Local::now().date_naive() {
        local.format("%H:%M").to_string()
    } else {
        local.format("%d %b").to_string()
    }
}

fn format_value(value: f64) -> String {
    if (value - value.round()).abs() < 1e-9 {
        format!("{:.0}", value)
    } else {
        format!("{value:.4}")
            .trim_end_matches('0')
            .trim_end_matches('.')
            .to_string()
    }
}

fn ui_color(hex: &str) -> slint::Color {
    let color = theme::color(hex);
    slint::Color::from_argb_u8(
        (color.alpha() * 255.0).round() as u8,
        (color.red() * 255.0).round() as u8,
        (color.green() * 255.0).round() as u8,
        (color.blue() * 255.0).round() as u8,
    )
}

fn ui_palette(palette: ThemePalette) -> crate::Palette {
    crate::Palette {
        paper: ui_color(palette.paper),
        ink: ui_color(palette.ink),
        muted: ui_color(palette.muted),
        faint: ui_color(palette.faint),
        accent: ui_color(palette.accent),
        accentSoft: ui_color(palette.accent_soft),
        border: ui_color(palette.border),
        panel: ui_color(palette.panel),
        sidebar: ui_color(palette.sidebar),
        bg: ui_color(palette.bg),
        danger: ui_color(palette.danger),
        highlight: ui_color(palette.highlight),
    }
}

fn pixmap_to_image(pixmap: tiny_skia::Pixmap) -> Image {
    let buffer = SharedPixelBuffer::<Rgba8Pixel>::clone_from_slice(
        pixmap.data(),
        pixmap.width(),
        pixmap.height(),
    );
    Image::from_rgba8(buffer)
}

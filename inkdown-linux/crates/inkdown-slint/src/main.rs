//! Inkdown for Linux, Slint edition.
//!
//! The Slint interface owns presentation; `inkdown-core` owns the document
//! model, Markdown, mathematics, storage and export. This crate is the bridge
//! between the two, and the replacement for the egui UI over time.

slint::include_modules!();

mod render;

use inkdown_core::diff::{self, DiffKind};
use inkdown_core::markdown::{self, Alignment, Block};
use inkdown_core::math::CompiledExpr;
use inkdown_core::models::{
    CanvasDocument, CanvasItem, CanvasPageSize, ChartData, ChartKind, ChartSeries, GraphData,
    GraphFunction, GraphParameter, GraphViewport, ImageData, ItemKind,
};
use inkdown_core::note_graph;
use inkdown_core::repository::{NotesRepository, StoredDocument};
use inkdown_core::search::{self, SearchHit};
use inkdown_core::versions::{VersionSnapshot, VersionStore};
use slint::{ModelRc, VecModel};
use std::cell::RefCell;
use std::collections::hash_map::DefaultHasher;
use std::collections::{BTreeMap, HashSet};
use std::hash::{Hash, Hasher};
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::time::{Duration, Instant};
use uuid::Uuid;

const STATUS_LIFETIME: Duration = Duration::from_secs(4);

struct LoadedNote {
    document: CanvasDocument,
    url: PathBuf,
    folder: String,
}

#[derive(Clone, Debug, Default, serde::Serialize, serde::Deserialize)]
#[serde(default)]
struct SessionState {
    tabs: Vec<Uuid>,
    active: Option<Uuid>,
}

enum MarkupTarget {
    CanvasImage(Uuid),
    ParagraphImage { paragraph: Uuid, source: String },
}

struct TableDraft {
    paragraph: Uuid,
    raw: String,
    headers: Vec<String>,
    rows: Vec<Vec<String>>,
    alignments: Vec<Alignment>,
}

struct MarkupState {
    target: MarkupTarget,
    original: image::DynamicImage,
    current: image::DynamicImage,
}

#[derive(Clone, Copy)]
enum MarkupOp {
    RotateLeft,
    RotateRight,
    FlipHorizontal,
    FlipVertical,
    Brighter,
    Darker,
    MoreContrast,
    LessContrast,
}

struct AppState {
    repo: NotesRepository,
    notes: Vec<LoadedNote>,
    active: Option<Uuid>,
    tabs: Vec<Uuid>,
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
    preview: bool,
    confirm_delete: Option<Uuid>,
    trash: Vec<StoredDocument>,
    versions: Vec<VersionSnapshot>,
    signature: u64,
    last_scan: Instant,
    search_text: String,
    replace_text: String,
    search_hits: Vec<SearchHit>,
    autosave_ms: u64,
    reading_aid: i32,
    high_contrast: bool,
    reduce_transparency: bool,
    property_new_key: String,
    property_new_value: String,
    templates: Vec<(String, CanvasDocument)>,
    template_name: String,
    zoom: f32,
    editing_paragraph: Option<Uuid>,
    editing_text: String,
    canvas_selected: Option<Uuid>,
    chart_draft: Option<(Uuid, ChartData)>,
    graph_draft: Option<(Uuid, GraphData)>,
    pending_image_target: Option<Uuid>,
    undo_stack: Vec<CanvasDocument>,
    redo_stack: Vec<CanvasDocument>,
    markup: Option<MarkupState>,
    math_expression: String,
    math_x: String,
    math_a: String,
    math_b: String,
    math_result: String,
    browser_mode: String,
    browser_dir: PathBuf,
    browser_entries: Vec<(String, PathBuf, bool)>,
    browser_selected: Option<PathBuf>,
    table_draft: Option<TableDraft>,
}

const CANVAS_WIDTH: f64 = 788.0;
const CANVAS_HEIGHT: f64 = 470.0;
const CANVAS_GRID: f64 = 8.0;

impl AppState {
    fn new() -> Self {
        let vault_settings = NotesRepository::read_settings();
        let startup = std::env::args().nth(1).map(PathBuf::from);
        let folder = startup
            .as_ref()
            .map(|path| {
                if path.is_dir() {
                    path.clone()
                } else {
                    path.parent()
                        .filter(|parent| !parent.as_os_str().is_empty())
                        .map(PathBuf::from)
                        .unwrap_or_else(|| PathBuf::from("."))
                }
            })
            .unwrap_or_else(|| {
                if vault_settings.folder.trim().is_empty() {
                    NotesRepository::default_folder()
                } else {
                    PathBuf::from(&vault_settings.folder)
                }
            });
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
        notes.sort_by_key(|note| std::cmp::Reverse(note.document.updated_at));
        let startup_active = startup
            .as_ref()
            .filter(|path| path.is_file())
            .and_then(|path| {
                notes
                    .iter()
                    .find(|note| same_path(&note.url, path))
                    .map(|note| note.document.id)
            });
        let session = load_session(&repo.folder);
        let mut tabs: Vec<Uuid> = session
            .tabs
            .into_iter()
            .filter(|id| notes.iter().any(|note| note.document.id == *id))
            .collect();
        let active = startup_active
            .or_else(|| {
                session
                    .active
                    .filter(|id| notes.iter().any(|note| note.document.id == *id))
            })
            .or_else(|| notes.first().map(|note| note.document.id));
        if let Some(active) = active {
            if !tabs.contains(&active) {
                tabs.push(active);
            }
        }
        let (dark, show_sidebar) = load_prefs();
        let prefs = read_prefs();
        let autosave_ms = prefs
            .get("autosave_ms")
            .and_then(|value| value.as_u64())
            .unwrap_or(700);
        let reading_aid = prefs
            .get("reading_aid")
            .and_then(|value| value.as_i64())
            .unwrap_or(0) as i32;
        let high_contrast = prefs
            .get("high_contrast")
            .and_then(|value| value.as_bool())
            .unwrap_or(false);
        let reduce_transparency = prefs
            .get("reduce_transparency")
            .and_then(|value| value.as_bool())
            .unwrap_or(false);
        let zoom = prefs
            .get("zoom")
            .and_then(|value| value.as_f64())
            .unwrap_or(1.0) as f32;
        let signature = vault_signature(&repo.folder);

        Self {
            repo,
            notes,
            active,
            tabs,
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
            preview: true,
            confirm_delete: None,
            trash: Vec::new(),
            versions: Vec::new(),
            signature,
            last_scan: Instant::now(),
            search_text: String::new(),
            replace_text: String::new(),
            search_hits: Vec::new(),
            autosave_ms,
            reading_aid,
            high_contrast,
            reduce_transparency,
            property_new_key: String::new(),
            property_new_value: String::new(),
            templates: Vec::new(),
            template_name: String::new(),
            zoom,
            editing_paragraph: None,
            editing_text: String::new(),
            canvas_selected: None,
            chart_draft: None,
            graph_draft: None,
            pending_image_target: None,
            undo_stack: Vec::new(),
            redo_stack: Vec::new(),
            markup: None,
            math_expression: "x^2".into(),
            math_x: "1".into(),
            math_a: "0".into(),
            math_b: "1".into(),
            math_result: String::new(),
            browser_mode: String::new(),
            browser_dir: PathBuf::new(),
            browser_entries: Vec::new(),
            browser_selected: None,
            table_draft: None,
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
        self.save_deadline = Some(Instant::now() + Duration::from_millis(self.autosave_ms));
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
        self.signature = vault_signature(&self.repo.folder);
        self.last_scan = Instant::now();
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

/// A cheap fingerprint of the vault's note files: paths, sizes and mtimes.
/// Hidden folders (`.trash`, `.backups`, `.versions`) are skipped.
fn vault_signature(root: &Path) -> u64 {
    fn walk(dir: &Path, hasher: &mut DefaultHasher) {
        let Ok(entries) = std::fs::read_dir(dir) else {
            return;
        };
        let mut entries: Vec<_> = entries.flatten().collect();
        entries.sort_by_key(|entry| entry.path());
        for entry in entries {
            let path = entry.path();
            if entry.file_name().to_string_lossy().starts_with('.') {
                continue;
            }
            if path.is_dir() {
                walk(&path, hasher);
            } else if path.extension().and_then(|extension| extension.to_str()) == Some("inkdown") {
                path.hash(hasher);
                if let Ok(metadata) = entry.metadata() {
                    metadata.len().hash(hasher);
                    if let Ok(modified) = metadata.modified() {
                        if let Ok(elapsed) = modified.duration_since(std::time::UNIX_EPOCH) {
                            elapsed.as_nanos().hash(hasher);
                        }
                    }
                }
            }
        }
    }
    let mut hasher = DefaultHasher::new();
    walk(root, &mut hasher);
    hasher.finish()
}

fn same_path(left: &Path, right: &Path) -> bool {
    match (left.canonicalize(), right.canonicalize()) {
        (Ok(left), Ok(right)) => left == right,
        _ => left == right,
    }
}

fn load_image(repo: &NotesRepository, name: &str) -> Option<slint::Image> {
    let path = repo.resolve_image(name)?;
    let decoded = image::open(path).ok()?.to_rgba8();
    let (width, height) = decoded.dimensions();
    let buffer = slint::SharedPixelBuffer::<slint::Rgba8Pixel>::clone_from_slice(
        decoded.as_raw(),
        width,
        height,
    );
    Some(slint::Image::from_rgba8(buffer))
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
            let lines: usize = data
                .markdown
                .lines()
                .map(|line| line.chars().count().div_ceil(60))
                .sum::<usize>()
                .max(1);
            Some(ParagraphRow {
                id: item.id.to_string().into(),
                text: data.markdown.clone().into(),
                height: (lines as f32 * 24.0 + 26.0).max(84.0),
            })
        })
        .collect()
}

fn inline_text(tokens: &[markdown::Inline]) -> String {
    use markdown::Inline;
    let mut output = String::new();
    for token in tokens {
        match token {
            Inline::Text(text) => output.push_str(text),
            Inline::Emphasis(inner)
            | Inline::Strong(inner)
            | Inline::Strike(inner)
            | Inline::Highlight(inner) => output.push_str(&inline_text(inner)),
            Inline::Code(code) => output.push_str(code),
            Inline::Math(math) => output.push_str(&inkdown_core::math::unicode_math(math)),
            Inline::Link { text, .. } => output.push_str(&inline_text(text)),
            Inline::Wiki { target, alias } => {
                output.push_str(alias.as_deref().unwrap_or(target));
            }
            Inline::Image { alt, .. } => output.push_str(alt),
            Inline::FootnoteRef(id) => {
                output.push('[');
                output.push_str(id);
                output.push(']');
            }
        }
    }
    output
}

fn inline_source(source: &str) -> String {
    inline_text(&markdown::parse_inline(source))
}

fn render_rows(document: &CanvasDocument, repo: &NotesRepository) -> Vec<RenderRow> {
    let mut rows = Vec::new();
    for item in document.paragraphs_sorted() {
        let Some(paragraph) = item.paragraph_data() else {
            continue;
        };
        let start = rows.len();
        let paragraph_id = item.id.to_string();
        let mut task_index = 0usize;
        for block in markdown::parse(&paragraph.markdown) {
            match block {
                Block::Heading { level, text } => rows.push(RenderRow {
                    kind: "heading".into(),
                    text: inline_source(&text).into(),
                    level: level as i32,
                    has_image: false,
                    image: slint::Image::default(),
                    paragraph_id: "".into(),
                    first: false,
                    task_index: -1,
                    checked: false,
                    image_source: "".into(),
                    table: false,
                    cell0: "".into(),
                    cell1: "".into(),
                    cell2: "".into(),
                    cell3: "".into(),
                    cell4: "".into(),
                    cell5: "".into(),
                    columns: 0,
                    header: false,
                }),
                Block::Paragraph(text) => rows.push(RenderRow {
                    kind: "text".into(),
                    text: inline_source(&text).into(),
                    level: 0,
                    has_image: false,
                    image: slint::Image::default(),
                    paragraph_id: "".into(),
                    first: false,
                    task_index: -1,
                    checked: false,
                    image_source: "".into(),
                    table: false,
                    cell0: "".into(),
                    cell1: "".into(),
                    cell2: "".into(),
                    cell3: "".into(),
                    cell4: "".into(),
                    cell5: "".into(),
                    columns: 0,
                    header: false,
                }),
                Block::BulletList(items) => {
                    for item in items {
                        let indent = "  ".repeat(item.level);
                        let checked = item.checked;
                        let text = if checked.is_some() {
                            format!("{indent}{}", inline_source(&item.text))
                        } else {
                            format!("{indent}- {}", inline_source(&item.text))
                        };
                        rows.push(RenderRow {
                            kind: "text".into(),
                            text: text.into(),
                            level: 0,
                            has_image: false,
                            image: slint::Image::default(),
                            paragraph_id: "".into(),
                            first: false,
                            task_index: -1,
                            checked: false,
                            image_source: "".into(),
                            table: false,
                            cell0: "".into(),
                            cell1: "".into(),
                            cell2: "".into(),
                            cell3: "".into(),
                            cell4: "".into(),
                            cell5: "".into(),
                            columns: 0,
                            header: false,
                        });
                        if let Some(is_checked) = checked {
                            if let Some(row) = rows.last_mut() {
                                row.task_index = task_index as i32;
                                row.checked = is_checked;
                                task_index += 1;
                            }
                        }
                    }
                }
                Block::OrderedList(items) => {
                    for item in items {
                        let indent = "  ".repeat(item.level);
                        let checked = item.checked;
                        let text = if checked.is_some() {
                            format!("{indent}{}", inline_source(&item.text))
                        } else {
                            let marker = item
                                .number
                                .map(|number| format!("{number}."))
                                .unwrap_or_else(|| "-".into());
                            format!("{indent}{marker} {}", inline_source(&item.text))
                        };
                        rows.push(RenderRow {
                            kind: "text".into(),
                            text: text.into(),
                            level: 0,
                            has_image: false,
                            image: slint::Image::default(),
                            paragraph_id: "".into(),
                            first: false,
                            task_index: -1,
                            checked: false,
                            image_source: "".into(),
                            table: false,
                            cell0: "".into(),
                            cell1: "".into(),
                            cell2: "".into(),
                            cell3: "".into(),
                            cell4: "".into(),
                            cell5: "".into(),
                            columns: 0,
                            header: false,
                        });
                        if let Some(is_checked) = checked {
                            if let Some(row) = rows.last_mut() {
                                row.task_index = task_index as i32;
                                row.checked = is_checked;
                                task_index += 1;
                            }
                        }
                    }
                }
                Block::Quote(text) => rows.push(RenderRow {
                    kind: "quote".into(),
                    text: inline_source(&text).into(),
                    level: 0,
                    has_image: false,
                    image: slint::Image::default(),
                    paragraph_id: "".into(),
                    first: false,
                    task_index: -1,
                    checked: false,
                    image_source: "".into(),
                    table: false,
                    cell0: "".into(),
                    cell1: "".into(),
                    cell2: "".into(),
                    cell3: "".into(),
                    cell4: "".into(),
                    cell5: "".into(),
                    columns: 0,
                    header: false,
                }),
                Block::Callout {
                    kind, title, text, ..
                } => rows.push(RenderRow {
                    kind: "callout".into(),
                    text: format!(
                        "{}{} {}",
                        if title.is_empty() {
                            kind.as_str()
                        } else {
                            title.as_str()
                        },
                        if title.is_empty() { "" } else { ":" },
                        inline_source(&text)
                    )
                    .into(),
                    level: 0,
                    has_image: false,
                    image: slint::Image::default(),
                    paragraph_id: "".into(),
                    first: false,
                    task_index: -1,
                    checked: false,
                    image_source: "".into(),
                    table: false,
                    cell0: "".into(),
                    cell1: "".into(),
                    cell2: "".into(),
                    cell3: "".into(),
                    cell4: "".into(),
                    cell5: "".into(),
                    columns: 0,
                    header: false,
                }),
                Block::Code { language, content } => rows.push(RenderRow {
                    kind: "code".into(),
                    text: match language {
                        Some(language) if !language.is_empty() => {
                            format!("{language}\n{content}")
                        }
                        _ => content,
                    }
                    .into(),
                    level: 0,
                    has_image: false,
                    image: slint::Image::default(),
                    paragraph_id: "".into(),
                    first: false,
                    task_index: -1,
                    checked: false,
                    image_source: "".into(),
                    table: false,
                    cell0: "".into(),
                    cell1: "".into(),
                    cell2: "".into(),
                    cell3: "".into(),
                    cell4: "".into(),
                    cell5: "".into(),
                    columns: 0,
                    header: false,
                }),
                Block::Rule => rows.push(RenderRow {
                    kind: "text".into(),
                    text: "--------------------------------".into(),
                    level: 0,
                    has_image: false,
                    image: slint::Image::default(),
                    paragraph_id: "".into(),
                    first: false,
                    task_index: -1,
                    checked: false,
                    image_source: "".into(),
                    table: false,
                    cell0: "".into(),
                    cell1: "".into(),
                    cell2: "".into(),
                    cell3: "".into(),
                    cell4: "".into(),
                    cell5: "".into(),
                    columns: 0,
                    header: false,
                }),
                Block::Math(text) => rows.push(RenderRow {
                    kind: "math".into(),
                    text: inkdown_core::math::unicode_math(&text).into(),
                    level: 0,
                    has_image: false,
                    image: slint::Image::default(),
                    paragraph_id: "".into(),
                    first: false,
                    task_index: -1,
                    checked: false,
                    image_source: "".into(),
                    table: false,
                    cell0: "".into(),
                    cell1: "".into(),
                    cell2: "".into(),
                    cell3: "".into(),
                    cell4: "".into(),
                    cell5: "".into(),
                    columns: 0,
                    header: false,
                }),
                Block::Table {
                    headers,
                    rows: table_rows,
                    ..
                } => {
                    let columns = headers
                        .len()
                        .max(table_rows.iter().map(Vec::len).max().unwrap_or(0));
                    if columns > 6 {
                        let mut lines = vec![headers.join(" | ")];
                        for row in &table_rows {
                            lines.push(row.join(" | "));
                        }
                        rows.push(RenderRow {
                            kind: "table".into(),
                            text: lines.join("\n").into(),
                            level: 0,
                            has_image: false,
                            image: slint::Image::default(),
                            paragraph_id: "".into(),
                            first: false,
                            task_index: -1,
                            checked: false,
                            image_source: "".into(),
                            table: true,
                            cell0: "".into(),
                            cell1: "".into(),
                            cell2: "".into(),
                            cell3: "".into(),
                            cell4: "".into(),
                            cell5: "".into(),
                            columns: 0,
                            header: false,
                        });
                    } else {
                        let table_row = |cells: &[String], header: bool| RenderRow {
                            kind: "table-row".into(),
                            text: "".into(),
                            level: 0,
                            has_image: false,
                            image: slint::Image::default(),
                            paragraph_id: "".into(),
                            first: false,
                            task_index: -1,
                            checked: false,
                            image_source: "".into(),
                            table: header,
                            cell0: cells.first().cloned().unwrap_or_default().into(),
                            cell1: cells.get(1).cloned().unwrap_or_default().into(),
                            cell2: cells.get(2).cloned().unwrap_or_default().into(),
                            cell3: cells.get(3).cloned().unwrap_or_default().into(),
                            cell4: cells.get(4).cloned().unwrap_or_default().into(),
                            cell5: cells.get(5).cloned().unwrap_or_default().into(),
                            columns: columns as i32,
                            header,
                        };
                        let header_cells: Vec<String> =
                            headers.iter().map(|header| inline_source(header)).collect();
                        rows.push(table_row(&header_cells, true));
                        for row in &table_rows {
                            let cells: Vec<String> =
                                row.iter().map(|cell| inline_source(cell)).collect();
                            rows.push(table_row(&cells, false));
                        }
                    }
                }
                Block::Image { alt, source } => {
                    let image = load_image(repo, &source);
                    rows.push(RenderRow {
                        kind: "image".into(),
                        text: alt.into(),
                        level: 0,
                        has_image: image.is_some(),
                        image: image.unwrap_or_default(),
                        paragraph_id: "".into(),
                        first: false,
                        task_index: -1,
                        checked: false,
                        image_source: source.into(),
                        table: false,
                        cell0: "".into(),
                        cell1: "".into(),
                        cell2: "".into(),
                        cell3: "".into(),
                        cell4: "".into(),
                        cell5: "".into(),
                        columns: 0,
                        header: false,
                    });
                }
                Block::Embed(source) => rows.push(RenderRow {
                    kind: "text".into(),
                    text: format!("[embed] {source}").into(),
                    level: 0,
                    has_image: false,
                    image: slint::Image::default(),
                    paragraph_id: "".into(),
                    first: false,
                    task_index: -1,
                    checked: false,
                    image_source: "".into(),
                    table: false,
                    cell0: "".into(),
                    cell1: "".into(),
                    cell2: "".into(),
                    cell3: "".into(),
                    cell4: "".into(),
                    cell5: "".into(),
                    columns: 0,
                    header: false,
                }),
                Block::Mermaid(source) => rows.push(RenderRow {
                    kind: "code".into(),
                    text: source.into(),
                    level: 0,
                    has_image: false,
                    image: slint::Image::default(),
                    paragraph_id: "".into(),
                    first: false,
                    task_index: -1,
                    checked: false,
                    image_source: "".into(),
                    table: false,
                    cell0: "".into(),
                    cell1: "".into(),
                    cell2: "".into(),
                    cell3: "".into(),
                    cell4: "".into(),
                    cell5: "".into(),
                    columns: 0,
                    header: false,
                }),
                Block::Html(source) => rows.push(RenderRow {
                    kind: "code".into(),
                    text: source.into(),
                    level: 0,
                    has_image: false,
                    image: slint::Image::default(),
                    paragraph_id: "".into(),
                    first: false,
                    task_index: -1,
                    checked: false,
                    image_source: "".into(),
                    table: false,
                    cell0: "".into(),
                    cell1: "".into(),
                    cell2: "".into(),
                    cell3: "".into(),
                    cell4: "".into(),
                    cell5: "".into(),
                    columns: 0,
                    header: false,
                }),
                Block::Footnote { id, text } => rows.push(RenderRow {
                    kind: "text".into(),
                    text: format!("[{id}] {}", inline_source(&text)).into(),
                    level: 0,
                    has_image: false,
                    image: slint::Image::default(),
                    paragraph_id: "".into(),
                    first: false,
                    task_index: -1,
                    checked: false,
                    image_source: "".into(),
                    table: false,
                    cell0: "".into(),
                    cell1: "".into(),
                    cell2: "".into(),
                    cell3: "".into(),
                    cell4: "".into(),
                    cell5: "".into(),
                    columns: 0,
                    header: false,
                }),
            }
        }
        if rows.len() == start {
            rows.push(RenderRow {
                kind: "text".into(),
                text: "".into(),
                level: 0,
                has_image: false,
                image: slint::Image::default(),
                paragraph_id: "".into(),
                first: false,
                task_index: -1,
                checked: false,
                image_source: "".into(),
                table: false,
                cell0: "".into(),
                cell1: "".into(),
                cell2: "".into(),
                cell3: "".into(),
                cell4: "".into(),
                cell5: "".into(),
                columns: 0,
                header: false,
            });
        }
        for (offset, row) in rows[start..].iter_mut().enumerate() {
            row.paragraph_id = paragraph_id.clone().into();
            row.first = offset == 0;
        }
    }
    rows
}

fn card_rows(document: &CanvasDocument, repo: &NotesRepository) -> Vec<CardRow> {
    document
        .items
        .iter()
        .filter(|item| !item.is_paragraph())
        .map(|item| {
            let (kind, label): (&str, String) = match &item.kind {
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
            let image = match &item.kind {
                ItemKind::image(data) => load_image(repo, &data.file_name),
                ItemKind::graph(data) => Some(render::graph_image(data, 560, 132)),
                ItemKind::chart(data) => Some(render::chart_image(data, 560, 132)),
                ItemKind::drawing(data) => Some(render::ink_image(data, 560, 132)),
                _ => None,
            };
            CardRow {
                id: item.id.to_string().into(),
                kind: kind.into(),
                label: label.into(),
                has_image: image.is_some(),
                image: image.unwrap_or_default(),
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

fn read_prefs() -> serde_json::Value {
    let value: serde_json::Value = std::fs::read_to_string(prefs_path())
        .ok()
        .and_then(|text| serde_json::from_str(&text).ok())
        .unwrap_or_else(|| serde_json::json!({}));
    if value.is_object() {
        value
    } else {
        serde_json::json!({})
    }
}

fn write_prefs(value: &serde_json::Value) {
    let path = prefs_path();
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    if let Ok(text) = serde_json::to_string_pretty(value) {
        let _ = std::fs::write(path, text);
    }
}

fn load_prefs() -> (bool, bool) {
    let value = read_prefs();
    (
        value.get("dark").and_then(|v| v.as_bool()).unwrap_or(false),
        value
            .get("show_sidebar")
            .and_then(|v| v.as_bool())
            .unwrap_or(true),
    )
}

fn save_prefs(dark: bool, show_sidebar: bool) {
    let mut value = read_prefs();
    value["dark"] = serde_json::json!(dark);
    value["show_sidebar"] = serde_json::json!(show_sidebar);
    write_prefs(&value);
}

fn write_pref(key: &str, value: serde_json::Value) {
    let mut prefs = read_prefs();
    prefs[key] = value;
    write_prefs(&prefs);
}

fn load_session(vault: &Path) -> SessionState {
    read_prefs()
        .get("sessions")
        .and_then(|sessions| sessions.get(vault.display().to_string()))
        .and_then(|session| serde_json::from_value(session.clone()).ok())
        .unwrap_or_default()
}

fn save_session(vault: &Path, tabs: &[Uuid], active: Option<Uuid>) {
    let mut value = read_prefs();
    if !value
        .get("sessions")
        .is_some_and(|sessions| sessions.is_object())
    {
        value["sessions"] = serde_json::json!({});
    }
    let session = SessionState {
        tabs: tabs.to_vec(),
        active,
    };
    if let Ok(session) = serde_json::to_value(session) {
        value["sessions"][vault.display().to_string()] = session;
        write_prefs(&value);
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
    let tab_rows: Vec<TabRow> = state
        .tabs
        .iter()
        .filter_map(|id| {
            state.note_by_id(*id).map(|note| TabRow {
                id: id.to_string().into(),
                title: note_title(&note.document).into(),
                active: state.active == Some(*id),
            })
        })
        .collect();
    ui.set_tabs(ModelRc::new(VecModel::from(tab_rows)));
    ui.set_editing_paragraph(
        state
            .editing_paragraph
            .map(|id| id.to_string())
            .unwrap_or_default()
            .into(),
    );
    ui.set_editing_text(state.editing_text.clone().into());

    if let Some(note) = state.active_note() {
        ui.set_active_id(note.document.id.to_string().into());
        ui.set_active_title(note.document.title.clone().into());
        ui.set_active_folder(folder_label(&note.folder).into());
        ui.set_active_favorite(note.document.favorite());
        ui.set_active_pinned(note.document.pinned());
        ui.set_paragraphs(ModelRc::new(VecModel::from(paragraph_rows(&note.document))));
        ui.set_cards(ModelRc::new(VecModel::from(card_rows(
            &note.document,
            &state.repo,
        ))));
        ui.set_render_rows(ModelRc::new(VecModel::from(render_rows(
            &note.document,
            &state.repo,
        ))));
    } else {
        ui.set_active_id("".into());
        ui.set_active_title("".into());
        ui.set_active_folder("".into());
        ui.set_active_favorite(false);
        ui.set_active_pinned(false);
        ui.set_paragraphs(ModelRc::new(VecModel::from(Vec::<ParagraphRow>::new())));
        ui.set_cards(ModelRc::new(VecModel::from(Vec::<CardRow>::new())));
        ui.set_render_rows(ModelRc::new(VecModel::from(Vec::<RenderRow>::new())));
    }
    ui.set_preview_mode(state.preview);
}

fn refresh_chrome(ui: &AppWindow, state: &AppState) {
    ui.global::<Palette>().set_dark(state.dark);
    ui.set_dark(state.dark);
    ui.set_show_sidebar(state.show_sidebar);
    ui.set_status(state.status.clone().into());
    ui.set_save_state(
        if state.dirty.is_empty() {
            "Saved"
        } else {
            "Unsaved changes"
        }
        .into(),
    );
    ui.set_vault_path(state.vault_label().into());
    ui.set_zoom(state.zoom);
    refresh_settings(ui, state);
}

fn set_zoom(ui: &AppWindow, state: &mut AppState, zoom: f32) {
    state.zoom = zoom.clamp(0.5, 3.0);
    write_pref("zoom", serde_json::json!(state.zoom));
    ui.set_zoom(state.zoom);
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
    state.editing_paragraph = None;
    state.editing_text.clear();
    state.canvas_selected = None;
    state.undo_stack.clear();
    state.redo_stack.clear();
    state.active = Some(id);
    if !state.tabs.contains(&id) {
        state.tabs.push(id);
    }
    save_session(&state.repo.folder, &state.tabs, state.active);
    refresh_all(ui, state);
}

fn close_tab(ui: &AppWindow, state: &mut AppState, id: Uuid) {
    let Some(index) = state.tabs.iter().position(|tab| *tab == id) else {
        return;
    };
    state.tabs.remove(index);
    if state.active == Some(id) {
        state.active = state
            .tabs
            .get(index.saturating_sub(1))
            .copied()
            .or_else(|| state.tabs.first().copied())
            .or_else(|| state.notes.first().map(|note| note.document.id));
    }
    save_session(&state.repo.folder, &state.tabs, state.active);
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
            if !state.tabs.contains(&id) {
                state.tabs.push(id);
            }
            save_session(&state.repo.folder, &state.tabs, state.active);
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
            if !state.tabs.contains(&id) {
                state.tabs.push(id);
            }
            save_session(&state.repo.folder, &state.tabs, state.active);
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
    state.tabs.retain(|tab| *tab != id);
    if state.active == Some(id) {
        state.active = state
            .tabs
            .first()
            .copied()
            .or_else(|| state.notes.first().map(|note| note.document.id));
    }
    save_session(&state.repo.folder, &state.tabs, state.active);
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
        .sort_by_key(|note| std::cmp::Reverse(note.document.updated_at));
    let session = load_session(&state.repo.folder);
    state.tabs = session
        .tabs
        .into_iter()
        .filter(|id| state.notes.iter().any(|note| note.document.id == *id))
        .collect();
    state.active = session
        .active
        .filter(|id| state.notes.iter().any(|note| note.document.id == *id))
        .or_else(|| state.notes.first().map(|note| note.document.id));
    if let Some(active) = state.active {
        if !state.tabs.contains(&active) {
            state.tabs.push(active);
        }
    }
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
    state.signature = vault_signature(&state.repo.folder);
    state.last_scan = Instant::now();
    state.set_status("Vault changed");
    refresh_all(ui, state);
}

fn reload_notes(state: &mut AppState) {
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
        .sort_by_key(|note| std::cmp::Reverse(note.document.updated_at));
    state
        .tabs
        .retain(|id| state.notes.iter().any(|note| note.document.id == *id));
    let active_exists = state
        .active
        .is_some_and(|id| state.notes.iter().any(|note| note.document.id == id));
    if !active_exists {
        state.active = state
            .tabs
            .first()
            .copied()
            .or_else(|| state.notes.first().map(|note| note.document.id));
    }
    if let Some(active) = state.active {
        if !state.tabs.contains(&active) {
            state.tabs.push(active);
        }
    }
}

fn refresh_trash(ui: &AppWindow, state: &AppState) {
    let rows: Vec<TrashRow> = state
        .trash
        .iter()
        .map(|stored| TrashRow {
            url: stored.url.display().to_string().into(),
            title: note_title(&stored.document).into(),
            folder: folder_label(&stored.folder).into(),
        })
        .collect();
    ui.set_trash_rows(ModelRc::new(VecModel::from(rows)));
}

fn open_trash(ui: &AppWindow, state: &mut AppState) {
    state.trash = state.repo.trashed_documents();
    refresh_trash(ui, state);
    ui.set_show_trash(true);
}

fn restore_trash(ui: &AppWindow, state: &mut AppState, url: &str) {
    match state.repo.restore_trash(Path::new(url)) {
        Ok(_) => {
            state.set_status("Restored note");
            reload_notes(state);
        }
        Err(error) => state.set_status(format!("Restore failed: {error}")),
    }
    state.trash = state.repo.trashed_documents();
    refresh_trash(ui, state);
    refresh_all(ui, state);
}

fn delete_trash(ui: &AppWindow, state: &mut AppState, url: &str) {
    match state.repo.delete_permanently(Path::new(url)) {
        Ok(()) => state.set_status("Deleted permanently"),
        Err(error) => state.set_status(format!("Delete failed: {error}")),
    }
    state.trash = state.repo.trashed_documents();
    refresh_trash(ui, state);
    refresh_chrome(ui, state);
}

fn empty_trash(ui: &AppWindow, state: &mut AppState) {
    let documents = state.trash.clone();
    let mut failed = 0;
    for stored in documents {
        if state.repo.delete_permanently(&stored.url).is_err() {
            failed += 1;
        }
    }
    state.set_status(if failed == 0 {
        "Trash emptied"
    } else {
        "Some trashed notes could not be deleted"
    });
    state.trash = state.repo.trashed_documents();
    refresh_trash(ui, state);
    refresh_chrome(ui, state);
}

fn run_search(state: &mut AppState) {
    let documents: Vec<CanvasDocument> = state
        .notes
        .iter()
        .map(|note| note.document.clone())
        .collect();
    state.search_hits = search::search(&documents, &state.search_text);
}

fn refresh_search(ui: &AppWindow, state: &AppState) {
    let rows: Vec<SearchRow> = state
        .search_hits
        .iter()
        .map(|hit| SearchRow {
            id: hit.document_id.to_string().into(),
            title: hit.title.clone().into(),
            snippet: hit.snippet.clone().into(),
            field: hit.field.clone().into(),
        })
        .collect();
    ui.set_search_rows(ModelRc::new(VecModel::from(rows)));
    ui.set_search_info(format!("{} matches", state.search_hits.len()).into());
}

fn refresh_settings(ui: &AppWindow, state: &AppState) {
    ui.set_setting_autosave(state.autosave_ms.to_string().into());
    ui.set_setting_reading_aid(state.reading_aid);
    ui.set_setting_high_contrast(state.high_contrast);
    ui.set_setting_reduce_transparency(state.reduce_transparency);
}

fn page_size_from_label(label: &str) -> Option<CanvasPageSize> {
    match label {
        "A4" => Some(CanvasPageSize::A4),
        "US Letter" | "Letter" => Some(CanvasPageSize::Letter),
        "A3" => Some(CanvasPageSize::A3),
        "Infinite" => Some(CanvasPageSize::Infinite),
        _ => None,
    }
}

fn set_page_size(ui: &AppWindow, state: &mut AppState, label: &str) {
    let Some(size) = page_size_from_label(label) else {
        return;
    };
    let Some(active) = state.active else { return };
    if let Some(note) = state.note_by_id_mut(active) {
        note.document.page_size = Some(size);
    }
    state.mark_dirty(active);
    refresh_settings(ui, state);
    refresh_properties(ui, state);
    refresh_editor(ui, state);
}

fn refresh_properties(ui: &AppWindow, state: &AppState) {
    if let Some(note) = state.active_note() {
        let rows: Vec<PropertyRow> = note
            .document
            .frontmatter
            .as_ref()
            .map(|frontmatter| {
                frontmatter
                    .iter()
                    .map(|(key, value)| PropertyRow {
                        key: key.clone().into(),
                        value: value.clone().into(),
                    })
                    .collect()
            })
            .unwrap_or_default();
        ui.set_property_rows(ModelRc::new(VecModel::from(rows)));
        ui.set_property_page_size(note.document.resolved_page_size().display_name().into());
    } else {
        ui.set_property_rows(ModelRc::new(VecModel::from(Vec::<PropertyRow>::new())));
        ui.set_property_page_size("A4".into());
    }
}

fn open_properties(ui: &AppWindow, state: &mut AppState) {
    state.property_new_key.clear();
    state.property_new_value.clear();
    ui.set_property_new_key("".into());
    ui.set_property_new_value("".into());
    refresh_properties(ui, state);
    ui.set_show_properties(true);
}

fn property_edited(state: &mut AppState, key: &str, value: &str) {
    let Some(active) = state.active else { return };
    if let Some(note) = state.note_by_id_mut(active) {
        let frontmatter = note
            .document
            .frontmatter
            .get_or_insert_with(Default::default);
        frontmatter.insert(key.to_string(), value.to_string());
    }
    state.mark_dirty(active);
}

fn property_removed(ui: &AppWindow, state: &mut AppState, key: &str) {
    let Some(active) = state.active else { return };
    if let Some(note) = state.note_by_id_mut(active) {
        let empty = if let Some(frontmatter) = note.document.frontmatter.as_mut() {
            frontmatter.remove(key);
            frontmatter.is_empty()
        } else {
            false
        };
        if empty {
            note.document.frontmatter = None;
        }
    }
    state.mark_dirty(active);
    refresh_properties(ui, state);
}

fn add_property(ui: &AppWindow, state: &mut AppState) {
    let key = state.property_new_key.trim().to_string();
    if key.is_empty() {
        return;
    }
    let value = state.property_new_value.clone();
    property_edited(state, &key, &value);
    state.property_new_key.clear();
    state.property_new_value.clear();
    ui.set_property_new_key("".into());
    ui.set_property_new_value("".into());
    refresh_properties(ui, state);
}

fn refresh_templates(ui: &AppWindow, state: &AppState) {
    let rows: Vec<TemplateRow> = state
        .templates
        .iter()
        .map(|(name, _)| TemplateRow {
            name: name.clone().into(),
        })
        .collect();
    ui.set_template_rows(ModelRc::new(VecModel::from(rows)));
    ui.set_template_name(state.template_name.clone().into());
}

fn open_templates(ui: &AppWindow, state: &mut AppState) {
    state.templates = state.repo.templates();
    refresh_templates(ui, state);
    ui.set_show_templates(true);
}

fn open_template(ui: &AppWindow, state: &mut AppState, name: &str) {
    let Some((_, template)) = state
        .templates
        .iter()
        .find(|(template_name, _)| template_name == name)
        .cloned()
    else {
        return;
    };
    let mut document = template;
    document.id = inkdown_core::models::new_id();
    document.title = name.to_string();
    document.created_at = chrono::Utc::now();
    document.updated_at = document.created_at;
    match state.repo.save(&document, None, "") {
        Ok(url) => {
            let id = document.id;
            state.notes.push(LoadedNote {
                document,
                url,
                folder: String::new(),
            });
            state.active = Some(id);
            if !state.tabs.contains(&id) {
                state.tabs.push(id);
            }
            save_session(&state.repo.folder, &state.tabs, state.active);
            state.set_status("Note created from template");
            ui.set_show_templates(false);
            refresh_all(ui, state);
        }
        Err(error) => {
            state.set_status(format!("Template failed: {error}"));
            refresh_chrome(ui, state);
        }
    }
}

fn delete_template(ui: &AppWindow, state: &mut AppState, name: &str) {
    match state.repo.delete_template(name) {
        Ok(()) => state.set_status("Template deleted"),
        Err(error) => state.set_status(format!("Delete failed: {error}")),
    }
    state.templates = state.repo.templates();
    refresh_templates(ui, state);
    refresh_chrome(ui, state);
}

fn save_template(ui: &AppWindow, state: &mut AppState) {
    let name = state.template_name.trim().to_string();
    if name.is_empty() {
        state.set_status("Name the template first");
        refresh_chrome(ui, state);
        return;
    }
    let Some(active) = state.active else { return };
    let Some(note) = state.note_by_id(active) else {
        return;
    };
    match state.repo.save_template(&note.document, &name) {
        Ok(()) => state.set_status("Template saved"),
        Err(error) => state.set_status(format!("Template failed: {error}")),
    }
    state.templates = state.repo.templates();
    refresh_templates(ui, state);
    refresh_chrome(ui, state);
}

fn daily_note(ui: &AppWindow, state: &mut AppState) {
    let title = chrono::Utc::now().format("%Y-%m-%d").to_string();
    if let Some(note) = state.notes.iter().find(|note| note.document.title == title) {
        let id = note.document.id;
        open_note(ui, state, id);
        return;
    }
    let mut document = CanvasDocument::blank();
    document.title = title;
    match state.repo.save(&document, None, "") {
        Ok(url) => {
            let id = document.id;
            state.notes.push(LoadedNote {
                document,
                url,
                folder: String::new(),
            });
            state.active = Some(id);
            if !state.tabs.contains(&id) {
                state.tabs.push(id);
            }
            save_session(&state.repo.folder, &state.tabs, state.active);
            state.set_status("Daily note");
            refresh_all(ui, state);
        }
        Err(error) => {
            state.set_status(format!("Daily note failed: {error}"));
            refresh_chrome(ui, state);
        }
    }
}

fn open_note_graph(ui: &AppWindow, state: &AppState) {
    let documents: Vec<CanvasDocument> = state
        .notes
        .iter()
        .map(|note| note.document.clone())
        .collect();
    let mut graph = note_graph::build(&documents);
    note_graph::layout(&mut graph, 720.0, 420.0);
    let mut commands = String::new();
    for edge in &graph.edges {
        if let (Some(from), Some(to)) = (graph.nodes.get(edge.from), graph.nodes.get(edge.to)) {
            commands.push_str(&format!(
                "M {:.1} {:.1} L {:.1} {:.1} ",
                from.x, from.y, to.x, to.y
            ));
        }
    }
    let rows: Vec<GraphNodeRow> = graph
        .nodes
        .iter()
        .map(|node| GraphNodeRow {
            id: node.id.to_string().into(),
            title: node.title.clone().into(),
            x: node.x as f32,
            y: node.y as f32,
            degree: node.degree as i32,
        })
        .collect();
    ui.set_graph_edges(commands.into());
    ui.set_graph_info(format!("{} notes · {} links", graph.nodes.len(), graph.edges.len()).into());
    ui.set_graph_nodes(ModelRc::new(VecModel::from(rows)));
    ui.set_show_note_graph(true);
}

fn begin_edit_paragraph(ui: &AppWindow, state: &mut AppState, id: Uuid) {
    let Some(active) = state.active else { return };
    let markdown = state
        .note_by_id(active)
        .and_then(|note| note.document.item(id))
        .and_then(|item| item.paragraph_data())
        .map(|paragraph| paragraph.markdown.clone());
    let Some(markdown) = markdown else { return };
    state.editing_paragraph = Some(id);
    state.editing_text = markdown;
    ui.set_editing_paragraph(id.to_string().into());
    ui.set_editing_text(state.editing_text.clone().into());
}

fn editing_text_edited(state: &mut AppState, text: &str) {
    let Some(id) = state.editing_paragraph else {
        return;
    };
    let Some(active) = state.active else { return };
    if let Some(note) = state.note_by_id_mut(active) {
        if let Some(item) = note.document.item_mut(id) {
            if let Some(paragraph) = item.paragraph_data_mut() {
                paragraph.markdown = text.to_string();
            }
        }
    }
    state.editing_text = text.to_string();
    state.mark_dirty(active);
}

fn toggle_task(ui: &AppWindow, state: &mut AppState, id: Uuid, index: i32) {
    let Some(active) = state.active else { return };
    let mut changed = false;
    if let Some(note) = state.note_by_id_mut(active) {
        if let Some(item) = note.document.item_mut(id) {
            if let Some(paragraph) = item.paragraph_data_mut() {
                if let Some(updated) =
                    markdown::toggle_task(&paragraph.markdown, index.max(0) as usize)
                {
                    paragraph.markdown = updated;
                    changed = true;
                }
            }
        }
    }
    if changed {
        state.mark_dirty(active);
        refresh_editor(ui, state);
    }
}

fn finish_editing(ui: &AppWindow, state: &mut AppState) {
    state.editing_paragraph = None;
    state.editing_text.clear();
    refresh_editor(ui, state);
}

fn canvas_grid() -> String {
    let mut commands = String::new();
    let mut x = 0.0;
    while x <= CANVAS_WIDTH {
        commands.push_str(&format!("M {x} 0 L {x} {CANVAS_HEIGHT} "));
        x += 40.0;
    }
    let mut y = 0.0;
    while y <= CANVAS_HEIGHT {
        commands.push_str(&format!("M 0 {y} L {CANVAS_WIDTH} {y} "));
        y += 40.0;
    }
    commands
}

fn canvas_scale(state: &AppState) -> f64 {
    let Some(note) = state.active_note() else {
        return 1.0;
    };
    let page = note.document.resolved_page_size();
    let page_width = page.width().max(1.0);
    let content_height = note
        .document
        .items
        .iter()
        .filter(|item| item.is_floating())
        .map(|item| item.max_y())
        .fold(0.0_f64, f64::max)
        .max(1.0);
    (CANVAS_WIDTH / page_width)
        .min(CANVAS_HEIGHT / content_height)
        .clamp(0.2, 1.0)
}

fn canvas_label(item: &CanvasItem) -> String {
    match &item.kind {
        ItemKind::chart(data) => {
            if data.title.trim().is_empty() {
                format!("{:?}", data.kind)
            } else {
                data.title.clone()
            }
        }
        ItemKind::graph(data) => {
            if data.title.trim().is_empty() {
                "Graph".into()
            } else {
                data.title.clone()
            }
        }
        ItemKind::image(data) => {
            if data.alt_text.trim().is_empty() {
                data.file_name.clone()
            } else {
                data.alt_text.clone()
            }
        }
        ItemKind::drawing(data) => format!("{:?}", data.tool),
        ItemKind::textBox(data) => data.text.lines().next().unwrap_or("").to_string(),
        ItemKind::paragraph(data) => data.markdown.lines().next().unwrap_or("").to_string(),
    }
}

fn canvas_image(item: &CanvasItem, scale: f64, repo: &NotesRepository) -> Option<slint::Image> {
    let width = ((item.width * scale) as u32).clamp(40, 320);
    let height = ((item.height * scale) as u32).clamp(30, 200);
    match &item.kind {
        ItemKind::image(data) => load_image(repo, &data.file_name),
        ItemKind::graph(data) => Some(render::graph_image(data, width, height)),
        ItemKind::chart(data) => Some(render::chart_image(data, width, height)),
        ItemKind::drawing(data) => Some(render::ink_image(data, width, height)),
        _ => None,
    }
}

fn refresh_canvas(ui: &AppWindow, state: &AppState) {
    let Some(note) = state.active_note() else {
        return;
    };
    let scale = canvas_scale(state);
    let mut items: Vec<&CanvasItem> = note
        .document
        .items
        .iter()
        .filter(|item| item.is_floating())
        .collect();
    items.sort_by_key(|item| item.layer.unwrap_or(0));
    let rows: Vec<CanvasItemRow> = items
        .into_iter()
        .map(|item| {
            let image = canvas_image(item, scale, &state.repo);
            CanvasItemRow {
                id: item.id.to_string().into(),
                kind: item.kind_name().into(),
                label: canvas_label(item).into(),
                x: (item.x * scale) as f32,
                y: (item.y * scale) as f32,
                width: (item.width * scale).max(16.0) as f32,
                height: (item.height * scale).max(12.0) as f32,
                selected: state.canvas_selected == Some(item.id),
                locked: item.is_locked(),
                has_image: image.is_some(),
                image: image.unwrap_or_default(),
            }
        })
        .collect();
    ui.set_canvas_items(ModelRc::new(VecModel::from(rows)));
    ui.set_canvas_selected(
        state
            .canvas_selected
            .map(|id| id.to_string())
            .unwrap_or_default()
            .into(),
    );
    let info = state
        .canvas_selected
        .and_then(|id| note.document.item(id))
        .map(|item| {
            format!(
                "{} at ({:.0}, {:.0}) {:.0} x {:.0}",
                item.kind_name(),
                item.x,
                item.y,
                item.width,
                item.height
            )
        })
        .unwrap_or_else(|| "No selection".into());
    ui.set_canvas_info(info.into());
    ui.set_canvas_can_undo(!state.undo_stack.is_empty());
    ui.set_canvas_can_redo(!state.redo_stack.is_empty());
    ui.set_canvas_grid(canvas_grid().into());
    let (label, value) = state
        .canvas_selected
        .and_then(|id| note.document.item(id))
        .map(|item| match &item.kind {
            ItemKind::chart(data) => ("Chart title", data.title.clone()),
            ItemKind::graph(data) => ("Graph title", data.title.clone()),
            ItemKind::textBox(data) => ("Text", data.text.clone()),
            ItemKind::drawing(data) => ("Ink colour", data.color_hex.clone()),
            ItemKind::image(data) => ("Alt text", data.alt_text.clone()),
            ItemKind::paragraph(data) => ("Markdown", data.markdown.clone()),
        })
        .unwrap_or_else(|| ("Property", String::new()));
    ui.set_canvas_property_label(label.into());
    ui.set_canvas_property_value(value.into());
}

fn canvas_property_edited(ui: &AppWindow, state: &mut AppState, value: &str) {
    let Some(id) = state.canvas_selected else {
        return;
    };
    let Some(active) = state.active else { return };
    if let Some(note) = state.note_by_id_mut(active) {
        if let Some(item) = note.document.item_mut(id) {
            match &mut item.kind {
                ItemKind::chart(data) => data.title = value.to_string(),
                ItemKind::graph(data) => data.title = value.to_string(),
                ItemKind::textBox(data) => data.text = value.to_string(),
                ItemKind::drawing(data) => data.color_hex = value.to_string(),
                ItemKind::image(data) => data.alt_text = value.to_string(),
                ItemKind::paragraph(data) => data.markdown = value.to_string(),
            }
        }
    }
    state.mark_dirty(active);
    refresh_canvas(ui, state);
    refresh_editor(ui, state);
}

fn open_canvas(ui: &AppWindow, state: &mut AppState) {
    state.canvas_selected = None;
    refresh_canvas(ui, state);
    ui.set_show_canvas(true);
}

fn push_undo(state: &mut AppState) {
    let Some(active) = state.active else { return };
    let Some(note) = state.note_by_id(active) else {
        return;
    };
    if state.undo_stack.last() == Some(&note.document) {
        return;
    }
    state.undo_stack.push(note.document.clone());
    if state.undo_stack.len() > 50 {
        state.undo_stack.remove(0);
    }
    state.redo_stack.clear();
}

fn select_canvas_item(ui: &AppWindow, state: &mut AppState, id: Uuid) {
    state.canvas_selected = Some(id);
    refresh_canvas(ui, state);
}

fn begin_canvas_drag(ui: &AppWindow, state: &mut AppState, id: Uuid) {
    push_undo(state);
    state.canvas_selected = Some(id);
    refresh_canvas(ui, state);
}

fn snap(value: f64) -> f64 {
    (value / CANVAS_GRID).round() * CANVAS_GRID
}

fn drag_canvas_item(ui: &AppWindow, state: &mut AppState, id: Uuid, dx: f32, dy: f32) {
    let scale = canvas_scale(state);
    let Some(active) = state.active else { return };
    let mut changed = false;
    if let Some(note) = state.note_by_id_mut(active) {
        if let Some(item) = note.document.item_mut(id) {
            if !item.is_locked() {
                let x = snap(item.x + dx as f64 / scale);
                let y = snap(item.y + dy as f64 / scale);
                if x != item.x || y != item.y {
                    item.x = x;
                    item.y = y;
                    changed = true;
                }
            }
        }
    }
    if changed {
        state.mark_dirty(active);
        refresh_canvas(ui, state);
    }
}

fn resize_canvas_item(ui: &AppWindow, state: &mut AppState, id: Uuid, dx: f32, dy: f32) {
    let scale = canvas_scale(state);
    let Some(active) = state.active else { return };
    let mut changed = false;
    if let Some(note) = state.note_by_id_mut(active) {
        if let Some(item) = note.document.item_mut(id) {
            if !item.is_locked() {
                let width = snap((item.width + dx as f64 / scale).max(40.0));
                let height = snap((item.height + dy as f64 / scale).max(30.0));
                if width != item.width || height != item.height {
                    item.width = width;
                    item.height = height;
                    changed = true;
                }
            }
        }
    }
    if changed {
        state.mark_dirty(active);
        refresh_canvas(ui, state);
    }
}

fn delete_canvas_item(ui: &AppWindow, state: &mut AppState) {
    let Some(id) = state.canvas_selected else {
        return;
    };
    push_undo(state);
    let Some(active) = state.active else { return };
    if let Some(note) = state.note_by_id_mut(active) {
        note.document.items.retain(|item| item.id != id);
    }
    state.canvas_selected = None;
    state.mark_dirty(active);
    refresh_all(ui, state);
    refresh_canvas(ui, state);
}

fn duplicate_canvas_item(ui: &AppWindow, state: &mut AppState) {
    let Some(id) = state.canvas_selected else {
        return;
    };
    push_undo(state);
    let Some(active) = state.active else { return };
    let mut copy_id = None;
    if let Some(note) = state.note_by_id_mut(active) {
        if let Some(item) = note.document.item(id).cloned() {
            let mut copy = item;
            copy.id = inkdown_core::models::new_id();
            copy.x += 16.0;
            copy.y += 16.0;
            copy_id = Some(copy.id);
            note.document.items.push(copy);
        }
    }
    state.canvas_selected = copy_id;
    state.mark_dirty(active);
    refresh_all(ui, state);
    refresh_canvas(ui, state);
}

fn toggle_canvas_lock(ui: &AppWindow, state: &mut AppState) {
    let Some(id) = state.canvas_selected else {
        return;
    };
    push_undo(state);
    let Some(active) = state.active else { return };
    if let Some(note) = state.note_by_id_mut(active) {
        if let Some(item) = note.document.item_mut(id) {
            item.locked = if item.is_locked() { None } else { Some(true) };
        }
    }
    state.mark_dirty(active);
    refresh_all(ui, state);
    refresh_canvas(ui, state);
}

fn canvas_layer(ui: &AppWindow, state: &mut AppState, delta: i32) {
    let Some(id) = state.canvas_selected else {
        return;
    };
    push_undo(state);
    let Some(active) = state.active else { return };
    if let Some(note) = state.note_by_id_mut(active) {
        if let Some(item) = note.document.item_mut(id) {
            item.layer = Some(item.layer.unwrap_or(0) + delta);
        }
    }
    state.mark_dirty(active);
    refresh_canvas(ui, state);
}

fn canvas_undo(ui: &AppWindow, state: &mut AppState) {
    let Some(previous) = state.undo_stack.pop() else {
        return;
    };
    let Some(active) = state.active else { return };
    if let Some(note) = state.note_by_id(active) {
        state.redo_stack.push(note.document.clone());
    }
    if let Some(note) = state.note_by_id_mut(active) {
        note.document = previous;
    }
    state.canvas_selected = None;
    state.mark_dirty(active);
    refresh_all(ui, state);
    refresh_canvas(ui, state);
}

fn canvas_redo(ui: &AppWindow, state: &mut AppState) {
    let Some(next) = state.redo_stack.pop() else {
        return;
    };
    let Some(active) = state.active else { return };
    if let Some(note) = state.note_by_id(active) {
        state.undo_stack.push(note.document.clone());
    }
    if let Some(note) = state.note_by_id_mut(active) {
        note.document = next;
    }
    state.canvas_selected = None;
    state.mark_dirty(active);
    refresh_all(ui, state);
    refresh_canvas(ui, state);
}

fn add_canvas_image(ui: &AppWindow, state: &mut AppState, path: &Path) {
    let Some(active) = state.active else { return };
    match state.repo.import_image(path) {
        Ok(data) => {
            push_undo(state);
            let y = state
                .note_by_id(active)
                .map(|note| note.document.max_content_y() + 16.0)
                .unwrap_or(96.0);
            let item = CanvasItem::image(
                data,
                inkdown_core::models::PageMetrics::MARGIN,
                y,
                320.0,
                220.0,
            );
            let id = item.id;
            if let Some(note) = state.note_by_id_mut(active) {
                note.document.items.push(item);
            }
            state.canvas_selected = Some(id);
            state.mark_dirty(active);
            refresh_all(ui, state);
            refresh_canvas(ui, state);
        }
        Err(error) => {
            state.set_status(format!("Image import failed: {error}"));
            refresh_chrome(ui, state);
        }
    }
}

fn replace_canvas_image(ui: &AppWindow, state: &mut AppState, id: Uuid, path: &Path) {
    match state.repo.import_image(path) {
        Ok(data) => {
            push_undo(state);
            let Some(active) = state.active else { return };
            if let Some(note) = state.note_by_id_mut(active) {
                if let Some(item) = note.document.item_mut(id) {
                    if matches!(item.kind, ItemKind::image(_)) {
                        item.kind = ItemKind::image(data);
                    }
                }
            }
            state.mark_dirty(active);
            refresh_all(ui, state);
            refresh_canvas(ui, state);
        }
        Err(error) => {
            state.set_status(format!("Image import failed: {error}"));
            refresh_chrome(ui, state);
        }
    }
}

fn to_slint_image(image: &image::DynamicImage) -> slint::Image {
    let rgba = image.to_rgba8();
    let (width, height) = rgba.dimensions();
    let buffer = slint::SharedPixelBuffer::<slint::Rgba8Pixel>::clone_from_slice(
        rgba.as_raw(),
        width,
        height,
    );
    slint::Image::from_rgba8(buffer)
}

fn open_markup(
    ui: &AppWindow,
    state: &mut AppState,
    target: MarkupTarget,
    path: &Path,
    title: &str,
) {
    let Ok(image) = image::open(path) else {
        state.set_status("Could not open that image");
        refresh_chrome(ui, state);
        return;
    };
    ui.set_markup_image(to_slint_image(&image));
    ui.set_markup_title(title.into());
    state.markup = Some(MarkupState {
        target,
        original: image.clone(),
        current: image,
    });
    ui.set_show_markup(true);
}

fn open_markup_paragraph(ui: &AppWindow, state: &mut AppState, paragraph: Uuid, source: &str) {
    let Some(path) = state.repo.resolve_image(source) else {
        state.set_status("Image not found in the vault");
        refresh_chrome(ui, state);
        return;
    };
    open_markup(
        ui,
        state,
        MarkupTarget::ParagraphImage {
            paragraph,
            source: source.to_string(),
        },
        &path,
        "Image markup",
    );
}

fn open_markup_canvas(ui: &AppWindow, state: &mut AppState) {
    let Some(id) = state.canvas_selected else {
        state.set_status("Select an image first");
        refresh_chrome(ui, state);
        return;
    };
    let file_name = {
        let Some(note) = state.active_note() else {
            return;
        };
        let Some(item) = note.document.item(id) else {
            return;
        };
        let Some(data) = item.image_data() else {
            state.set_status("Select an image first");
            refresh_chrome(ui, state);
            return;
        };
        data.file_name.clone()
    };
    let Some(path) = state.repo.resolve_image(&file_name) else {
        state.set_status("Image not found in the vault");
        refresh_chrome(ui, state);
        return;
    };
    open_markup(
        ui,
        state,
        MarkupTarget::CanvasImage(id),
        &path,
        "Image markup",
    );
}

fn adjust_pixels(
    image: &image::DynamicImage,
    brightness: i32,
    contrast: f32,
) -> image::DynamicImage {
    let mut rgba = image.to_rgba8();
    for pixel in rgba.pixels_mut() {
        for channel in 0..3 {
            let value = pixel[channel] as f32;
            let adjusted = (value - 128.0) * contrast + 128.0 + brightness as f32;
            pixel[channel] = adjusted.clamp(0.0, 255.0) as u8;
        }
    }
    image::DynamicImage::ImageRgba8(rgba)
}

fn apply_markup(ui: &AppWindow, state: &mut AppState, op: MarkupOp) {
    let Some(markup) = state.markup.as_mut() else {
        return;
    };
    markup.current = match op {
        MarkupOp::RotateLeft => markup.current.rotate270(),
        MarkupOp::RotateRight => markup.current.rotate90(),
        MarkupOp::FlipHorizontal => markup.current.fliph(),
        MarkupOp::FlipVertical => markup.current.flipv(),
        MarkupOp::Brighter => adjust_pixels(&markup.current, 18, 1.0),
        MarkupOp::Darker => adjust_pixels(&markup.current, -18, 1.0),
        MarkupOp::MoreContrast => adjust_pixels(&markup.current, 0, 1.12),
        MarkupOp::LessContrast => adjust_pixels(&markup.current, 0, 0.88),
    };
    ui.set_markup_image(to_slint_image(&markup.current));
}

fn markup_crop(
    ui: &AppWindow,
    state: &mut AppState,
    left: &str,
    top: &str,
    right: &str,
    bottom: &str,
) {
    let Some(markup) = state.markup.as_mut() else {
        return;
    };
    let left = left.parse::<u32>().unwrap_or(0);
    let top = top.parse::<u32>().unwrap_or(0);
    let right = right.parse::<u32>().unwrap_or(0);
    let bottom = bottom.parse::<u32>().unwrap_or(0);
    let width = markup.current.width();
    let height = markup.current.height();
    if left + right < width && top + bottom < height {
        markup.current =
            markup
                .current
                .crop_imm(left, top, width - left - right, height - top - bottom);
        ui.set_markup_image(to_slint_image(&markup.current));
    }
}

fn markup_reset(ui: &AppWindow, state: &mut AppState) {
    let Some(markup) = state.markup.as_mut() else {
        return;
    };
    markup.current = markup.original.clone();
    ui.set_markup_image(to_slint_image(&markup.current));
}

fn markup_cancel(ui: &AppWindow, state: &mut AppState) {
    state.markup = None;
    ui.set_show_markup(false);
}

fn markup_save(ui: &AppWindow, state: &mut AppState) {
    let Some(markup) = state.markup.take() else {
        return;
    };
    let Some(active) = state.active else { return };
    let mut bytes = Vec::new();
    let mut cursor = std::io::Cursor::new(&mut bytes);
    if markup
        .current
        .write_to(&mut cursor, image::ImageFormat::Png)
        .is_err()
    {
        state.set_status("Could not encode the image");
        refresh_chrome(ui, state);
        return;
    }
    let file_name = format!("markup-{}.png", Uuid::new_v4());
    match state.repo.save_image(&file_name, &bytes) {
        Ok(stored) => {
            match markup.target {
                MarkupTarget::CanvasImage(id) => {
                    if let Some(note) = state.note_by_id_mut(active) {
                        if let Some(item) = note.document.item_mut(id) {
                            let alt = item
                                .image_data()
                                .map(|data| data.alt_text.clone())
                                .unwrap_or_default();
                            item.kind = ItemKind::image(ImageData {
                                file_name: stored,
                                alt_text: alt,
                            });
                        }
                    }
                }
                MarkupTarget::ParagraphImage { paragraph, source } => {
                    if let Some(note) = state.note_by_id_mut(active) {
                        if let Some(item) = note.document.item_mut(paragraph) {
                            if let Some(data) = item.paragraph_data_mut() {
                                data.markdown = data.markdown.replace(&source, &stored);
                            }
                        }
                    }
                }
            }
            state.mark_dirty(active);
            state.set_status("Image saved");
            ui.set_show_markup(false);
            refresh_all(ui, state);
            refresh_canvas(ui, state);
        }
        Err(error) => {
            state.set_status(format!("Image save failed: {error}"));
            refresh_chrome(ui, state);
        }
    }
}

fn eval_at(expr: &CompiledExpr, x: f64) -> f64 {
    let mut variables = BTreeMap::new();
    variables.insert("x".to_string(), x);
    expr.eval(&variables)
}

fn parse_math(state: &AppState) -> Result<CompiledExpr, String> {
    CompiledExpr::parse(&state.math_expression).map_err(|error| format!("Parse error: {error}"))
}

fn math_number(value: f64) -> String {
    if value.is_finite() {
        let rounded = (value * 10_000.0).round() / 10_000.0;
        inkdown_core::math::format_number(rounded)
    } else {
        "not a finite number".into()
    }
}

fn math_evaluate(ui: &AppWindow, state: &mut AppState) {
    let result = match parse_math(state) {
        Ok(expr) => {
            let x = state.math_x.parse::<f64>().unwrap_or(0.0);
            format!("f({x}) = {}", math_number(eval_at(&expr, x)))
        }
        Err(error) => error,
    };
    state.math_result = result;
    ui.set_math_operation("evaluate".into());
    ui.set_math_result(state.math_result.clone().into());
}

fn derivative_at(expr: &CompiledExpr, x: f64) -> f64 {
    let h = 1e-5 * x.abs().max(1.0);
    (eval_at(expr, x + h) - eval_at(expr, x - h)) / (2.0 * h)
}

fn simpson(expr: &CompiledExpr, a: f64, b: f64) -> f64 {
    let steps = 512;
    let h = (b - a) / steps as f64;
    let mut sum = eval_at(expr, a) + eval_at(expr, b);
    for index in 1..steps {
        let x = a + index as f64 * h;
        sum += if index % 2 == 0 { 2.0 } else { 4.0 } * eval_at(expr, x);
    }
    sum * h / 3.0
}

fn find_roots(expr: &CompiledExpr, a: f64, b: f64) -> Vec<f64> {
    let samples = 512;
    let mut roots = Vec::new();
    let mut previous_x = a;
    let mut previous_y = eval_at(expr, a);
    for index in 1..=samples {
        let x = a + (b - a) * index as f64 / samples as f64;
        let y = eval_at(expr, x);
        if previous_y.is_finite() && y.is_finite() && previous_y * y <= 0.0 {
            let mut low = previous_x;
            let mut high = x;
            let mut low_value = previous_y;
            for _ in 0..60 {
                let middle = (low + high) / 2.0;
                let middle_value = eval_at(expr, middle);
                if low_value * middle_value <= 0.0 {
                    high = middle;
                } else {
                    low = middle;
                    low_value = middle_value;
                }
            }
            let root = (low + high) / 2.0;
            if roots
                .last()
                .map_or(true, |last: &f64| (root - last).abs() > 1e-6)
            {
                roots.push(root);
            }
        }
        previous_x = x;
        previous_y = y;
    }
    roots
}

fn math_derivative(ui: &AppWindow, state: &mut AppState) {
    let result = match parse_math(state) {
        Ok(expr) => {
            let x = state.math_x.parse::<f64>().unwrap_or(0.0);
            format!("f'({x}) = {}", math_number(derivative_at(&expr, x)))
        }
        Err(error) => error,
    };
    state.math_result = result;
    ui.set_math_operation("derivative".into());
    ui.set_math_result(state.math_result.clone().into());
}

fn math_integral(ui: &AppWindow, state: &mut AppState) {
    let result = match parse_math(state) {
        Ok(expr) => {
            let a = state.math_a.parse::<f64>().unwrap_or(0.0);
            let b = state.math_b.parse::<f64>().unwrap_or(1.0);
            if b <= a {
                "b must be greater than a".into()
            } else {
                format!(
                    "integral from {a} to {b} = {}",
                    math_number(simpson(&expr, a, b))
                )
            }
        }
        Err(error) => error,
    };
    state.math_result = result;
    ui.set_math_operation("integral".into());
    ui.set_math_result(state.math_result.clone().into());
}

fn math_roots(ui: &AppWindow, state: &mut AppState) {
    let result = match parse_math(state) {
        Ok(expr) => {
            let a = state.math_a.parse::<f64>().unwrap_or(-10.0);
            let b = state.math_b.parse::<f64>().unwrap_or(10.0);
            if b <= a {
                "b must be greater than a".into()
            } else {
                let roots = find_roots(&expr, a, b);
                if roots.is_empty() {
                    format!("No roots found in [{a}, {b}]")
                } else {
                    format!(
                        "Roots in [{a}, {b}]: {}",
                        roots
                            .iter()
                            .map(|root| math_number(*root))
                            .collect::<Vec<_>>()
                            .join(", ")
                    )
                }
            }
        }
        Err(error) => error,
    };
    state.math_result = result;
    ui.set_math_result(state.math_result.clone().into());
}

fn browser_accepts(path: &Path, mode: &str) -> bool {
    let extension = path
        .extension()
        .and_then(|extension| extension.to_str())
        .unwrap_or("")
        .to_lowercase();
    match mode {
        "import" => matches!(extension.as_str(), "md" | "markdown" | "txt"),
        "image-add" | "image-replace" => matches!(
            extension.as_str(),
            "png" | "jpg" | "jpeg" | "gif" | "webp" | "bmp" | "tiff"
        ),
        _ => false,
    }
}

fn refresh_browser(ui: &AppWindow, state: &mut AppState) {
    let mut entries = Vec::new();
    if let Ok(read) = std::fs::read_dir(&state.browser_dir) {
        for entry in read.flatten() {
            let path = entry.path();
            let name = entry.file_name().to_string_lossy().to_string();
            if name.starts_with('.') {
                continue;
            }
            let is_dir = path.is_dir();
            if !is_dir && !browser_accepts(&path, &state.browser_mode) {
                continue;
            }
            entries.push((name, path, is_dir));
        }
    }
    entries.sort_by(|left, right| {
        right
            .2
            .cmp(&left.2)
            .then_with(|| left.0.to_lowercase().cmp(&right.0.to_lowercase()))
    });
    let rows: Vec<BrowserEntryRow> = entries
        .iter()
        .map(|(name, path, is_dir)| BrowserEntryRow {
            name: name.clone().into(),
            path: path.display().to_string().into(),
            is_dir: *is_dir,
        })
        .collect();
    state.browser_entries = entries;
    ui.set_browser_entries(ModelRc::new(VecModel::from(rows)));
    ui.set_browser_dir(state.browser_dir.display().to_string().into());
    ui.set_browser_selected(
        state
            .browser_selected
            .as_ref()
            .map(|path| path.display().to_string())
            .unwrap_or_default()
            .into(),
    );
}

fn open_browser(
    ui: &AppWindow,
    state: &mut AppState,
    mode: &str,
    start: PathBuf,
    title: &str,
    folder_mode: bool,
) {
    state.browser_mode = mode.into();
    state.browser_dir = start;
    state.browser_selected = None;
    ui.set_browser_folder_mode(folder_mode);
    ui.set_browser_title(title.into());
    refresh_browser(ui, state);
    ui.set_show_browser(true);
}

fn browser_select(ui: &AppWindow, state: &mut AppState, path: &str) {
    state.browser_selected = Some(PathBuf::from(path));
    ui.set_browser_selected(path.into());
}

fn browser_open_selected(ui: &AppWindow, state: &mut AppState) {
    let Some(path) = state.browser_selected.clone() else {
        return;
    };
    browser_open(ui, state, &path.display().to_string());
}

fn browser_open(ui: &AppWindow, state: &mut AppState, path: &str) {
    let path = PathBuf::from(path);
    if path.is_dir() {
        state.browser_dir = path;
        state.browser_selected = None;
        refresh_browser(ui, state);
        return;
    }
    ui.set_show_browser(false);
    match state.browser_mode.as_str() {
        "import" => import_markdown(ui, state, &path),
        "image-add" => add_canvas_image(ui, state, &path),
        "image-replace" => {
            if let Some(id) = state.pending_image_target.take() {
                replace_canvas_image(ui, state, id, &path);
            }
        }
        _ => {}
    }
}

fn browser_up(ui: &AppWindow, state: &mut AppState) {
    if let Some(parent) = state.browser_dir.parent() {
        state.browser_dir = parent.to_path_buf();
        refresh_browser(ui, state);
    }
}

fn browser_use_folder(ui: &AppWindow, state: &mut AppState) {
    let folder = state.browser_dir.clone();
    ui.set_show_browser(false);
    change_vault(ui, state, folder);
}

fn browser_type_path(ui: &AppWindow, state: &mut AppState) {
    ui.set_show_browser(false);
    ui.set_path_mode(state.browser_mode.clone().into());
    ui.set_path_prompt_title("Type a path".into());
    ui.set_path_value(state.browser_dir.display().to_string().into());
    ui.set_show_path_prompt(true);
}

fn split_cells(text: &str) -> Vec<String> {
    text.split('|')
        .map(|cell| cell.trim().to_string())
        .collect()
}

fn resize_cells(mut cells: Vec<String>, columns: usize) -> Vec<String> {
    cells.truncate(columns);
    while cells.len() < columns {
        cells.push(String::new());
    }
    cells
}

fn refresh_table(ui: &AppWindow, state: &AppState) {
    let Some(draft) = state.table_draft.as_ref() else {
        return;
    };
    let columns = draft.headers.len() as i32;
    let make_row = |index: i32, header: bool, cells: &[String]| TableRowRow {
        index,
        header,
        cell0: cells.first().cloned().unwrap_or_default().into(),
        cell1: cells.get(1).cloned().unwrap_or_default().into(),
        cell2: cells.get(2).cloned().unwrap_or_default().into(),
        cell3: cells.get(3).cloned().unwrap_or_default().into(),
        cell4: cells.get(4).cloned().unwrap_or_default().into(),
        cell5: cells.get(5).cloned().unwrap_or_default().into(),
        columns,
    };
    let mut rows = vec![make_row(-1, true, &draft.headers)];
    for (index, row) in draft.rows.iter().enumerate() {
        rows.push(make_row(index as i32, false, row));
    }
    ui.set_table_rows(ModelRc::new(VecModel::from(rows)));
    ui.set_table_header(draft.headers.join(" | ").into());
    ui.set_table_info(format!("{} columns, {} rows", draft.headers.len(), draft.rows.len()).into());
}

fn open_table_editor(ui: &AppWindow, state: &mut AppState, paragraph: Uuid) {
    let Some(active) = state.active else { return };
    let draft = {
        let Some(note) = state.note_by_id(active) else {
            return;
        };
        let Some(item) = note.document.item(paragraph) else {
            return;
        };
        let Some(data) = item.paragraph_data() else {
            return;
        };
        markdown::parse(&data.markdown)
            .into_iter()
            .find_map(|block| match block {
                Block::Table {
                    headers,
                    alignments,
                    rows,
                    raw,
                } => Some(TableDraft {
                    paragraph,
                    raw,
                    headers,
                    rows,
                    alignments,
                }),
                _ => None,
            })
    };
    let Some(draft) = draft else { return };
    state.table_draft = Some(draft);
    refresh_table(ui, state);
    ui.set_show_table_editor(true);
}

fn table_header_edited(ui: &AppWindow, state: &mut AppState, text: &str) {
    let Some(draft) = state.table_draft.as_mut() else {
        return;
    };
    draft.headers = split_cells(text);
    while draft.alignments.len() < draft.headers.len() {
        draft.alignments.push(Alignment::Left);
    }
    draft.alignments.truncate(draft.headers.len());
    let columns = draft.headers.len();
    for row in &mut draft.rows {
        *row = resize_cells(row.clone(), columns);
    }
    refresh_table(ui, state);
}

fn table_row_edited(ui: &AppWindow, state: &mut AppState, index: i32, text: &str) {
    let Some(draft) = state.table_draft.as_mut() else {
        return;
    };
    let columns = draft.headers.len();
    if let Some(row) = draft.rows.get_mut(index.max(0) as usize) {
        *row = resize_cells(split_cells(text), columns);
    }
    refresh_table(ui, state);
}

fn table_cell_edited(ui: &AppWindow, state: &mut AppState, index: i32, column: i32, text: &str) {
    let Some(draft) = state.table_draft.as_mut() else {
        return;
    };
    let column = column.max(0) as usize;
    if index < 0 {
        if let Some(cell) = draft.headers.get_mut(column) {
            *cell = text.to_string();
        }
    } else if let Some(row) = draft.rows.get_mut(index as usize) {
        if let Some(cell) = row.get_mut(column) {
            *cell = text.to_string();
        }
    }
    refresh_table(ui, state);
}

fn table_remove_row_at(ui: &AppWindow, state: &mut AppState, index: i32) {
    if index < 0 {
        return;
    }
    let Some(draft) = state.table_draft.as_mut() else {
        return;
    };
    if (index as usize) < draft.rows.len() {
        draft.rows.remove(index as usize);
    }
    refresh_table(ui, state);
}

fn table_add_row(ui: &AppWindow, state: &mut AppState) {
    let Some(draft) = state.table_draft.as_mut() else {
        return;
    };
    let columns = draft.headers.len();
    draft.rows.push(vec![String::new(); columns]);
    refresh_table(ui, state);
}

fn table_remove_row(ui: &AppWindow, state: &mut AppState) {
    let Some(draft) = state.table_draft.as_mut() else {
        return;
    };
    draft.rows.pop();
    refresh_table(ui, state);
}

fn table_add_column(ui: &AppWindow, state: &mut AppState) {
    let Some(draft) = state.table_draft.as_mut() else {
        return;
    };
    draft.headers.push(String::new());
    draft.alignments.push(Alignment::Left);
    for row in &mut draft.rows {
        row.push(String::new());
    }
    refresh_table(ui, state);
}

fn table_remove_column(ui: &AppWindow, state: &mut AppState) {
    let Some(draft) = state.table_draft.as_mut() else {
        return;
    };
    if draft.headers.len() <= 1 {
        return;
    }
    draft.headers.pop();
    draft.alignments.pop();
    for row in &mut draft.rows {
        row.pop();
    }
    refresh_table(ui, state);
}

fn table_markdown(headers: &[String], alignments: &[Alignment], rows: &[Vec<String>]) -> String {
    let mut table = String::new();
    table.push_str("| ");
    table.push_str(&headers.join(" | "));
    table.push_str(" |\n| ");
    table.push_str(
        &alignments
            .iter()
            .map(|alignment| match alignment {
                Alignment::Left => "---",
                Alignment::Center => ":---:",
                Alignment::Right => "---:",
            })
            .collect::<Vec<_>>()
            .join(" | "),
    );
    table.push_str(" |\n");
    for row in rows {
        table.push_str("| ");
        table.push_str(&row.join(" | "));
        table.push_str(" |\n");
    }
    table.trim_end().to_string()
}

fn table_save(ui: &AppWindow, state: &mut AppState) {
    let Some(draft) = state.table_draft.take() else {
        return;
    };
    let Some(active) = state.active else { return };
    let table = table_markdown(&draft.headers, &draft.alignments, &draft.rows);
    if let Some(note) = state.note_by_id_mut(active) {
        if let Some(item) = note.document.item_mut(draft.paragraph) {
            if let Some(data) = item.paragraph_data_mut() {
                data.markdown = data.markdown.replace(&draft.raw, &table);
            }
        }
    }
    state.mark_dirty(active);
    ui.set_show_table_editor(false);
    refresh_editor(ui, state);
}

fn number_list(values: &[f64]) -> String {
    values
        .iter()
        .map(|value| inkdown_core::math::format_number(*value))
        .collect::<Vec<_>>()
        .join(", ")
}

fn parse_number_list(text: &str) -> Vec<f64> {
    text.split(',')
        .filter_map(|part| part.trim().parse::<f64>().ok())
        .collect()
}

fn refresh_chart_editor(ui: &AppWindow, state: &AppState) {
    let Some((_, chart)) = state.chart_draft.as_ref() else {
        return;
    };
    ui.set_chart_title(chart.title.clone().into());
    let kinds: Vec<slint::SharedString> = ChartKind::ALL
        .iter()
        .map(|kind| kind.display_name().into())
        .collect();
    ui.set_chart_kinds(ModelRc::new(VecModel::from(kinds)));
    ui.set_chart_kind_index(
        ChartKind::ALL
            .iter()
            .position(|kind| *kind == chart.kind)
            .unwrap_or(0) as i32,
    );
    ui.set_chart_labels(chart.labels.join(", ").into());
    ui.set_chart_x_label(chart.x_axis_label.clone().unwrap_or_default().into());
    ui.set_chart_y_label(chart.y_axis_label.clone().unwrap_or_default().into());
    ui.set_chart_show_legend(chart.show_legend);
    ui.set_chart_log_x(chart.logarithmic_x.unwrap_or(false));
    ui.set_chart_log_y(chart.logarithmic_y.unwrap_or(false));
    let rows: Vec<ChartSeriesRow> = chart
        .series
        .iter()
        .enumerate()
        .map(|(index, series)| ChartSeriesRow {
            index: index as i32,
            name: series.name.clone().into(),
            values: number_list(&series.values).into(),
            color: series.color_hex.clone().into(),
        })
        .collect();
    ui.set_chart_series(ModelRc::new(VecModel::from(rows)));
}

fn open_canvas_editor(ui: &AppWindow, state: &mut AppState) {
    let Some(id) = state.canvas_selected else {
        return;
    };
    let kind = state
        .active_note()
        .and_then(|note| note.document.item(id))
        .map(|item| item.kind.clone());
    match kind {
        Some(ItemKind::chart(chart)) => {
            state.chart_draft = Some((id, chart));
            refresh_chart_editor(ui, state);
            ui.set_show_chart_editor(true);
        }
        Some(ItemKind::graph(graph)) => {
            state.graph_draft = Some((id, graph));
            refresh_graph_editor(ui, state);
            ui.set_show_graph_editor(true);
        }
        _ => {
            state.set_status("Select a chart or graph to edit");
            refresh_chrome(ui, state);
        }
    }
}

fn chart_save(ui: &AppWindow, state: &mut AppState) {
    let Some((id, chart)) = state.chart_draft.take() else {
        return;
    };
    let Some(active) = state.active else { return };
    if let Some(note) = state.note_by_id_mut(active) {
        if let Some(item) = note.document.item_mut(id) {
            item.kind = ItemKind::chart(chart);
        }
    }
    state.mark_dirty(active);
    ui.set_show_chart_editor(false);
    refresh_all(ui, state);
    refresh_canvas(ui, state);
}

fn chart_series_edited(state: &mut AppState, index: i32, name: &str, values: &str, color: &str) {
    let Some((_, chart)) = state.chart_draft.as_mut() else {
        return;
    };
    if let Some(series) = chart.series.get_mut(index.max(0) as usize) {
        series.name = name.to_string();
        series.values = parse_number_list(values);
        series.color_hex = color.to_string();
    }
}

fn chart_add_series(ui: &AppWindow, state: &mut AppState) {
    let Some((_, chart)) = state.chart_draft.as_mut() else {
        return;
    };
    let index = chart.series.len();
    chart.series.push(ChartSeries::new(
        format!("Series {}", index + 1),
        Vec::new(),
        ChartData::PALETTE[index % ChartData::PALETTE.len()],
    ));
    refresh_chart_editor(ui, state);
}

fn chart_remove_series(ui: &AppWindow, state: &mut AppState, index: i32) {
    let Some((_, chart)) = state.chart_draft.as_mut() else {
        return;
    };
    if (index.max(0) as usize) < chart.series.len() {
        chart.series.remove(index.max(0) as usize);
    }
    refresh_chart_editor(ui, state);
}

fn refresh_graph_editor(ui: &AppWindow, state: &AppState) {
    let Some((_, graph)) = state.graph_draft.as_ref() else {
        return;
    };
    ui.set_graph_title(graph.title.clone().into());
    ui.set_graph_x_min(inkdown_core::math::format_number(graph.viewport.x_min).into());
    ui.set_graph_x_max(inkdown_core::math::format_number(graph.viewport.x_max).into());
    ui.set_graph_y_min(inkdown_core::math::format_number(graph.viewport.y_min).into());
    ui.set_graph_y_max(inkdown_core::math::format_number(graph.viewport.y_max).into());
    let functions: Vec<GraphFunctionRow> = graph
        .functions
        .iter()
        .enumerate()
        .map(|(index, function)| GraphFunctionRow {
            index: index as i32,
            expression: function.expression.clone().into(),
            color: function.color_hex.clone().into(),
            visible: function.is_visible,
            derivative: function.shows_derivative,
        })
        .collect();
    ui.set_graph_functions(ModelRc::new(VecModel::from(functions)));
    let parameters: Vec<GraphParameterRow> = graph
        .parameters
        .iter()
        .enumerate()
        .map(|(index, parameter)| GraphParameterRow {
            index: index as i32,
            name: parameter.name.clone().into(),
            value: inkdown_core::math::format_number(parameter.value).into(),
        })
        .collect();
    ui.set_graph_parameters(ModelRc::new(VecModel::from(parameters)));
}

fn graph_save(ui: &AppWindow, state: &mut AppState) {
    let Some((id, graph)) = state.graph_draft.take() else {
        return;
    };
    let Some(active) = state.active else { return };
    if let Some(note) = state.note_by_id_mut(active) {
        if let Some(item) = note.document.item_mut(id) {
            item.kind = ItemKind::graph(graph);
        }
    }
    state.mark_dirty(active);
    ui.set_show_graph_editor(false);
    refresh_all(ui, state);
    refresh_canvas(ui, state);
}

fn graph_function_edited(
    state: &mut AppState,
    index: i32,
    expression: &str,
    color: &str,
    visible: bool,
    derivative: bool,
) {
    let Some((_, graph)) = state.graph_draft.as_mut() else {
        return;
    };
    if let Some(function) = graph.functions.get_mut(index.max(0) as usize) {
        function.expression = expression.to_string();
        function.color_hex = color.to_string();
        function.is_visible = visible;
        function.shows_derivative = derivative;
    }
}

fn graph_add_function(ui: &AppWindow, state: &mut AppState) {
    let Some((_, graph)) = state.graph_draft.as_mut() else {
        return;
    };
    graph.functions.push(GraphFunction::default());
    refresh_graph_editor(ui, state);
}

fn graph_remove_function(ui: &AppWindow, state: &mut AppState, index: i32) {
    let Some((_, graph)) = state.graph_draft.as_mut() else {
        return;
    };
    if graph.functions.len() > 1 && (index.max(0) as usize) < graph.functions.len() {
        graph.functions.remove(index.max(0) as usize);
    }
    refresh_graph_editor(ui, state);
}

fn graph_parameter_edited(state: &mut AppState, index: i32, name: &str, value: &str) {
    let Some((_, graph)) = state.graph_draft.as_mut() else {
        return;
    };
    if let Some(parameter) = graph.parameters.get_mut(index.max(0) as usize) {
        parameter.name = name.to_string();
        if let Ok(value) = value.trim().parse::<f64>() {
            parameter.value = value;
        }
    }
}

fn graph_add_parameter(ui: &AppWindow, state: &mut AppState) {
    let Some((_, graph)) = state.graph_draft.as_mut() else {
        return;
    };
    graph.parameters.push(GraphParameter {
        id: inkdown_core::models::new_id(),
        name: "a".into(),
        value: 1.0,
        minimum: -5.0,
        maximum: 5.0,
        step: 0.1,
    });
    refresh_graph_editor(ui, state);
}

fn graph_remove_parameter(ui: &AppWindow, state: &mut AppState, index: i32) {
    let Some((_, graph)) = state.graph_draft.as_mut() else {
        return;
    };
    if (index.max(0) as usize) < graph.parameters.len() {
        graph.parameters.remove(index.max(0) as usize);
    }
    refresh_graph_editor(ui, state);
}

fn graph_viewport_edited(state: &mut AppState, x_min: &str, x_max: &str, y_min: &str, y_max: &str) {
    let Some((_, graph)) = state.graph_draft.as_mut() else {
        return;
    };
    let parse = |text: &str, fallback: f64| text.trim().parse::<f64>().unwrap_or(fallback);
    graph.viewport = GraphViewport {
        x_min: parse(x_min, graph.viewport.x_min),
        x_max: parse(x_max, graph.viewport.x_max),
        y_min: parse(y_min, graph.viewport.y_min),
        y_max: parse(y_max, graph.viewport.y_max),
    }
    .normalized();
}

fn outline_rows(document: &CanvasDocument) -> Vec<OutlineRow> {
    let mut rows = Vec::new();
    for item in document.paragraphs_sorted() {
        let Some(paragraph) = item.paragraph_data() else {
            continue;
        };
        for block in markdown::parse(&paragraph.markdown) {
            if let Block::Heading { level, text } = block {
                rows.push(OutlineRow {
                    level: level as i32,
                    text: inline_source(&text).into(),
                });
            }
        }
    }
    rows
}

fn open_outline(ui: &AppWindow, state: &AppState) {
    let Some(note) = state.active_note() else {
        return;
    };
    let rows = outline_rows(&note.document);
    ui.set_outline_rows(ModelRc::new(VecModel::from(rows)));
    ui.set_show_outline(true);
}

fn open_backlinks(ui: &AppWindow, state: &AppState) {
    let Some(active) = state.active else { return };
    let documents: Vec<CanvasDocument> = state
        .notes
        .iter()
        .map(|note| note.document.clone())
        .collect();
    let rows: Vec<BacklinkRow> = search::backlinks(&documents, active)
        .into_iter()
        .map(|backlink| BacklinkRow {
            id: backlink.document_id.to_string().into(),
            title: backlink.title.into(),
            snippet: backlink.snippet.into(),
            linked: backlink.linked,
        })
        .collect();
    ui.set_backlink_rows(ModelRc::new(VecModel::from(rows)));
    ui.set_show_backlinks(true);
}

fn open_search(ui: &AppWindow, state: &mut AppState) {
    run_search(state);
    refresh_search(ui, state);
    ui.set_search_text(state.search_text.clone().into());
    ui.set_replace_text(state.replace_text.clone().into());
    ui.set_show_search(true);
}

fn replace_all(ui: &AppWindow, state: &mut AppState) {
    let query = state.search_text.clone();
    let replacement = state.replace_text.clone();
    if query.is_empty() {
        return;
    }
    let mut changed = 0;
    let mut touched = Vec::new();
    for note in &mut state.notes {
        let count = search::replace_all(&mut note.document, &query, &replacement);
        if count > 0 {
            changed += count;
            touched.push(note.document.id);
        }
    }
    for id in touched {
        state.mark_dirty(id);
    }
    if changed > 0 {
        state.save_dirty();
        state.set_status(format!("Replaced {changed} occurrence(s)"));
    } else {
        state.set_status("No matches to replace");
    }
    run_search(state);
    refresh_search(ui, state);
    refresh_all(ui, state);
}

fn version_store(state: &AppState) -> VersionStore {
    VersionStore::new(state.repo.versions_dir())
}

fn refresh_versions(ui: &AppWindow, state: &AppState) {
    let rows: Vec<VersionRow> = state
        .versions
        .iter()
        .map(|snapshot| VersionRow {
            url: snapshot.url.display().to_string().into(),
            label: snapshot
                .label
                .clone()
                .unwrap_or_else(|| "Snapshot".into())
                .into(),
            created: snapshot
                .created_at
                .format("%Y-%m-%d %H:%M")
                .to_string()
                .into(),
        })
        .collect();
    ui.set_version_rows(ModelRc::new(VecModel::from(rows)));
}

fn open_versions(ui: &AppWindow, state: &mut AppState) {
    let Some(active) = state.active else { return };
    state.versions = version_store(state).snapshots(active);
    refresh_versions(ui, state);
    ui.set_version_label("".into());
    ui.set_show_versions(true);
}

fn capture_version(ui: &AppWindow, state: &mut AppState, label: &str) {
    let Some(active) = state.active else { return };
    let Some(note) = state.note_by_id(active) else {
        return;
    };
    match version_store(state).capture(&note.document, Some(label)) {
        Ok(Some(_)) => state.set_status("Snapshot saved"),
        Ok(None) => state.set_status("No changes since the last snapshot"),
        Err(error) => state.set_status(format!("Snapshot failed: {error}")),
    }
    state.versions = version_store(state).snapshots(active);
    refresh_versions(ui, state);
    refresh_chrome(ui, state);
}

fn select_version(ui: &AppWindow, state: &AppState, url: &str) {
    let Some(active) = state.active else { return };
    let Some(note) = state.note_by_id(active) else {
        return;
    };
    let Ok(snapshot) = state.repo.document_at(Path::new(url)) else {
        return;
    };
    let lines = diff::lines(&document_text(&snapshot), &document_text(&note.document));
    let (added, removed) = diff::summary(&lines);
    let rows: Vec<VersionDiffRow> = lines
        .iter()
        .take(500)
        .map(|line| VersionDiffRow {
            kind: match line.kind {
                DiffKind::Equal => "equal",
                DiffKind::Added => "added",
                DiffKind::Removed => "removed",
            }
            .into(),
            text: line.text.clone().into(),
        })
        .collect();
    ui.set_version_diff(ModelRc::new(VecModel::from(rows)));
    ui.set_version_diff_summary(format!("{added} added · {removed} removed").into());
}

fn restore_version(ui: &AppWindow, state: &mut AppState, url: &str) {
    let Some(active) = state.active else { return };
    match state.repo.document_at(Path::new(url)) {
        Ok(mut document) => {
            document.id = active;
            document.updated_at = chrono::Utc::now();
            if let Some(note) = state.note_by_id_mut(active) {
                note.document = document;
            }
            state.mark_dirty(active);
            state.save_dirty();
            state.set_status("Version restored");
            state.versions = version_store(state).snapshots(active);
            refresh_versions(ui, state);
            refresh_all(ui, state);
        }
        Err(error) => state.set_status(format!("Restore failed: {error}")),
    }
    refresh_chrome(ui, state);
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
    ui.on_close_tab({
        let state = state.clone();
        let weak = weak.clone();
        move |id| {
            let Some(ui) = weak.upgrade() else { return };
            let Ok(id) = Uuid::parse_str(&id) else { return };
            close_tab(&ui, &mut state.borrow_mut(), id);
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
    ui.on_edit_paragraph({
        let state = state.clone();
        let weak = weak.clone();
        move |id| {
            let Some(ui) = weak.upgrade() else { return };
            let Ok(id) = Uuid::parse_str(&id) else { return };
            begin_edit_paragraph(&ui, &mut state.borrow_mut(), id);
        }
    });
    ui.on_editing_text_edited({
        let state = state.clone();
        move |text| {
            editing_text_edited(&mut state.borrow_mut(), text.as_str());
        }
    });
    ui.on_toggle_task({
        let state = state.clone();
        let weak = weak.clone();
        move |id, index| {
            let Some(ui) = weak.upgrade() else { return };
            let Ok(id) = Uuid::parse_str(&id) else { return };
            toggle_task(&ui, &mut state.borrow_mut(), id, index);
        }
    });
    ui.on_finish_editing({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            finish_editing(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_open_canvas({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            open_canvas(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_close_canvas({
        let weak = weak.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_show_canvas(false);
            }
        }
    });
    ui.on_select_canvas_item({
        let state = state.clone();
        let weak = weak.clone();
        move |id| {
            let Some(ui) = weak.upgrade() else { return };
            let Ok(id) = Uuid::parse_str(&id) else { return };
            select_canvas_item(&ui, &mut state.borrow_mut(), id);
        }
    });
    ui.on_begin_canvas_drag({
        let state = state.clone();
        let weak = weak.clone();
        move |id| {
            let Some(ui) = weak.upgrade() else { return };
            let Ok(id) = Uuid::parse_str(&id) else { return };
            begin_canvas_drag(&ui, &mut state.borrow_mut(), id);
        }
    });
    ui.on_drag_canvas_item({
        let state = state.clone();
        let weak = weak.clone();
        move |id, dx, dy| {
            let Some(ui) = weak.upgrade() else { return };
            let Ok(id) = Uuid::parse_str(&id) else { return };
            drag_canvas_item(&ui, &mut state.borrow_mut(), id, dx, dy);
        }
    });
    ui.on_resize_canvas_item({
        let state = state.clone();
        let weak = weak.clone();
        move |id, dx, dy| {
            let Some(ui) = weak.upgrade() else { return };
            let Ok(id) = Uuid::parse_str(&id) else { return };
            resize_canvas_item(&ui, &mut state.borrow_mut(), id, dx, dy);
        }
    });
    ui.on_delete_canvas_item({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            delete_canvas_item(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_duplicate_canvas_item({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            duplicate_canvas_item(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_toggle_canvas_lock({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            toggle_canvas_lock(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_canvas_layer_up({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            canvas_layer(&ui, &mut state.borrow_mut(), 1);
        }
    });
    ui.on_canvas_layer_down({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            canvas_layer(&ui, &mut state.borrow_mut(), -1);
        }
    });
    ui.on_canvas_property_edited({
        let state = state.clone();
        let weak = weak.clone();
        move |value| {
            let Some(ui) = weak.upgrade() else { return };
            canvas_property_edited(&ui, &mut state.borrow_mut(), value.as_str());
        }
    });
    ui.on_canvas_undo({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            canvas_undo(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_canvas_redo({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            canvas_redo(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_add_canvas_image({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            let mut guard = state.borrow_mut();
            let start = guard.repo.folder.clone();
            open_browser(
                &ui,
                &mut guard,
                "image-add",
                start,
                "Add an image to the canvas",
                false,
            );
        }
    });
    ui.on_replace_canvas_image({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            let mut guard = state.borrow_mut();
            let Some(id) = guard.canvas_selected else {
                guard.set_status("Select an image first");
                drop(guard);
                refresh_chrome(&ui, &state.borrow());
                return;
            };
            guard.pending_image_target = Some(id);
            let start = guard.repo.folder.clone();
            open_browser(
                &ui,
                &mut guard,
                "image-replace",
                start,
                "Replace the selected image",
                false,
            );
        }
    });
    ui.on_markup_paragraph({
        let state = state.clone();
        let weak = weak.clone();
        move |id, source| {
            let Some(ui) = weak.upgrade() else { return };
            let Ok(id) = Uuid::parse_str(&id) else { return };
            open_markup_paragraph(&ui, &mut state.borrow_mut(), id, source.as_str());
        }
    });
    ui.on_open_canvas_markup({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            open_markup_canvas(&ui, &mut state.borrow_mut());
        }
    });
    macro_rules! markup_handler {
        ($callback:ident, $op:expr) => {{
            let state = state.clone();
            let weak = weak.clone();
            ui.$callback(move || {
                let Some(ui) = weak.upgrade() else { return };
                apply_markup(&ui, &mut state.borrow_mut(), $op);
            });
        }};
    }
    markup_handler!(on_markup_rotate_left, MarkupOp::RotateLeft);
    markup_handler!(on_markup_rotate_right, MarkupOp::RotateRight);
    markup_handler!(on_markup_flip_horizontal, MarkupOp::FlipHorizontal);
    markup_handler!(on_markup_flip_vertical, MarkupOp::FlipVertical);
    markup_handler!(on_markup_brighter, MarkupOp::Brighter);
    markup_handler!(on_markup_darker, MarkupOp::Darker);
    markup_handler!(on_markup_more_contrast, MarkupOp::MoreContrast);
    markup_handler!(on_markup_less_contrast, MarkupOp::LessContrast);
    ui.on_markup_crop({
        let state = state.clone();
        let weak = weak.clone();
        move |left, top, right, bottom| {
            let Some(ui) = weak.upgrade() else { return };
            markup_crop(
                &ui,
                &mut state.borrow_mut(),
                left.as_str(),
                top.as_str(),
                right.as_str(),
                bottom.as_str(),
            );
        }
    });
    ui.on_markup_reset({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            markup_reset(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_markup_save({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            markup_save(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_markup_cancel({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            markup_cancel(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_open_math_tools({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            let guard = state.borrow();
            ui.set_math_expression(guard.math_expression.clone().into());
            ui.set_math_x(guard.math_x.clone().into());
            ui.set_math_a(guard.math_a.clone().into());
            ui.set_math_b(guard.math_b.clone().into());
            ui.set_math_result(guard.math_result.clone().into());
            ui.set_show_math_tools(true);
        }
    });
    ui.on_close_math_tools({
        let weak = weak.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_show_math_tools(false);
            }
        }
    });
    ui.on_math_expression_edited({
        let state = state.clone();
        move |text| {
            state.borrow_mut().math_expression = text.to_string();
        }
    });
    ui.on_math_x_edited({
        let state = state.clone();
        move |text| {
            state.borrow_mut().math_x = text.to_string();
        }
    });
    ui.on_math_a_edited({
        let state = state.clone();
        move |text| {
            state.borrow_mut().math_a = text.to_string();
        }
    });
    ui.on_math_b_edited({
        let state = state.clone();
        move |text| {
            state.borrow_mut().math_b = text.to_string();
        }
    });
    ui.on_math_evaluate({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            math_evaluate(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_math_derivative({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            math_derivative(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_math_integral({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            math_integral(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_math_roots({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            math_roots(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_edit_table({
        let state = state.clone();
        let weak = weak.clone();
        move |id| {
            let Some(ui) = weak.upgrade() else { return };
            let Ok(id) = Uuid::parse_str(&id) else { return };
            open_table_editor(&ui, &mut state.borrow_mut(), id);
        }
    });
    ui.on_close_table_editor({
        let weak = weak.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_show_table_editor(false);
            }
        }
    });
    ui.on_table_header_edited({
        let state = state.clone();
        let weak = weak.clone();
        move |text| {
            let Some(ui) = weak.upgrade() else { return };
            table_header_edited(&ui, &mut state.borrow_mut(), text.as_str());
        }
    });
    ui.on_table_row_edited({
        let state = state.clone();
        let weak = weak.clone();
        move |index, text| {
            let Some(ui) = weak.upgrade() else { return };
            table_row_edited(&ui, &mut state.borrow_mut(), index, text.as_str());
        }
    });
    ui.on_table_cell_edited({
        let state = state.clone();
        let weak = weak.clone();
        move |index, column, text| {
            let Some(ui) = weak.upgrade() else { return };
            table_cell_edited(&ui, &mut state.borrow_mut(), index, column, text.as_str());
        }
    });
    ui.on_table_remove_row_at({
        let state = state.clone();
        let weak = weak.clone();
        move |index| {
            let Some(ui) = weak.upgrade() else { return };
            table_remove_row_at(&ui, &mut state.borrow_mut(), index);
        }
    });
    ui.on_table_add_row({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            table_add_row(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_table_remove_row({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            table_remove_row(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_table_add_column({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            table_add_column(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_table_remove_column({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            table_remove_column(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_table_save({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            table_save(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_open_canvas_editor({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            open_canvas_editor(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_close_chart_editor({
        let weak = weak.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_show_chart_editor(false);
            }
        }
    });
    ui.on_chart_title_edited({
        let state = state.clone();
        move |text| {
            if let Some((_, chart)) = state.borrow_mut().chart_draft.as_mut() {
                chart.title = text.to_string();
            }
        }
    });
    ui.on_chart_kind_selected({
        let state = state.clone();
        move |index| {
            if let Some(kind) = ChartKind::ALL.get(index.max(0) as usize).cloned() {
                if let Some((_, chart)) = state.borrow_mut().chart_draft.as_mut() {
                    chart.kind = kind;
                }
            }
        }
    });
    ui.on_chart_labels_edited({
        let state = state.clone();
        move |text| {
            if let Some((_, chart)) = state.borrow_mut().chart_draft.as_mut() {
                chart.labels = text
                    .split(',')
                    .map(|label| label.trim().to_string())
                    .filter(|label| !label.is_empty())
                    .collect();
            }
        }
    });
    ui.on_chart_x_label_edited({
        let state = state.clone();
        move |text| {
            if let Some((_, chart)) = state.borrow_mut().chart_draft.as_mut() {
                chart.x_axis_label = (!text.is_empty()).then(|| text.to_string());
            }
        }
    });
    ui.on_chart_y_label_edited({
        let state = state.clone();
        move |text| {
            if let Some((_, chart)) = state.borrow_mut().chart_draft.as_mut() {
                chart.y_axis_label = (!text.is_empty()).then(|| text.to_string());
            }
        }
    });
    ui.on_chart_show_legend_toggled({
        let state = state.clone();
        move |value| {
            if let Some((_, chart)) = state.borrow_mut().chart_draft.as_mut() {
                chart.show_legend = value;
            }
        }
    });
    ui.on_chart_log_x_toggled({
        let state = state.clone();
        move |value| {
            if let Some((_, chart)) = state.borrow_mut().chart_draft.as_mut() {
                chart.logarithmic_x = value.then_some(true);
            }
        }
    });
    ui.on_chart_log_y_toggled({
        let state = state.clone();
        move |value| {
            if let Some((_, chart)) = state.borrow_mut().chart_draft.as_mut() {
                chart.logarithmic_y = value.then_some(true);
            }
        }
    });
    ui.on_chart_series_edited({
        let state = state.clone();
        move |index, name, values, color| {
            chart_series_edited(
                &mut state.borrow_mut(),
                index,
                name.as_str(),
                values.as_str(),
                color.as_str(),
            );
        }
    });
    ui.on_chart_add_series({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            chart_add_series(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_chart_remove_series({
        let state = state.clone();
        let weak = weak.clone();
        move |index| {
            let Some(ui) = weak.upgrade() else { return };
            chart_remove_series(&ui, &mut state.borrow_mut(), index);
        }
    });
    ui.on_chart_save({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            chart_save(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_close_graph_editor({
        let weak = weak.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_show_graph_editor(false);
            }
        }
    });
    ui.on_graph_title_edited({
        let state = state.clone();
        move |text| {
            if let Some((_, graph)) = state.borrow_mut().graph_draft.as_mut() {
                graph.title = text.to_string();
            }
        }
    });
    ui.on_graph_viewport_edited({
        let state = state.clone();
        move |x_min, x_max, y_min, y_max| {
            graph_viewport_edited(
                &mut state.borrow_mut(),
                x_min.as_str(),
                x_max.as_str(),
                y_min.as_str(),
                y_max.as_str(),
            );
        }
    });
    ui.on_graph_function_edited({
        let state = state.clone();
        move |index, expression, color, visible, derivative| {
            graph_function_edited(
                &mut state.borrow_mut(),
                index,
                expression.as_str(),
                color.as_str(),
                visible,
                derivative,
            );
        }
    });
    ui.on_graph_add_function({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            graph_add_function(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_graph_remove_function({
        let state = state.clone();
        let weak = weak.clone();
        move |index| {
            let Some(ui) = weak.upgrade() else { return };
            graph_remove_function(&ui, &mut state.borrow_mut(), index);
        }
    });
    ui.on_graph_parameter_edited({
        let state = state.clone();
        move |index, name, value| {
            graph_parameter_edited(
                &mut state.borrow_mut(),
                index,
                name.as_str(),
                value.as_str(),
            );
        }
    });
    ui.on_graph_add_parameter({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            graph_add_parameter(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_graph_remove_parameter({
        let state = state.clone();
        let weak = weak.clone();
        move |index| {
            let Some(ui) = weak.upgrade() else { return };
            graph_remove_parameter(&ui, &mut state.borrow_mut(), index);
        }
    });
    ui.on_graph_save({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            graph_save(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_zoom_in({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            let mut guard = state.borrow_mut();
            let zoom = guard.zoom + 0.1;
            set_zoom(&ui, &mut guard, zoom);
        }
    });
    ui.on_zoom_out({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            let mut guard = state.borrow_mut();
            let zoom = guard.zoom - 0.1;
            set_zoom(&ui, &mut guard, zoom);
        }
    });
    ui.on_zoom_reset({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            set_zoom(&ui, &mut state.borrow_mut(), 1.0);
        }
    });
    ui.on_open_templates({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            open_templates(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_close_templates({
        let weak = weak.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_show_templates(false);
            }
        }
    });
    ui.on_open_template({
        let state = state.clone();
        let weak = weak.clone();
        move |name| {
            let Some(ui) = weak.upgrade() else { return };
            open_template(&ui, &mut state.borrow_mut(), name.as_str());
        }
    });
    ui.on_delete_template({
        let state = state.clone();
        let weak = weak.clone();
        move |name| {
            let Some(ui) = weak.upgrade() else { return };
            delete_template(&ui, &mut state.borrow_mut(), name.as_str());
        }
    });
    ui.on_save_template({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            save_template(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_template_name_edited({
        let state = state.clone();
        move |text| {
            state.borrow_mut().template_name = text.to_string();
        }
    });
    ui.on_daily_note({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            daily_note(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_open_note_graph({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            open_note_graph(&ui, &state.borrow());
        }
    });
    ui.on_close_note_graph({
        let weak = weak.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_show_note_graph(false);
            }
        }
    });
    ui.on_open_graph_note({
        let state = state.clone();
        let weak = weak.clone();
        move |id| {
            let Some(ui) = weak.upgrade() else { return };
            let Ok(id) = Uuid::parse_str(&id) else { return };
            open_note(&ui, &mut state.borrow_mut(), id);
            ui.set_show_note_graph(false);
        }
    });
    ui.on_open_settings({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            let guard = state.borrow();
            refresh_settings(&ui, &guard);
            refresh_properties(&ui, &guard);
            ui.set_show_settings(true);
        }
    });
    ui.on_close_settings({
        let weak = weak.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_show_settings(false);
            }
        }
    });
    ui.on_autosave_edited({
        let state = state.clone();
        move |text| {
            if let Ok(milliseconds) = text.parse::<u64>() {
                let mut guard = state.borrow_mut();
                guard.autosave_ms = milliseconds.clamp(50, 60_000);
                write_pref("autosave_ms", serde_json::json!(guard.autosave_ms));
            }
        }
    });
    ui.on_page_size_selected({
        let state = state.clone();
        let weak = weak.clone();
        move |label| {
            let Some(ui) = weak.upgrade() else { return };
            set_page_size(&ui, &mut state.borrow_mut(), label.as_str());
        }
    });
    ui.on_reading_aid_selected({
        let state = state.clone();
        let weak = weak.clone();
        move |aid| {
            let Some(ui) = weak.upgrade() else { return };
            let mut guard = state.borrow_mut();
            guard.reading_aid = aid;
            write_pref("reading_aid", serde_json::json!(aid));
            refresh_settings(&ui, &guard);
        }
    });
    ui.on_high_contrast_toggled({
        let state = state.clone();
        let weak = weak.clone();
        move |enabled| {
            let Some(ui) = weak.upgrade() else { return };
            let mut guard = state.borrow_mut();
            guard.high_contrast = enabled;
            write_pref("high_contrast", serde_json::json!(enabled));
            refresh_settings(&ui, &guard);
        }
    });
    ui.on_reduce_transparency_toggled({
        let state = state.clone();
        let weak = weak.clone();
        move |enabled| {
            let Some(ui) = weak.upgrade() else { return };
            let mut guard = state.borrow_mut();
            guard.reduce_transparency = enabled;
            write_pref("reduce_transparency", serde_json::json!(enabled));
            refresh_settings(&ui, &guard);
        }
    });
    ui.on_open_properties({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            open_properties(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_close_properties({
        let weak = weak.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_show_properties(false);
            }
        }
    });
    ui.on_property_edited({
        let state = state.clone();
        move |key, value| {
            property_edited(&mut state.borrow_mut(), key.as_str(), value.as_str());
        }
    });
    ui.on_property_removed({
        let state = state.clone();
        let weak = weak.clone();
        move |key| {
            let Some(ui) = weak.upgrade() else { return };
            property_removed(&ui, &mut state.borrow_mut(), key.as_str());
        }
    });
    ui.on_add_property({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            add_property(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_property_new_key_edited({
        let state = state.clone();
        move |text| {
            state.borrow_mut().property_new_key = text.to_string();
        }
    });
    ui.on_property_new_value_edited({
        let state = state.clone();
        move |text| {
            state.borrow_mut().property_new_value = text.to_string();
        }
    });
    ui.on_open_outline({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            open_outline(&ui, &state.borrow());
        }
    });
    ui.on_close_outline({
        let weak = weak.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_show_outline(false);
            }
        }
    });
    ui.on_open_backlinks({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            open_backlinks(&ui, &state.borrow());
        }
    });
    ui.on_close_backlinks({
        let weak = weak.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_show_backlinks(false);
            }
        }
    });
    ui.on_open_backlink({
        let state = state.clone();
        let weak = weak.clone();
        move |id| {
            let Some(ui) = weak.upgrade() else { return };
            let Ok(id) = Uuid::parse_str(&id) else { return };
            open_note(&ui, &mut state.borrow_mut(), id);
            ui.set_show_backlinks(false);
        }
    });
    ui.on_open_search({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            open_search(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_close_search({
        let weak = weak.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_show_search(false);
            }
        }
    });
    ui.on_search_text_edited({
        let state = state.clone();
        let weak = weak.clone();
        move |text| {
            let Some(ui) = weak.upgrade() else { return };
            let mut guard = state.borrow_mut();
            guard.search_text = text.to_string();
            run_search(&mut guard);
            refresh_search(&ui, &guard);
        }
    });
    ui.on_replace_text_edited({
        let state = state.clone();
        move |text| {
            state.borrow_mut().replace_text = text.to_string();
        }
    });
    ui.on_open_search_hit({
        let state = state.clone();
        let weak = weak.clone();
        move |id| {
            let Some(ui) = weak.upgrade() else { return };
            let Ok(id) = Uuid::parse_str(&id) else { return };
            open_note(&ui, &mut state.borrow_mut(), id);
            ui.set_show_search(false);
        }
    });
    ui.on_replace_all({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            replace_all(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_open_trash({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            open_trash(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_close_trash({
        let weak = weak.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_show_trash(false);
            }
        }
    });
    ui.on_restore_trash({
        let state = state.clone();
        let weak = weak.clone();
        move |url| {
            let Some(ui) = weak.upgrade() else { return };
            restore_trash(&ui, &mut state.borrow_mut(), url.as_str());
        }
    });
    ui.on_delete_trash({
        let state = state.clone();
        let weak = weak.clone();
        move |url| {
            let Some(ui) = weak.upgrade() else { return };
            delete_trash(&ui, &mut state.borrow_mut(), url.as_str());
        }
    });
    ui.on_empty_trash({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            empty_trash(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_open_versions({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            open_versions(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_close_versions({
        let weak = weak.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_show_versions(false);
            }
        }
    });
    ui.on_capture_version({
        let state = state.clone();
        let weak = weak.clone();
        move |label| {
            let Some(ui) = weak.upgrade() else { return };
            capture_version(&ui, &mut state.borrow_mut(), label.as_str());
        }
    });
    ui.on_select_version({
        let state = state.clone();
        let weak = weak.clone();
        move |url| {
            let Some(ui) = weak.upgrade() else { return };
            select_version(&ui, &state.borrow(), url.as_str());
        }
    });
    ui.on_restore_version({
        let state = state.clone();
        let weak = weak.clone();
        move |url| {
            let Some(ui) = weak.upgrade() else { return };
            restore_version(&ui, &mut state.borrow_mut(), url.as_str());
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
    ui.on_toggle_preview({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            let mut guard = state.borrow_mut();
            guard.preview = !guard.preview;
            refresh_editor(&ui, &guard);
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
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            let mut guard = state.borrow_mut();
            let start = guard.repo.folder.clone();
            open_browser(
                &ui,
                &mut guard,
                "import",
                start,
                "Import a Markdown file",
                false,
            );
        }
    });
    ui.on_change_vault({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            let mut guard = state.borrow_mut();
            let start = guard.repo.folder.clone();
            open_browser(&ui, &mut guard, "vault", start, "Open a vault folder", true);
        }
    });
    ui.on_browser_open({
        let state = state.clone();
        let weak = weak.clone();
        move |path| {
            let Some(ui) = weak.upgrade() else { return };
            browser_open(&ui, &mut state.borrow_mut(), path.as_str());
        }
    });
    ui.on_browser_select({
        let state = state.clone();
        let weak = weak.clone();
        move |path| {
            let Some(ui) = weak.upgrade() else { return };
            browser_select(&ui, &mut state.borrow_mut(), path.as_str());
        }
    });
    ui.on_browser_open_selected({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            browser_open_selected(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_browser_up({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            browser_up(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_browser_use_folder({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            browser_use_folder(&ui, &mut state.borrow_mut());
        }
    });
    ui.on_browser_cancel({
        let weak = weak.clone();
        move || {
            if let Some(ui) = weak.upgrade() {
                ui.set_show_browser(false);
            }
        }
    });
    ui.on_browser_type_path({
        let state = state.clone();
        let weak = weak.clone();
        move || {
            let Some(ui) = weak.upgrade() else { return };
            browser_type_path(&ui, &mut state.borrow_mut());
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
            } else if mode == "image-add" {
                add_canvas_image(&ui, &mut state, &path);
            } else if mode == "image-replace" {
                if let Some(id) = state.pending_image_target.take() {
                    replace_canvas_image(&ui, &mut state, id, &path);
                }
            }
        }
    });
}

/// Dev aid used by the screenshot pass: `INKDOWN_SCREENSHOT_VIEW=<view>`
/// opens one interface state with representative data before the event loop.
fn apply_screenshot_view(ui: &AppWindow, state: &Rc<RefCell<AppState>>) {
    let Ok(view) = std::env::var("INKDOWN_SCREENSHOT_VIEW") else {
        return;
    };
    let mut state = state.borrow_mut();
    match view.as_str() {
        "edit" => {
            state.preview = false;
            refresh_editor(ui, &state);
        }
        "dark" => {
            state.dark = true;
            refresh_all(ui, &state);
        }
        "search" => {
            state.search_text = "Welcome".into();
            run_search(&mut state);
            refresh_search(ui, &state);
            ui.set_search_text(state.search_text.clone().into());
            ui.set_show_search(true);
        }
        "outline" => open_outline(ui, &state),
        "backlinks" => {
            let target = state.active;
            if let Some(active) = target {
                if let Some(note) = state.note_by_id(active) {
                    let mut linked = CanvasDocument::blank();
                    linked.title = "A note linking back".into();
                    linked.items[0].paragraph_data_mut().unwrap().markdown =
                        format!("See [[{}]] for the welcome tour.", note.document.title);
                    let _ = state.repo.save(&linked, None, "");
                    reload_notes(&mut state);
                }
            }
            state.active = target;
            open_backlinks(ui, &state);
        }
        "graph" => open_note_graph(ui, &state),
        "settings" => {
            refresh_settings(ui, &state);
            ui.set_show_settings(true);
        }
        "properties" => open_properties(ui, &mut state),
        "templates" => {
            if let Some(active) = state.active {
                if let Some(note) = state.note_by_id(active) {
                    let _ = state.repo.save_template(&note.document, "Math note");
                }
            }
            open_templates(ui, &mut state);
        }
        "trash" => {
            let mut document = state
                .active_note()
                .map(|note| note.document.clone())
                .unwrap_or_else(CanvasDocument::blank);
            document.id = inkdown_core::models::new_id();
            document.title = "Old draft".into();
            if let Ok(url) = state.repo.save(&document, None, "") {
                let _ = state.repo.delete(&url);
            }
            open_trash(ui, &mut state);
        }
        "versions" => {
            if let Some(active) = state.active {
                if let Some(note) = state.note_by_id(active) {
                    let mut snapshot = note.document.clone();
                    if let Some(item) = snapshot.items.iter_mut().find(|item| item.is_paragraph()) {
                        if let Some(paragraph) = item.paragraph_data_mut() {
                            paragraph
                                .markdown
                                .push_str("\n\nThis paragraph only exists in the saved version.");
                        }
                    }
                    let store = VersionStore::new(state.repo.versions_dir());
                    let _ = store.capture(&snapshot, Some("Before rewrite"));
                }
            }
            open_versions(ui, &mut state);
            if let Some(snapshot) = state.versions.first() {
                let url = snapshot.url.display().to_string();
                select_version(ui, &state, &url);
            }
        }
        "chart-editor" => {
            let mut target = None;
            if let Some(active) = state.active {
                if let Some(note) = state.note_by_id_mut(active) {
                    let mut chart = ChartData::starter(ChartKind::Bar);
                    chart.title = "Quarterly results".into();
                    chart.labels = vec!["Q1".into(), "Q2".into(), "Q3".into(), "Q4".into()];
                    chart.series = vec![ChartSeries::new(
                        "Revenue",
                        vec![12.0, 18.0, 9.0, 22.0],
                        "#2F6B4F",
                    )];
                    let item = CanvasItem::chart(chart, 80.0, 300.0, 360.0, 220.0);
                    target = Some(item.id);
                    note.document.items.push(item);
                }
            }
            state.canvas_selected = target;
            open_canvas_editor(ui, &mut state);
        }
        "graph-editor" => {
            let mut target = None;
            if let Some(active) = state.active {
                if let Some(note) = state.note_by_id_mut(active) {
                    let mut graph = GraphData {
                        title: "Damped wave".into(),
                        ..Default::default()
                    };
                    graph.functions[0].expression = "sin(x) * exp(-x / 5)".into();
                    graph.parameters.push(GraphParameter {
                        id: inkdown_core::models::new_id(),
                        name: "a".into(),
                        value: 1.0,
                        minimum: -5.0,
                        maximum: 5.0,
                        step: 0.1,
                    });
                    let item = CanvasItem::graph(graph, 80.0, 300.0, 360.0, 220.0);
                    target = Some(item.id);
                    note.document.items.push(item);
                }
            }
            state.canvas_selected = target;
            open_canvas_editor(ui, &mut state);
        }
        "canvas" => {
            if let Some(active) = state.active {
                if let Some(note) = state.note_by_id_mut(active) {
                    let mut chart = ChartData::starter(ChartKind::Bar);
                    chart.title = "Quarterly results".into();
                    note.document
                        .items
                        .push(CanvasItem::chart(chart, 80.0, 300.0, 360.0, 220.0));
                    note.document.items.push(CanvasItem::graph(
                        GraphData::default(),
                        80.0,
                        560.0,
                        360.0,
                        220.0,
                    ));
                }
            }
            open_canvas(ui, &mut state);
        }
        "math" => {
            state.math_expression = "x^2 + sin(x)".into();
            state.math_a = "0".into();
            state.math_b = "3".into();
            math_integral(ui, &mut state);
            ui.set_math_expression(state.math_expression.clone().into());
            ui.set_math_x(state.math_x.clone().into());
            ui.set_math_a(state.math_a.clone().into());
            ui.set_math_b(state.math_b.clone().into());
            ui.set_math_result(state.math_result.clone().into());
            ui.set_show_math_tools(true);
        }
        "browser" => {
            let start = state.repo.folder.clone();
            let sample = start.join("example.md");
            let _ = std::fs::write(&sample, "# Example\n\nA file to import.\n");
            open_browser(
                ui,
                &mut state,
                "import",
                start,
                "Import a Markdown file",
                false,
            );
            state.browser_selected = Some(sample);
            refresh_browser(ui, &mut state);
        }
        "table" => {
            let paragraph = state.active_note().and_then(|note| {
                note.document
                    .items
                    .iter()
                    .find(|item| {
                        item.paragraph_data()
                            .is_some_and(|data| data.markdown.contains("| Quantity"))
                    })
                    .map(|item| item.id)
            });
            if let Some(paragraph) = paragraph {
                open_table_editor(ui, &mut state, paragraph);
            }
        }
        "delete" => delete_note(ui, &mut state),
        "path" => {
            ui.set_path_mode("import".into());
            ui.set_path_prompt_title("Type a path".into());
            ui.set_path_value(state.repo.folder.display().to_string().into());
            ui.set_show_path_prompt(true);
        }
        "markup" => {
            let mut bytes = Vec::new();
            let mut source = image::RgbaImage::new(360, 220);
            for (x, y, pixel) in source.enumerate_pixels_mut() {
                *pixel = image::Rgba([(x * 255 / 360) as u8, (y * 200 / 220) as u8, 140, 255]);
            }
            let mut cursor = std::io::Cursor::new(&mut bytes);
            let _ = image::DynamicImage::ImageRgba8(source)
                .write_to(&mut cursor, image::ImageFormat::Png);
            let stored = state
                .repo
                .save_image("screenshot-markup.png", &bytes)
                .unwrap_or_default();
            let mut target = None;
            if let Some(active) = state.active {
                if let Some(note) = state.note_by_id_mut(active) {
                    let item = CanvasItem::image(
                        ImageData {
                            file_name: stored,
                            alt_text: "Sample image".into(),
                        },
                        100.0,
                        300.0,
                        360.0,
                        220.0,
                    );
                    target = Some(item.id);
                    note.document.items.push(item);
                }
            }
            state.canvas_selected = target;
            open_markup_canvas(ui, &mut state);
        }
        _ => {}
    }
}

/// Renders one interface view offscreen with the software renderer. No window
/// or display is involved; `INKDOWN_SCREENSHOT_OUT` names the PNG to write.
fn headless_screenshot() -> Result<(), slint::PlatformError> {
    use slint::platform::software_renderer::{MinimalSoftwareWindow, RepaintBufferType};
    use slint::platform::{Platform, WindowAdapter};

    struct HeadlessPlatform(Rc<MinimalSoftwareWindow>);
    impl Platform for HeadlessPlatform {
        fn create_window_adapter(&self) -> Result<Rc<dyn WindowAdapter>, slint::PlatformError> {
            Ok(self.0.clone())
        }
    }

    let window = MinimalSoftwareWindow::new(RepaintBufferType::NewBuffer);
    slint::platform::set_platform(Box::new(HeadlessPlatform(window.clone())))
        .map_err(|error| slint::PlatformError::Other(error.to_string()))?;
    let ui = AppWindow::new()?;
    let state = Rc::new(RefCell::new(AppState::new()));
    wire(&ui, state.clone());
    refresh_all(&ui, &state.borrow());
    apply_screenshot_view(&ui, &state);

    let width = 1220u32;
    let height = 860u32;
    window.set_size(slint::WindowSize::Physical(slint::PhysicalSize::new(
        width, height,
    )));
    window.request_redraw();
    let mut buffer = slint::SharedPixelBuffer::<slint::Rgb8Pixel>::new(width, height);
    window.draw_if_needed(|renderer| {
        renderer.render(buffer.make_mut_slice(), width as usize);
    });
    let output =
        std::env::var("INKDOWN_SCREENSHOT_OUT").unwrap_or_else(|_| "screenshot.png".into());
    image::save_buffer(
        &output,
        buffer.as_bytes(),
        width,
        height,
        image::ColorType::Rgb8,
    )
    .map_err(|error| slint::PlatformError::Other(error.to_string()))?;
    Ok(())
}

fn main() -> Result<(), slint::PlatformError> {
    if std::env::var_os("INKDOWN_HEADLESS").is_some() {
        return headless_screenshot();
    }
    let ui = AppWindow::new()?;
    let state = Rc::new(RefCell::new(AppState::new()));
    wire(&ui, state.clone());
    refresh_all(&ui, &state.borrow());
    apply_screenshot_view(&ui, &state);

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
                let mut reloaded = false;
                if state.last_scan.elapsed() >= Duration::from_secs(2) {
                    state.last_scan = Instant::now();
                    let signature = vault_signature(&state.repo.folder);
                    if signature != state.signature {
                        state.signature = signature;
                        if state.dirty.is_empty() {
                            reload_notes(&mut state);
                            state.set_status("Vault reloaded from disk");
                            reloaded = true;
                        }
                    }
                }
                if state
                    .status_until
                    .is_some_and(|deadline| Instant::now() >= deadline)
                {
                    state.status.clear();
                    state.status_until = None;
                    changed = true;
                }
                if reloaded {
                    refresh_all(&ui, &state);
                } else if changed {
                    refresh_chrome(&ui, &state);
                    refresh_notes(&ui, &state);
                }
            },
        );
    }

    ui.run()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn paragraph_document(markdown: &str) -> CanvasDocument {
        let mut document = CanvasDocument::blank();
        document.items[0].paragraph_data_mut().unwrap().markdown = markdown.into();
        document
    }

    #[test]
    fn render_rows_cover_headings_lists_and_code() {
        let document = paragraph_document(
            "# Title\n\nSome prose.\n\n- one\n- [x] two\n\n```rust\nfn main() {}\n```",
        );
        let rows = render_rows(&document, &NotesRepository::new("/nonexistent"));
        assert_eq!(rows[0].kind.as_str(), "heading");
        assert_eq!(rows[0].level, 1);
        assert_eq!(rows[0].text.as_str(), "Title");
        assert!(rows.iter().any(|row| row.text.as_str() == "Some prose."));
        assert!(rows.iter().any(|row| row.text.as_str() == "- one"));
        assert!(rows
            .iter()
            .any(|row| row.text.as_str() == "two" && row.checked));
        assert!(rows
            .iter()
            .any(|row| row.kind.as_str() == "code" && row.text.contains("fn main")));
    }

    #[test]
    fn task_rows_carry_their_toggle_index() {
        let document = paragraph_document("- [ ] one\n- plain\n- [x] two");
        let rows = render_rows(&document, &NotesRepository::new("/nonexistent"));
        let tasks: Vec<(i32, bool)> = rows
            .iter()
            .filter(|row| row.task_index >= 0)
            .map(|row| (row.task_index, row.checked))
            .collect();
        assert_eq!(tasks, vec![(0, false), (1, true)]);
        assert!(rows.iter().any(|row| row.text.as_str().contains("plain")));
    }

    #[test]
    fn outline_rows_keep_heading_levels() {
        let document = paragraph_document("## Second\n\ntext\n\n# First");
        let rows = outline_rows(&document);
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0].level, 2);
        assert_eq!(rows[0].text.as_str(), "Second");
        assert_eq!(rows[1].level, 1);
    }

    #[test]
    fn session_state_matches_the_egui_json_shape() {
        let id = Uuid::new_v4();
        let value = serde_json::json!({ "tabs": [id], "active": id });
        let session: SessionState = serde_json::from_value(value).unwrap();
        assert_eq!(session.tabs, vec![id]);
        assert_eq!(session.active, Some(id));
        let round_trip = serde_json::to_value(&session).unwrap();
        assert_eq!(round_trip["tabs"][0], serde_json::json!(id));
        assert_eq!(round_trip["active"], serde_json::json!(id));
    }

    #[test]
    fn vault_signature_tracks_note_changes() {
        let folder = std::env::temp_dir().join(format!("inkdown-signature-{}", Uuid::new_v4()));
        std::fs::create_dir_all(&folder).unwrap();
        let empty = vault_signature(&folder);
        let note = folder.join("note.inkdown");
        std::fs::write(&note, "{}").unwrap();
        let created = vault_signature(&folder);
        assert_ne!(empty, created);
        std::fs::write(&note, "{\"title\":\"longer\"}").unwrap();
        let edited = vault_signature(&folder);
        assert_ne!(created, edited);
        std::fs::remove_dir_all(&folder).unwrap();
    }

    #[test]
    fn table_cells_split_resize_and_rebuild() {
        assert_eq!(split_cells("a | b | c"), vec!["a", "b", "c"]);
        assert_eq!(resize_cells(vec!["a".into()], 3), vec!["a", "", ""]);
        assert_eq!(
            resize_cells(vec!["a".into(), "b".into(), "c".into()], 2),
            vec!["a", "b"]
        );
        let markdown = table_markdown(
            &["Left".into(), "Right".into()],
            &[Alignment::Left, Alignment::Right],
            &[vec!["1".into(), "2".into()]],
        );
        let parsed = markdown::parse(&markdown);
        let Block::Table {
            headers,
            alignments,
            rows,
            ..
        } = &parsed[0]
        else {
            panic!("expected a table");
        };
        assert_eq!(headers, &vec!["Left".to_string(), "Right".to_string()]);
        assert_eq!(alignments, &vec![Alignment::Left, Alignment::Right]);
        assert_eq!(rows, &vec![vec!["1".to_string(), "2".to_string()]]);
    }

    #[test]
    fn browser_filters_files_by_mode() {
        assert!(browser_accepts(Path::new("note.md"), "import"));
        assert!(browser_accepts(Path::new("note.MARKDOWN"), "import"));
        assert!(!browser_accepts(Path::new("note.pdf"), "import"));
        assert!(browser_accepts(Path::new("picture.PNG"), "image-add"));
        assert!(!browser_accepts(Path::new("picture.svg"), "image-replace"));
    }

    #[test]
    fn numeric_math_helpers_agree_with_known_values() {
        let expr = CompiledExpr::parse("x^2").unwrap();
        assert!((eval_at(&expr, 3.0) - 9.0).abs() < 1e-9);
        assert!((derivative_at(&expr, 3.0) - 6.0).abs() < 1e-3);
        assert!((simpson(&expr, 0.0, 1.0) - 1.0 / 3.0).abs() < 1e-6);
        let roots = find_roots(&expr, -2.0, 2.0);
        assert_eq!(roots.len(), 1);
        assert!(roots[0].abs() < 1e-6);
    }

    #[test]
    fn markup_adjustments_keep_dimensions_and_clamp_channels() {
        let image = image::DynamicImage::ImageRgba8(image::RgbaImage::from_pixel(
            4,
            3,
            image::Rgba([200, 100, 50, 255]),
        ));
        let brighter = adjust_pixels(&image, 100, 1.0);
        assert_eq!(brighter.width(), 4);
        assert_eq!(brighter.height(), 3);
        let pixel = brighter.to_rgba8().get_pixel(0, 0).0;
        assert_eq!(pixel[0], 255);
        assert_eq!(pixel[1], 200);
    }

    #[test]
    fn canvas_positions_snap_to_the_design_grid() {
        assert_eq!(snap(0.0), 0.0);
        assert_eq!(snap(3.0), 0.0);
        assert_eq!(snap(13.0), 16.0);
        assert_eq!(snap(-10.0), -8.0);
    }

    #[test]
    fn folder_labels_use_the_last_path_segment() {
        assert_eq!(folder_label(""), "Vault");
        assert_eq!(folder_label("math"), "math");
        assert_eq!(folder_label("math/algebra"), "algebra");
    }
}

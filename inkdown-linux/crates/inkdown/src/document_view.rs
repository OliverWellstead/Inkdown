//! The continuous page.
//!
//! Prose is typeset; clicking a block opens its Markdown source in place and
//! clicking away returns to the typeset view. Anchored charts, graphs and
//! images flow after their paragraph; absolute items and ink keep their page
//! coordinates.

use eframe::egui::{
    self, Align, Align2, Color32, CornerRadius, CursorIcon, FontFamily, FontId, Id, Pos2, Rect,
    Response, RichText, Sense, Stroke, TextEdit, Ui, Vec2,
};
use inkdown_core::markdown::{self, Alignment, Block, Inline};
use inkdown_core::mermaid;
use inkdown_core::models::{
    CanvasDocument, CanvasItem, ChartData, DrawingData, DrawingTool, ItemKind, PageMetrics,
};
use inkdown_core::repository::NotesRepository;
use std::collections::HashMap;
use std::ops::Range;
use uuid::Uuid;

use crate::theme::{hex, Palette};
use crate::{chart_view, graph_view, math_layout};

#[derive(Clone, Debug, PartialEq)]
pub enum DocAction {
    OpenNote(String),
    OpenUrl(String),
    BeginEdit(Uuid),
    EditChart(Uuid),
    EditGraph(Uuid),
    EditTextBox(Uuid),
    DeleteItem(Uuid),
    EraseStroke { id: Uuid, point: (f64, f64), tolerance: f64 },
    DuplicateItem(Uuid),
    /// Push an undo snapshot before a direct canvas transform.
    Snapshot,
    AddInk(DrawingData),
}

#[derive(Default)]
pub struct EditorState {
    pub editing: Option<Uuid>,
    pub buffer: String,
    pub focus_request: bool,
    pub selected: Vec<Uuid>,
    pub drag_origin: Option<Vec<(Uuid, f64, f64, f64, f64)>>,
    pub resize_origin: Option<(Uuid, f64, f64, f64, f64)>,
}

impl EditorState {
    pub fn is_editing(&self, id: Uuid) -> bool {
        self.editing == Some(id)
    }
}

#[derive(Clone, Debug, PartialEq)]
pub enum InkTool {
    Select,
    Lasso,
    Pen,
    Highlighter,
    Line,
    Arrow,
    Rectangle,
    Ellipse,
    Diamond,
    Eraser,
}

impl InkTool {
    pub fn drawing_tool(&self) -> Option<DrawingTool> {
        match self {
            Self::Pen => Some(DrawingTool::Pen),
            Self::Highlighter => Some(DrawingTool::Highlighter),
            Self::Line => Some(DrawingTool::Line),
            Self::Arrow => Some(DrawingTool::Arrow),
            Self::Rectangle => Some(DrawingTool::Rectangle),
            Self::Ellipse => Some(DrawingTool::Ellipse),
            Self::Diamond => Some(DrawingTool::Diamond),
            Self::Select | Self::Lasso | Self::Eraser => None,
        }
    }

    pub fn display_name(&self) -> &'static str {
        match self {
            Self::Select => "Select",
            Self::Lasso => "Lasso",
            Self::Pen => "Pen",
            Self::Highlighter => "Highlighter",
            Self::Line => "Line",
            Self::Arrow => "Arrow",
            Self::Rectangle => "Rectangle",
            Self::Ellipse => "Ellipse",
            Self::Diamond => "Diamond",
            Self::Eraser => "Eraser",
        }
    }

    pub const ALL: [Self; 10] = [
        Self::Select,
        Self::Lasso,
        Self::Pen,
        Self::Highlighter,
        Self::Line,
        Self::Arrow,
        Self::Rectangle,
        Self::Ellipse,
        Self::Diamond,
        Self::Eraser,
    ];
}

#[derive(Clone, Debug)]
pub struct InkState {
    pub tool: Option<InkTool>,
    pub color: Color32,
    pub width: f32,
    pub current: Option<DrawingData>,
    pub lasso_start: Option<Pos2>,
}

impl Default for InkState {
    fn default() -> Self {
        Self {
            tool: None,
            color: Color32::from_rgb(37, 34, 28),
            width: 2.5,
            current: None,
            lasso_start: None,
        }
    }
}

#[derive(Default)]
pub struct TextureCache {
    entries: HashMap<String, Option<egui::TextureHandle>>,
    failed: std::collections::HashSet<String>,
}

impl TextureCache {
    pub fn get(
        &mut self,
        ctx: &egui::Context,
        repo: &NotesRepository,
        name: &str,
    ) -> Option<egui::TextureHandle> {
        if let Some(entry) = self.entries.get(name) {
            return entry.clone();
        }
        if self.failed.contains(name) {
            return None;
        }
        let path = repo.resolve_image(name).or_else(|| {
            let candidate = std::path::Path::new(name);
            candidate.exists().then(|| candidate.to_path_buf())
        });
        let Some(path) = path else {
            self.failed.insert(name.to_string());
            return None;
        };
        let Ok(bytes) = std::fs::read(&path) else {
            self.failed.insert(name.to_string());
            return None;
        };
        let Ok(image) = image::load_from_memory(&bytes) else {
            self.failed.insert(name.to_string());
            return None;
        };
        let rgba = image.to_rgba8();
        let size = [rgba.width() as usize, rgba.height() as usize];
        let color_image = egui::ColorImage::from_rgba_unmultiplied(size, rgba.as_raw());
        let texture = ctx.load_texture(name, color_image, egui::TextureOptions::LINEAR);
        self.entries.insert(name.to_string(), Some(texture.clone()));
        Some(texture)
    }
}

pub struct DocResponse {
    pub changed: bool,
    pub actions: Vec<DocAction>,
    pub scale: f32,
}

pub fn commit_edit(document: &mut CanvasDocument, editor: &mut EditorState) -> bool {
    let Some(id) = editor.editing.take() else { return false };
    let buffer = std::mem::take(&mut editor.buffer);
    if let Some(item) = document.item_mut(id) {
        if let Some(paragraph) = item.paragraph_data_mut() {
            if paragraph.markdown != buffer {
                paragraph.markdown = buffer;
                document.updated_at = chrono::Utc::now();
                return true;
            }
        }
    }
    false
}

pub fn begin_edit(document: &CanvasDocument, editor: &mut EditorState, id: Uuid) -> bool {
    let Some(item) = document.item(id) else { return false };
    let Some(paragraph) = item.paragraph_data() else { return false };
    editor.editing = Some(id);
    editor.buffer = paragraph.markdown.clone();
    editor.focus_request = true;
    true
}

#[allow(clippy::too_many_arguments)]
pub fn show(
    ui: &mut Ui,
    document: &mut CanvasDocument,
    editor: &mut EditorState,
    textures: &mut TextureCache,
    repo: &NotesRepository,
    palette: &Palette,
    zoom: f32,
    ink: &mut InkState,
    scroll_to: Option<Uuid>,
) -> DocResponse {
    let mut response = DocResponse { changed: false, actions: Vec::new(), scale: 1.0 };
    let available = ui.available_width();
    let base = (available - 110.0).clamp(280.0, 720.0) * palette.reading_aid.measure_scale();
    let content_width = base * zoom.clamp(0.6, 2.0);
    let scale = content_width / PageMetrics::COLUMN_WIDTH as f32;
    response.scale = scale;
    let side_margin = ((available - content_width) / 2.0).max(22.0);

    let page_x = ui.cursor().left() + side_margin - PageMetrics::MARGIN as f32 * scale;
    let page_y = ui.cursor().top() + 28.0 - PageMetrics::MARGIN as f32 * scale;

    // The paper sits behind every block. Its height grows with the note so the
    // page reads as one continuous sheet rather than a fixed viewport.
    let paper_height = ((document.max_content_y() + PageMetrics::MARGIN * 3.0) * scale as f64)
        .max(PageMetrics::HEIGHT as f64 * scale as f64) as f32;
    let paper_rect = Rect::from_min_size(
        Pos2::new(page_x, page_y),
        Vec2::new(PageMetrics::WIDTH as f32 * scale, paper_height),
    );
    let painter = ui.painter();
    painter.rect_filled(
        paper_rect.translate(Vec2::new(0.0, 4.0)),
        2.0,
        Color32::from_black_alpha(18),
    );
    painter.rect(
        paper_rect,
        2.0,
        palette.note_paper(),
        Stroke::new(1.0_f32, palette.border),
        egui::StrokeKind::Inside,
    );

    let paragraphs: Vec<(Uuid, String)> = document
        .paragraphs_sorted()
        .iter()
        .map(|item| {
            (
                item.id,
                item.paragraph_data().map(|p| p.markdown.clone()).unwrap_or_default(),
            )
        })
        .collect();
    let anchored: Vec<(Uuid, Uuid, f64)> = document
        .items
        .iter()
        .filter_map(|item| item.anchor.map(|a| (item.id, a.paragraph_id, a.offset_y)))
        .collect();
    let mut anchor_positions: HashMap<Uuid, Pos2> = HashMap::new();
    let mut rendered: Vec<Uuid> = Vec::new();
    let mut target_rect = None;

    ui.horizontal_top(|ui| {
        ui.add_space(side_margin);
        ui.vertical(|ui| {
            ui.set_max_width(content_width);
            ui.add_space(28.0);

            let title = TextEdit::singleline(&mut document.title)
                .id(Id::new(("note-title", document.id)))
                .frame(false)
                .desired_width(content_width)
                .font(FontId::new(
                    (30.0 * scale.clamp(0.82, 1.3)).max(23.0),
                    FontFamily::Name("serif".into()),
                ))
                .margin(egui::Margin::symmetric(0, 2))
                .text_color(palette.ink)
                .hint_text("Untitled");
            if ui.add(title).changed() {
                document.updated_at = chrono::Utc::now();
                response.changed = true;
            }
            ui.add_space(3.0);
            ui.horizontal(|ui| {
                ui.label(
                    RichText::new(format!(
                        "{} words",
                        document.word_count()
                    ))
                    .small()
                    .color(palette.faint),
                );
                if document.favorite() {
                    ui.label(RichText::new("★").small().color(palette.series(4)));
                }
                if document.pinned() {
                    ui.label(RichText::new("▴ pinned").small().color(palette.faint));
                }
            });
            ui.add_space(16.0);

            for (id, source) in &paragraphs {
                let top = ui.cursor().top();
                let left = ui.cursor().left();
                anchor_positions.insert(*id, Pos2::new(left, top));
                if scroll_to == Some(*id) {
                    target_rect = Some(Rect::from_min_size(
                        Pos2::new(left, top),
                        Vec2::new(content_width, 64.0),
                    ));
                }

                let clicked = if editor.is_editing(*id) {
                    let outcome = render_editor(ui, *id, editor, palette, content_width);
                    if outcome.finish {
                        response.changed |= commit_edit(document, editor);
                    }
                    false
                } else {
                    if ui.input(|i| i.key_pressed(egui::Key::Escape)) {
                        let _ = commit_edit(document, editor);
                    }
                    let result = render_paragraph(
                        ui,
                        document,
                        *id,
                        source,
                        textures,
                        repo,
                        palette,
                        content_width,
                        scale,
                    );
                    response.changed |= result.changed;
                    response.actions.extend(result.actions);
                    result.clicked
                };
                if clicked {
                    response.changed |= commit_edit(document, editor);
                    editor.selected.clear();
                    begin_edit(document, editor, *id);
                    response.actions.push(DocAction::BeginEdit(*id));
                }
                ui.add_space(12.0 * palette.reading_aid.spacing_scale());

                for (float_id, _anchor, _offset) in anchored
                    .iter()
                    .filter(|(_, anchor, offset)| anchor == id && offset.abs() <= 2.0)
                {
                    render_float_flow(
                        ui,
                        document,
                        *float_id,
                        textures,
                        repo,
                        palette,
                        content_width,
                        &mut response,
                    );
                    rendered.push(*float_id);
                }
            }

            if let Some(rect) = target_rect {
                ui.scroll_to_rect(rect, Some(Align::Center));
            }

            let flow_bottom = ui.cursor().top();
            let page_rect = Rect::from_min_max(
                Pos2::new(page_x, page_y),
                Pos2::new(
                    page_x + PageMetrics::WIDTH as f32 * scale,
                    (flow_bottom + 360.0).max(page_y + PageMetrics::HEIGHT as f32 * scale),
                ),
            );

            // Absolute items keep their stored page coordinates; anchored
            // items with a deliberate offset start at their anchor.
            let mut float_responses = Vec::new();
            for item in document.items.clone() {
                if item.is_paragraph() || item.is_drawing() || rendered.contains(&item.id) {
                    continue;
                }
                let origin = item
                    .anchor
                    .and_then(|anchor| anchor_positions.get(&anchor.paragraph_id).map(|p| (p.y, anchor.offset_y)))
                    .map(|(y, offset)| y + offset as f32 * scale)
                    .unwrap_or(page_y + item.y as f32 * scale);
                let rect = Rect::from_min_size(
                    Pos2::new(page_x + item.x as f32 * scale, origin),
                    Vec2::new(
                        (item.width as f32 * scale).max(140.0),
                        (item.height as f32 * scale).max(90.0),
                    ),
                );
                let interaction = render_float_absolute(
                    ui,
                    &item,
                    rect,
                    textures,
                    repo,
                    palette,
                    &mut response,
                );
                float_responses.push((item.id, rect, interaction));
            }

            let shift = ui.input(|input| input.modifiers.shift);
            for (id, rect, interaction) in &float_responses {
                let locked = document.item(*id).map(|item| item.is_locked()).unwrap_or(false);
                if interaction.clicked() {
                    if shift {
                        if let Some(index) = editor.selected.iter().position(|selected| selected == id) {
                            editor.selected.remove(index);
                        } else {
                            editor.selected.push(*id);
                        }
                    } else {
                        editor.selected = vec![*id];
                    }
                }
                if interaction.drag_started() && !locked {
                    if !editor.selected.contains(id) {
                        editor.selected = vec![*id];
                    }
                    editor.drag_origin = Some(
                        document
                            .items
                            .iter()
                            .filter(|item| {
                                editor.selected.contains(&item.id)
                                    && item.anchor.is_none()
                                    && !item.is_locked()
                            })
                            .map(|item| (item.id, item.x, item.y, item.width, item.height))
                            .collect(),
                    );
                    response.actions.push(DocAction::Snapshot);
                } else if interaction.dragged() && !locked {
                    if let Some(origins) = editor.drag_origin.clone() {
                        let delta = interaction.drag_delta() / scale.max(0.1);
                        let snap = |value: f64| (value / 8.0).round() * 8.0;
                        for (item_id, x, y, _, _) in origins {
                            if let Some(item) = document.item_mut(item_id) {
                                item.x = snap(x + delta.x as f64);
                                item.y = snap(y + delta.y as f64);
                            }
                        }
                        response.changed = true;
                    }
                }
                if interaction.drag_stopped() {
                    editor.drag_origin = None;
                }
                if editor.selected.contains(id) {
                    ui.painter().rect_stroke(
                        *rect,
                        CornerRadius::same(3),
                        Stroke::new(1.6_f32, palette.accent),
                        egui::StrokeKind::Outside,
                    );
                }
            }

            if editor.selected.len() == 1 {
                let id = editor.selected[0];
                if let Some(item) = document.item(id).cloned() {
                    if item.anchor.is_none() && !item.is_locked() {
                        let origin = page_y + item.y as f32 * scale;
                        let rect = Rect::from_min_size(
                            Pos2::new(page_x + item.x as f32 * scale, origin),
                            Vec2::new(
                                (item.width as f32 * scale).max(140.0),
                                (item.height as f32 * scale).max(90.0),
                            ),
                        );
                        let handle = Rect::from_center_size(
                            rect.right_bottom(),
                            Vec2::splat(12.0),
                        );
                        let handle_response = ui.interact(
                            handle,
                            Id::new(("resize-float", id)),
                            Sense::drag(),
                        );
                        ui.painter().rect_filled(handle, 2.0, palette.accent);
                        if handle_response.hovered() {
                            ui.ctx().set_cursor_icon(CursorIcon::ResizeNwSe);
                        }
                        if handle_response.drag_started() {
                            editor.resize_origin = Some((id, item.x, item.y, item.width, item.height));
                            response.actions.push(DocAction::Snapshot);
                        } else if handle_response.dragged() {
                            if let Some((_, x, y, width, height)) = editor.resize_origin {
                                let delta = handle_response.drag_delta() / scale.max(0.1);
                                let snap = |value: f64| (value / 8.0).round() * 8.0;
                                if let Some(item) = document.item_mut(id) {
                                    item.x = x;
                                    item.y = y;
                                    item.width = snap(width + delta.x as f64).max(120.0);
                                    item.height = snap(height + delta.y as f64).max(80.0);
                                }
                                response.changed = true;
                            }
                        }
                        if handle_response.drag_stopped() {
                            editor.resize_origin = None;
                        }
                    }
                }
            }

            paint_ink(ui, document, page_x, page_y, scale);
            if let Some(current) = &ink.current {
                paint_drawing(ui.painter(), current, page_x, page_y, scale, 0.7);
            }
            handle_ink_input(
                ui,
                document,
                editor,
                ink,
                page_rect,
                page_x,
                page_y,
                scale,
                &mut response,
            );
            ui.add_space((page_rect.bottom() - ui.cursor().top()).max(120.0));
        });
    });

    let edit_active = editor.editing.is_some();
    let pointer_pressed = ui.input(|i| i.pointer.any_pressed());
    if edit_active && pointer_pressed && !ui.ctx().is_pointer_over_area() {
        response.changed |= commit_edit(document, editor);
    }
    response
}

struct EditorOutcome {
    finish: bool,
}

fn render_editor(
    ui: &mut Ui,
    id: Uuid,
    editor: &mut EditorState,
    palette: &Palette,
    width: f32,
) -> EditorOutcome {
    let editor_id = Id::new(("paragraph-editor", id));
    let mut layouter = |ui: &Ui, text: &str, wrap_width: f32| {
        let job = editor_job(text, wrap_width, palette);
        ui.fonts(|fonts| fonts.layout_job(job))
    };
    let output = TextEdit::multiline(&mut editor.buffer)
        .id(editor_id)
        .frame(false)
        .desired_width(width)
        .desired_rows(1)
        .margin(egui::Margin::symmetric(0, 2))
        .layouter(&mut layouter)
        .text_color(palette.ink)
        .show(ui);
    if editor.focus_request {
        output.response.request_focus();
        editor.focus_request = false;
    }
    let escape = ui.input(|i| i.key_pressed(egui::Key::Escape));
    let commit_keys = ui.input(|i| i.modifiers.command && i.key_pressed(egui::Key::Enter));
    if escape || commit_keys || output.response.lost_focus() {
        return EditorOutcome { finish: true };
    }
    EditorOutcome { finish: false }
}

fn editor_job(text: &str, wrap_width: f32, palette: &Palette) -> egui::text::LayoutJob {
    let mut job = egui::text::LayoutJob::default();
    job.wrap.max_width = wrap_width;
    let size = 16.0 * palette.reading_aid.size_scale();
    let parts: Vec<&str> = text.split('\n').collect();
    for (index, line) in parts.iter().enumerate() {
        let trimmed = line.trim_start();
        let heading = trimmed.chars().take_while(|c| *c == '#').count();
        let (font_size, color) = if heading > 0 && trimmed[heading..].starts_with(' ') {
            (size * (1.55 - heading as f32 * 0.07).max(1.0), palette.ink)
        } else if trimmed.starts_with("```") || trimmed.starts_with("$$") {
            (size * 0.92, palette.accent)
        } else {
            (size, palette.ink)
        };
        let font = if trimmed.starts_with('`') || trimmed.starts_with("    ") {
            FontId::monospace(font_size * 0.92)
        } else {
            palette.prose_font(font_size)
        };
        job.append(
            line,
            0.0,
            egui::TextFormat {
                font_id: font,
                color,
                line_height: Some(font_size * 1.55 * palette.reading_aid.line_scale()),
                extra_letter_spacing: font_size * palette.reading_aid.tracking(),
                ..Default::default()
            },
        );
        if index + 1 < parts.len() {
            job.append("\n", 0.0, egui::TextFormat::default());
        }
    }
    job
}

// ---------------------------------------------------------------------------
// Paragraph blocks
// ---------------------------------------------------------------------------

struct ParagraphRender {
    clicked: bool,
    changed: bool,
    actions: Vec<DocAction>,
}

struct PaintedText {
    rect: Rect,
    response: Response,
    links: Vec<(Range<usize>, DocAction)>,
    galley: std::sync::Arc<egui::Galley>,
}

#[allow(clippy::too_many_arguments)]
fn render_paragraph(
    ui: &mut Ui,
    document: &mut CanvasDocument,
    id: Uuid,
    source: &str,
    textures: &mut TextureCache,
    repo: &NotesRepository,
    palette: &Palette,
    width: f32,
    scale: f32,
) -> ParagraphRender {
    let mut result = ParagraphRender { clicked: false, changed: false, actions: Vec::new() };
    let blocks = markdown::parse(source);
    let text_size = 16.0 * scale.clamp(0.82, 1.5) * palette.reading_aid.size_scale();

    if blocks.is_empty() {
        let (rect, response) = ui.allocate_exact_size(Vec2::new(width, 30.0), Sense::click());
        ui.painter().text(
            rect.left_top() + Vec2::new(2.0, 4.0),
            Align2::LEFT_TOP,
            "Click to write…",
            palette.prose_font(15.0),
            palette.faint,
        );
        result.clicked = response.clicked();
        return result;
    }

    // Tasks are numbered across every list in the paragraph, matching
    // `markdown::toggle_task`, which scans the paragraph as one document.
    let mut task_counter = 0usize;
    for (block_index, block) in blocks.into_iter().enumerate() {
        let block_id = Id::new(("block", id, block_index));
        let ordered = matches!(&block, Block::OrderedList(_));
        match block {
            Block::Heading { level, text } => {
                ui.add_space(if level <= 2 { 16.0 } else { 9.0 });
                let size = match level {
                    1 => 29.0,
                    2 => 23.0,
                    3 => 19.0,
                    4 => 16.5,
                    _ => 15.5,
                } * scale.clamp(0.82, 1.5);
                let painted = paint_inline(ui, &text, palette, size, width, block_id, true);
                if painted.response.clicked() {
                    result.clicked = true;
                    resolve_links(ui, &painted, &mut result);
                }
                ui.add_space(4.0);
            }
            Block::Paragraph(text) => {
                ui.add_space(3.0);
                let painted = paint_inline(ui, &text, palette, text_size, width, block_id, false);
                if painted.response.clicked() {
                    result.clicked = true;
                    resolve_links(ui, &painted, &mut result);
                }
                ui.add_space(2.0);
            }
            Block::BulletList(items) | Block::OrderedList(items) => {
                for (index, item) in items.iter().enumerate() {
                    ui.horizontal_top(|ui| {
                        ui.add_space(12.0 + item.level as f32 * 16.0);
                        let marker = if ordered {
                            format!("{}.", item.number.unwrap_or(index + 1))
                        } else {
                            "•".to_string()
                        };
                        let (marker_rect, _) =
                            ui.allocate_exact_size(Vec2::new(18.0, 20.0), Sense::hover());
                        ui.painter().text(
                            marker_rect.right_top(),
                            Align2::RIGHT_TOP,
                            &marker,
                            palette.prose_font(14.0),
                            palette.muted,
                        );
                        if let Some(checked) = item.checked {
                            let (check_rect, check_response) =
                                ui.allocate_exact_size(Vec2::new(18.0, 18.0), Sense::click());
                            let center = check_rect.center();
                            ui.painter().rect(
                                Rect::from_center_size(center, Vec2::new(13.0, 13.0)),
                                CornerRadius::same(3),
                                if checked { palette.accent } else { palette.paper },
                                Stroke::new(1.2_f32, palette.muted),
                                egui::StrokeKind::Inside,
                            );
                            if checked {
                                ui.painter().line_segment(
                                    [center + Vec2::new(-4.0, 0.0), center + Vec2::new(-1.0, 3.0)],
                                    Stroke::new(1.6_f32, palette.paper),
                                );
                                ui.painter().line_segment(
                                    [center + Vec2::new(-1.0, 3.0), center + Vec2::new(4.0, -3.5)],
                                    Stroke::new(1.6_f32, palette.paper),
                                );
                            }
                            if check_response.clicked() {
                                if let Some(updated) = markdown::toggle_task(source, task_counter) {
                                    if let Some(item) = document.item_mut(id) {
                                        if let Some(paragraph) = item.paragraph_data_mut() {
                                            paragraph.markdown = updated;
                                            result.changed = true;
                                        }
                                    }
                                }
                            }
                            task_counter += 1;
                        }
                        let painted = paint_inline(
                            ui,
                            &item.text,
                            palette,
                            text_size,
                            (width - 66.0).max(80.0),
                            Id::new((block_id, index)),
                            false,
                        );
                        if painted.response.clicked() {
                            result.clicked = true;
                            resolve_links(ui, &painted, &mut result);
                        }
                    });
                    ui.add_space(3.0);
                }
                ui.add_space(5.0);
            }
            Block::Quote(text) => {
                ui.horizontal_top(|ui| {
                    let (bar, _) = ui.allocate_exact_size(Vec2::new(3.0, 22.0), Sense::hover());
                    ui.painter().rect_filled(bar, 2.0, palette.accent.gamma_multiply(0.55));
                    ui.add_space(10.0);
                    let painted = paint_inline(
                        ui,
                        &text,
                        palette,
                        text_size,
                        (width - 30.0).max(80.0),
                        Id::new((block_id, "quote")),
                        false,
                    );
                    if painted.response.clicked() {
                        result.clicked = true;
                        resolve_links(ui, &painted, &mut result);
                    }
                });
                ui.add_space(5.0);
            }
            Block::Callout { kind, title, text, .. } => {
                let color = callout_color(&kind, palette);
                let inner_width = (width - 28.0).max(80.0);
                let job = inline_job(&text, palette, 15.0 * scale.clamp(0.82, 1.4), inner_width, false);
                let galley = ui.fonts(|fonts| fonts.layout_job(job.job));
                let height = galley.size().y + 44.0;
                let (rect, response) =
                    ui.allocate_exact_size(Vec2::new(width, height), Sense::click());
                ui.painter().rect(
                    rect,
                    CornerRadius::same(7),
                    color.gamma_multiply(0.10),
                    Stroke::new(1.0_f32, color.gamma_multiply(0.4)),
                    egui::StrokeKind::Inside,
                );
                ui.painter().text(
                    rect.left_top() + Vec2::new(14.0, 11.0),
                    Align2::LEFT_TOP,
                    &title,
                    FontId::proportional(13.5),
                    color,
                );
                ui.painter()
                    .galley(rect.left_top() + Vec2::new(14.0, 32.0), galley, palette.ink);
                if response.clicked() {
                    result.clicked = true;
                }
                ui.add_space(7.0);
            }
            Block::Code { language, content } => {
                let job = code_job(&content, palette, 13.0 * scale.clamp(0.85, 1.2));
                let galley = ui.fonts(|fonts| fonts.layout_job(job));
                let height = galley.size().y + 26.0;
                let (rect, response) =
                    ui.allocate_exact_size(Vec2::new(width, height), Sense::click());
                ui.painter().rect_filled(rect, 6.0, palette.panel);
                if let Some(language) = &language {
                    ui.painter().text(
                        rect.left_top() + Vec2::new(12.0, 6.0),
                        Align2::LEFT_TOP,
                        language,
                        FontId::monospace(9.5),
                        palette.faint,
                    );
                }
                ui.painter().galley(
                    rect.left_top() + Vec2::new(12.0, if language.is_some() { 20.0 } else { 12.0 }),
                    galley,
                    palette.ink,
                );
                if response.clicked() {
                    result.clicked = true;
                }
                ui.add_space(7.0);
            }
            Block::Rule => {
                let (rect, _) = ui.allocate_exact_size(Vec2::new(width, 18.0), Sense::hover());
                ui.painter().line_segment(
                    [Pos2::new(rect.left(), rect.center().y), Pos2::new(rect.right(), rect.center().y)],
                    Stroke::new(1.0_f32, palette.border),
                );
            }
            Block::Math(text) => {
                let font_size = 19.0 * scale.clamp(0.82, 1.5);
                let height = math_layout::estimate_height(&text, font_size);
                let (rect, response) =
                    ui.allocate_exact_size(Vec2::new(width, height), Sense::click());
                math_layout::draw(
                    ui.painter(),
                    rect.left_top() + Vec2::new(4.0, 4.0),
                    rect.width() - 8.0,
                    &text,
                    font_size,
                    palette.ink,
                );
                if response.clicked() {
                    result.clicked = true;
                }
                ui.add_space(7.0);
            }
            Block::Table { headers, alignments, rows, .. } => {
                render_table(ui, &headers, &alignments, &rows, palette, width, scale);
                ui.add_space(7.0);
            }
            Block::Image { alt, source } => {
                ui.add_space(5.0);
                render_image_block(ui, textures, repo, &source, &alt, palette, width, scale);
            }
            Block::Embed(name) => {
                let (rect, response) = ui.allocate_exact_size(Vec2::new(width, 46.0), Sense::click());
                ui.painter().rect_filled(rect, 5.0, palette.panel);
                ui.painter().text(
                    rect.left_center() + Vec2::new(12.0, 0.0),
                    Align2::LEFT_CENTER,
                    if is_image_name(&name) {
                        format!("Embedded image · {name}")
                    } else {
                        format!("Embedded note · {name}")
                    },
                    FontId::proportional(13.0),
                    palette.accent,
                );
                if response.clicked() {
                    result.actions.push(DocAction::OpenNote(name));
                }
                ui.add_space(5.0);
            }
            Block::Mermaid(text) => {
                if let Some(diagram) = mermaid::layout(&text) {
                    paint_mermaid(ui, &diagram, palette, width);
                } else {
                    let job = code_job(&text, palette, 12.0);
                    let galley = ui.fonts(|fonts| fonts.layout_job(job));
                    let (rect, _) = ui.allocate_exact_size(
                        Vec2::new(width, galley.size().y + 34.0),
                        Sense::hover(),
                    );
                    ui.painter().rect_filled(rect, 6.0, palette.panel);
                    ui.painter().text(
                        rect.left_top() + Vec2::new(12.0, 8.0),
                        Align2::LEFT_TOP,
                        "Mermaid source (this diagram kind is not laid out natively)",
                        FontId::proportional(10.5),
                        palette.faint,
                    );
                    ui.painter()
                        .galley(rect.left_top() + Vec2::new(12.0, 26.0), galley, palette.muted);
                }
            }
            Block::Footnote { id, text } => {
                ui.horizontal_top(|ui| {
                    ui.label(
                        RichText::new(format!("^{id}"))
                            .small()
                            .color(palette.accent),
                    );
                    let painted = paint_inline(
                        ui,
                        &text,
                        palette,
                        13.0 * scale.clamp(0.82, 1.3),
                        (width - 30.0).max(80.0),
                        Id::new((block_id, "footnote")),
                        false,
                    );
                    if painted.response.clicked() {
                        result.clicked = true;
                        resolve_links(ui, &painted, &mut result);
                    }
                });
                ui.add_space(6.0);
            }
            Block::Html(text) => {
                let plain = strip_tags(&inkdown_core::export::sanitize_html(&text));
                let job = code_job(&plain, palette, 12.0);
                let galley = ui.fonts(|fonts| fonts.layout_job(job));
                let (rect, _) = ui.allocate_exact_size(
                    Vec2::new(width, galley.size().y + 22.0),
                    Sense::hover(),
                );
                ui.painter().rect_filled(rect, 5.0, palette.panel);
                ui.painter()
                    .galley(rect.left_top() + Vec2::new(10.0, 10.0), galley, palette.muted);
            }
        }
    }
    result
}

fn paint_mermaid(
    ui: &mut Ui,
    diagram: &mermaid::Flowchart,
    palette: &Palette,
    width: f32,
) {
    let scale = (width as f64 / diagram.width).min(1.0).max(0.35);
    let height = (diagram.height * scale) as f32;
    let (rect, _) = ui.allocate_exact_size(Vec2::new(width, height.max(90.0)), Sense::hover());
    let painter = ui.painter();
    painter.rect_filled(rect, 6.0, palette.panel);
    let offset = rect.min + Vec2::new(6.0, 6.0);
    let map = |x: f64, y: f64| offset + Vec2::new((x * scale) as f32, (y * scale) as f32);
    for edge in &diagram.edges {
        let Some(((from_x, from_y), (to_x, to_y))) = mermaid::edge_points(diagram, edge) else {
            continue;
        };
        let start = map(from_x, from_y);
        let end = map(to_x, to_y);
        let color = if edge.dotted {
            palette.faint
        } else {
            palette.muted
        };
        painter.line_segment(
            [start, end],
            Stroke::new(if edge.thick { 2.0_f32 } else { 1.1_f32 }, color),
        );
        let direction = (end - start).normalized();
        let normal = Vec2::new(-direction.y, direction.x);
        let base = end - direction * 8.0;
        painter.add(egui::Shape::convex_polygon(
            vec![end, base + normal * 3.5, base - normal * 3.5],
            color,
            Stroke::NONE,
        ));
        if !edge.label.is_empty() {
            painter.text(
                start + (end - start) * 0.5 + normal * 8.0,
                Align2::CENTER_CENTER,
                &edge.label,
                FontId::proportional((10.0 * scale as f32).max(8.0)),
                palette.faint,
            );
        }
    }
    for node in &diagram.nodes {
        let min = map(node.x, node.y);
        let size = Vec2::new(
            (node.width * scale) as f32,
            (node.height * scale) as f32,
        );
        let node_rect = Rect::from_min_size(min, size);
        let stroke = Stroke::new(1.1_f32, palette.border);
        match node.shape {
            mermaid::NodeShape::Rectangle => {
                painter.rect(node_rect, 4.0, palette.paper, stroke, egui::StrokeKind::Inside);
            }
            mermaid::NodeShape::Rounded => {
                painter.rect(node_rect, 9.0, palette.paper, stroke, egui::StrokeKind::Inside);
            }
            mermaid::NodeShape::Stadium => {
                painter.rect(
                    node_rect,
                    (size.y / 2.0).max(4.0),
                    palette.paper,
                    stroke,
                    egui::StrokeKind::Inside,
                );
            }
            mermaid::NodeShape::Diamond => {
                let points = vec![
                    Pos2::new(node_rect.center().x, node_rect.top()),
                    Pos2::new(node_rect.right(), node_rect.center().y),
                    Pos2::new(node_rect.center().x, node_rect.bottom()),
                    Pos2::new(node_rect.left(), node_rect.center().y),
                ];
                painter.add(egui::Shape::convex_polygon(points, palette.paper, stroke));
            }
        }
        let font_size = ((node.height * scale) as f32 * 0.30).clamp(8.0, 14.0);
        painter.text(
            node_rect.center(),
            Align2::CENTER_CENTER,
            &node.label,
            FontId::proportional(font_size),
            palette.ink,
        );
    }
}

fn resolve_links(_ui: &Ui, painted: &PaintedText, result: &mut ParagraphRender) {
    if painted.links.is_empty() {
        return;
    }
    let pointer = painted.response.interact_pointer_pos();
    if let Some(pointer) = pointer {
        if let Some(action) = hit_link(painted, pointer) {
            result.actions.push(action);
            result.clicked = false;
        }
    }
}

fn hit_link(painted: &PaintedText, pointer: Pos2) -> Option<DocAction> {
    let cursor = painted.galley.cursor_from_pos(pointer - painted.rect.min);
    let index = cursor.ccursor.index;
    painted
        .links
        .iter()
        .find(|(range, _)| range.contains(&index))
        .map(|(_, action)| action.clone())
}

fn paint_inline(
    ui: &mut Ui,
    source: &str,
    palette: &Palette,
    size: f32,
    width: f32,
    id: Id,
    heading: bool,
) -> PaintedText {
    let inline = inline_job(source, palette, size, width, heading);
    let galley = ui.fonts(|fonts| fonts.layout_job(inline.job));
    let size_vec = Vec2::new(width.max(galley.size().x), galley.size().y);
    let (rect, response) = ui.allocate_exact_size(size_vec, Sense::click());
    ui.painter()
        .galley(rect.left_top(), galley.clone(), palette.ink);
    let _ = id;
    PaintedText { rect, response, links: inline.links, galley }
}

fn inline_job(
    source: &str,
    palette: &Palette,
    size: f32,
    width: f32,
    heading: bool,
) -> InlineLayout {
    let mut layout = InlineLayout::default();
    layout.job.wrap.max_width = width;
    layout.job.wrap.break_anywhere = false;
    let tokens = markdown::parse_inline(source);
    append_inline(&mut layout, &tokens, palette, size, heading, false, false);
    layout
}

#[derive(Default)]
struct InlineLayout {
    job: egui::text::LayoutJob,
    links: Vec<(Range<usize>, DocAction)>,
}

fn append_inline(
    layout: &mut InlineLayout,
    tokens: &[Inline],
    palette: &Palette,
    size: f32,
    heading: bool,
    italic: bool,
    bold: bool,
) {
    for token in tokens {
        match token {
            Inline::Text(text) => append_text(layout, text, palette, size, heading, italic, bold),
            Inline::Emphasis(children) => append_inline(layout, children, palette, size, heading, true, bold),
            Inline::Strong(children) => append_inline(layout, children, palette, size, heading, italic, true),
            Inline::Strike(children) => {
                let start = layout.job.sections.len();
                append_inline(layout, children, palette, size, heading, italic, bold);
                for section in &mut layout.job.sections[start..] {
                    section.format.strikethrough = Stroke::new(1.0_f32, palette.muted);
                }
            }
            Inline::Highlight(children) => {
                let start = layout.job.sections.len();
                append_inline(layout, children, palette, size, heading, italic, bold);
                for section in &mut layout.job.sections[start..] {
                    section.format.background = palette.highlight;
                }
            }
            Inline::Code(text) => {
                layout.job.append(
                    text,
                    0.0,
                    egui::TextFormat {
                        font_id: FontId::monospace(size * 0.9),
                        color: palette.accent,
                        background: palette.panel,
                        ..Default::default()
                    },
                );
            }
            Inline::Math(text) => {
                let text = math_layout::inline_text(text);
                layout.job.append(
                    &text,
                    0.0,
                    egui::TextFormat {
                        font_id: palette.math_font(size * 1.02),
                        color: palette.ink,
                        italics: true,
                        ..Default::default()
                    },
                );
            }
            Inline::Link { text, destination } => {
                let start = layout.job.text.chars().count();
                let section_start = layout.job.sections.len();
                append_inline(layout, text, palette, size, heading, italic, bold);
                let end = layout.job.text.chars().count();
                for section in &mut layout.job.sections[section_start..] {
                    section.format.color = palette.accent;
                    section.format.underline = Stroke::new(1.0_f32, palette.accent);
                }
                layout
                    .links
                    .push((start..end, DocAction::OpenUrl(destination.clone())));
            }
            Inline::Wiki { target, alias } => {
                let start = layout.job.text.chars().count();
                let label = alias.as_deref().unwrap_or(target);
                layout.job.append(
                    label,
                    0.0,
                    egui::TextFormat {
                        font_id: palette.prose_font(size),
                        color: palette.accent,
                        underline: Stroke::new(1.0_f32, palette.accent.gamma_multiply(0.6)),
                        ..Default::default()
                    },
                );
                let end = layout.job.text.chars().count();
                layout
                    .links
                    .push((start..end, DocAction::OpenNote(target.clone())));
            }
            Inline::Image { alt, .. } => append_text(layout, alt, palette, size * 0.9, heading, true, false),
            Inline::FootnoteRef(id) => {
                let start = layout.job.sections.len();
                append_text(
                    layout,
                    &format!("^{id}"),
                    palette,
                    size * 0.72,
                    heading,
                    false,
                    false,
                );
                for section in &mut layout.job.sections[start..] {
                    section.format.color = palette.accent;
                }
            }
        }
    }
}

fn append_text(
    layout: &mut InlineLayout,
    text: &str,
    palette: &Palette,
    size: f32,
    _heading: bool,
    italic: bool,
    bold: bool,
) {
    if text.is_empty() {
        return;
    }
    let font = if bold && !palette.reading_aid.is_enabled() {
        FontId::new(size, FontFamily::Name("serif-bold".into()))
    } else {
        palette.prose_font(size)
    };
    layout.job.append(
        text,
        0.0,
        egui::TextFormat {
            font_id: font,
            color: palette.ink,
            italics: italic,
            line_height: Some(size * 1.62 * palette.reading_aid.line_scale()),
            extra_letter_spacing: size * palette.reading_aid.tracking(),
            ..Default::default()
        },
    );
}

fn render_table(
    ui: &mut Ui,
    headers: &[String],
    alignments: &[Alignment],
    rows: &[Vec<String>],
    palette: &Palette,
    width: f32,
    scale: f32,
) {
    let columns = headers.len().max(1);
    let font = palette.prose_font(13.0 * scale.clamp(0.82, 1.3));
    let code_font = FontId::proportional(12.5);
    let mut natural = vec![46.0f32; columns];
    for (index, header) in headers.iter().enumerate() {
        natural[index] = natural[index].max(header.chars().count() as f32 * 7.6 + 22.0);
    }
    for row in rows {
        for (index, cell) in row.iter().enumerate().take(columns) {
            natural[index] = natural[index].max(cell.chars().count() as f32 * 7.1 + 22.0);
        }
    }
    let total: f32 = natural.iter().sum();
    let widths: Vec<f32> = natural.iter().map(|w| w / total * width).collect();
    let row_height = 27.0;
    let height = row_height * (rows.len() + 1) as f32;
    let (rect, _) = ui.allocate_exact_size(Vec2::new(width, height), Sense::hover());
    let painter = ui.painter();
    let mut y = rect.top();
    let all_rows: Vec<&[String]> = std::iter::once(headers).chain(rows.iter().map(|r| r.as_slice())).collect();
    for (row_index, row) in all_rows.iter().enumerate() {
        let mut x = rect.left();
        for (column_index, cell) in row.iter().enumerate().take(columns) {
            let cell_rect =
                Rect::from_min_size(Pos2::new(x, y), Vec2::new(widths[column_index], row_height));
            if row_index == 0 {
                painter.rect_filled(cell_rect, 0.0, palette.panel);
            }
            painter.rect_stroke(
                cell_rect,
                0.0,
                Stroke::new(1.0_f32, palette.border),
                egui::StrokeKind::Inside,
            );
            let alignment = alignments.get(column_index).copied().unwrap_or(Alignment::Left);
            let galley = painter.layout_no_wrap(
                cell.clone(),
                if row_index == 0 { code_font.clone() } else { font.clone() },
                palette.ink,
            );
            let text_x = match alignment {
                Alignment::Left => cell_rect.left() + 8.0,
                Alignment::Center => cell_rect.center().x - galley.size().x / 2.0,
                Alignment::Right => cell_rect.right() - 8.0 - galley.size().x,
            };
            painter.galley(
                Pos2::new(text_x, cell_rect.center().y - galley.size().y / 2.0),
                galley,
                palette.ink,
            );
            x += widths[column_index];
        }
        y += row_height;
    }
}

#[allow(clippy::too_many_arguments)]
fn render_image_block(
    ui: &mut Ui,
    textures: &mut TextureCache,
    repo: &NotesRepository,
    name: &str,
    alt: &str,
    palette: &Palette,
    width: f32,
    scale: f32,
) {
    let texture = textures.get(ui.ctx(), repo, name);
    if let Some(texture) = texture {
        let size = texture.size_vec2();
        let draw_width = width.min(size.x.max(80.0));
        let height = draw_width * size.y / size.x.max(1.0);
        let (rect, _) = ui.allocate_exact_size(Vec2::new(width, height), Sense::hover());
        let image_rect = Rect::from_min_size(rect.left_top(), Vec2::new(draw_width, height));
        ui.painter().image(
            texture.id(),
            image_rect,
            Rect::from_min_max(Pos2::ZERO, Pos2::new(1.0, 1.0)),
            Color32::WHITE,
        );
    } else {
        let height = 130.0 * scale.clamp(0.85, 1.3);
        let (rect, _) = ui.allocate_exact_size(Vec2::new(width, height), Sense::hover());
        ui.painter().rect_filled(rect, 5.0, palette.panel);
        ui.painter().text(
            rect.center(),
            Align2::CENTER_CENTER,
            if alt.is_empty() { format!("Missing image · {name}") } else { alt.to_string() },
            FontId::proportional(12.0),
            palette.muted,
        );
    }
}

fn code_job(source: &str, palette: &Palette, size: f32) -> egui::text::LayoutJob {
    let mut job = egui::text::LayoutJob::default();
    job.wrap.max_width = f32::INFINITY;
    let lines: Vec<&str> = source.lines().collect();
    for (index, line) in lines.iter().enumerate() {
        for (token, kind) in highlight(line) {
            let color = match kind {
                1 => palette.accent,
                2 => palette.series(5),
                3 => palette.series(2),
                4 => palette.muted,
                _ => palette.ink,
            };
            job.append(
                &token,
                0.0,
                egui::TextFormat {
                    font_id: FontId::monospace(size),
                    color,
                    line_height: Some(size * 1.5),
                    ..Default::default()
                },
            );
        }
        if index + 1 < lines.len() {
            job.append("\n", 0.0, egui::TextFormat::default());
        }
    }
    job
}

fn highlight(line: &str) -> Vec<(String, u8)> {
    let mut tokens = Vec::new();
    let mut word = String::new();
    let keywords = [
        "fn", "let", "mut", "const", "struct", "enum", "impl", "return", "if", "else", "for",
        "while", "match", "use", "mod", "pub", "class", "def", "import", "from", "function",
        "var", "int", "float", "double", "true", "false", "None", "null",
    ];
    let flush = |tokens: &mut Vec<(String, u8)>, word: &mut String| {
        if word.is_empty() {
            return;
        }
        let kind = if keywords.contains(&word.as_str()) {
            1
        } else if word.chars().all(|c| c.is_ascii_digit() || c == '.') {
            2
        } else {
            0
        };
        tokens.push((std::mem::take(word), kind));
    };
    for character in line.chars() {
        if character.is_alphanumeric() || character == '_' || character == '.' {
            word.push(character);
        } else {
            flush(&mut tokens, &mut word);
            tokens.push((
                character.to_string(),
                if "\"'".contains(character) { 3 } else { 4 },
            ));
        }
    }
    flush(&mut tokens, &mut word);
    tokens
}

fn strip_tags(source: &str) -> String {
    let mut output = String::new();
    let mut inside = false;
    for character in source.chars() {
        match character {
            '<' => inside = true,
            '>' => inside = false,
            other if !inside => output.push(other),
            _ => {}
        }
    }
    output.trim().to_string()
}

fn callout_color(kind: &str, palette: &Palette) -> Color32 {
    match kind {
        "tip" | "success" => palette.series(2),
        "warning" | "caution" => palette.series(6),
        "danger" | "error" | "bug" => palette.series(4),
        "question" | "help" => palette.series(5),
        _ => palette.accent,
    }
}

fn is_image_name(name: &str) -> bool {
    let lower = name.to_lowercase();
    inkdown_core::repository::IMAGE_EXTENSIONS
        .iter()
        .any(|extension| lower.ends_with(&format!(".{extension}")))
}

// ---------------------------------------------------------------------------
// Floats
// ---------------------------------------------------------------------------

#[allow(clippy::too_many_arguments)]
fn render_float_flow(
    ui: &mut Ui,
    document: &mut CanvasDocument,
    id: Uuid,
    textures: &mut TextureCache,
    repo: &NotesRepository,
    palette: &Palette,
    width: f32,
    response: &mut DocResponse,
) {
    let Some(kind) = document.item(id).map(|item| item.kind.clone()) else { return };
    match kind {
        ItemKind::chart(chart) => {
            let height = document
                .item(id)
                .map(|item| item.height as f32)
                .unwrap_or(300.0)
                .clamp(190.0, 520.0);
            render_chart_block(ui, id, &chart, palette, width, height, response);
        }
        ItemKind::graph(_) => {
            ui.add_space(8.0);
            let height = document
                .item(id)
                .map(|item| (item.height as f32).clamp(230.0, 560.0))
                .unwrap_or(300.0);
            let Some(item) = document.item_mut(id) else { return };
            if let Some(graph) = item.graph_data_mut() {
                graph_view::widget(ui, graph, palette, height);
            }
            ui.add_space(6.0);
        }
        ItemKind::image(image) => {
            ui.add_space(6.0);
            render_image_block(ui, textures, repo, &image.file_name, &image.alt_text, palette, width, 1.0);
            ui.add_space(6.0);
        }
        ItemKind::textBox(text_box) => {
            let (rect, child) = ui.allocate_exact_size(
                Vec2::new(width, (text_box.font_size as f32 * 4.0).max(70.0)),
                Sense::click(),
            );
            ui.painter().rect_filled(rect, 5.0, palette.panel);
            let job = inline_job(&text_box.text, palette, text_box.font_size as f32, rect.width() - 28.0, false);
            let galley = ui.fonts(|fonts| fonts.layout_job(job.job));
            ui.painter()
                .galley(rect.left_top() + Vec2::new(14.0, 12.0), galley, palette.ink);
            if child.double_clicked() {
                response.actions.push(DocAction::EditTextBox(id));
            }
            child.context_menu(|ui| {
                if ui.button("Edit text…").clicked() {
                    response.actions.push(DocAction::EditTextBox(id));
                    ui.close_menu();
                }
                if ui.button("Duplicate").clicked() {
                    response.actions.push(DocAction::DuplicateItem(id));
                    ui.close_menu();
                }
                if ui.button("Delete").clicked() {
                    response.actions.push(DocAction::DeleteItem(id));
                    ui.close_menu();
                }
            });
        }
        _ => {}
    }
}

fn render_chart_block(
    ui: &mut Ui,
    id: Uuid,
    chart: &ChartData,
    palette: &Palette,
    width: f32,
    height: f32,
    response: &mut DocResponse,
) {
    ui.add_space(8.0);
    let (rect, child) = ui.allocate_exact_size(Vec2::new(width, height), Sense::click());
    ui.painter().rect(
        rect,
        CornerRadius::same(6),
        palette.paper,
        Stroke::new(1.0_f32, palette.border),
        egui::StrokeKind::Inside,
    );
    chart_view::draw(
        ui.painter(),
        rect.shrink(6.0),
        chart,
        palette,
        &Default::default(),
    );
    if child.double_clicked() {
        response.actions.push(DocAction::EditChart(id));
    }
    child.context_menu(|ui| {
        if ui.button("Edit chart…").clicked() {
            response.actions.push(DocAction::EditChart(id));
            ui.close_menu();
        }
        if ui.button("Duplicate").clicked() {
            response.actions.push(DocAction::DuplicateItem(id));
            ui.close_menu();
        }
        if ui.button("Delete").clicked() {
            response.actions.push(DocAction::DeleteItem(id));
            ui.close_menu();
        }
    });
    ui.add_space(7.0);
}

#[allow(clippy::too_many_arguments)]
fn render_float_absolute(
    ui: &mut Ui,
    item: &CanvasItem,
    rect: Rect,
    textures: &mut TextureCache,
    repo: &NotesRepository,
    palette: &Palette,
    response: &mut DocResponse,
) -> Response {
    let painter = ui.painter();
    match &item.kind {
        ItemKind::chart(chart) => {
            painter.rect(
                rect,
                CornerRadius::same(5),
                palette.paper,
                Stroke::new(1.0_f32, palette.border),
                egui::StrokeKind::Inside,
            );
            chart_view::draw(painter, rect.shrink(5.0), chart, palette, &Default::default());
        }
        ItemKind::graph(graph) => {
            painter.rect_filled(rect, 5.0, palette.paper);
            graph_view::draw_static(painter, rect.shrink(4.0), graph, palette);
        }
        ItemKind::image(image) => {
            if let Some(texture) = textures.get(ui.ctx(), repo, &image.file_name) {
                painter.image(
                    texture.id(),
                    rect,
                    Rect::from_min_max(Pos2::ZERO, Pos2::new(1.0, 1.0)),
                    Color32::WHITE,
                );
            } else {
                painter.rect_filled(rect, 5.0, palette.panel);
                painter.text(
                    rect.center(),
                    Align2::CENTER_CENTER,
                    format!("Missing image · {}", image.file_name),
                    FontId::proportional(12.0),
                    palette.muted,
                );
            }
        }
        ItemKind::textBox(text_box) => {
            painter.rect_filled(rect, 5.0, palette.panel);
            let job = inline_job(
                &text_box.text,
                palette,
                (text_box.font_size as f32).min(28.0),
                (rect.width() - 20.0).max(60.0),
                false,
            );
            let galley = ui.fonts(|fonts| fonts.layout_job(job.job));
            painter.galley(rect.left_top() + Vec2::new(10.0, 8.0), galley, palette.ink);
        }
        _ => {}
    }
    let interaction = ui.interact(rect, Id::new(("float", item.id)), Sense::click());
    if interaction.double_clicked() {
        match &item.kind {
            ItemKind::chart(_) => response.actions.push(DocAction::EditChart(item.id)),
            ItemKind::graph(_) => response.actions.push(DocAction::EditGraph(item.id)),
            ItemKind::textBox(_) => response.actions.push(DocAction::EditTextBox(item.id)),
            _ => {}
        }
    }
    let menu_response = interaction.clone();
    menu_response.context_menu(|ui| {
        if matches!(item.kind, ItemKind::chart(_)) && ui.button("Edit chart…").clicked() {
            response.actions.push(DocAction::EditChart(item.id));
            ui.close_menu();
        }
        if matches!(item.kind, ItemKind::graph(_)) && ui.button("Edit graph…").clicked() {
            response.actions.push(DocAction::EditGraph(item.id));
            ui.close_menu();
        }
        if matches!(item.kind, ItemKind::textBox(_)) && ui.button("Edit text…").clicked() {
            response.actions.push(DocAction::EditTextBox(item.id));
            ui.close_menu();
        }
        if ui.button("Duplicate").clicked() {
            response.actions.push(DocAction::DuplicateItem(item.id));
            ui.close_menu();
        }
        if ui.button("Delete").clicked() {
            response.actions.push(DocAction::DeleteItem(item.id));
            ui.close_menu();
        }
    });
    interaction
}

// ---------------------------------------------------------------------------
// Ink
// ---------------------------------------------------------------------------

#[allow(clippy::too_many_arguments)]
fn handle_ink_input(
    ui: &mut Ui,
    document: &CanvasDocument,
    editor: &mut EditorState,
    ink: &mut InkState,
    page_rect: Rect,
    page_x: f32,
    page_y: f32,
    scale: f32,
    response: &mut DocResponse,
) {
    let Some(tool) = ink.tool.clone() else { return };
    if matches!(tool, InkTool::Select) {
        ink.lasso_start = None;
        return;
    }
    let surface = Rect::from_min_max(
        Pos2::new(page_rect.left(), page_rect.top()),
        Pos2::new(page_rect.right(), page_rect.bottom() - 20.0),
    );
    let surface_response = ui.interact(
        surface,
        Id::new(("ink-surface", document.id)),
        Sense::click_and_drag(),
    );
    if surface_response.hovered() {
        ui.ctx().set_cursor_icon(CursorIcon::Crosshair);
    }
    let pointer = ui.input(|i| i.pointer.interact_pos());
    let page_point = |position: Pos2| {
        inkdown_core::models::Vec2::new(
            ((position.x - page_x) / scale) as f64,
            ((position.y - page_y) / scale) as f64,
        )
    };

    if matches!(tool, InkTool::Lasso) {
        if surface_response.drag_started() {
            if let Some(start) = pointer.filter(|point| surface.contains(*point)) {
                ink.lasso_start = Some(start);
            }
        }
        if let Some(start) = ink.lasso_start {
            let current = ui
                .input(|i| i.pointer.latest_pos())
                .or(pointer)
                .unwrap_or(start);
            let lasso = Rect::from_two_pos(start, current);
            ui.painter().rect_filled(lasso, 0.0, Color32::from_rgba_unmultiplied(47, 107, 79, 26));
            ui.painter().rect_stroke(
                lasso,
                0.0,
                Stroke::new(1.0_f32, Color32::from_rgb(47, 107, 79)),
                egui::StrokeKind::Inside,
            );
            if surface_response.drag_stopped() {
                let a = page_point(lasso.min);
                let b = page_point(lasso.max);
                let (min_x, max_x) = (a.x.min(b.x), a.x.max(b.x));
                let (min_y, max_y) = (a.y.min(b.y), a.y.max(b.y));
                editor.selected = document
                    .items
                    .iter()
                    .filter(|item| {
                        item.anchor.is_none()
                            && !item.is_paragraph()
                            && !item.is_drawing()
                            && item.x < max_x
                            && item.x + item.width > min_x
                            && item.y < max_y
                            && item.y + item.height > min_y
                    })
                    .map(|item| item.id)
                    .collect();
                ink.lasso_start = None;
            }
        } else if surface_response.clicked() {
            editor.selected.clear();
        }
        return;
    }

    let Some(pointer) = pointer.filter(|p| surface.contains(*p)) else {
        return;
    };

    if surface_response.clicked() && matches!(tool, InkTool::Eraser) {
        let point = page_point(pointer);
        let tolerance = 9.0 / scale.max(0.1) as f64;
        if let Some(hit) = document.drawing_items().iter().rev().find(|item| {
            item.drawing_data()
                .map(|drawing| drawing.hit_test(point, tolerance))
                .unwrap_or(false)
        }) {
            response.actions.push(DocAction::EraseStroke {
                id: hit.id,
                point: (point.x, point.y),
                tolerance,
            });
        }
        return;
    }

    if (surface_response.drag_started() || (surface_response.clicked() && !matches!(tool, InkTool::Eraser)))
        && tool.drawing_tool().is_some()
    {
        if let Some(drawing_tool) = tool.drawing_tool() {
            let mut drawing = DrawingData {
                tool: drawing_tool,
                color_hex: crate::theme::to_hex(ink.color),
                line_width: if drawing_tool == DrawingTool::Highlighter {
                    ink.width as f64 * 4.5
                } else {
                    ink.width as f64
                },
                ..Default::default()
            };
            drawing.start = page_point(pointer);
            drawing.end = drawing.start;
            if drawing_tool.is_freehand() {
                drawing.points.push(drawing.start);
            }
            ink.current = Some(drawing);
        }
    }
    if surface_response.dragged() {
        if let Some(current) = &mut ink.current {
            let point = page_point(pointer);
            if current.tool.is_freehand() {
                let last = current.points.last().copied().unwrap_or(point);
                if last.distance(point) > 1.0 {
                    current.points.push(point);
                }
            } else {
                current.end = point;
            }
        }
    }
    if surface_response.drag_stopped() || surface_response.clicked() {
        if let Some(current) = ink.current.take() {
            let valid = if current.tool.is_freehand() {
                current.points.len() > 1
            } else {
                current.start.distance(current.end) > 2.0
            };
            if valid {
                response.actions.push(DocAction::AddInk(current));
            }
        }
    }
}

fn paint_ink(ui: &Ui, document: &CanvasDocument, page_x: f32, page_y: f32, scale: f32) {
    for item in document.drawing_items() {
        if let Some(drawing) = item.drawing_data() {
            paint_drawing(ui.painter(), drawing, page_x, page_y, scale, 1.0);
        }
    }
}

fn paint_drawing(
    painter: &egui::Painter,
    drawing: &DrawingData,
    page_x: f32,
    page_y: f32,
    scale: f32,
    opacity: f32,
) {
    let color = hex(&drawing.color_hex).gamma_multiply(opacity);
    let stroke = Stroke::new((drawing.line_width as f32 * scale).max(1.0), color);
    let map = |point: &inkdown_core::models::Vec2| {
        Pos2::new(page_x + point.x as f32 * scale, page_y + point.y as f32 * scale)
    };
    match drawing.tool {
        DrawingTool::Pen | DrawingTool::Highlighter => {
            let points: Vec<Pos2> = drawing.points.iter().map(map).collect();
            if points.len() > 1 {
                painter.add(egui::Shape::line(points, stroke));
            }
        }
        DrawingTool::Line => {
            painter.line_segment([map(&drawing.start), map(&drawing.end)], stroke);
        }
        DrawingTool::Arrow => {
            let start = map(&drawing.start);
            let end = map(&drawing.end);
            painter.line_segment([start, end], stroke);
            let direction = (end - start).normalized();
            let normal = Vec2::new(-direction.y, direction.x);
            let head = 10.0 * scale;
            painter.add(egui::Shape::convex_polygon(
                vec![
                    end,
                    end - direction * head + normal * head * 0.4,
                    end - direction * head - normal * head * 0.4,
                ],
                color,
                Stroke::NONE,
            ));
        }
        DrawingTool::Rectangle => {
            let rect = Rect::from_two_pos(map(&drawing.start), map(&drawing.end));
            if drawing.filled {
                painter.rect_filled(rect, 0.0, color.gamma_multiply(0.25));
            }
            painter.rect_stroke(rect, 0.0, stroke, egui::StrokeKind::Middle);
        }
        DrawingTool::Ellipse => {
            let rect = Rect::from_two_pos(map(&drawing.start), map(&drawing.end));
            if drawing.filled {
                painter.circle_filled(
                    rect.center(),
                    rect.width().min(rect.height()) / 2.0,
                    color.gamma_multiply(0.25),
                );
            }
            painter.circle_stroke(
                rect.center(),
                rect.width().min(rect.height()) / 2.0,
                stroke,
            );
        }
        DrawingTool::Diamond => {
            let rect = Rect::from_two_pos(map(&drawing.start), map(&drawing.end));
            let points = vec![
                Pos2::new(rect.center().x, rect.top()),
                Pos2::new(rect.right(), rect.center().y),
                Pos2::new(rect.center().x, rect.bottom()),
                Pos2::new(rect.left(), rect.center().y),
            ];
            if drawing.filled {
                painter.add(egui::Shape::convex_polygon(
                    points.clone(),
                    color.gamma_multiply(0.25),
                    Stroke::NONE,
                ));
            }
            painter.add(egui::Shape::closed_line(points, stroke));
        }
    }
}

//! Page composition and editor previews.

pub mod chart;
pub mod fonts;
pub mod graph;
pub mod images;
pub mod ink;
pub mod markdown;
pub mod scene;

use inkdown_core::models::{CanvasDocument, CanvasItem, GraphData, PageMetrics};
use inkdown_core::repository::NotesRepository;
use std::collections::HashMap;
use tiny_skia::Pixmap;
use uuid::Uuid;

use crate::theme::{color, Palette, LIGHT};
use fonts::FontBook;
use images::ImageCache;
use scene::{Align, Scene, Span, Style};

#[derive(Clone, Debug)]
pub struct ItemRect {
    pub id: Uuid,
    pub x: f32,
    pub y: f32,
    pub width: f32,
    pub height: f32,
    pub kind: &'static str,
}

pub struct PageRender {
    pub pixmap: Pixmap,
    pub width: f32,
    pub height: f32,
    pub rects: Vec<ItemRect>,
}

#[allow(clippy::too_many_arguments)]
pub fn render_page(
    repo: &NotesRepository,
    fonts: &FontBook,
    images: &mut ImageCache,
    document: &CanvasDocument,
    palette: &Palette,
    scale: f32,
) -> PageRender {
    let page_size = document.resolved_page_size();
    let page_width = page_size.width().max(320.0) as f32;
    let mut scene = Scene::new(page_width);
    let margin = if page_width <= 800.0 {
        PageMetrics::MARGIN as f32
    } else {
        PageMetrics::MARGIN as f32 * 1.25
    };
    let ink = color(palette.ink);

    // Page title.
    let title = if document.title.trim().is_empty() {
        "Untitled".to_string()
    } else {
        document.title.clone()
    };
    let title_style = Style::new(fonts::Role::Sans, 27.0, ink).bold(true);
    scene.text(
        fonts,
        &[Span::new(title, title_style)],
        margin,
        18.0,
        page_width - margin * 2.0,
        Align::Left,
        1.25,
    );

    let mut rects: Vec<ItemRect> = Vec::new();
    let mut paragraph_bottoms: HashMap<Uuid, f32> = HashMap::new();

    // Paragraphs first: anchored floats need their measured heights.
    for item in document.items.iter().filter(|item| item.is_paragraph()) {
        let Some(paragraph) = item.paragraph_data() else {
            continue;
        };
        let width = if item.width > 8.0 {
            item.width as f32
        } else {
            PageMetrics::COLUMN_WIDTH as f32
        };
        let height = markdown::draw(
            &mut scene,
            fonts,
            repo,
            &paragraph.markdown,
            item.x as f32,
            item.y as f32,
            width,
            paragraph.font_size as f32,
            palette,
        )
        .max(12.0);
        paragraph_bottoms.insert(item.id, item.y as f32 + height);
        rects.push(ItemRect {
            id: item.id,
            x: item.x as f32,
            y: item.y as f32,
            width,
            height,
            kind: "Text",
        });
    }

    // Ink sits above prose but below floating objects.
    for item in document.items.iter().filter(|item| item.is_drawing()) {
        let Some(drawing) = item.drawing_data() else {
            continue;
        };
        let (x, y, width, height) = ink::draw_drawing(&mut scene, drawing);
        rects.push(ItemRect {
            id: item.id,
            x,
            y,
            width: width.max(6.0),
            height: height.max(6.0),
            kind: "Ink",
        });
    }

    // Floating text boxes, images, charts and graphs.
    let mut floating: Vec<&CanvasItem> = document
        .items
        .iter()
        .filter(|item| {
            item.text_box_data().is_some()
                || item.image_data().is_some()
                || item.chart_data().is_some()
                || item.graph_data().is_some()
        })
        .collect();
    floating.sort_by(|left, right| {
        let left_layer = left.layer.unwrap_or(0);
        let right_layer = right.layer.unwrap_or(0);
        left_layer.cmp(&right_layer).then_with(|| {
            left.y
                .partial_cmp(&right.y)
                .unwrap_or(std::cmp::Ordering::Equal)
        })
    });

    for item in floating {
        let anchor_y = item
            .anchor
            .and_then(|anchor| paragraph_bottoms.get(&anchor.paragraph_id).copied())
            .map(|bottom| {
                bottom
                    + item
                        .anchor
                        .map(|anchor| anchor.offset_y as f32)
                        .unwrap_or(0.0)
            });
        let y = anchor_y.unwrap_or(item.y as f32);
        let x = item.x as f32;
        let width = item.width.max(40.0) as f32;
        let height = item.height.max(40.0) as f32;

        if let Some(text_box) = item.text_box_data() {
            let padding = 10.0;
            let mut inner = Scene::new((width - padding * 2.0).max(20.0));
            let inner_height = markdown::draw(
                &mut inner,
                fonts,
                repo,
                &text_box.text,
                0.0,
                0.0,
                (width - padding * 2.0).max(20.0),
                text_box.font_size as f32,
                palette,
            );
            let box_height = (inner_height + padding * 2.0).max(height);
            scene.rect(x, y, width, box_height, color(palette.paper), 7.0);
            scene.line(
                x + 0.7,
                y,
                x + 0.7,
                y + box_height,
                color(palette.border),
                1.4,
            );
            scene.line(
                x,
                y + box_height,
                x + width,
                y + box_height,
                color(palette.border),
                1.4,
            );
            scene.append(inner, x + padding, y + padding);
            rects.push(ItemRect {
                id: item.id,
                x,
                y,
                width,
                height: box_height,
                kind: "Text box",
            });
        } else if let Some(image) = item.image_data() {
            let path = repo.resolve_image(&image.file_name);
            if let Some(path) = path {
                let (source_width, source_height) =
                    image::image_dimensions(&path).unwrap_or((4, 3));
                let ratio = source_height as f32 / source_width.max(1) as f32;
                let mut fit_width = width;
                let mut fit_height = fit_width * ratio;
                if fit_height > height {
                    fit_height = height;
                    fit_width = fit_height / ratio.max(1e-6);
                }
                scene.image(
                    path,
                    x + (width - fit_width) / 2.0,
                    y + (height - fit_height) / 2.0,
                    fit_width,
                    fit_height,
                );
            } else {
                let style = Style::new(fonts::Role::Sans, 11.0, color(palette.muted));
                scene.text(
                    fonts,
                    &[Span::new(
                        if image.alt_text.is_empty() {
                            format!("Image: {}", image.file_name)
                        } else {
                            image.alt_text.clone()
                        },
                        style,
                    )],
                    x + 8.0,
                    y + 8.0,
                    width - 16.0,
                    Align::Left,
                    1.4,
                );
                scene.rect(x, y, width, height, color(palette.panel), 6.0);
            }
            rects.push(ItemRect {
                id: item.id,
                x,
                y,
                width,
                height,
                kind: "Image",
            });
        } else if let Some(chart) = item.chart_data() {
            chart::draw_chart(&mut scene, fonts, chart, x, y, width, height, palette);
            rects.push(ItemRect {
                id: item.id,
                x,
                y,
                width,
                height,
                kind: "Chart",
            });
        } else if let Some(graph) = item.graph_data() {
            graph::draw_graph(&mut scene, fonts, graph, x, y, width, height, palette);
            rects.push(ItemRect {
                id: item.id,
                x,
                y,
                width,
                height,
                kind: "Graph",
            });
        }
    }

    let base_height = document.resolved_page_size().height() as f32;
    let height = (scene.height + 64.0).max(base_height);
    scene.height = height;

    let width_px = (page_width * scale).ceil().max(1.0);
    let height_px = (height * scale).ceil().max(1.0);
    let max_pixels = 28_000_000.0;
    let adjusted_scale = if width_px * height_px > max_pixels {
        (max_pixels / (page_width * height)).sqrt().max(0.35)
    } else {
        scale
    };
    let pixmap = scene.execute(fonts, images, adjusted_scale, color(palette.paper));
    PageRender {
        pixmap,
        width: page_width,
        height,
        rects,
    }
}

pub fn render_chart_preview(
    fonts: &FontBook,
    chart: &inkdown_core::models::ChartData,
    width: f32,
    height: f32,
    palette: &Palette,
) -> Pixmap {
    let mut scene = Scene::new(width);
    chart::draw_chart(&mut scene, fonts, chart, 0.0, 0.0, width, height, palette);
    scene.height = height;
    let mut images = ImageCache::default();
    scene.execute(fonts, &mut images, 1.5, color(palette.paper))
}

pub fn render_graph_preview(
    fonts: &FontBook,
    graph: &GraphData,
    width: f32,
    height: f32,
    palette: &Palette,
) -> Pixmap {
    let mut scene = Scene::new(width);
    graph::draw_graph(&mut scene, fonts, graph, 0.0, 0.0, width, height, palette);
    scene.height = height;
    let mut images = ImageCache::default();
    scene.execute(fonts, &mut images, 1.5, color(palette.paper))
}

pub fn empty_preview(width: f32, height: f32, palette: &Palette) -> Pixmap {
    let mut scene = Scene::new(width);
    scene.height = height;
    let mut images = ImageCache::default();
    scene.execute(
        &FontBookPreview::load(),
        &mut images,
        1.0,
        color(palette.paper),
    )
}

// `empty_preview` is only used before fonts are ready; keep a lazily built book.
struct FontBookPreview;

impl FontBookPreview {
    fn load() -> FontBook {
        FontBook::load()
    }
}

pub fn preview_palette() -> Palette {
    LIGHT
}

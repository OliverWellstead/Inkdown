//! Interactive function graphs: explicit, implicit, parametric and polar.

use eframe::egui::{self, FontId, Pos2, Rect, Sense, Stroke, Vec2};
use inkdown_core::graph::{
    self, implicit_segments, key_points, sample_derivative, sample_function, sample_parametric,
    sample_polar, KeyPointKind,
};
use inkdown_core::math::format_number;
use inkdown_core::models::GraphData;

use crate::theme::{hex, Palette};

pub fn widget(ui: &mut egui::Ui, data: &mut GraphData, palette: &Palette, height: f32) -> bool {
    let width = ui.available_width().max(160.0);
    let height = height.max(160.0);
    let (rect, response) = ui.allocate_exact_size(Vec2::new(width, height), Sense::click_and_drag());
    let mut changed = false;

    let plot = Rect::from_min_max(
        Pos2::new(rect.left() + 44.0, rect.top() + 10.0),
        Pos2::new(rect.right() - 12.0, rect.bottom() - 26.0),
    );
    let painter = ui.painter_at(rect);
    painter.rect_filled(rect, 6.0, palette.paper);
    if plot.width() < 30.0 || plot.height() < 30.0 {
        return false;
    }

    // Pan and zoom.
    if response.dragged() {
        let delta = response.drag_delta();
        let dx = -delta.x as f64 / plot.width() as f64 * data.viewport.x_span();
        let dy = delta.y as f64 / plot.height() as f64 * data.viewport.y_span();
        data.viewport = data.viewport.panned(dx, dy);
        changed = true;
    }
    if response.hovered() {
        let scroll = ui.input(|i| i.smooth_scroll_delta.y);
        if scroll.abs() > 0.1 {
            let factor = (-scroll as f64 * 0.0025).exp();
            let pointer = ui.input(|i| i.pointer.hover_pos()).unwrap_or(plot.center());
            let anchor_x = data.viewport.x_min
                + ((pointer.x - plot.left()) / plot.width()) as f64 * data.viewport.x_span();
            let anchor_y = data.viewport.y_max
                - ((pointer.y - plot.top()) / plot.height()) as f64 * data.viewport.y_span();
            data.viewport = data.viewport.zoomed(factor, Some(anchor_x), Some(anchor_y));
            changed = true;
        }
    }
    if response.double_clicked() {
        data.viewport = data.home_viewport;
        changed = true;
    }

    let viewport = data.viewport.normalized();
    let to_screen = |x: f64, y: f64| -> Pos2 {
        Pos2::new(
            plot.left() + ((x - viewport.x_min) / viewport.x_span()) as f32 * plot.width(),
            plot.top() + ((viewport.y_max - y) / viewport.y_span()) as f32 * plot.height(),
        )
    };

    let font = FontId::proportional(10.0);
    let x_ticks = graph::nice_ticks(viewport.x_min, viewport.x_max, 8);
    let y_ticks = graph::nice_ticks(viewport.y_min, viewport.y_max, 6);

    if data.shows_grid {
        for tick in &x_ticks {
            let x = to_screen(*tick, 0.0).x;
            painter.line_segment(
                [Pos2::new(x, plot.top()), Pos2::new(x, plot.bottom())],
                Stroke::new(1.0_f32, palette.border.gamma_multiply(0.65)),
            );
        }
        for tick in &y_ticks {
            let y = to_screen(0.0, *tick).y;
            painter.line_segment(
                [Pos2::new(plot.left(), y), Pos2::new(plot.right(), y)],
                Stroke::new(1.0_f32, palette.border.gamma_multiply(0.65)),
            );
        }
    }

    if data.shows_axes {
        if (0.0 - viewport.y_min) >= 0.0 && viewport.y_min <= 0.0 {
            let y = to_screen(0.0, 0.0).y;
            painter.line_segment(
                [Pos2::new(plot.left(), y), Pos2::new(plot.right(), y)],
                Stroke::new(1.2_f32, palette.muted),
            );
        }
        if viewport.x_min <= 0.0 && viewport.x_max >= 0.0 {
            let x = to_screen(0.0, 0.0).x;
            painter.line_segment(
                [Pos2::new(x, plot.top()), Pos2::new(x, plot.bottom())],
                Stroke::new(1.2_f32, palette.muted),
            );
        }
    }
    for tick in &x_ticks {
        let position = to_screen(*tick, 0.0);
        if position.x < plot.left() - 1.0 || position.x > plot.right() + 1.0 {
            continue;
        }
        painter.text(
            Pos2::new(position.x, plot.bottom() + 4.0),
            egui::Align2::CENTER_TOP,
            format_number(*tick),
            font.clone(),
            palette.muted,
        );
    }
    for tick in &y_ticks {
        let position = to_screen(0.0, *tick);
        if position.y < plot.top() - 1.0 || position.y > plot.bottom() + 1.0 {
            continue;
        }
        painter.text(
            Pos2::new(plot.left() - 5.0, position.y),
            egui::Align2::RIGHT_CENTER,
            format_number(*tick),
            font.clone(),
            palette.muted,
        );
    }

    let parameters = data.parameter_values();
    let cache_key = format!(
        "{:?}|{:?}|{}|{}|{}",
        data.functions.iter().map(|f| (f.expression.clone(), f.is_visible, f.shows_derivative)).collect::<Vec<_>>(),
        parameters,
        viewport.x_min,
        viewport.x_max,
        data.implicit_relations.as_ref().map(|r| r.len()).unwrap_or(0)
    );

    for (index, function) in data.functions.iter().enumerate() {
        if !function.is_visible {
            continue;
        }
        let color = if function.color_hex.starts_with('#') {
            hex(&function.color_hex)
        } else {
            palette.series(index)
        };
        let segments = sample_function(&function.expression, &parameters, viewport.x_min, viewport.x_max, 1200);
        for segment in &segments {
            let points: Vec<Pos2> = segment.iter().map(|point| to_screen(point.x, point.y)).collect();
            if points.len() > 1 {
                painter.add(egui::Shape::line(points, Stroke::new(2.0_f32, color)));
            }
        }
        if function.shows_derivative {
            let segments = sample_derivative(&function.expression, &parameters, viewport.x_min, viewport.x_max, 900);
            for segment in &segments {
                let points: Vec<Pos2> = segment.iter().map(|point| to_screen(point.x, point.y)).collect();
                for pair in points.windows(2) {
                    dashed(&painter, pair[0], pair[1], Stroke::new(1.2_f32, color.gamma_multiply(0.7)));
                }
            }
        }
        painter.text(
            Pos2::new(plot.right() - 4.0, plot.top() + 4.0 + index as f32 * 13.0),
            egui::Align2::RIGHT_TOP,
            format!("{}(x) = {}", function.display_label(), function.expression),
            FontId::proportional(10.5),
            color,
        );
    }

    if let Some(relations) = &data.implicit_relations {
        for (index, relation) in relations.iter().enumerate() {
            if !relation.is_visible || !relation.equation.contains('=') {
                continue;
            }
            let color = if relation.color_hex.starts_with('#') {
                hex(&relation.color_hex)
            } else {
                palette.series(index)
            };
            let segments = implicit_segments(&relation.equation, &parameters, viewport, 96);
            for segment in segments {
                painter.line_segment(
                    [to_screen(segment[0].x, segment[0].y), to_screen(segment[1].x, segment[1].y)],
                    Stroke::new(1.6_f32, color),
                );
            }
        }
    }
    if let Some(curves) = &data.parametric_curves {
        for (index, curve) in curves.iter().enumerate() {
            if !curve.is_visible {
                continue;
            }
            let color = if curve.color_hex.starts_with('#') {
                hex(&curve.color_hex)
            } else {
                palette.series(index + 2)
            };
            for segment in sample_parametric(
                &curve.x_expression,
                &curve.y_expression,
                &parameters,
                curve.t_min,
                curve.t_max,
                900,
            ) {
                let points: Vec<Pos2> = segment.iter().map(|p| to_screen(p.x, p.y)).collect();
                if points.len() > 1 {
                    painter.add(egui::Shape::line(points, Stroke::new(1.8_f32, color)));
                }
            }
        }
    }
    if let Some(curves) = &data.polar_curves {
        for (index, curve) in curves.iter().enumerate() {
            if !curve.is_visible {
                continue;
            }
            let color = if curve.color_hex.starts_with('#') {
                hex(&curve.color_hex)
            } else {
                palette.series(index + 3)
            };
            for segment in sample_polar(
                &curve.expression,
                &parameters,
                curve.theta_min,
                curve.theta_max,
                1200,
            ) {
                let points: Vec<Pos2> = segment.iter().map(|p| to_screen(p.x, p.y)).collect();
                if points.len() > 1 {
                    painter.add(egui::Shape::line(points, Stroke::new(1.8_f32, color)));
                }
            }
        }
    }

    if data.shows_key_points {
        let points = cached_key_points(&cache_key, data);
        for point in points.iter().take(80) {
            if point.point.x < viewport.x_min
                || point.point.x > viewport.x_max
                || point.point.y < viewport.y_min
                || point.point.y > viewport.y_max
            {
                continue;
            }
            let position = to_screen(point.point.x, point.point.y);
            let color = match point.kind {
                KeyPointKind::Root => palette.series(2),
                KeyPointKind::Intersection => palette.series(5),
                _ => palette.series(0),
            };
            painter.circle(pos2_circle(position), 3.0, palette.paper, Stroke::new(1.6_f32, color));
            painter.text(
                position + Vec2::new(6.0, -6.0),
                egui::Align2::LEFT_BOTTOM,
                format!("({}, {})", format_number(point.point.x), format_number(point.point.y)),
                FontId::proportional(9.5),
                color,
            );
        }
    }

    if let Some(annotations) = &data.annotations {
        for annotation in annotations {
            let position = to_screen(annotation.x, annotation.y);
            if plot.contains(position) {
                painter.circle_filled(position, 3.0, hex(&annotation.color_hex));
                painter.text(
                    position + Vec2::new(6.0, 0.0),
                    egui::Align2::LEFT_CENTER,
                    &annotation.text,
                    FontId::proportional(11.0),
                    palette.ink,
                );
            }
        }
    }

    // Parameter controls.
    if !data.parameters.is_empty() {
        ui.add_space(4.0);
        for parameter in &mut data.parameters {
            ui.horizontal(|ui| {
                ui.label(
                    egui::RichText::new(if parameter.name.is_empty() { "a" } else { &parameter.name })
                        .monospace()
                        .color(palette.accent),
                );
                let response = ui.add(
                    egui::Slider::new(&mut parameter.value, parameter.minimum..=parameter.maximum)
                        .show_value(true),
                );
                if response.changed() {
                    changed = true;
                }
            });
        }
    }
    changed
}

fn pos2_circle(position: Pos2) -> Pos2 {
    position
}

use std::cell::RefCell;
use std::collections::HashMap;

thread_local! {
    static KEY_CACHE: RefCell<HashMap<String, Vec<inkdown_core::graph::KeyPoint>>> =
        RefCell::new(HashMap::new());
}

fn cached_key_points(key: &str, data: &GraphData) -> Vec<inkdown_core::graph::KeyPoint> {
    KEY_CACHE.with(|cache| {
        let mut cache = cache.borrow_mut();
        if cache.len() > 24 {
            cache.clear();
        }
        cache.entry(key.to_string()).or_insert_with(|| key_points(data)).clone()
    })
}

fn dashed(painter: &egui::Painter, from: Pos2, to: Pos2, stroke: Stroke) {
    let length = (to - from).length();
    if length <= 1.0 {
        return;
    }
    let direction = (to - from) / length;
    let mut cursor = 0.0;
    while cursor < length {
        let end = (cursor + 5.0).min(length);
        painter.line_segment([from + direction * cursor, from + direction * end], stroke);
        cursor += 9.0;
    }
}

/// Static painting for a graph placed at absolute page coordinates.
pub fn draw_static(painter: &egui::Painter, rect: Rect, data: &GraphData, palette: &Palette) {
    let plot = Rect::from_min_max(
        Pos2::new(rect.left() + 38.0, rect.top() + 8.0),
        Pos2::new(rect.right() - 8.0, rect.bottom() - 20.0),
    );
    if plot.width() < 20.0 || plot.height() < 20.0 {
        return;
    }
    let viewport = data.viewport.normalized();
    let to_screen = |x: f64, y: f64| {
        Pos2::new(
            plot.left() + ((x - viewport.x_min) / viewport.x_span()) as f32 * plot.width(),
            plot.top() + ((viewport.y_max - y) / viewport.y_span()) as f32 * plot.height(),
        )
    };
    if data.shows_grid {
        for tick in graph::nice_ticks(viewport.x_min, viewport.x_max, 8) {
            let x = to_screen(tick, 0.0).x;
            painter.line_segment(
                [Pos2::new(x, plot.top()), Pos2::new(x, plot.bottom())],
                Stroke::new(1.0_f32, palette.border.gamma_multiply(0.7)),
            );
        }
        for tick in graph::nice_ticks(viewport.y_min, viewport.y_max, 6) {
            let y = to_screen(0.0, tick).y;
            painter.line_segment(
                [Pos2::new(plot.left(), y), Pos2::new(plot.right(), y)],
                Stroke::new(1.0_f32, palette.border.gamma_multiply(0.7)),
            );
        }
    }
    if data.shows_axes {
        let origin = to_screen(0.0, 0.0);
        painter.line_segment(
            [Pos2::new(plot.left(), origin.y), Pos2::new(plot.right(), origin.y)],
            Stroke::new(1.1_f32, palette.muted),
        );
        painter.line_segment(
            [Pos2::new(origin.x, plot.top()), Pos2::new(origin.x, plot.bottom())],
            Stroke::new(1.1_f32, palette.muted),
        );
    }
    let parameters = data.parameter_values();
    for (index, function) in data.functions.iter().enumerate() {
        if !function.is_visible {
            continue;
        }
        let color = if function.color_hex.starts_with('#') {
            hex(&function.color_hex)
        } else {
            palette.series(index)
        };
        for segment in sample_function(
            &function.expression,
            &parameters,
            viewport.x_min,
            viewport.x_max,
            700,
        ) {
            let points: Vec<Pos2> = segment.iter().map(|p| to_screen(p.x, p.y)).collect();
            if points.len() > 1 {
                painter.add(egui::Shape::line(points, Stroke::new(1.8_f32, color)));
            }
        }
    }
    if let Some(relations) = &data.implicit_relations {
        for (index, relation) in relations.iter().enumerate() {
            if !relation.is_visible {
                continue;
            }
            let color = if relation.color_hex.starts_with('#') {
                hex(&relation.color_hex)
            } else {
                palette.series(index)
            };
            for segment in implicit_segments(&relation.equation, &parameters, viewport, 72) {
                painter.line_segment(
                    [to_screen(segment[0].x, segment[0].y), to_screen(segment[1].x, segment[1].y)],
                    Stroke::new(1.4_f32, color),
                );
            }
        }
    }
}

/// A graph preview used by the editor panel when the full item is not visible.
pub fn fit_to_functions(data: &mut GraphData) {
    let mut min_y = f64::INFINITY;
    let mut max_y = f64::NEG_INFINITY;
    let parameters = data.parameter_values();
    for function in data.visible_functions() {
        for segment in sample_function(&function.expression, &parameters, data.viewport.x_min, data.viewport.x_max, 600) {
            for point in segment {
                min_y = min_y.min(point.y);
                max_y = max_y.max(point.y);
            }
        }
    }
    if min_y.is_finite() && max_y.is_finite() && min_y < max_y {
        let padding = (max_y - min_y) * 0.1;
        data.viewport.y_min = min_y - padding;
        data.viewport.y_max = max_y + padding;
        data.home_viewport = data.viewport;
    }
}

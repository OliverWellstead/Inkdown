//! Function graph drawing: grids, sampled curves, parameters and geometry.

use inkdown_core::graph::{
    implicit_segments, nice_ticks, sample_derivative, sample_function, sample_parametric,
    sample_polar, Segment,
};
use inkdown_core::models::{GraphData, Vec2};
use tiny_skia::{Color, PathBuilder};

use super::fonts::{FontBook, Role};
use super::scene::{Align, Scene, Span, Style};
use crate::theme::{alpha, color, series_color, Palette};

#[derive(Clone, Copy)]
struct Area {
    x: f32,
    y: f32,
    width: f32,
    height: f32,
}

impl Area {
    fn right(self) -> f32 {
        self.x + self.width
    }

    fn bottom(self) -> f32 {
        self.y + self.height
    }

    fn contains(self, x: f32, y: f32) -> bool {
        x >= self.x - 1.0
            && x <= self.right() + 1.0
            && y >= self.y - 1.0
            && y <= self.bottom() + 1.0
    }
}

pub fn draw_graph(
    scene: &mut Scene,
    fonts: &FontBook,
    graph: &GraphData,
    x: f32,
    y: f32,
    width: f32,
    height: f32,
    palette: &Palette,
) {
    let border = color(palette.border);
    let paper = color(palette.paper);
    let ink = color(palette.ink);
    let muted = color(palette.muted);
    let vp = graph.viewport.normalized();
    let parameters = graph.parameter_values();

    scene.rect(x, y, width, height, border, 8.0);
    scene.rect(x + 1.0, y + 1.0, width - 2.0, height - 2.0, paper, 7.0);
    let title = if graph.title.trim().is_empty() {
        "Function graph".to_string()
    } else {
        graph.title.clone()
    };
    scene.text(
        fonts,
        &[Span::new(
            title,
            Style::new(Role::Sans, 13.0, ink).bold(true),
        )],
        x + 14.0,
        y + 10.0,
        width - 28.0,
        Align::Left,
        1.25,
    );

    let plot = Area {
        x: x + 50.0,
        y: y + 36.0,
        width: (width - 66.0).max(40.0),
        height: (height - 84.0).max(40.0),
    };
    scene.rect(
        plot.x,
        plot.y,
        plot.width,
        plot.height,
        alpha(palette.paper, 0.4),
        2.0,
    );
    let map_x = |value: f64| plot.x + ((value - vp.x_min) / vp.x_span()) as f32 * plot.width;
    let map_y =
        |value: f64| plot.bottom() - ((value - vp.y_min) / vp.y_span()) as f32 * plot.height;

    if graph.shows_grid {
        for tick in nice_ticks(vp.x_min, vp.x_max, 8) {
            let px = map_x(tick);
            if px < plot.x || px > plot.right() {
                continue;
            }
            scene.line(
                px,
                plot.y,
                px,
                plot.bottom(),
                alpha(palette.border, 0.7),
                0.7,
            );
            let style = Style::new(Role::Sans, 9.0, muted);
            scene.text(
                fonts,
                &[Span::new(format_tick(tick), style)],
                px - 22.0,
                plot.bottom() + 5.0,
                44.0,
                Align::Center,
                1.2,
            );
        }
        for tick in nice_ticks(vp.y_min, vp.y_max, 6) {
            let py = map_y(tick);
            if py < plot.y || py > plot.bottom() {
                continue;
            }
            scene.line(
                plot.x,
                py,
                plot.right(),
                py,
                alpha(palette.border, 0.7),
                0.7,
            );
            let style = Style::new(Role::Sans, 9.0, muted);
            scene.text(
                fonts,
                &[Span::new(format_tick(tick), style)],
                x + 2.0,
                py - 6.0,
                42.0,
                Align::Right,
                1.2,
            );
        }
    }
    if graph.shows_axes {
        if vp.y_min < 0.0 && vp.y_max > 0.0 {
            let py = map_y(0.0);
            scene.line(plot.x, py, plot.right(), py, alpha(palette.ink, 0.55), 1.0);
        }
        if vp.x_min < 0.0 && vp.x_max > 0.0 {
            let px = map_x(0.0);
            scene.line(px, plot.y, px, plot.bottom(), alpha(palette.ink, 0.55), 1.0);
        }
    }

    for (index, function) in graph.visible_functions().enumerate() {
        let tint = color(&function.color_hex);
        let segments = sample_function(&function.expression, &parameters, vp.x_min, vp.x_max, 900);
        draw_segments(scene, &segments, &map_x, &map_y, plot, tint, 1.9, false);
        if function.shows_derivative {
            let derivative =
                sample_derivative(&function.expression, &parameters, vp.x_min, vp.x_max, 500);
            let derivative_color = if tint == color("#000000") {
                series_color(palette, index + 1)
            } else {
                tint
            };
            draw_segments(
                scene,
                &derivative,
                &map_x,
                &map_y,
                plot,
                alpha(&derivative_color.to_hex(), 0.75),
                1.2,
                true,
            );
        }
    }

    if let Some(relations) = &graph.implicit_relations {
        for (index, relation) in relations
            .iter()
            .enumerate()
            .filter(|(_, relation)| relation.is_visible)
        {
            let tint = if relation.color_hex.is_empty() {
                series_color(palette, index)
            } else {
                color(&relation.color_hex)
            };
            for pair in implicit_segments(&relation.equation, &parameters, vp, 110) {
                let start = (map_x(pair[0].x), map_y(pair[0].y));
                let end = (map_x(pair[1].x), map_y(pair[1].y));
                if plot.contains(start.0, start.1) && plot.contains(end.0, end.1) {
                    scene.line(start.0, start.1, end.0, end.1, tint, 1.6);
                }
            }
        }
    }

    if let Some(curves) = &graph.parametric_curves {
        for curve in curves.iter().filter(|curve| curve.is_visible) {
            let tint = color(&curve.color_hex);
            let segments = sample_parametric(
                &curve.x_expression,
                &curve.y_expression,
                &parameters,
                curve.t_min,
                curve.t_max,
                700,
            );
            draw_segments(scene, &segments, &map_x, &map_y, plot, tint, 1.8, false);
        }
    }
    if let Some(curves) = &graph.polar_curves {
        for curve in curves.iter().filter(|curve| curve.is_visible) {
            let tint = color(&curve.color_hex);
            let segments = sample_polar(
                &curve.expression,
                &parameters,
                curve.theta_min,
                curve.theta_max,
                700,
            );
            draw_segments(scene, &segments, &map_x, &map_y, plot, tint, 1.8, false);
        }
    }

    if let Some(annotations) = &graph.annotations {
        for annotation in annotations {
            let px = map_x(annotation.x);
            let py = map_y(annotation.y);
            if !plot.contains(px, py) {
                continue;
            }
            draw_dot(scene, px, py, 3.0, color(&annotation.color_hex));
            let style = Style::new(Role::Sans, 9.0, color(palette.ink));
            scene.text(
                fonts,
                &[Span::new(annotation.text.clone(), style)],
                px + 5.0,
                py - 14.0,
                140.0,
                Align::Left,
                1.2,
            );
        }
    }

    if let Some(constructions) = &graph.constructions {
        for construction in constructions {
            for segment in &construction.segments {
                let (Some(start), Some(end)) = (
                    construction
                        .points
                        .iter()
                        .find(|point| point.id == segment.start_id),
                    construction
                        .points
                        .iter()
                        .find(|point| point.id == segment.end_id),
                ) else {
                    continue;
                };
                scene.line(
                    map_x(start.x),
                    map_y(start.y),
                    map_x(end.x),
                    map_y(end.y),
                    color(&segment.color_hex),
                    1.5,
                );
            }
            for circle in &construction.circles {
                let (Some(center), Some(through)) = (
                    construction
                        .points
                        .iter()
                        .find(|point| point.id == circle.center_id),
                    construction
                        .points
                        .iter()
                        .find(|point| point.id == circle.through_id),
                ) else {
                    continue;
                };
                let radius =
                    Vec2::new(center.x, center.y).distance(Vec2::new(through.x, through.y));
                let rx = (radius / vp.x_span()) as f32 * plot.width;
                let ry = (radius / vp.y_span()) as f32 * plot.height;
                let mut builder = PathBuilder::new();
                let steps = 72;
                for step in 0..=steps {
                    let angle = std::f32::consts::TAU * step as f32 / steps as f32;
                    let px = map_x(center.x) + angle.cos() * rx;
                    let py = map_y(center.y) + angle.sin() * ry;
                    if step == 0 {
                        builder.move_to(px, py);
                    } else {
                        builder.line_to(px, py);
                    }
                }
                builder.close();
                if let Some(path) = builder.finish() {
                    scene.path(
                        path,
                        None,
                        Some((color(&circle.color_hex), 1.4)),
                        map_y(center.y) + ry,
                    );
                }
            }
            for point in &construction.points {
                let px = map_x(point.x);
                let py = map_y(point.y);
                if !plot.contains(px, py) {
                    continue;
                }
                draw_dot(scene, px, py, 3.2, color(palette.accent));
                let style = Style::new(Role::Sans, 9.0, color(palette.ink));
                scene.text(
                    fonts,
                    &[Span::new(point.name.clone(), style)],
                    px + 4.0,
                    py - 13.0,
                    80.0,
                    Align::Left,
                    1.1,
                );
            }
        }
    }

    // Legend row.
    let legend_style = Style::new(Role::Sans, 9.0, muted);
    let mut cursor = plot.x;
    for (index, function) in graph.visible_functions().enumerate() {
        let label = format!("{}(x) = {}", function.display_label(), function.expression);
        let text = truncate(&label, 26);
        let text_width = fonts.width(legend_style.face(), &text, legend_style.size);
        if cursor + text_width + 18.0 > plot.right() {
            break;
        }
        draw_dot(
            scene,
            cursor + 4.0,
            plot.bottom() + 24.0,
            3.0,
            color(&function.color_hex),
        );
        scene.text(
            fonts,
            &[Span::new(text.clone(), legend_style.clone())],
            cursor + 10.0,
            plot.bottom() + 18.0,
            text_width + 10.0,
            Align::Left,
            1.2,
        );
        cursor += text_width + 24.0;
        let _ = index;
    }
}

fn draw_segments(
    scene: &mut Scene,
    segments: &[Segment],
    map_x: &impl Fn(f64) -> f32,
    map_y: &impl Fn(f64) -> f32,
    plot: Area,
    color: Color,
    width: f32,
    dashed: bool,
) {
    for segment in segments {
        let mut run: Vec<(f32, f32)> = Vec::new();
        for point in segment {
            let px = map_x(point.x);
            let py = map_y(point.y);
            if px.is_finite() && py.is_finite() && plot.contains(px, py) {
                run.push((px, py));
            } else if run.len() > 1 {
                emit_run(scene, &run, color, width, dashed);
                run.clear();
            } else {
                run.clear();
            }
        }
        if run.len() > 1 {
            emit_run(scene, &run, color, width, dashed);
        }
    }
}

fn emit_run(scene: &mut Scene, run: &[(f32, f32)], color: Color, width: f32, dashed: bool) {
    if dashed {
        for (index, pair) in run.windows(2).enumerate() {
            if index % 2 == 0 {
                scene.line(pair[0].0, pair[0].1, pair[1].0, pair[1].1, color, width);
            }
        }
        return;
    }
    let mut builder = PathBuilder::new();
    builder.move_to(run[0].0, run[0].1);
    for point in &run[1..] {
        builder.line_to(point.0, point.1);
    }
    if let Some(path) = builder.finish() {
        let bottom = run.iter().map(|point| point.1).fold(0.0, f32::max);
        scene.path(path, None, Some((color, width)), bottom);
    }
}

fn draw_dot(scene: &mut Scene, cx: f32, cy: f32, radius: f32, color: Color) {
    let mut builder = PathBuilder::new();
    builder.move_to(cx - radius, cy);
    builder.quad_to(cx, cy - radius, cx + radius, cy);
    builder.quad_to(cx, cy + radius, cx - radius, cy);
    builder.close();
    if let Some(path) = builder.finish() {
        scene.path(path, Some(color), None, cy + radius);
    }
}

fn format_tick(value: f64) -> String {
    if value.abs() >= 1000.0 || (value != 0.0 && value.abs() < 0.01) {
        format!("{value:.1}")
    } else if (value - value.round()).abs() < 1e-6 {
        format!("{:.0}", value)
    } else {
        format!("{value:.2}")
    }
}

fn truncate(value: &str, limit: usize) -> String {
    let mut output: String = value.chars().take(limit).collect();
    if value.chars().count() > limit {
        output.push('…');
    }
    output
}

trait ToHex {
    fn to_hex(&self) -> String;
}

impl ToHex for Color {
    fn to_hex(&self) -> String {
        format!(
            "#{:02X}{:02X}{:02X}",
            (self.red() * 255.0).round() as u8,
            (self.green() * 255.0).round() as u8,
            (self.blue() * 255.0).round() as u8
        )
    }
}

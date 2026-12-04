//! Vector ink: freehand strokes, highlighter, arrows and shapes.

use inkdown_core::models::{DrawingData, DrawingTool, Vec2};
use tiny_skia::{Color, PathBuilder};

use super::scene::Scene;
use crate::theme::{alpha, color};

pub fn draw_drawing(scene: &mut Scene, drawing: &DrawingData) -> (f32, f32, f32, f32) {
    let (x, y, width, height) = drawing.bounds();
    let ink = color(&drawing.color_hex);
    let line_width = drawing.line_width.max(0.8) as f32;
    match drawing.tool {
        DrawingTool::Pen => {
            stroke_points(scene, &drawing.points, ink, line_width, false);
        }
        DrawingTool::Highlighter => {
            let highlight = alpha(&drawing.color_hex, 0.33);
            stroke_points(
                scene,
                &drawing.points,
                highlight,
                line_width.max(6.0) * 2.4,
                true,
            );
        }
        DrawingTool::Line => {
            scene.line(
                drawing.start.x as f32,
                drawing.start.y as f32,
                drawing.end.x as f32,
                drawing.end.y as f32,
                ink,
                line_width,
            );
        }
        DrawingTool::Arrow => {
            draw_arrow(scene, drawing.start, drawing.end, ink, line_width);
        }
        DrawingTool::Rectangle => {
            let (left, top) = (
                drawing.start.x.min(drawing.end.x) as f32,
                drawing.start.y.min(drawing.end.y) as f32,
            );
            let (w, h) = (
                (drawing.end.x - drawing.start.x).abs() as f32,
                (drawing.end.y - drawing.start.y).abs() as f32,
            );
            if drawing.filled {
                scene.rect(left, top, w, h, alpha(&drawing.color_hex, 0.18), 0.0);
            }
            scene.line(left, top, left + w, top, ink, line_width);
            scene.line(left + w, top, left + w, top + h, ink, line_width);
            scene.line(left + w, top + h, left, top + h, ink, line_width);
            scene.line(left, top + h, left, top, ink, line_width);
        }
        DrawingTool::Ellipse => {
            let center = Vec2::new(
                (drawing.start.x + drawing.end.x) / 2.0,
                (drawing.start.y + drawing.end.y) / 2.0,
            );
            let rx = ((drawing.end.x - drawing.start.x) / 2.0).abs() as f32;
            let ry = ((drawing.end.y - drawing.start.y) / 2.0).abs() as f32;
            let mut builder = PathBuilder::new();
            let steps = 72;
            for step in 0..=steps {
                let angle = std::f32::consts::TAU * step as f32 / steps as f32;
                let px = center.x as f32 + angle.cos() * rx;
                let py = center.y as f32 + angle.sin() * ry;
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
                    drawing.filled.then(|| alpha(&drawing.color_hex, 0.18)),
                    Some((ink, line_width)),
                    (center.y as f32 + ry).max(y as f32),
                );
            }
        }
        DrawingTool::Diamond => {
            let center = Vec2::new(
                (drawing.start.x + drawing.end.x) / 2.0,
                (drawing.start.y + drawing.end.y) / 2.0,
            );
            let half_w = ((drawing.end.x - drawing.start.x) / 2.0).abs() as f32;
            let half_h = ((drawing.end.y - drawing.start.y) / 2.0).abs() as f32;
            let mut builder = PathBuilder::new();
            builder.move_to(center.x as f32, center.y as f32 - half_h);
            builder.line_to(center.x as f32 + half_w, center.y as f32);
            builder.line_to(center.x as f32, center.y as f32 + half_h);
            builder.line_to(center.x as f32 - half_w, center.y as f32);
            builder.close();
            if let Some(path) = builder.finish() {
                scene.path(
                    path,
                    drawing.filled.then(|| alpha(&drawing.color_hex, 0.18)),
                    Some((ink, line_width)),
                    center.y as f32 + half_h,
                );
            }
        }
    }
    (x as f32, y as f32, width as f32, height as f32)
}

fn stroke_points(scene: &mut Scene, points: &[Vec2], color: Color, width: f32, smooth: bool) {
    if points.is_empty() {
        return;
    }
    if points.len() == 1 {
        let point = points[0];
        let mut builder = PathBuilder::new();
        builder.move_to(point.x as f32 - width / 2.0, point.y as f32);
        builder.quad_to(
            point.x as f32,
            point.y as f32 - width / 2.0,
            point.x as f32 + width / 2.0,
            point.y as f32,
        );
        builder.quad_to(
            point.x as f32,
            point.y as f32 + width / 2.0,
            point.x as f32 - width / 2.0,
            point.y as f32,
        );
        if let Some(path) = builder.finish() {
            scene.path(path, Some(color), None, point.y as f32 + width);
        }
        return;
    }
    let mut builder = PathBuilder::new();
    builder.move_to(points[0].x as f32, points[0].y as f32);
    if smooth {
        for pair in points.windows(2) {
            let midpoint = (
                ((pair[0].x + pair[1].x) / 2.0) as f32,
                ((pair[0].y + pair[1].y) / 2.0) as f32,
            );
            builder.quad_to(pair[1].x as f32, pair[1].y as f32, midpoint.0, midpoint.1);
        }
        let last = points[points.len() - 1];
        builder.line_to(last.x as f32, last.y as f32);
    } else {
        for point in &points[1..] {
            builder.line_to(point.x as f32, point.y as f32);
        }
    }
    if let Some(path) = builder.finish() {
        let bottom = points
            .iter()
            .map(|point| point.y as f32)
            .fold(0.0, f32::max)
            + width;
        scene.path(path, None, Some((color, width)), bottom);
    }
}

fn draw_arrow(scene: &mut Scene, start: Vec2, end: Vec2, color: Color, width: f32) {
    let (sx, sy) = (start.x as f32, start.y as f32);
    let (ex, ey) = (end.x as f32, end.y as f32);
    scene.line(sx, sy, ex, ey, color, width);
    let angle = (ey - sy).atan2(ex - sx);
    let head = (width * 5.0).max(8.0);
    for offset in [2.65_f32, -2.65_f32] {
        scene.line(
            ex,
            ey,
            ex + (angle + offset).cos() * head,
            ey + (angle + offset).sin() * head,
            color,
            width,
        );
    }
}

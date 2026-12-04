//! Minimal software rasteriser for canvas previews.
//!
//! Slint's software renderer draws the widgets; this module paints the
//! mathematical canvas objects (function graphs, charts and ink) into RGBA
//! buffers that Slint then shows as images. It is deliberately small: lines,
//! discs, rectangles and polygons are enough for a readable preview.

use inkdown_core::graph::{self, nice_ticks};
use inkdown_core::models::{ChartData, ChartKind, DrawingData, DrawingTool, GraphData};
use slint::{Image, Rgba8Pixel, SharedPixelBuffer};
use std::collections::BTreeMap;

type Rgba = [u8; 4];

const INK: Rgba = [47, 107, 79, 235];
const GRID: Rgba = [120, 116, 104, 38];
const AXIS: Rgba = [120, 116, 104, 150];

struct Canvas {
    width: i32,
    height: i32,
    pixels: Vec<u8>,
}

impl Canvas {
    fn new(width: u32, height: u32) -> Self {
        Self {
            width: width as i32,
            height: height as i32,
            pixels: vec![0; width as usize * height as usize * 4],
        }
    }

    fn blend(&mut self, x: i32, y: i32, color: Rgba) {
        if x < 0 || y < 0 || x >= self.width || y >= self.height {
            return;
        }
        let index = ((y * self.width + x) * 4) as usize;
        let alpha = color[3] as u32;
        if alpha == 255 {
            self.pixels[index..index + 4].copy_from_slice(&color);
            return;
        }
        let inverse = 255 - alpha;
        for (channel, value) in color.iter().enumerate().take(3) {
            let existing = self.pixels[index + channel] as u32;
            self.pixels[index + channel] =
                ((*value as u32 * alpha + existing * inverse) / 255) as u8;
        }
        let existing_alpha = self.pixels[index + 3] as u32;
        self.pixels[index + 3] = (alpha + existing_alpha * inverse / 255) as u8;
    }

    fn disc(&mut self, cx: f32, cy: f32, radius: f32, color: Rgba) {
        let radius = radius.max(0.5);
        let left = (cx - radius).floor() as i32;
        let right = (cx + radius).ceil() as i32;
        let top = (cy - radius).floor() as i32;
        let bottom = (cy + radius).ceil() as i32;
        for y in top..=bottom {
            for x in left..=right {
                let dx = x as f32 + 0.5 - cx;
                let dy = y as f32 + 0.5 - cy;
                if dx * dx + dy * dy <= radius * radius {
                    self.blend(x, y, color);
                }
            }
        }
    }

    fn line(&mut self, x0: f32, y0: f32, x1: f32, y1: f32, color: Rgba, thickness: f32) {
        let dx = x1 - x0;
        let dy = y1 - y0;
        let steps = dx.abs().max(dy.abs()).ceil().max(1.0) as i32;
        for step in 0..=steps {
            let t = step as f32 / steps as f32;
            self.disc(x0 + dx * t, y0 + dy * t, thickness / 2.0, color);
        }
    }

    fn polyline(&mut self, points: &[(f32, f32)], color: Rgba, thickness: f32) {
        for pair in points.windows(2) {
            self.line(pair[0].0, pair[0].1, pair[1].0, pair[1].1, color, thickness);
        }
    }

    fn rect(&mut self, x: f32, y: f32, width: f32, height: f32, color: Rgba) {
        let left = x.round() as i32;
        let top = y.round() as i32;
        let right = (x + width).round() as i32;
        let bottom = (y + height).round() as i32;
        for row in top..bottom {
            for column in left..right {
                self.blend(column, row, color);
            }
        }
    }

    fn polygon(&mut self, points: &[(f32, f32)], color: Rgba) {
        if points.len() < 3 {
            return;
        }
        let min_y = points
            .iter()
            .map(|point| point.1)
            .fold(f32::INFINITY, f32::min)
            .floor() as i32;
        let max_y = points
            .iter()
            .map(|point| point.1)
            .fold(f32::NEG_INFINITY, f32::max)
            .ceil() as i32;
        for y in min_y..=max_y {
            let scan = y as f32 + 0.5;
            let mut crossings = Vec::new();
            for index in 0..points.len() {
                let (x0, y0) = points[index];
                let (x1, y1) = points[(index + 1) % points.len()];
                if (y0 <= scan && y1 > scan) || (y1 <= scan && y0 > scan) {
                    let t = (scan - y0) / (y1 - y0);
                    crossings.push(x0 + (x1 - x0) * t);
                }
            }
            crossings.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
            for pair in crossings.chunks(2) {
                if let [start, end] = pair {
                    for x in start.round() as i32..end.round() as i32 {
                        self.blend(x, y, color);
                    }
                }
            }
        }
    }

    fn into_image(self) -> Image {
        let buffer = SharedPixelBuffer::<Rgba8Pixel>::clone_from_slice(
            &self.pixels,
            self.width as u32,
            self.height as u32,
        );
        Image::from_rgba8(buffer)
    }
}

fn parse_color(source: &str) -> Rgba {
    let hex = source.trim().trim_start_matches('#');
    if hex.len() >= 6 {
        let red = u8::from_str_radix(&hex[0..2], 16).unwrap_or(47);
        let green = u8::from_str_radix(&hex[2..4], 16).unwrap_or(107);
        let blue = u8::from_str_radix(&hex[4..6], 16).unwrap_or(79);
        [red, green, blue, 235]
    } else {
        INK
    }
}

/// Renders a function graph with grid, axes and every visible function.
pub fn graph_image(data: &GraphData, width: u32, height: u32) -> Image {
    let mut canvas = Canvas::new(width, height);
    let viewport = data.viewport.normalized();
    let pad = 14.0;
    let plot_width = width as f64 - pad * 2.0;
    let plot_height = height as f64 - pad * 2.0;
    if plot_width <= 1.0 || plot_height <= 1.0 {
        return canvas.into_image();
    }
    let map = |x: f64, y: f64| -> (f32, f32) {
        let px = (pad + (x - viewport.x_min) / viewport.x_span() * plot_width) as f32;
        let py = (pad + (viewport.y_max - y) / viewport.y_span() * plot_height) as f32;
        (
            px.clamp(pad as f32, (width as f64 - pad) as f32),
            py.clamp(pad as f32, (height as f64 - pad) as f32),
        )
    };

    for tick in nice_ticks(viewport.x_min, viewport.x_max, 6) {
        let (x, _) = map(tick, 0.0);
        canvas.line(x, pad as f32, x, (height as f64 - pad) as f32, GRID, 1.0);
    }
    for tick in nice_ticks(viewport.y_min, viewport.y_max, 5) {
        let (_, y) = map(0.0, tick);
        canvas.line(pad as f32, y, (width as f64 - pad) as f32, y, GRID, 1.0);
    }
    if viewport.x_min <= 0.0 && 0.0 <= viewport.x_max {
        let (x, _) = map(0.0, 0.0);
        canvas.line(x, pad as f32, x, (height as f64 - pad) as f32, AXIS, 1.0);
    }
    if viewport.y_min <= 0.0 && 0.0 <= viewport.y_max {
        let (_, y) = map(0.0, 0.0);
        canvas.line(pad as f32, y, (width as f64 - pad) as f32, y, AXIS, 1.0);
    }

    let parameters: BTreeMap<String, f64> = data
        .parameters
        .iter()
        .map(|parameter| (parameter.name.clone(), parameter.value))
        .collect();
    for function in data.functions.iter().filter(|function| function.is_visible) {
        let color = parse_color(&function.color_hex);
        let segments = graph::sample_function(
            &function.expression,
            &parameters,
            viewport.x_min,
            viewport.x_max,
            320,
        );
        for segment in segments {
            let points: Vec<(f32, f32)> =
                segment.iter().map(|point| map(point.x, point.y)).collect();
            canvas.polyline(&points, color, 1.6);
        }
        if function.shows_derivative {
            let segments = graph::sample_derivative(
                &function.expression,
                &parameters,
                viewport.x_min,
                viewport.x_max,
                320,
            );
            for segment in segments {
                let points: Vec<(f32, f32)> =
                    segment.iter().map(|point| map(point.x, point.y)).collect();
                canvas.polyline(&points, [color[0], color[1], color[2], 120], 1.0);
            }
        }
    }
    canvas.into_image()
}

/// Renders a chart preview. Every chart kind draws something readable; the
/// text labels live in the card title because the rasteriser has no font.
pub fn chart_image(data: &ChartData, width: u32, height: u32) -> Image {
    let mut canvas = Canvas::new(width, height);
    let pad = 14.0;
    let plot_width = width as f64 - pad * 2.0;
    let plot_height = height as f64 - pad * 2.0;
    if plot_width <= 1.0 || plot_height <= 1.0 {
        return canvas.into_image();
    }
    let values: Vec<f64> = data
        .series
        .iter()
        .flat_map(|series| series.values.iter().copied())
        .filter(|value| value.is_finite())
        .collect();
    let maximum = values
        .iter()
        .copied()
        .fold(f64::NEG_INFINITY, f64::max)
        .max(0.0);
    let minimum = values
        .iter()
        .copied()
        .fold(f64::INFINITY, f64::min)
        .min(0.0);
    let span = (maximum - minimum).max(1e-9);
    let baseline = pad + (maximum / span) * plot_height;
    let map_y = |value: f64| -> f32 { (pad + (maximum - value) / span * plot_height) as f32 };

    canvas.line(
        pad as f32,
        baseline as f32,
        (width as f64 - pad) as f32,
        baseline as f32,
        AXIS,
        1.0,
    );

    let series_count = data.series.len().max(1);
    let palette = ChartData::PALETTE;
    match data.kind {
        ChartKind::Pie | ChartKind::Donut => {
            let total: f64 = data
                .series
                .first()
                .map(|series| series.values.iter().filter(|value| **value > 0.0).sum())
                .unwrap_or(0.0);
            if total > 0.0 {
                let center = (width as f32 / 2.0, height as f32 / 2.0);
                let radius = plot_height.min(plot_width) as f32 / 2.0;
                let inner = if data.kind == ChartKind::Donut {
                    radius * 0.55
                } else {
                    0.0
                };
                let mut start = -90.0_f32;
                for (index, value) in data
                    .series
                    .first()
                    .map(|series| series.values.clone())
                    .unwrap_or_default()
                    .into_iter()
                    .enumerate()
                {
                    if value <= 0.0 {
                        continue;
                    }
                    let sweep = (value / total * 360.0) as f32;
                    let color = parse_color(palette[index % palette.len()]);
                    let steps = ((sweep.abs() / 4.0).ceil() as usize).max(2);
                    let mut points = Vec::new();
                    for step in 0..=steps {
                        let angle = (start + sweep * step as f32 / steps as f32).to_radians();
                        points.push((
                            center.0 + radius * angle.cos(),
                            center.1 + radius * angle.sin(),
                        ));
                    }
                    if inner > 0.0 {
                        for step in (0..=steps).rev() {
                            let angle = (start + sweep * step as f32 / steps as f32).to_radians();
                            points.push((
                                center.0 + inner * angle.cos(),
                                center.1 + inner * angle.sin(),
                            ));
                        }
                    } else {
                        points.push(center);
                    }
                    canvas.polygon(&points, color);
                    start += sweep;
                }
            }
        }
        ChartKind::Bar | ChartKind::StackedBar | ChartKind::Histogram => {
            let rows = data
                .series
                .iter()
                .map(|series| series.values.len())
                .max()
                .unwrap_or(0);
            if rows > 0 {
                let group_width = plot_width / rows as f64;
                let bar_width = (group_width * 0.8 / series_count as f64).max(1.0);
                for (series_index, series) in data.series.iter().enumerate() {
                    let color = parse_color(if series.color_hex.is_empty() {
                        palette[series_index % palette.len()]
                    } else {
                        &series.color_hex
                    });
                    for (row, value) in series.values.iter().enumerate() {
                        if !value.is_finite() {
                            continue;
                        }
                        let x = pad
                            + row as f64 * group_width
                            + group_width * 0.1
                            + series_index as f64 * bar_width;
                        let y = map_y(*value);
                        let top = y.min(baseline as f32);
                        let bottom = y.max(baseline as f32);
                        canvas.rect(
                            x as f32,
                            top,
                            bar_width as f32,
                            (bottom - top).max(1.0),
                            color,
                        );
                    }
                }
            }
        }
        ChartKind::HorizontalBar => {
            let rows = data
                .series
                .iter()
                .map(|series| series.values.len())
                .max()
                .unwrap_or(0);
            if rows > 0 {
                let row_height = plot_height / rows as f64;
                let maximum_bar = values
                    .iter()
                    .copied()
                    .fold(0.0_f64, |accumulator, value| accumulator.max(value.abs()))
                    .max(1e-9);
                for (series_index, series) in data.series.iter().enumerate() {
                    let color = parse_color(if series.color_hex.is_empty() {
                        palette[series_index % palette.len()]
                    } else {
                        &series.color_hex
                    });
                    for (row, value) in series.values.iter().enumerate() {
                        if !value.is_finite() {
                            continue;
                        }
                        let y = pad + row as f64 * row_height;
                        let length = value.abs() / maximum_bar * plot_width;
                        canvas.rect(
                            pad as f32,
                            y as f32 + 1.0,
                            length as f32,
                            (row_height - 2.0).max(1.0) as f32,
                            color,
                        );
                    }
                }
            }
        }
        ChartKind::Scatter | ChartKind::DotPlot => {
            for (series_index, series) in data.series.iter().enumerate() {
                let color = parse_color(if series.color_hex.is_empty() {
                    palette[series_index % palette.len()]
                } else {
                    &series.color_hex
                });
                let count = series.values.len().max(1);
                for (row, value) in series.values.iter().enumerate() {
                    if !value.is_finite() {
                        continue;
                    }
                    let x = pad + row as f64 / (count - 1).max(1) as f64 * plot_width;
                    canvas.disc(x as f32, map_y(*value), 2.2, color);
                }
            }
        }
        ChartKind::BoxPlot => {
            for (series_index, series) in data.series.iter().enumerate() {
                let mut sorted: Vec<f64> = series
                    .values
                    .iter()
                    .copied()
                    .filter(|value| value.is_finite())
                    .collect();
                if sorted.is_empty() {
                    continue;
                }
                sorted.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
                let quantile = |fraction: f64| -> f64 {
                    let position = fraction * (sorted.len() - 1) as f64;
                    let lower = position.floor() as usize;
                    let upper = position.ceil() as usize;
                    let weight = position - lower as f64;
                    sorted[lower] * (1.0 - weight) + sorted[upper] * weight
                };
                let center = pad
                    + (series_index as f64 + 0.5) / data.series.len().max(1) as f64 * plot_width;
                let width = (plot_width / data.series.len().max(1) as f64 * 0.4) as f32;
                let color = parse_color(palette[series_index % palette.len()]);
                let min = map_y(quantile(0.0));
                let q1 = map_y(quantile(0.25));
                let median = map_y(quantile(0.5));
                let q3 = map_y(quantile(0.75));
                let max = map_y(quantile(1.0));
                canvas.line(center as f32, min, center as f32, max, color, 1.0);
                canvas.rect(
                    center as f32 - width / 2.0,
                    q3.min(q1),
                    width,
                    (q1 - q3).abs().max(1.0),
                    [color[0], color[1], color[2], 90],
                );
                canvas.line(
                    center as f32 - width / 2.0,
                    median,
                    center as f32 + width / 2.0,
                    median,
                    color,
                    1.4,
                );
            }
        }
        _ => {
            for (series_index, series) in data.series.iter().enumerate() {
                let color = parse_color(if series.color_hex.is_empty() {
                    palette[series_index % palette.len()]
                } else {
                    &series.color_hex
                });
                let count = series.values.len().max(1);
                let points: Vec<(f32, f32)> = series
                    .values
                    .iter()
                    .enumerate()
                    .filter(|(_, value)| value.is_finite())
                    .map(|(row, value)| {
                        (
                            (pad + row as f64 / (count - 1).max(1) as f64 * plot_width) as f32,
                            map_y(*value),
                        )
                    })
                    .collect();
                if matches!(data.kind, ChartKind::Area | ChartKind::StackedArea) && points.len() > 1
                {
                    let mut polygon = points.clone();
                    polygon.push((
                        points.last().map(|point| point.0).unwrap_or(pad as f32),
                        baseline as f32,
                    ));
                    polygon.push((points[0].0, baseline as f32));
                    canvas.polygon(&polygon, [color[0], color[1], color[2], 60]);
                }
                if data.kind == ChartKind::StepLine {
                    let mut stepped = Vec::new();
                    for pair in points.windows(2) {
                        stepped.push(pair[0]);
                        stepped.push((pair[1].0, pair[0].1));
                    }
                    if let Some(last) = points.last() {
                        stepped.push(*last);
                    }
                    canvas.polyline(&stepped, color, 1.6);
                } else {
                    canvas.polyline(&points, color, 1.6);
                }
            }
        }
    }
    canvas.into_image()
}

/// Renders an ink drawing, scaled to fit.
pub fn ink_image(data: &DrawingData, width: u32, height: u32) -> Image {
    let mut canvas = Canvas::new(width, height);
    let (bounds_x, bounds_y, bounds_width, bounds_height) = data.bounds();
    if bounds_width <= 0.0 || bounds_height <= 0.0 {
        return canvas.into_image();
    }
    let pad = 10.0;
    let scale_x = (width as f64 - pad * 2.0) / bounds_width;
    let scale_y = (height as f64 - pad * 2.0) / bounds_height;
    let scale = scale_x.min(scale_y);
    let offset_x = (width as f64 - bounds_width * scale) / 2.0;
    let offset_y = (height as f64 - bounds_height * scale) / 2.0;
    let map = |x: f64, y: f64| -> (f32, f32) {
        (
            (offset_x + (x - bounds_x) * scale) as f32,
            (offset_y + (y - bounds_y) * scale) as f32,
        )
    };
    let color = parse_color(&data.color_hex);
    let thickness = (data.line_width * scale).clamp(1.0, 6.0) as f32;
    match data.tool {
        DrawingTool::Pen | DrawingTool::Highlighter => {
            let points: Vec<(f32, f32)> = data
                .points
                .iter()
                .map(|point| map(point.x, point.y))
                .collect();
            canvas.polyline(&points, color, thickness);
        }
        DrawingTool::Line | DrawingTool::Arrow => {
            let start = map(data.start.x, data.start.y);
            let end = map(data.end.x, data.end.y);
            canvas.line(start.0, start.1, end.0, end.1, color, thickness);
            if data.tool == DrawingTool::Arrow {
                let angle = (end.1 - start.1).atan2(end.0 - start.0);
                let length = 8.0;
                for side in [2.6, -2.6] {
                    canvas.line(
                        end.0,
                        end.1,
                        end.0 - length * (angle + side).cos(),
                        end.1 - length * (angle + side).sin(),
                        color,
                        thickness,
                    );
                }
            }
        }
        DrawingTool::Rectangle => {
            let start = map(data.start.x, data.start.y);
            let end = map(data.end.x, data.end.y);
            let left = start.0.min(end.0);
            let top = start.1.min(end.1);
            let width = (start.0 - end.0).abs();
            let height = (start.1 - end.1).abs();
            if data.filled {
                canvas.rect(left, top, width, height, [color[0], color[1], color[2], 80]);
            }
            canvas.line(left, top, left + width, top, color, thickness);
            canvas.line(
                left + width,
                top,
                left + width,
                top + height,
                color,
                thickness,
            );
            canvas.line(
                left + width,
                top + height,
                left,
                top + height,
                color,
                thickness,
            );
            canvas.line(left, top + height, left, top, color, thickness);
        }
        DrawingTool::Ellipse => {
            let start = map(data.start.x, data.start.y);
            let end = map(data.end.x, data.end.y);
            let center = ((start.0 + end.0) / 2.0, (start.1 + end.1) / 2.0);
            let radius_x = (start.0 - end.0).abs() / 2.0;
            let radius_y = (start.1 - end.1).abs() / 2.0;
            let points: Vec<(f32, f32)> = (0..=48)
                .map(|step| {
                    let angle = step as f32 / 48.0 * std::f32::consts::TAU;
                    (
                        center.0 + radius_x * angle.cos(),
                        center.1 + radius_y * angle.sin(),
                    )
                })
                .collect();
            if data.filled {
                canvas.polygon(&points, [color[0], color[1], color[2], 80]);
            }
            canvas.polyline(&points, color, thickness);
        }
        DrawingTool::Diamond => {
            let start = map(data.start.x, data.start.y);
            let end = map(data.end.x, data.end.y);
            let center_x = (start.0 + end.0) / 2.0;
            let center_y = (start.1 + end.1) / 2.0;
            let points = [
                (center_x, start.1),
                (end.0, center_y),
                (center_x, end.1),
                (start.0, center_y),
                (center_x, start.1),
            ];
            if data.filled {
                canvas.polygon(&points, [color[0], color[1], color[2], 80]);
            }
            canvas.polyline(&points, color, thickness);
        }
    }
    canvas.into_image()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn colors_parse_hex_and_fall_back() {
        assert_eq!(parse_color("#2F6B4F"), [47, 107, 79, 235]);
        assert_eq!(parse_color("nonsense"), INK);
    }

    #[test]
    fn graph_and_chart_images_have_the_requested_size() {
        let graph = graph_image(&GraphData::default(), 320, 120);
        assert_eq!(graph.size().width, 320);
        assert_eq!(graph.size().height, 120);
        let chart = chart_image(&ChartData::starter(ChartKind::Line), 320, 120);
        assert_eq!(chart.size().width, 320);
    }

    #[test]
    fn empty_ink_does_not_panic() {
        let image = ink_image(&DrawingData::default(), 100, 60);
        assert_eq!(image.size().width, 100);
    }
}

//! Chart drawing: line, area, bar, scatter, pie, donut, histogram and box
//! plots share one card layout and value scale.

use inkdown_core::models::{ChartData, ChartKind, ChartSeries};
use std::collections::BTreeMap;
use tiny_skia::{Color, LineCap, LineJoin, PathBuilder, Stroke, Transform};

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
}

pub fn draw_chart(
    scene: &mut Scene,
    fonts: &FontBook,
    chart: &ChartData,
    x: f32,
    y: f32,
    width: f32,
    height: f32,
    palette: &Palette,
) {
    let card = color(palette.paper);
    let border = color(palette.border);
    let ink = color(palette.ink);
    let muted = color(palette.muted);
    let panel = color(palette.panel);
    let radius = 8.0;
    scene.rect(x, y, width, height, border, radius);
    scene.rect(
        x + 1.0,
        y + 1.0,
        width - 2.0,
        height - 2.0,
        card,
        radius - 1.0,
    );

    let title = if chart.title.trim().is_empty() {
        format!("{} chart", chart.kind.display_name())
    } else {
        chart.title.clone()
    };
    let title_style = Style::new(Role::Sans, 13.0, ink).bold(true);
    scene.text(
        fonts,
        &[Span::new(title, title_style)],
        x + 14.0,
        y + 10.0,
        width - 28.0,
        Align::Left,
        1.25,
    );

    if chart.kind == ChartKind::Pie || chart.kind == ChartKind::Donut {
        draw_pie(scene, fonts, chart, x, y, width, height, palette);
        return;
    }
    if chart.kind == ChartKind::Histogram {
        draw_histogram(scene, fonts, chart, x, y, width, height, palette);
        return;
    }
    if chart.kind == ChartKind::BoxPlot {
        draw_box_plot(scene, fonts, chart, x, y, width, height, palette);
        return;
    }

    let series = chart.evaluated_series(&BTreeMap::new());
    let labels = &chart.labels;
    let count = labels.len().max(1);
    let legend_height = if chart.show_legend && !series.is_empty() {
        22.0
    } else {
        0.0
    };
    let plot = Area {
        x: x + 52.0,
        y: y + 36.0,
        width: (width - 70.0).max(40.0),
        height: (height - 86.0 - legend_height).max(30.0),
    };
    scene.rect(
        plot.x,
        plot.y,
        plot.width,
        plot.height,
        alpha(palette.panel, 0.35),
        3.0,
    );

    let (minimum, maximum) = value_range(chart, &series);
    let log_y = chart.uses_logarithmic_y() && minimum > 0.0;
    let map_y = |value: f64| -> f32 {
        let value = if log_y { value.max(1e-9).ln() } else { value };
        let minimum = if log_y {
            minimum.max(1e-9).ln()
        } else {
            minimum
        };
        let maximum = if log_y {
            maximum.max(1e-9).ln()
        } else {
            maximum
        };
        let span = (maximum - minimum).max(1e-9);
        plot.bottom() - ((value - minimum) / span) as f32 * plot.height
    };
    let band = plot.width / count as f32;
    let map_x = |index: usize| -> f32 {
        if matches!(
            chart.kind,
            ChartKind::Bar | ChartKind::StackedBar | ChartKind::HorizontalBar | ChartKind::DotPlot
        ) {
            plot.x + band * (index as f32 + 0.5)
        } else if count <= 1 {
            plot.x + plot.width / 2.0
        } else {
            plot.x + plot.width * index as f32 / (count - 1) as f32
        }
    };

    // Grid and value labels.
    let ticks = inkdown_core::graph::nice_ticks(minimum, maximum, 4);
    for tick in &ticks {
        if !tick.is_finite() {
            continue;
        }
        let y = map_y(*tick);
        if y < plot.y - 1.0 || y > plot.bottom() + 1.0 {
            continue;
        }
        scene.line(plot.x, y, plot.right(), y, alpha(palette.border, 0.75), 0.7);
        let label = format_tick(*tick);
        let style = Style::new(Role::Sans, 9.0, muted);
        scene.text(
            fonts,
            &[Span::new(label, style)],
            x + 3.0,
            y - 6.0,
            44.0,
            Align::Right,
            1.1,
        );
    }
    scene.line(
        plot.x,
        plot.bottom(),
        plot.right(),
        plot.bottom(),
        border,
        1.0,
    );

    // Category labels.
    let label_step = (count as f32 / 8.0).ceil().max(1.0) as usize;
    for index in (0..count).step_by(label_step) {
        if let Some(label) = labels.get(index) {
            let style = Style::new(Role::Sans, 9.0, muted);
            let text = truncate(label, 14);
            let left = map_x(index) - band / 2.0;
            scene.text(
                fonts,
                &[Span::new(text, style)],
                left,
                plot.bottom() + 6.0,
                band,
                Align::Center,
                1.2,
            );
        }
    }

    match chart.kind {
        ChartKind::Line | ChartKind::SmoothLine | ChartKind::StepLine => {
            for (index, item) in series.iter().enumerate() {
                draw_line_series(
                    scene,
                    item,
                    &map_x,
                    &map_y,
                    count,
                    chart.kind,
                    series_color(palette, index),
                    false,
                    0.0,
                );
            }
        }
        ChartKind::Area => {
            for (index, item) in series.iter().enumerate() {
                let color = series_color(palette, index);
                let points: Vec<(f32, f32)> = (0..count)
                    .map(|position| {
                        (
                            map_x(position),
                            map_y(*item.values.get(position).unwrap_or(&0.0)),
                        )
                    })
                    .collect();
                if let Some(path) = area_path(&points, plot.bottom()) {
                    scene.path(
                        path,
                        Some(alpha(color.to_hex().as_str(), 0.18)),
                        None,
                        plot.bottom(),
                    );
                }
                draw_line_series(
                    scene,
                    item,
                    &map_x,
                    &map_y,
                    count,
                    ChartKind::Line,
                    color,
                    true,
                    0.0,
                );
            }
        }
        ChartKind::StackedArea => {
            let mut baseline = vec![0.0_f64; count];
            for (index, item) in series.iter().enumerate() {
                let mut top = Vec::with_capacity(count);
                for position in 0..count {
                    let value = *item.values.get(position).unwrap_or(&0.0);
                    top.push(baseline[position] + value);
                }
                let mut upper: Vec<(f32, f32)> = Vec::with_capacity(count);
                let mut lower: Vec<(f32, f32)> = Vec::with_capacity(count);
                for position in 0..count {
                    upper.push((map_x(position), map_y(top[position])));
                    lower.push((map_x(position), map_y(baseline[position])));
                }
                lower.reverse();
                upper.extend(lower);
                if let Some(path) = area_path(&upper, plot.bottom()) {
                    let tint = series_color(palette, index);
                    scene.path(
                        path,
                        Some(alpha(tint.to_hex().as_str(), 0.30)),
                        None,
                        plot.bottom(),
                    );
                }
                baseline = top;
            }
        }
        ChartKind::Bar | ChartKind::StackedBar => {
            let group = if chart.kind == ChartKind::StackedBar {
                1
            } else {
                series.len().max(1)
            };
            let slot = band * 0.72 / group as f32;
            for (series_index, item) in series.iter().enumerate() {
                let mut stack = 0.0_f64;
                for position in 0..count {
                    let value = *item.values.get(position).unwrap_or(&0.0);
                    let (low, high) = if chart.kind == ChartKind::StackedBar {
                        let low = stack;
                        stack += value;
                        (low, stack)
                    } else {
                        (0.0, value)
                    };
                    let top = map_y(low.max(high));
                    let bottom = map_y(low.min(high));
                    let center = map_x(position);
                    let offset = if group > 1 {
                        (series_index as f32 - (group as f32 - 1.0) / 2.0) * slot
                    } else {
                        0.0
                    };
                    let left = center - band * 0.36 + offset + slot / 2.0 - slot * 0.42;
                    scene.rect(
                        left,
                        top.max(plot.y),
                        slot * 0.84,
                        (bottom - top.max(plot.y)).max(1.0),
                        series_color(palette, series_index),
                        2.0,
                    );
                }
            }
        }
        ChartKind::HorizontalBar => {
            let slot = plot.height / count as f32;
            let bar = (slot * 0.66 / series.len().max(1) as f32).max(3.0);
            for (series_index, item) in series.iter().enumerate() {
                for position in 0..count {
                    let value = *item.values.get(position).unwrap_or(&0.0);
                    let zero = map_y(0.0);
                    let value_y = map_y(value);
                    let left = zero.min(value_y);
                    let top =
                        plot.y + slot * position as f32 + slot * 0.14 + series_index as f32 * bar;
                    scene.rect(
                        left,
                        top,
                        (value_y - zero).abs().max(1.0),
                        bar * 0.86,
                        series_color(palette, series_index),
                        2.0,
                    );
                }
            }
            for tick in &ticks {
                let xpos = map_y(*tick);
                if xpos >= plot.x && xpos <= plot.right() {
                    let style = Style::new(Role::Sans, 9.0, muted);
                    scene.text(
                        fonts,
                        &[Span::new(format_tick(*tick), style)],
                        xpos - 20.0,
                        plot.bottom() + 6.0,
                        40.0,
                        Align::Center,
                        1.1,
                    );
                }
            }
        }
        ChartKind::Scatter | ChartKind::DotPlot => {
            for (index, item) in series.iter().enumerate() {
                let color = series_color(palette, index);
                for position in 0..count {
                    let value = *item.values.get(position).unwrap_or(&0.0);
                    let cx = map_x(position);
                    let cy = map_y(value);
                    draw_dot(scene, cx, cy, 3.1, color);
                }
            }
        }
        _ => {}
    }

    if let Some(trend) = &chart.trend_line {
        if let Some(item) = series.get(trend.series_index) {
            let values = chart.trend_values(trend);
            let points: Vec<(f32, f32)> = values
                .iter()
                .enumerate()
                .map(|(index, value)| (map_x(index), map_y(*value)))
                .collect();
            draw_polyline(scene, &points, alpha(palette.accent, 0.8), 1.3, true);
            let _ = item;
        }
    }

    if let Some(bars) = &chart.error_bars {
        for (series_index, item) in series.iter().enumerate() {
            let Some(error) = bars.iter().find(|bar| bar.series_id == item.id) else {
                continue;
            };
            let color = series_color(palette, series_index);
            for position in 0..count {
                let value = *item.values.get(position).unwrap_or(&0.0);
                let low = value - error.lower_value(position).abs();
                let high = value + error.upper_value(position).abs();
                let cx = map_x(position);
                scene.line(cx, map_y(low), cx, map_y(high), color, 1.0);
                scene.line(cx - 3.0, map_y(low), cx + 3.0, map_y(low), color, 1.0);
                scene.line(cx - 3.0, map_y(high), cx + 3.0, map_y(high), color, 1.0);
            }
        }
    }

    if let Some(annotations) = &chart.annotations {
        for annotation in annotations {
            let Some(item) = series.get(annotation.series_index) else {
                continue;
            };
            let Some(value) = item.values.get(annotation.point_index) else {
                continue;
            };
            let cx = map_x(annotation.point_index);
            let cy = map_y(*value);
            draw_dot(scene, cx, cy, 2.6, color(palette.danger));
            let style = Style::new(Role::Sans, 9.0, color(palette.ink));
            scene.text(
                fonts,
                &[Span::new(annotation.text.clone(), style)],
                cx + 5.0,
                cy - 14.0,
                130.0,
                Align::Left,
                1.15,
            );
        }
    }

    if chart.show_legend {
        draw_legend(
            scene,
            fonts,
            &series,
            plot.right(),
            plot.bottom() + 20.0,
            palette,
        );
    }
    let _ = panel;
}

fn draw_line_series(
    scene: &mut Scene,
    series: &ChartSeries,
    map_x: &impl Fn(usize) -> f32,
    map_y: &impl Fn(f64) -> f32,
    count: usize,
    kind: ChartKind,
    color: Color,
    skip_stroke: bool,
    _offset: f32,
) {
    let points: Vec<(f32, f32)> = (0..count)
        .map(|index| {
            let value = *series.values.get(index).unwrap_or(&0.0);
            (map_x(index), map_y(value))
        })
        .collect();
    if points.is_empty() {
        return;
    }
    if !skip_stroke {
        match kind {
            ChartKind::SmoothLine => draw_smooth(scene, &points, color, 1.8),
            ChartKind::StepLine => {
                for pair in points.windows(2) {
                    scene.line(pair[0].0, pair[0].1, pair[1].0, pair[0].1, color, 1.7);
                    scene.line(pair[1].0, pair[0].1, pair[1].0, pair[1].1, color, 1.7);
                }
            }
            _ => draw_polyline(scene, &points, color, 1.8, false),
        }
    }
}

fn draw_smooth(scene: &mut Scene, points: &[(f32, f32)], color: Color, width: f32) {
    if points.len() < 2 {
        return;
    }
    let mut builder = PathBuilder::new();
    builder.move_to(points[0].0, points[0].1);
    for index in 1..points.len() {
        let previous = points[index - 1];
        let current = points[index];
        let midpoint = (
            (previous.0 + current.0) / 2.0,
            (previous.1 + current.1) / 2.0,
        );
        if index == 1 {
            builder.line_to(midpoint.0, midpoint.1);
        } else {
            builder.quad_to(previous.0, previous.1, midpoint.0, midpoint.1);
        }
    }
    let last = points[points.len() - 1];
    builder.line_to(last.0, last.1);
    if let Some(path) = builder.finish() {
        scene.path(path, None, Some((color, width)), last.1);
    }
}

fn draw_polyline(scene: &mut Scene, points: &[(f32, f32)], color: Color, width: f32, dashed: bool) {
    if points.len() < 2 {
        return;
    }
    if dashed {
        for (index, pair) in points.windows(2).enumerate() {
            if index % 2 == 0 {
                scene.line(pair[0].0, pair[0].1, pair[1].0, pair[1].1, color, width);
            }
        }
        return;
    }
    let mut builder = PathBuilder::new();
    builder.move_to(points[0].0, points[0].1);
    for point in &points[1..] {
        builder.line_to(point.0, point.1);
    }
    if let Some(path) = builder.finish() {
        let bottom = points.iter().map(|point| point.1).fold(0.0, f32::max);
        scene.path(path, None, Some((color, width)), bottom);
    }
}

fn area_path(points: &[(f32, f32)], baseline: f32) -> Option<tiny_skia::Path> {
    if points.len() < 2 {
        return None;
    }
    let mut builder = PathBuilder::new();
    builder.move_to(points[0].0, baseline);
    for point in points {
        builder.line_to(point.0, point.1);
    }
    builder.line_to(points[points.len() - 1].0, baseline);
    builder.close();
    builder.finish()
}

fn value_range(chart: &ChartData, series: &[ChartSeries]) -> (f64, f64) {
    let mut minimum = f64::INFINITY;
    let mut maximum = f64::NEG_INFINITY;
    let stacked = matches!(chart.kind, ChartKind::StackedArea | ChartKind::StackedBar);
    let count = chart.labels.len().max(1);
    for index in 0..count {
        let mut sum = 0.0;
        for item in series {
            let value = *item.values.get(index).unwrap_or(&0.0);
            if stacked {
                sum += value;
            } else {
                minimum = minimum.min(value);
                maximum = maximum.max(value);
            }
        }
        if stacked {
            minimum = minimum.min(sum.min(0.0));
            maximum = maximum.max(sum.max(0.0));
        }
    }
    if let Some(range) = chart.y_axis_range {
        return (range.min, range.max);
    }
    minimum = minimum.min(0.0);
    maximum = maximum.max(0.0);
    if !minimum.is_finite() || !maximum.is_finite() {
        return (0.0, 1.0);
    }
    if (maximum - minimum).abs() < 1e-9 {
        maximum = minimum + 1.0;
    }
    let padding = (maximum - minimum) * 0.08;
    (minimum - padding, maximum + padding)
}

fn draw_legend(
    scene: &mut Scene,
    fonts: &FontBook,
    series: &[ChartSeries],
    right: f32,
    y: f32,
    palette: &Palette,
) {
    let muted = color(palette.muted);
    let style = Style::new(Role::Sans, 9.5, muted);
    let mut cursor = right;
    for (index, item) in series.iter().enumerate().rev() {
        let label = truncate(&item.name, 18);
        let text_width = fonts.width(style.face(), &label, style.size);
        let width = text_width + 16.0;
        cursor -= width;
        if cursor < 0.0 {
            break;
        }
        draw_dot(
            scene,
            cursor + 4.0,
            y + 5.0,
            3.2,
            series_color(palette, index),
        );
        scene.text(
            fonts,
            &[Span::new(label, style.clone())],
            cursor + 10.0,
            y - 1.0,
            text_width + 8.0,
            Align::Left,
            1.2,
        );
        cursor -= 8.0;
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

fn draw_pie(
    scene: &mut Scene,
    fonts: &FontBook,
    chart: &ChartData,
    x: f32,
    y: f32,
    width: f32,
    height: f32,
    palette: &Palette,
) {
    let series = chart.evaluated_series(&BTreeMap::new());
    let Some(first) = series.first() else {
        return;
    };
    let positive: Vec<f64> = chart
        .labels
        .iter()
        .enumerate()
        .map(|(index, _)| *first.values.get(index).unwrap_or(&0.0))
        .map(|value| value.max(0.0))
        .collect();
    let total: f64 = positive.iter().sum();
    if total <= 0.0 {
        return;
    }
    let legend_width = width * 0.36;
    let center = (
        x + 18.0 + (width - legend_width - 40.0) / 2.0,
        y + height / 2.0 + 8.0,
    );
    let radius = ((height - 60.0).min(width - legend_width - 50.0) / 2.0).max(24.0);
    let mut angle = -std::f32::consts::FRAC_PI_2;
    for (index, value) in positive.iter().enumerate() {
        let fraction = (*value / total) as f32;
        let sweep = fraction * std::f32::consts::TAU;
        if sweep <= 0.0 {
            continue;
        }
        let mut builder = PathBuilder::new();
        builder.move_to(center.0, center.1);
        let steps = ((sweep / 0.08).ceil() as usize).max(2);
        for step in 0..=steps {
            let current = angle + sweep * step as f32 / steps as f32;
            builder.line_to(
                center.0 + current.cos() * radius,
                center.1 + current.sin() * radius,
            );
        }
        builder.close();
        if let Some(path) = builder.finish() {
            let tint = if chart.series.len() > 1 {
                series_color(palette, index)
            } else {
                color(&chart.series[0].color_hex)
            };
            scene.path(
                path,
                Some(tint),
                Some((color(palette.paper), 1.2)),
                center.1 + radius,
            );
        }
        angle += sweep;
    }
    if chart.kind == ChartKind::Donut {
        let mut builder = PathBuilder::new();
        builder.move_to(center.0 - radius * 0.56, center.1);
        let steps = 64;
        for step in 0..=steps {
            let current = std::f32::consts::TAU * step as f32 / steps as f32;
            builder.line_to(
                center.0 + current.cos() * radius * 0.56,
                center.1 + current.sin() * radius * 0.56,
            );
        }
        builder.close();
        if let Some(path) = builder.finish() {
            scene.path(path, Some(color(palette.paper)), None, center.1 + radius);
        }
    }

    // Legend with values and percentages.
    let mut cursor = y + 44.0;
    for (index, label) in chart.labels.iter().enumerate() {
        if cursor > y + height - 14.0 {
            break;
        }
        let value = *positive.get(index).unwrap_or(&0.0);
        let tint = if chart.series.len() > 1 {
            series_color(palette, index)
        } else {
            color(&chart.series[0].color_hex)
        };
        draw_dot(
            scene,
            x + width - legend_width + 4.0,
            cursor + 5.0,
            3.4,
            tint,
        );
        let style = Style::new(Role::Sans, 9.5, color(palette.ink));
        let value_style = Style::new(Role::Sans, 9.0, color(palette.muted));
        scene.text(
            fonts,
            &[Span::new(truncate(label, 20), style)],
            x + width - legend_width + 14.0,
            cursor,
            legend_width - 30.0,
            Align::Left,
            1.2,
        );
        scene.text(
            fonts,
            &[Span::new(
                format!("{} · {:.0}%", format_value(value), value / total * 100.0),
                value_style,
            )],
            x + width - legend_width + 12.0,
            cursor + 12.0,
            legend_width - 24.0,
            Align::Left,
            1.2,
        );
        cursor += 29.0;
    }
}

fn draw_histogram(
    scene: &mut Scene,
    fonts: &FontBook,
    chart: &ChartData,
    x: f32,
    y: f32,
    width: f32,
    height: f32,
    palette: &Palette,
) {
    let series = chart.evaluated_series(&BTreeMap::new());
    let values: Vec<f64> = series
        .iter()
        .flat_map(|item| item.values.iter().copied())
        .filter(|value| value.is_finite())
        .collect();
    if values.is_empty() {
        return;
    }
    let minimum = values.iter().copied().fold(f64::INFINITY, f64::min);
    let maximum = values.iter().copied().fold(f64::NEG_INFINITY, f64::max);
    let span = (maximum - minimum).max(1e-9);
    let bins = 12usize;
    let mut counts = vec![0.0_f64; bins];
    for value in &values {
        let index = (((value - minimum) / span) * bins as f64).floor() as usize;
        counts[index.min(bins - 1)] += 1.0;
    }
    let plot = Area {
        x: x + 44.0,
        y: y + 40.0,
        width: width - 62.0,
        height: height - 92.0,
    };
    let ceiling = counts.iter().copied().fold(1.0, f64::max) * 1.1;
    let slot = plot.width / bins as f32;
    let tint = color(
        &chart
            .series
            .first()
            .map(|item| item.color_hex.as_str())
            .unwrap_or("#2F6B4F"),
    );
    for (index, count) in counts.iter().enumerate() {
        let bar_height = (*count / ceiling) as f32 * plot.height;
        scene.rect(
            plot.x + index as f32 * slot + 1.0,
            plot.bottom() - bar_height,
            slot - 2.0,
            bar_height,
            tint,
            1.5,
        );
    }
    scene.line(
        plot.x,
        plot.bottom(),
        plot.right(),
        plot.bottom(),
        color(palette.border),
        1.0,
    );
    let style = Style::new(Role::Sans, 9.0, color(palette.muted));
    scene.text(
        fonts,
        &[Span::new(format_value(minimum), style.clone())],
        plot.x,
        plot.bottom() + 5.0,
        plot.width / 2.0,
        Align::Left,
        1.2,
    );
    scene.text(
        fonts,
        &[Span::new(format_value(maximum), style)],
        plot.x + plot.width / 2.0,
        plot.bottom() + 5.0,
        plot.width / 2.0,
        Align::Right,
        1.2,
    );
}

fn draw_box_plot(
    scene: &mut Scene,
    fonts: &FontBook,
    chart: &ChartData,
    x: f32,
    y: f32,
    width: f32,
    height: f32,
    palette: &Palette,
) {
    let series = chart.evaluated_series(&BTreeMap::new());
    let plot = Area {
        x: x + 52.0,
        y: y + 40.0,
        width: width - 70.0,
        height: height - 92.0,
    };
    let mut minimum = f64::INFINITY;
    let mut maximum = f64::NEG_INFINITY;
    for item in &series {
        for value in &item.values {
            minimum = minimum.min(*value);
            maximum = maximum.max(*value);
        }
    }
    if !minimum.is_finite() || !maximum.is_finite() {
        return;
    }
    let span = (maximum - minimum).max(1e-9);
    let map_y = |value: f64| plot.bottom() - ((value - minimum) / span) as f32 * plot.height;
    let slot = plot.width / series.len().max(1) as f32;
    for (index, item) in series.iter().enumerate() {
        let mut values: Vec<f64> = item.values.clone();
        values.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
        if values.is_empty() {
            continue;
        }
        let quantile = |q: f64| -> f64 {
            let position = (values.len() - 1) as f64 * q;
            let lower = position.floor() as usize;
            let upper = position.ceil() as usize;
            let fraction = position - lower as f64;
            values[lower] * (1.0 - fraction) + values[upper] * fraction
        };
        let q1 = quantile(0.25);
        let median = quantile(0.5);
        let q3 = quantile(0.75);
        let low = values[0];
        let high = values[values.len() - 1];
        let cx = plot.x + slot * (index as f32 + 0.5);
        let tint = series_color(palette, index);
        let ink = color(palette.ink);
        scene.line(
            cx,
            map_y(low),
            cx,
            map_y(high),
            alpha(palette.ink, 0.65),
            1.0,
        );
        scene.rect(
            cx - slot * 0.22,
            map_y(q3),
            slot * 0.44,
            (map_y(q1) - map_y(q3)).max(2.0),
            alpha(tint.to_hex().as_str(), 0.35),
            2.0,
        );
        scene.line(
            cx - slot * 0.22,
            map_y(median),
            cx + slot * 0.22,
            map_y(median),
            ink,
            1.6,
        );
        scene.line(
            cx - slot * 0.12,
            map_y(low),
            cx + slot * 0.12,
            map_y(low),
            ink,
            1.0,
        );
        scene.line(
            cx - slot * 0.12,
            map_y(high),
            cx + slot * 0.12,
            map_y(high),
            ink,
            1.0,
        );
        let style = Style::new(Role::Sans, 9.0, color(palette.muted));
        scene.text(
            fonts,
            &[Span::new(truncate(&item.name, 14), style)],
            cx - slot / 2.0,
            plot.bottom() + 6.0,
            slot,
            Align::Center,
            1.2,
        );
    }
    scene.line(
        plot.x,
        plot.bottom(),
        plot.right(),
        plot.bottom(),
        color(palette.border),
        1.0,
    );
}

fn format_tick(value: f64) -> String {
    if value.abs() >= 1000.0 || (value != 0.0 && value.abs() < 0.01) {
        format!("{value:.1e}")
    } else if (value - value.round()).abs() < 1e-6 {
        format!("{:.0}", value)
    } else {
        format!("{value:.2}")
    }
}

fn format_value(value: f64) -> String {
    if value.abs() >= 1000.0 {
        format!("{value:.0}")
    } else if (value - value.round()).abs() < 1e-6 {
        format!("{value:.0}")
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

// Retained for callers that want a dashed path without a Stroke object.
#[allow(dead_code)]
fn dashed_stroke(width: f32) -> Stroke {
    Stroke {
        width,
        line_cap: LineCap::Round,
        line_join: LineJoin::Round,
        ..Default::default()
    }
}

#[allow(dead_code)]
fn identity() -> Transform {
    Transform::identity()
}

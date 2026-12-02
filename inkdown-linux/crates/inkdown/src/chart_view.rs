//! Custom chart painting. No web view, no plotting crate: every mark is drawn
//! with egui's painter so charts export and scale with the page.

use eframe::egui::{self, Color32, FontId, Painter, Pos2, Rect, Stroke, Vec2};
use inkdown_core::chart::MarkdownTable;
use inkdown_core::graph::nice_ticks;
use inkdown_core::math::format_number;
use inkdown_core::models::{ChartData, ChartKind, ChartTrendKind};
use std::collections::BTreeMap;

use crate::theme::{hex, Palette};

pub fn draw(
    painter: &Painter,
    rect: Rect,
    chart: &ChartData,
    palette: &Palette,
    parameters: &BTreeMap<String, f64>,
) {
    if rect.width() < 80.0 || rect.height() < 60.0 {
        return;
    }
    let chart = prepared(chart, parameters);
    let small = FontId::proportional(10.5);
    let label_font = FontId::proportional(11.0);

    painter.text(
        rect.left_top() + Vec2::new(2.0, 0.0),
        egui::Align2::LEFT_TOP,
        if chart.title.is_empty() { "Untitled chart" } else { &chart.title },
        FontId::proportional(13.0),
        palette.ink,
    );

    match chart.kind {
        ChartKind::Pie | ChartKind::Donut => {
            draw_pie(painter, rect.shrink2(Vec2::new(8.0, 26.0)), &chart, palette, small);
        }
        ChartKind::BoxPlot => draw_box_plot(painter, rect, &chart, palette, label_font, small),
        _ => draw_cartesian(painter, rect, &chart, palette, label_font, small),
    }
}

fn prepared(chart: &ChartData, parameters: &BTreeMap<String, f64>) -> ChartData {
    let mut chart = chart.clone();
    chart.series = chart.evaluated_series(parameters);
    chart.normalize();
    chart
}

fn series_color(chart: &ChartData, index: usize, palette: &Palette) -> Color32 {
    let hex_value = chart.series.get(index).map(|s| s.color_hex.as_str()).unwrap_or("");
    if hex_value.starts_with('#') {
        hex(hex_value)
    } else {
        palette.series(index)
    }
}

fn plot_rect(rect: Rect) -> Rect {
    Rect::from_min_max(
        Pos2::new(rect.left() + 48.0, rect.top() + 26.0),
        Pos2::new(rect.right() - 14.0, rect.bottom() - 30.0),
    )
}

fn value_range(chart: &ChartData) -> (f64, f64) {
    if let Some(range) = chart.y_axis_range {
        return (range.min, range.max);
    }
    let mut min = f64::INFINITY;
    let mut max = f64::NEG_INFINITY;
    let stacked = matches!(chart.kind, ChartKind::StackedArea | ChartKind::StackedBar);
    let category_count = chart.labels.len();
    if stacked {
        for index in 0..category_count {
            let sum: f64 = chart
                .series
                .iter()
                .filter(|s| !chart.is_secondary(s.id))
                .map(|s| s.values.get(index).copied().unwrap_or(0.0))
                .sum();
            min = min.min(0.0_f64.min(sum));
            max = max.max(sum);
        }
    } else {
        for series in &chart.series {
            for value in &series.values {
                if value.is_finite() {
                    min = min.min(*value);
                    max = max.max(*value);
                }
            }
        }
    }
    if matches!(
        chart.kind,
        ChartKind::Bar
            | ChartKind::HorizontalBar
            | ChartKind::Area
            | ChartKind::Histogram
            | ChartKind::BoxPlot
            | ChartKind::DotPlot
    ) {
        min = min.min(0.0);
        max = max.max(0.0);
    }
    if !min.is_finite() || !max.is_finite() {
        return (0.0, 1.0);
    }
    if min == max {
        return (min - 1.0, max + 1.0);
    }
    let padding = (max - min) * 0.08;
    (min - padding, max + padding)
}

fn draw_cartesian(
    painter: &Painter,
    rect: Rect,
    chart: &ChartData,
    palette: &Palette,
    label_font: FontId,
    small: FontId,
) {
    let plot = plot_rect(rect);
    if plot.width() < 20.0 || plot.height() < 20.0 {
        return;
    }
    let (mut y_min, y_max) = value_range(chart);
    let log_y = chart.uses_logarithmic_y() && y_min > 0.0 && y_max > 0.0;
    if chart.uses_logarithmic_y() && y_min <= 0.0 {
        y_min = y_max / 1000.0;
    }
    let transform = |value: f64| -> f64 {
        if log_y {
            let low = y_min.max(1e-12).ln();
            let high = y_max.max(low + 1e-9).ln();
            (value.max(1e-12).ln() - low) / (high - low)
        } else {
            (value - y_min) / (y_max - y_min)
        }
    };
    let y_for = |value: f64| plot.bottom() - (transform(value) as f32) * plot.height();

    // Grid and y labels.
    let mut ticks = nice_ticks(y_min, y_max, 5);
    if log_y {
        ticks = Vec::new();
        let start = y_min.max(1e-12).log10().floor() as i32;
        let end = y_max.log10().ceil() as i32;
        for power in start..=end {
            ticks.push(10f64.powi(power));
        }
    }
    for tick in &ticks {
        let y = y_for(*tick);
        if y < plot.top() - 1.0 || y > plot.bottom() + 1.0 {
            continue;
        }
        painter.line_segment(
            [Pos2::new(plot.left(), y), Pos2::new(plot.right(), y)],
            Stroke::new(1.0_f32, palette.border.gamma_multiply(0.7)),
        );
        painter.text(
            Pos2::new(plot.left() - 6.0, y),
            egui::Align2::RIGHT_CENTER,
            if log_y && tick.abs() > 0.0 && !(tick.abs() >= 0.01 && tick.abs() < 10000.0) {
                format!("{tick:.1e}")
            } else {
                format_number(*tick)
            },
            small.clone(),
            palette.muted,
        );
    }
    painter.line_segment(
        [plot.left_bottom(), plot.right_bottom()],
        Stroke::new(1.0_f32, palette.muted),
    );

    let categories = chart.labels.len().max(1);
    let slot = plot.width() / categories as f32;
    let x_for = |index: usize| plot.left() + (index as f32 + 0.5) * slot;

    // Category labels, thinned to fit.
    let mut last_right = f32::NEG_INFINITY;
    for (index, label) in chart.labels.iter().enumerate() {
        let galley = painter.layout_no_wrap(label.clone(), small.clone(), palette.muted);
        let width = galley.size().x;
        if index == 0 || x_for(index) - width / 2.0 > last_right + 6.0 {
            if x_for(index) + width / 2.0 < plot.right() + 4.0 {
                painter.galley(
                    Pos2::new(x_for(index) - width / 2.0, plot.bottom() + 6.0),
                    galley,
                    palette.muted,
                );
                last_right = x_for(index) + width / 2.0;
            }
        }
    }

    match chart.kind {
        ChartKind::Bar | ChartKind::StackedBar => {
            draw_bars(painter, chart, palette, plot, slot, &y_for, false);
        }
        ChartKind::HorizontalBar => {
            draw_bars(painter, chart, palette, plot, slot, &y_for, true);
        }
        ChartKind::Histogram => {
            if let Some(series) = chart.series.first() {
                let color = series_color(chart, 0, palette);
                for (index, value) in series.values.iter().enumerate() {
                    let x = plot.left() + index as f32 * slot;
                    let top = y_for(*value).min(plot.bottom());
                    painter.rect_filled(
                        Rect::from_min_max(Pos2::new(x, top), Pos2::new(x + slot - 1.0, plot.bottom())),
                        0.0,
                        color.gamma_multiply(0.75),
                    );
                }
            }
        }
        ChartKind::DotPlot => {
            for (index, series) in chart.series.iter().enumerate() {
                let color = series_color(chart, index, palette);
                for (point, value) in series.values.iter().enumerate() {
                    painter.circle_filled(
                        Pos2::new(x_for(point), y_for(*value)),
                        (slot * 0.16).clamp(1.5, 4.5),
                        color,
                    );
                }
            }
        }
        ChartKind::Scatter => {
            for (index, series) in chart.series.iter().enumerate() {
                let color = series_color(chart, index, palette);
                for (point, value) in series.values.iter().enumerate() {
                    painter.circle_filled(Pos2::new(x_for(point), y_for(*value)), 3.2, color);
                }
            }
        }
        ChartKind::Area | ChartKind::StackedArea => {
            let stacked = chart.kind == ChartKind::StackedArea;
            let mut baseline: Vec<f32> = vec![plot.bottom(); categories];
            for (index, series) in chart.series.iter().enumerate() {
                let color = series_color(chart, index, palette);
                let mut points = Vec::new();
                for point in 0..categories {
                    let value = series.values.get(point).copied().unwrap_or(0.0);
                    let y = if stacked {
                        let previous: f64 = chart
                            .series
                            .iter()
                            .take(index)
                            .map(|s| s.values.get(point).copied().unwrap_or(0.0))
                            .sum();
                        y_for(previous + value)
                    } else {
                        y_for(value)
                    };
                    points.push(Pos2::new(x_for(point), y));
                }
                if points.is_empty() {
                    continue;
                }
                let mut polygon = points.clone();
                if stacked {
                    for (point, y) in baseline.iter().enumerate().rev() {
                        polygon.push(Pos2::new(x_for(point), *y));
                    }
                    for point in 0..categories {
                        let value = series.values.get(point).copied().unwrap_or(0.0);
                        let previous: f64 = chart
                            .series
                            .iter()
                            .take(index)
                            .map(|s| s.values.get(point).copied().unwrap_or(0.0))
                            .sum();
                        baseline[point] = y_for(previous + value);
                    }
                } else {
                    polygon.push(Pos2::new(points[points.len() - 1].x, plot.bottom()));
                    polygon.push(Pos2::new(points[0].x, plot.bottom()));
                }
                painter.add(egui::Shape::convex_polygon(
                    polygon,
                    color.gamma_multiply(0.22),
                    Stroke::NONE,
                ));
                painter.add(egui::Shape::line(points, Stroke::new(1.8_f32, color)));
            }
        }
        ChartKind::Line | ChartKind::SmoothLine | ChartKind::StepLine => {
            for (index, series) in chart.series.iter().enumerate() {
                let color = series_color(chart, index, palette);
                let points: Vec<Pos2> = series
                    .values
                    .iter()
                    .enumerate()
                    .map(|(point, value)| Pos2::new(x_for(point), y_for(*value)))
                    .collect();
                let points = match chart.kind {
                    ChartKind::SmoothLine => smooth(&points),
                    ChartKind::StepLine => step(&points),
                    _ => points,
                };
                let secondary = chart.is_secondary(series.id);
                let stroke = if secondary {
                    Stroke::new(1.6_f32, color)
                } else {
                    Stroke::new(2.1_f32, color)
                };
                if secondary {
                    for pair in points.windows(2) {
                        dashed_line(painter, pair[0], pair[1], stroke, palette.paper);
                    }
                } else {
                    painter.add(egui::Shape::line(points, stroke));
                }
                for point in series.values.iter().enumerate() {
                    if categories <= 24 {
                        painter.circle_filled(
                            Pos2::new(x_for(point.0), y_for(*point.1)),
                            2.1,
                            color,
                        );
                    }
                }
            }
        }
        _ => {}
    }

    // Error bars.
    if chart.kind.supports_error_bars() {
        if let Some(bars) = &chart.error_bars {
            for bar in bars {
                let Some(series_index) = chart.series.iter().position(|s| s.id == bar.series_id) else {
                    continue;
                };
                let color = series_color(chart, series_index, palette);
                for point in 0..chart.labels.len() {
                    let value = chart.series[series_index].values.get(point).copied().unwrap_or(0.0);
                    let lower = bar.lower_value(point);
                    let upper = bar.upper_value(point);
                    let x = x_for(point);
                    let top = y_for(value + upper.abs());
                    let bottom = y_for(value - lower.abs());
                    painter.line_segment([Pos2::new(x, top), Pos2::new(x, bottom)], Stroke::new(1.0_f32, color));
                    painter.line_segment(
                        [Pos2::new(x - 3.0, top), Pos2::new(x + 3.0, top)],
                        Stroke::new(1.0_f32, color),
                    );
                    painter.line_segment(
                        [Pos2::new(x - 3.0, bottom), Pos2::new(x + 3.0, bottom)],
                        Stroke::new(1.0_f32, color),
                    );
                }
            }
        }
    }

    // Trend line.
    if chart.kind.supports_trend_line() {
        if let Some(trend) = &chart.trend_line {
            let values = chart.trend_values(trend);
            if values.len() > 1 {
                let color = series_color(chart, trend.series_index, palette);
                let points: Vec<Pos2> = values
                    .iter()
                    .enumerate()
                    .map(|(index, value)| Pos2::new(x_for(index), y_for(*value)))
                    .collect();
                for pair in points.windows(2) {
                    dashed_line(painter, pair[0], pair[1], Stroke::new(1.4_f32, color), palette.paper);
                }
            }
        }
    }

    // Annotations.
    if let Some(annotations) = &chart.annotations {
        for annotation in annotations {
            let Some(series) = chart.series.get(annotation.series_index) else { continue };
            let value = series.values.get(annotation.point_index).copied().unwrap_or(0.0);
            painter.text(
                Pos2::new(x_for(annotation.point_index), y_for(value) - 6.0),
                egui::Align2::CENTER_BOTTOM,
                &annotation.text,
                small.clone(),
                palette.ink,
            );
        }
    }

    if chart.show_legend && chart.series.len() > 1 {
        draw_legend(painter, rect, chart, palette, small.clone());
    }

    if let Some(label) = &chart.y_axis_label {
        painter.text(
            Pos2::new(rect.left() + 4.0, rect.top() + 4.0),
            egui::Align2::LEFT_TOP,
            label,
            small.clone(),
            palette.muted,
        );
    }
    let _ = label_font;
    let _ = ChartTrendKind::Linear;
}

#[allow(clippy::too_many_arguments)]
fn draw_bars(
    painter: &Painter,
    chart: &ChartData,
    palette: &Palette,
    plot: Rect,
    slot: f32,
    y_for: &dyn Fn(f64) -> f32,
    horizontal: bool,
) {
    let stacked = chart.kind == ChartKind::StackedBar;
    let count = chart.series.len().max(1) as f32;
    let group_width = slot * 0.72;
    let bar_width = if stacked { group_width } else { group_width / count };
    let category_count = chart.labels.len();

    for (series_index, series) in chart.series.iter().enumerate() {
        let color = series_color(chart, series_index, palette);
        for point in 0..category_count {
            let value = series.values.get(point).copied().unwrap_or(0.0);
            if horizontal {
                let total: f64 = if stacked {
                    chart.series.iter().take(series_index).map(|s| s.values.get(point).copied().unwrap_or(0.0)).sum()
                } else {
                    0.0
                };
                let start = y_for(total);
                let end = y_for(total + value);
                let row = plot.bottom() - (point as f32 + 1.0) * slot + slot * 0.14;
                let x0 = start.min(end);
                let width = (start - end).abs().max(1.0);
                let bar = Rect::from_min_size(
                    Pos2::new(x0, row + series_index as f32 * (slot * 0.0)),
                    Vec2::new(width, bar_width.min(slot * 0.72)),
                );
                painter.rect_filled(bar, 1.0, color.gamma_multiply(0.82));
            } else {
                let total: f64 = if stacked {
                    chart.series.iter().take(series_index).map(|s| s.values.get(point).copied().unwrap_or(0.0)).sum()
                } else {
                    0.0
                };
                let top = y_for(total + value.max(0.0));
                let bottom = y_for(total + value.min(0.0));
                let center = plot.left() + (point as f32 + 0.5) * slot;
                let x = if stacked {
                    center - group_width / 2.0
                } else {
                    center - group_width / 2.0 + series_index as f32 * bar_width
                };
                let bar = Rect::from_min_max(
                    Pos2::new(x + 0.5, top),
                    Pos2::new(x + bar_width - 0.5, bottom),
                );
                painter.rect_filled(bar, 1.0, color.gamma_multiply(0.82));
            }
        }
    }
}

fn draw_pie(
    painter: &Painter,
    rect: Rect,
    chart: &ChartData,
    palette: &Palette,
    small: FontId,
) {
    let Some(series) = chart.series.first() else { return };
    let total: f64 = series.values.iter().filter(|v| **v > 0.0).sum();
    if total <= 0.0 {
        painter.text(
            rect.center(),
            egui::Align2::CENTER_CENTER,
            "No positive values",
            small,
            palette.muted,
        );
        return;
    }
    let radius = (rect.width().min(rect.height()) * 0.5 - 18.0).max(10.0);
    let center = rect.center();
    let donut = chart.kind == ChartKind::Donut;
    let mut angle = -std::f32::consts::FRAC_PI_2;
    for (index, value) in series.values.iter().enumerate() {
        let positive = value.max(0.0);
        if positive <= 0.0 {
            continue;
        }
        let sweep = (positive / total) as f32 * std::f32::consts::TAU;
        let color = if chart.labels.len() > 1 {
            palette.series(index)
        } else {
            HexColor::from(series.color_hex.as_str()).to_color32(&palette.series(index))
        };
        let segments = ((sweep / 0.08).ceil() as usize).max(2);
        let mut points = vec![center];
        for step in 0..=segments {
            let current = angle + sweep * step as f32 / segments as f32;
            points.push(center + Vec2::new(current.cos(), current.sin()) * radius);
        }
        if donut {
            // Build a ring by walking the arc back at a smaller radius.
            let mut ring = Vec::with_capacity(points.len() * 2);
            for step in 0..=segments {
                let current = angle + sweep * step as f32 / segments as f32;
                ring.push(center + Vec2::new(current.cos(), current.sin()) * radius);
            }
            for step in (0..=segments).rev() {
                let current = angle + sweep * step as f32 / segments as f32;
                ring.push(center + Vec2::new(current.cos(), current.sin()) * radius * 0.58);
            }
            painter.add(egui::Shape::convex_polygon(ring, color, Stroke::NONE));
        } else {
            painter.add(egui::Shape::convex_polygon(points, color, Stroke::new(1.0_f32, palette.paper)));
        }

        let middle = angle + sweep / 2.0;
        let label_radius = radius + 12.0;
        if sweep > 0.18 {
            let label = chart.labels.get(index).cloned().unwrap_or_default();
            painter.text(
                center + Vec2::new(middle.cos(), middle.sin()) * label_radius,
                egui::Align2::CENTER_CENTER,
                format!("{label} {:.0}%", positive / total * 100.0),
                small.clone(),
                palette.muted,
            );
        }
        angle += sweep;
    }
    if donut {
        painter.circle_filled(center, radius * 0.55, palette.paper);
        painter.text(
            center,
            egui::Align2::CENTER_CENTER,
            format_number(total),
            FontId::proportional(16.0),
            palette.ink,
        );
    }
}

struct HexColor<'a>(&'a str);

impl<'a> From<&'a str> for HexColor<'a> {
    fn from(value: &'a str) -> Self {
        Self(value)
    }
}

impl HexColor<'_> {
    fn to_color32(&self, fallback: &Color32) -> Color32 {
        if self.0.starts_with('#') {
            hex(self.0)
        } else {
            *fallback
        }
    }
}

fn draw_box_plot(
    painter: &Painter,
    rect: Rect,
    chart: &ChartData,
    palette: &Palette,
    label_font: FontId,
    small: FontId,
) {
    let plot = plot_rect(rect);
    if plot.height() < 20.0 {
        return;
    }
    let (mut min, mut max) = (f64::INFINITY, f64::NEG_INFINITY);
    for series in &chart.series {
        for value in &series.values {
            if value.is_finite() {
                min = min.min(*value);
                max = max.max(*value);
            }
        }
    }
    if !min.is_finite() || min == max {
        min -= 1.0;
        max += 1.0;
    }
    let padding = (max - min) * 0.1;
    min -= padding;
    max += padding;
    let y_for = |value: f64| plot.bottom() - ((value - min) / (max - min)) as f32 * plot.height();
    for tick in nice_ticks(min, max, 5) {
        let y = y_for(tick);
        painter.line_segment(
            [Pos2::new(plot.left(), y), Pos2::new(plot.right(), y)],
            Stroke::new(1.0_f32, palette.border),
        );
        painter.text(
            Pos2::new(plot.left() - 6.0, y),
            egui::Align2::RIGHT_CENTER,
            format_number(tick),
            small.clone(),
            palette.muted,
        );
    }

    let count = chart.series.len().max(1);
    let slot = plot.width() / count as f32;
    for (index, series) in chart.series.iter().enumerate() {
        let mut values: Vec<f64> = series.values.iter().copied().filter(|v| v.is_finite()).collect();
        if values.is_empty() {
            continue;
        }
        values.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
        let quartile = |fraction: f64| -> f64 {
            let position = (values.len() - 1) as f64 * fraction;
            let lower = position.floor() as usize;
            let upper = position.ceil() as usize;
            let weight = position - lower as f64;
            values[lower] * (1.0 - weight) + values[upper] * weight
        };
        let q1 = quartile(0.25);
        let median = quartile(0.5);
        let q3 = quartile(0.75);
        let low = values[0];
        let high = values[values.len() - 1];
        let center = plot.left() + (index as f32 + 0.5) * slot;
        let half = (slot * 0.22).clamp(6.0, 40.0);
        let color = series_color(chart, index, palette);
        painter.line_segment(
            [Pos2::new(center, y_for(low)), Pos2::new(center, y_for(high))],
            Stroke::new(1.2_f32, color),
        );
        for whisker in [low, high] {
            painter.line_segment(
                [
                    Pos2::new(center - half * 0.55, y_for(whisker)),
                    Pos2::new(center + half * 0.55, y_for(whisker)),
                ],
                Stroke::new(1.2_f32, color),
            );
        }
        let box_rect = Rect::from_min_max(
            Pos2::new(center - half, y_for(q3)),
            Pos2::new(center + half, y_for(q1)),
        );
        painter.rect(
            box_rect,
            2.0,
            color.gamma_multiply(0.25),
            Stroke::new(1.2_f32, color),
            egui::StrokeKind::Inside,
        );
        painter.line_segment(
            [
                Pos2::new(center - half, y_for(median)),
                Pos2::new(center + half, y_for(median)),
            ],
            Stroke::new(1.8_f32, color),
        );
        painter.text(
            Pos2::new(center, plot.bottom() + 6.0),
            egui::Align2::CENTER_TOP,
            &series.name,
            label_font.clone(),
            palette.muted,
        );
    }
}

fn draw_legend(
    painter: &Painter,
    rect: Rect,
    chart: &ChartData,
    palette: &Palette,
    small: FontId,
) {
    let mut x = rect.left() + 4.0;
    let y = rect.top() + 2.0;
    for (index, series) in chart.series.iter().enumerate() {
        let color = series_color(chart, index, palette);
        painter.rect_filled(Rect::from_min_size(Pos2::new(x, y + 3.0), Vec2::new(8.0, 8.0)), 2.0, color);
        let galley = painter.layout_no_wrap(series.name.clone(), small.clone(), palette.muted);
        let width = galley.size().x;
        if x + 14.0 + width > rect.right() - 4.0 {
            break;
        }
        painter.galley(Pos2::new(x + 12.0, y), galley, palette.muted);
        x += 12.0 + width + 14.0;
    }
}

fn smooth(points: &[Pos2]) -> Vec<Pos2> {
    if points.len() < 3 {
        return points.to_vec();
    }
    let mut output = Vec::with_capacity(points.len() * 8);
    for index in 0..points.len() - 1 {
        let p0 = points[index.saturating_sub(1)];
        let p1 = points[index];
        let p2 = points[index + 1];
        let p3 = points[(index + 2).min(points.len() - 1)];
        for step in 0..8 {
            let t = step as f32 / 8.0;
            let t2 = t * t;
            let t3 = t2 * t;
            let x = 0.5
                * ((2.0 * p1.x)
                    + (-p0.x + p2.x) * t
                    + (2.0 * p0.x - 5.0 * p1.x + 4.0 * p2.x - p3.x) * t2
                    + (-p0.x + 3.0 * p1.x - 3.0 * p2.x + p3.x) * t3);
            let y = 0.5
                * ((2.0 * p1.y)
                    + (-p0.y + p2.y) * t
                    + (2.0 * p0.y - 5.0 * p1.y + 4.0 * p2.y - p3.y) * t2
                    + (-p0.y + 3.0 * p1.y - 3.0 * p2.y + p3.y) * t3);
            output.push(Pos2::new(x, y));
        }
    }
    output.push(*points.last().unwrap());
    output
}

fn step(points: &[Pos2]) -> Vec<Pos2> {
    let mut output = Vec::with_capacity(points.len() * 2);
    for (index, point) in points.iter().enumerate() {
        if index > 0 {
            output.push(Pos2::new(point.x, points[index - 1].y));
        }
        output.push(*point);
    }
    output
}

fn dashed_line(painter: &Painter, from: Pos2, to: Pos2, stroke: Stroke, gap_color: Color32) {
    let length = (to - from).length();
    if length <= 0.5 {
        return;
    }
    let direction = (to - from) / length;
    let dash = 6.0;
    let mut cursor = 0.0;
    while cursor < length {
        let end = (cursor + dash).min(length);
        painter.line_segment([from + direction * cursor, from + direction * end], stroke);
        painter.line_segment(
            [from + direction * end, from + direction * (end + 4.0).min(length)],
            Stroke::new(1.0_f32, gap_color),
        );
        cursor += dash + 4.0;
    }
}

/// Table binding used by the chart editor's "Use table above" action.
pub fn chart_from_table(table: &MarkdownTable, title: &str) -> ChartData {
    inkdown_core::chart::chart_from_table(table, title)
}

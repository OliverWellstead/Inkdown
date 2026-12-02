//! The `.inkdown` document format.
//!
//! The Serde shapes in this module deliberately match the macOS edition's
//! synthesized `Codable` output: externally tagged item enums, omitted `nil`
//! optionals and ISO-8601 dates. A vault written by either app opens in the
//! other.

use chrono::{DateTime, SecondsFormat, Utc};
use serde::{Deserialize, Deserializer, Serialize, Serializer};
use uuid::Uuid;

pub fn new_id() -> Uuid {
    Uuid::new_v4()
}

/// ISO-8601 with whole seconds, as written by Swift's `.iso8601` strategy.
pub mod iso8601 {
    use super::*;

    pub fn serialize<S: Serializer>(
        date: &DateTime<Utc>,
        serializer: S,
    ) -> Result<S::Ok, S::Error> {
        serializer.serialize_str(&date.to_rfc3339_opts(SecondsFormat::Secs, true))
    }

    pub fn deserialize<'de, D: Deserializer<'de>>(
        deserializer: D,
    ) -> Result<DateTime<Utc>, D::Error> {
        struct Visitor;
        impl<'de> serde::de::Visitor<'de> for Visitor {
            type Value = DateTime<Utc>;
            fn expecting(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
                f.write_str("an ISO-8601 timestamp")
            }
            fn visit_str<E: serde::de::Error>(self, value: &str) -> Result<Self::Value, E> {
                if let Ok(date) = DateTime::parse_from_rfc3339(value) {
                    return Ok(date.with_timezone(&Utc));
                }
                if let Ok(date) = chrono::NaiveDateTime::parse_from_str(value, "%Y-%m-%dT%H:%M:%S")
                {
                    return Ok(date.and_utc());
                }
                Err(E::custom(format!("invalid timestamp {value}")))
            }
        }
        deserializer.deserialize_str(Visitor)
    }
}

// ---------------------------------------------------------------------------
// Geometry and page
// ---------------------------------------------------------------------------

#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Vec2 {
    pub x: f64,
    pub y: f64,
}

impl Vec2 {
    pub const fn new(x: f64, y: f64) -> Self {
        Self { x, y }
    }

    pub fn distance(self, other: Vec2) -> f64 {
        (other.x - self.x).hypot(other.y - self.y)
    }
}

pub struct PageMetrics;

impl PageMetrics {
    pub const WIDTH: f64 = 794.0;
    pub const HEIGHT: f64 = 1123.0;
    pub const MARGIN: f64 = 96.0;
    pub const COLUMN_WIDTH: f64 = Self::WIDTH - Self::MARGIN * 2.0;
    pub const CONTENT_TOP: f64 = 74.0;
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum CanvasPageSize {
    #[default]
    A4,
    Letter,
    A3,
    Infinite,
}

impl CanvasPageSize {
    pub fn display_name(self) -> &'static str {
        match self {
            Self::A4 => "A4",
            Self::Letter => "US Letter",
            Self::A3 => "A3",
            Self::Infinite => "Infinite canvas",
        }
    }

    pub fn width(self) -> f64 {
        match self {
            Self::A4 => 794.0,
            Self::Letter => 816.0,
            Self::A3 => 1123.0,
            Self::Infinite => 1600.0,
        }
    }

    pub fn height(self) -> f64 {
        match self {
            Self::A4 => 1123.0,
            Self::Letter => 1056.0,
            Self::A3 => 1587.0,
            Self::Infinite => 2400.0,
        }
    }

    pub const ALL: [Self; 4] = [Self::A4, Self::Letter, Self::A3, Self::Infinite];
}

// ---------------------------------------------------------------------------
// Paragraphs, images, text boxes and ink
// ---------------------------------------------------------------------------

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ParagraphData {
    #[serde(default)]
    pub markdown: String,
    #[serde(default = "default_font_size")]
    #[serde(alias = "font_size")]
    pub font_size: f64,
}

fn default_font_size() -> f64 {
    16.0
}

impl Default for ParagraphData {
    fn default() -> Self {
        Self {
            markdown: String::new(),
            font_size: default_font_size(),
        }
    }
}

impl ParagraphData {
    pub fn new(markdown: impl Into<String>) -> Self {
        Self {
            markdown: markdown.into(),
            font_size: default_font_size(),
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ImageData {
    #[serde(default)]
    #[serde(alias = "file_name")]
    pub file_name: String,
    #[serde(default)]
    #[serde(alias = "alt_text")]
    pub alt_text: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TextBoxData {
    #[serde(default)]
    pub text: String,
    #[serde(default = "default_font_size")]
    #[serde(alias = "font_size")]
    pub font_size: f64,
}

impl Default for TextBoxData {
    fn default() -> Self {
        Self {
            text: String::new(),
            font_size: default_font_size(),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum DrawingTool {
    Pen,
    Highlighter,
    Line,
    Arrow,
    Rectangle,
    Ellipse,
    Diamond,
}

impl DrawingTool {
    pub fn is_freehand(self) -> bool {
        matches!(self, Self::Pen | Self::Highlighter)
    }

    pub fn display_name(self) -> &'static str {
        match self {
            Self::Pen => "Pen",
            Self::Highlighter => "Highlighter",
            Self::Line => "Line",
            Self::Arrow => "Arrow",
            Self::Rectangle => "Rectangle",
            Self::Ellipse => "Ellipse",
            Self::Diamond => "Diamond",
        }
    }

    pub const ALL: [Self; 7] = [
        Self::Pen,
        Self::Highlighter,
        Self::Line,
        Self::Arrow,
        Self::Rectangle,
        Self::Ellipse,
        Self::Diamond,
    ];
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DrawingData {
    pub tool: DrawingTool,
    #[serde(default)]
    pub points: Vec<Vec2>,
    #[serde(default)]
    pub start: Vec2,
    #[serde(default)]
    pub end: Vec2,
    #[serde(default = "default_ink_color")]
    #[serde(alias = "color_hex")]
    pub color_hex: String,
    #[serde(default = "default_line_width")]
    #[serde(alias = "line_width")]
    pub line_width: f64,
    #[serde(default)]
    pub filled: bool,
}

fn default_ink_color() -> String {
    "#25221C".into()
}

fn default_line_width() -> f64 {
    2.0
}

impl Default for DrawingData {
    fn default() -> Self {
        Self {
            tool: DrawingTool::Pen,
            points: Vec::new(),
            start: Vec2::default(),
            end: Vec2::default(),
            color_hex: default_ink_color(),
            line_width: 2.0,
            filled: false,
        }
    }
}

/// Axis-aligned bounds: `(x, y, width, height)`.
pub type Bounds = (f64, f64, f64, f64);

impl DrawingData {
    pub fn bounds(&self) -> Bounds {
        let (mut min_x, mut min_y, mut max_x, mut max_y);
        if self.tool.is_freehand() {
            match self.points.first() {
                Some(first) => {
                    min_x = first.x;
                    min_y = first.y;
                    max_x = first.x;
                    max_y = first.y;
                    for point in &self.points[1..] {
                        min_x = min_x.min(point.x);
                        min_y = min_y.min(point.y);
                        max_x = max_x.max(point.x);
                        max_y = max_y.max(point.y);
                    }
                }
                None => return (self.start.x, self.start.y, 0.0, 0.0),
            }
        } else {
            min_x = self.start.x.min(self.end.x);
            min_y = self.start.y.min(self.end.y);
            max_x = self.start.x.max(self.end.x);
            max_y = self.start.y.max(self.end.y);
        }
        let padding = self.line_width.max(2.0) / 2.0 + 2.0;
        (
            min_x - padding,
            min_y - padding,
            (max_x - min_x + padding * 2.0).max(4.0),
            (max_y - min_y + padding * 2.0).max(4.0),
        )
    }

    pub fn translated(&self, dx: f64, dy: f64) -> Self {
        let mut copy = self.clone();
        copy.start = Vec2::new(self.start.x + dx, self.start.y + dy);
        copy.end = Vec2::new(self.end.x + dx, self.end.y + dy);
        copy.points = self
            .points
            .iter()
            .map(|point| Vec2::new(point.x + dx, point.y + dy))
            .collect();
        copy
    }

    /// Splits a freehand stroke where the eraser crosses it. Returns the
    /// remaining runs; a run keeps the stroke's colour, width and tool.
    pub fn split_at(&self, point: Vec2, tolerance: f64) -> Vec<Self> {
        if !self.tool.is_freehand() || self.points.is_empty() {
            return Vec::new();
        }
        let reach = (self.line_width / 2.0).max(1.0) + tolerance;
        let mut runs: Vec<Vec<Vec2>> = Vec::new();
        let mut current: Vec<Vec2> = Vec::new();
        for (index, stroke_point) in self.points.iter().enumerate() {
            let self_inside = stroke_point.distance(point) <= reach;
            let previous = index.checked_sub(1).map(|previous| self.points[previous]);
            let next = self.points.get(index + 1).copied();
            let previous_inside =
                previous.is_some_and(|previous| previous.distance(point) <= reach);
            let next_inside = next.is_some_and(|next| next.distance(point) <= reach);
            let erased = self_inside
                || previous.is_some_and(|previous| {
                    !previous_inside && distance_to_segment(point, previous, *stroke_point) <= reach
                })
                || next.is_some_and(|next| {
                    !next_inside && distance_to_segment(point, *stroke_point, next) <= reach
                });
            if erased {
                if !current.is_empty() {
                    runs.push(std::mem::take(&mut current));
                }
            } else {
                current.push(*stroke_point);
            }
        }
        if !current.is_empty() {
            runs.push(current);
        }
        runs.into_iter()
            .filter(|run| !run.is_empty())
            .map(|points| {
                let mut copy = self.clone();
                copy.points = points;
                copy
            })
            .collect()
    }

    pub fn hit_test(&self, point: Vec2, tolerance: f64) -> bool {
        let reach = (self.line_width / 2.0).max(1.0) + tolerance;
        match self.tool {
            DrawingTool::Pen | DrawingTool::Highlighter => {
                if self.points.is_empty() {
                    return false;
                }
                if self.points.len() == 1 {
                    return self.points[0].distance(point) <= reach;
                }
                self.points
                    .windows(2)
                    .any(|pair| distance_to_segment(point, pair[0], pair[1]) <= reach)
            }
            DrawingTool::Line | DrawingTool::Arrow => {
                distance_to_segment(point, self.start, self.end) <= reach
            }
            DrawingTool::Rectangle => {
                let (x, y, w, h) = self.bounds();
                let inset = self.line_width.max(2.0) / 2.0 + 2.0;
                let (x, y, w, h) = (
                    x + inset,
                    y + inset,
                    (w - inset * 2.0).max(0.0),
                    (h - inset * 2.0).max(0.0),
                );
                if self.filled && point_in_rect(point, x, y, w, h) {
                    return true;
                }
                let corners = [
                    Vec2::new(x, y),
                    Vec2::new(x + w, y),
                    Vec2::new(x + w, y + h),
                    Vec2::new(x, y + h),
                ];
                (0..4)
                    .any(|i| distance_to_segment(point, corners[i], corners[(i + 1) % 4]) <= reach)
            }
            DrawingTool::Ellipse => {
                let center = Vec2::new(
                    (self.start.x + self.end.x) / 2.0,
                    (self.start.y + self.end.y) / 2.0,
                );
                let rx = (self.end.x - self.start.x).abs() / 2.0;
                let ry = (self.end.y - self.start.y).abs() / 2.0;
                if rx <= 0.0 || ry <= 0.0 {
                    return false;
                }
                if self.filled {
                    let n =
                        ((point.x - center.x) / rx).powi(2) + ((point.y - center.y) / ry).powi(2);
                    return n <= 1.15;
                }
                let mut previous = None;
                for step in 0..=48 {
                    let angle = step as f64 / 48.0 * std::f64::consts::TAU;
                    let candidate =
                        Vec2::new(center.x + angle.cos() * rx, center.y + angle.sin() * ry);
                    if let Some(previous) = previous {
                        if distance_to_segment(point, previous, candidate) <= reach {
                            return true;
                        }
                    }
                    previous = Some(candidate);
                }
                false
            }
            DrawingTool::Diamond => {
                let center = Vec2::new(
                    (self.start.x + self.end.x) / 2.0,
                    (self.start.y + self.end.y) / 2.0,
                );
                let half_w = (self.end.x - self.start.x).abs() / 2.0;
                let half_h = (self.end.y - self.start.y).abs() / 2.0;
                let corners = [
                    Vec2::new(center.x, center.y - half_h),
                    Vec2::new(center.x + half_w, center.y),
                    Vec2::new(center.x, center.y + half_h),
                    Vec2::new(center.x - half_w, center.y),
                ];
                if self.filled && point_in_polygon(point, &corners) {
                    return true;
                }
                (0..4)
                    .any(|i| distance_to_segment(point, corners[i], corners[(i + 1) % 4]) <= reach)
            }
        }
    }
}

pub fn distance_to_segment(point: Vec2, a: Vec2, b: Vec2) -> f64 {
    let dx = b.x - a.x;
    let dy = b.y - a.y;
    let length_squared = dx * dx + dy * dy;
    if length_squared <= f64::EPSILON {
        return point.distance(a);
    }
    let t = (((point.x - a.x) * dx + (point.y - a.y) * dy) / length_squared).clamp(0.0, 1.0);
    point.distance(Vec2::new(a.x + t * dx, a.y + t * dy))
}

fn point_in_rect(point: Vec2, x: f64, y: f64, w: f64, h: f64) -> bool {
    point.x >= x && point.x <= x + w && point.y >= y && point.y <= y + h
}

pub fn point_in_polygon(point: Vec2, polygon: &[Vec2]) -> bool {
    let mut inside = false;
    let mut j = polygon.len().wrapping_sub(1);
    for i in 0..polygon.len() {
        let (pi, pj) = (polygon[i], polygon[j]);
        if (pi.y > point.y) != (pj.y > point.y)
            && point.x < (pj.x - pi.x) * (point.y - pi.y) / (pj.y - pi.y) + pi.x
        {
            inside = !inside;
        }
        j = i;
    }
    inside
}

// ---------------------------------------------------------------------------
// Charts
// ---------------------------------------------------------------------------

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ChartKind {
    Line,
    SmoothLine,
    StepLine,
    Area,
    StackedArea,
    Bar,
    StackedBar,
    HorizontalBar,
    Scatter,
    Pie,
    Donut,
    Histogram,
    BoxPlot,
    DotPlot,
}

impl ChartKind {
    pub fn display_name(self) -> &'static str {
        match self {
            Self::Line => "Line",
            Self::SmoothLine => "Smooth line",
            Self::StepLine => "Step line",
            Self::Area => "Area",
            Self::StackedArea => "Stacked area",
            Self::Bar => "Bar",
            Self::StackedBar => "Stacked bar",
            Self::HorizontalBar => "Horizontal bar",
            Self::Scatter => "Scatter",
            Self::Pie => "Pie",
            Self::Donut => "Donut",
            Self::Histogram => "Histogram",
            Self::BoxPlot => "Box plot",
            Self::DotPlot => "Dot plot",
        }
    }

    pub fn uses_multiple_series(self) -> bool {
        !matches!(self, Self::Pie | Self::Donut | Self::Histogram)
    }

    pub fn supports_logarithmic_x(self) -> bool {
        self == Self::Histogram
    }

    pub fn supports_logarithmic_y(self) -> bool {
        !matches!(self, Self::Pie | Self::Donut)
    }

    pub fn supports_trend_line(self) -> bool {
        matches!(
            self,
            Self::Line
                | Self::SmoothLine
                | Self::StepLine
                | Self::Area
                | Self::Scatter
                | Self::Bar
                | Self::HorizontalBar
                | Self::DotPlot
        )
    }

    pub fn supports_error_bars(self) -> bool {
        matches!(
            self,
            Self::Line
                | Self::SmoothLine
                | Self::StepLine
                | Self::Area
                | Self::Scatter
                | Self::Bar
                | Self::HorizontalBar
        )
    }

    pub fn supports_secondary_series(self) -> bool {
        matches!(
            self,
            Self::Line | Self::SmoothLine | Self::StepLine | Self::Area | Self::Scatter
        )
    }

    pub const ALL: [Self; 14] = [
        Self::Line,
        Self::SmoothLine,
        Self::StepLine,
        Self::Area,
        Self::StackedArea,
        Self::Bar,
        Self::StackedBar,
        Self::HorizontalBar,
        Self::Scatter,
        Self::Pie,
        Self::Donut,
        Self::Histogram,
        Self::BoxPlot,
        Self::DotPlot,
    ];
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartSeries {
    #[serde(default = "new_id")]
    pub id: Uuid,
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub values: Vec<f64>,
    #[serde(default)]
    #[serde(alias = "color_hex")]
    pub color_hex: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub expressions: Option<Vec<String>>,
}

impl ChartSeries {
    pub fn new(name: impl Into<String>, values: Vec<f64>, color_hex: impl Into<String>) -> Self {
        Self {
            id: new_id(),
            name: name.into(),
            values,
            color_hex: color_hex.into(),
            expressions: None,
        }
    }

    /// Evaluates per-row expressions, keeping the numeric value when a row is
    /// blank or cannot be evaluated.
    pub fn evaluated_values(
        &self,
        parameters: &std::collections::BTreeMap<String, f64>,
    ) -> Vec<f64> {
        let Some(expressions) = &self.expressions else {
            return self.values.clone();
        };
        self.values
            .iter()
            .enumerate()
            .map(|(index, value)| {
                let Some(source) = expressions
                    .get(index)
                    .map(|s| s.trim())
                    .filter(|s| !s.is_empty())
                else {
                    return *value;
                };
                let Ok(expression) = crate::math::CompiledExpr::parse(source) else {
                    return *value;
                };
                let mut context = parameters.clone();
                context.entry("x".into()).or_insert((index + 1) as f64);
                context.entry("i".into()).or_insert(index as f64);
                context
                    .entry("n".into())
                    .or_insert(self.values.len() as f64);
                let result = expression.eval(&context);
                if result.is_finite() {
                    result
                } else {
                    *value
                }
            })
            .collect()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartAxisRange {
    pub min: f64,
    pub max: f64,
}

impl ChartAxisRange {
    pub fn normalized(self) -> Self {
        let mut copy = self;
        if !copy.min.is_finite() {
            copy.min = 0.0;
        }
        if !copy.max.is_finite() {
            copy.max = 1.0;
        }
        if copy.max <= copy.min {
            copy.max = copy.min + 1.0;
        }
        copy
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartErrorBar {
    #[serde(rename = "seriesID", alias = "series_id")]
    pub series_id: Uuid,
    #[serde(default)]
    pub lower: Vec<f64>,
    #[serde(default)]
    pub upper: Vec<f64>,
}

impl ChartErrorBar {
    pub fn lower_value(&self, index: usize) -> f64 {
        self.lower
            .get(index)
            .copied()
            .filter(|v| v.is_finite())
            .unwrap_or(0.0)
    }

    pub fn upper_value(&self, index: usize) -> f64 {
        self.upper
            .get(index)
            .copied()
            .filter(|v| v.is_finite())
            .unwrap_or_else(|| self.lower_value(index))
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartAnnotation {
    #[serde(default = "new_id")]
    pub id: Uuid,
    #[serde(default)]
    pub text: String,
    #[serde(default)]
    #[serde(alias = "series_index")]
    pub series_index: usize,
    #[serde(default)]
    #[serde(alias = "point_index")]
    pub point_index: usize,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ChartTrendKind {
    Linear,
    Quadratic,
    Exponential,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartTrendLine {
    pub kind: ChartTrendKind,
    #[serde(default)]
    #[serde(alias = "series_index")]
    pub series_index: usize,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartData {
    #[serde(default)]
    pub title: String,
    pub kind: ChartKind,
    #[serde(default)]
    pub labels: Vec<String>,
    #[serde(default)]
    pub series: Vec<ChartSeries>,
    #[serde(default = "default_true")]
    #[serde(alias = "show_legend")]
    pub show_legend: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(alias = "logarithmic_x")]
    pub logarithmic_x: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(alias = "logarithmic_y")]
    pub logarithmic_y: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(alias = "x_axis_range")]
    pub x_axis_range: Option<ChartAxisRange>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(alias = "y_axis_range")]
    pub y_axis_range: Option<ChartAxisRange>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(rename = "secondarySeriesIDs", alias = "secondary_series_ids")]
    pub secondary_series_ids: Option<Vec<Uuid>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(alias = "error_bars")]
    pub error_bars: Option<Vec<ChartErrorBar>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub annotations: Option<Vec<ChartAnnotation>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(alias = "trend_line")]
    pub trend_line: Option<ChartTrendLine>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(rename = "sourceTableID", alias = "source_table_id")]
    pub source_table_id: Option<Uuid>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(alias = "live_source")]
    pub live_source: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(alias = "x_axis_label")]
    pub x_axis_label: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(alias = "y_axis_label")]
    pub y_axis_label: Option<String>,
}

fn default_true() -> bool {
    true
}

impl ChartData {
    pub const PALETTE: [&'static str; 8] = [
        "#2F6B4F", "#3D6B8C", "#A3543F", "#7D5A6B", "#8A7A32", "#2C7A7B", "#6B5CA5", "#9A5B32",
    ];

    pub fn uses_logarithmic_x(&self) -> bool {
        self.logarithmic_x == Some(true)
    }

    pub fn uses_logarithmic_y(&self) -> bool {
        self.logarithmic_y == Some(true)
    }

    pub fn evaluated_series(
        &self,
        parameters: &std::collections::BTreeMap<String, f64>,
    ) -> Vec<ChartSeries> {
        self.series
            .iter()
            .map(|series| {
                let mut copy = series.clone();
                copy.values = series.evaluated_values(parameters);
                copy
            })
            .collect()
    }

    /// Aligns series with the label column and repairs empty metadata.
    pub fn normalize(&mut self) {
        let count = self.labels.len();
        for (index, series) in self.series.iter_mut().enumerate() {
            series.values.resize(count, 0.0);
            for value in &mut series.values {
                if !value.is_finite() {
                    *value = 0.0;
                }
            }
            if let Some(expressions) = &mut series.expressions {
                expressions.resize(count, String::new());
            }
            if series.name.trim().is_empty() {
                series.name = format!("Series {}", index + 1);
            }
        }

        if let Some(range) = self.x_axis_range {
            self.x_axis_range = Some(range.normalized());
        }
        if let Some(range) = self.y_axis_range {
            self.y_axis_range = Some(range.normalized());
        }

        let series_lengths: Vec<(Uuid, usize)> = self
            .series
            .iter()
            .map(|series| (series.id, series.values.len()))
            .collect();
        if let Some(bars) = &mut self.error_bars {
            for bar in bars.iter_mut() {
                let expected = series_lengths
                    .iter()
                    .find(|(id, _)| *id == bar.series_id)
                    .map(|(_, len)| *len)
                    .unwrap_or(count);
                bar.lower.resize(expected, 0.0);
                bar.upper.resize(expected, 0.0);
                for index in 0..expected {
                    if !bar.lower[index].is_finite() {
                        bar.lower[index] = 0.0;
                    }
                    if !bar.upper[index].is_finite() {
                        bar.upper[index] = 0.0;
                    }
                    if bar.lower[index] > bar.upper[index] {
                        let (lower, upper) = (&mut bar.lower[index], &mut bar.upper[index]);
                        std::mem::swap(lower, upper);
                    }
                }
            }
        }
        if let Some(ids) = self.secondary_series_ids.take() {
            let ids: Vec<Uuid> = ids
                .into_iter()
                .filter(|id| self.series.iter().any(|s| s.id == *id))
                .collect();
            self.secondary_series_ids = Some(ids);
        }
        if let Some(annotations) = self.annotations.take() {
            let count = self.labels.len();
            let annotations: Vec<_> = annotations
                .into_iter()
                .filter(|a| a.series_index < self.series.len() && a.point_index < count)
                .collect();
            self.annotations = Some(annotations);
        }
        if let Some(trend) = self.trend_line {
            if trend.series_index >= self.series.len() {
                self.trend_line = None;
            }
        }
    }

    pub fn is_secondary(&self, id: Uuid) -> bool {
        self.secondary_series_ids
            .as_ref()
            .is_some_and(|ids| ids.contains(&id))
    }

    /// Least-squares values for the selected trend type.
    pub fn trend_values(&self, trend: &ChartTrendLine) -> Vec<f64> {
        let Some(series) = self.series.get(trend.series_index) else {
            return Vec::new();
        };
        let values = &series.values;
        let n = values.len() as f64;
        if values.len() <= 1 {
            return values.clone();
        }
        let xs: Vec<f64> = (0..values.len()).map(|i| i as f64).collect();
        let mean_x = xs.iter().sum::<f64>() / n;
        let mean_y = values.iter().sum::<f64>() / n;

        match trend.kind {
            ChartTrendKind::Linear => {
                let numerator: f64 = xs
                    .iter()
                    .zip(values)
                    .map(|(x, y)| (x - mean_x) * (y - mean_y))
                    .sum();
                let denominator: f64 = xs.iter().map(|x| (x - mean_x).powi(2)).sum();
                let slope = if denominator == 0.0 {
                    0.0
                } else {
                    numerator / denominator
                };
                let intercept = mean_y - slope * mean_x;
                xs.iter().map(|x| intercept + slope * x).collect()
            }
            ChartTrendKind::Quadratic => {
                let sum_x: f64 = xs.iter().sum();
                let sum_x2: f64 = xs.iter().map(|x| x * x).sum();
                let sum_x3: f64 = xs.iter().map(|x| x * x * x).sum();
                let sum_x4: f64 = xs.iter().map(|x| x.powi(4)).sum();
                let sum_y: f64 = values.iter().sum();
                let sum_xy: f64 = xs.iter().zip(values).map(|(x, y)| x * y).sum();
                let sum_x2y: f64 = xs.iter().zip(values).map(|(x, y)| x * x * y).sum();
                match solve3(
                    [
                        [sum_x4, sum_x3, sum_x2],
                        [sum_x3, sum_x2, sum_x],
                        [sum_x2, sum_x, n],
                    ],
                    [sum_x2y, sum_xy, sum_y],
                ) {
                    Some([a, b, c]) => xs.iter().map(|x| a * x * x + b * x + c).collect(),
                    None => vec![mean_y; values.len()],
                }
            }
            ChartTrendKind::Exponential => {
                if values.iter().any(|v| *v <= 0.0) {
                    return vec![mean_y; values.len()];
                }
                let logs: Vec<f64> = values.iter().map(|v| v.ln()).collect();
                let mean_log = logs.iter().sum::<f64>() / n;
                let numerator: f64 = xs
                    .iter()
                    .zip(&logs)
                    .map(|(x, y)| (x - mean_x) * (y - mean_log))
                    .sum();
                let denominator: f64 = xs.iter().map(|x| (x - mean_x).powi(2)).sum();
                let slope = if denominator == 0.0 {
                    0.0
                } else {
                    numerator / denominator
                };
                let intercept = mean_log - slope * mean_x;
                xs.iter().map(|x| (intercept + slope * x).exp()).collect()
            }
        }
    }

    pub fn starter(kind: ChartKind) -> Self {
        Self {
            title: "Weekly focus".into(),
            kind,
            labels: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
                .iter()
                .map(|s| s.to_string())
                .collect(),
            series: vec![
                ChartSeries::new(
                    "Deep work",
                    vec![3.2, 4.1, 2.8, 5.2, 4.4, 2.1, 1.4],
                    "#2F6B4F",
                ),
                ChartSeries::new("Admin", vec![1.1, 1.6, 2.2, 0.8, 1.4, 0.6, 0.4], "#6B9E78"),
            ],
            show_legend: true,
            logarithmic_x: None,
            logarithmic_y: None,
            x_axis_range: None,
            y_axis_range: None,
            secondary_series_ids: None,
            error_bars: None,
            annotations: None,
            trend_line: None,
            source_table_id: None,
            live_source: None,
            x_axis_label: None,
            y_axis_label: None,
        }
    }

    pub fn composition_starter() -> Self {
        let mut chart = Self::starter(ChartKind::Donut);
        chart.title = "Where the time went".into();
        chart.labels = vec![
            "Writing".into(),
            "Drawing".into(),
            "Reading".into(),
            "Research".into(),
        ];
        chart.series = vec![ChartSeries::new(
            "Hours",
            vec![9.0, 6.0, 4.0, 3.0],
            "#2F6B4F",
        )];
        chart
    }
}

fn solve3(matrix: [[f64; 3]; 3], values: [f64; 3]) -> Option<[f64; 3]> {
    let [[a, b, c], [d, e, f], [g, h, i]] = matrix;
    let det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g);
    if det.abs() <= 1e-12 {
        return None;
    }
    let dx = values[0] * (e * i - f * h) - b * (values[1] * i - f * values[2])
        + c * (values[1] * h - e * values[2]);
    let dy = a * (values[1] * i - f * values[2]) - values[0] * (d * i - f * g)
        + c * (d * values[2] - values[1] * g);
    let dz = a * (e * values[2] - values[1] * h) - b * (d * values[2] - values[1] * g)
        + values[0] * (d * h - e * g);
    Some([dx / det, dy / det, dz / det])
}

// ---------------------------------------------------------------------------
// Graphs
// ---------------------------------------------------------------------------

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GraphViewport {
    #[serde(alias = "x_min")]
    pub x_min: f64,
    #[serde(alias = "x_max")]
    pub x_max: f64,
    #[serde(alias = "y_min")]
    pub y_min: f64,
    #[serde(alias = "y_max")]
    pub y_max: f64,
}

impl Default for GraphViewport {
    fn default() -> Self {
        Self {
            x_min: -10.0,
            x_max: 10.0,
            y_min: -6.0,
            y_max: 6.0,
        }
    }
}

impl GraphViewport {
    pub fn x_span(self) -> f64 {
        self.x_max - self.x_min
    }

    pub fn y_span(self) -> f64 {
        self.y_max - self.y_min
    }

    pub fn normalized(self) -> Self {
        let mut copy = self;
        if !copy.x_min.is_finite() || !copy.x_max.is_finite() {
            copy.x_min = -10.0;
            copy.x_max = 10.0;
        }
        if !copy.y_min.is_finite() || !copy.y_max.is_finite() {
            copy.y_min = -6.0;
            copy.y_max = 6.0;
        }
        if copy.x_max <= copy.x_min {
            copy.x_max = copy.x_min + 1.0;
        }
        if copy.y_max <= copy.y_min {
            copy.y_max = copy.y_min + 1.0;
        }
        const MIN_SPAN: f64 = 1e-9;
        if copy.x_span() < MIN_SPAN {
            copy.x_max = copy.x_min + MIN_SPAN;
        }
        if copy.y_span() < MIN_SPAN {
            copy.y_max = copy.y_min + MIN_SPAN;
        }
        const MAX_SPAN: f64 = 1e12;
        if copy.x_span() > MAX_SPAN {
            copy.x_min = -MAX_SPAN / 2.0;
            copy.x_max = MAX_SPAN / 2.0;
        }
        if copy.y_span() > MAX_SPAN {
            copy.y_min = -MAX_SPAN / 2.0;
            copy.y_max = MAX_SPAN / 2.0;
        }
        copy
    }

    pub fn zoomed(self, factor: f64, anchor_x: Option<f64>, anchor_y: Option<f64>) -> Self {
        let view = self.normalized();
        let scale = factor.clamp(0.02, 50.0);
        let ax = anchor_x.unwrap_or((view.x_min + view.x_max) / 2.0);
        let ay = anchor_y.unwrap_or((view.y_min + view.y_max) / 2.0);
        Self {
            x_min: ax - (ax - view.x_min) * scale,
            x_max: ax + (view.x_max - ax) * scale,
            y_min: ay - (ay - view.y_min) * scale,
            y_max: ay + (view.y_max - ay) * scale,
        }
        .normalized()
    }

    pub fn panned(self, dx: f64, dy: f64) -> Self {
        let view = self.normalized();
        Self {
            x_min: view.x_min + dx,
            x_max: view.x_max + dx,
            y_min: view.y_min + dy,
            y_max: view.y_max + dy,
        }
        .normalized()
    }

    pub fn standard() -> Self {
        Self::default()
    }

    pub fn trigonometric() -> Self {
        Self {
            x_min: -2.0 * std::f64::consts::PI,
            x_max: 2.0 * std::f64::consts::PI,
            y_min: -3.0,
            y_max: 3.0,
        }
    }

    pub fn calculus() -> Self {
        Self {
            x_min: -5.0,
            x_max: 5.0,
            y_min: -4.0,
            y_max: 6.0,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GraphFunction {
    #[serde(default = "new_id")]
    pub id: Uuid,
    #[serde(default = "default_function_label")]
    pub label: String,
    #[serde(default = "default_expression")]
    pub expression: String,
    #[serde(default = "default_graph_color")]
    #[serde(alias = "color_hex")]
    pub color_hex: String,
    #[serde(default = "default_true")]
    #[serde(alias = "is_visible")]
    pub is_visible: bool,
    #[serde(default)]
    #[serde(alias = "shows_derivative")]
    pub shows_derivative: bool,
}

fn default_function_label() -> String {
    "f".into()
}
fn default_expression() -> String {
    "x^2".into()
}
fn default_graph_color() -> String {
    ChartData::PALETTE[0].to_string()
}

impl Default for GraphFunction {
    fn default() -> Self {
        Self {
            id: new_id(),
            label: default_function_label(),
            expression: default_expression(),
            color_hex: default_graph_color(),
            is_visible: true,
            shows_derivative: false,
        }
    }
}

impl GraphFunction {
    pub fn display_label(&self) -> &str {
        if self.label.trim().is_empty() {
            "f"
        } else {
            self.label.trim()
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GraphParameter {
    #[serde(default = "new_id")]
    pub id: Uuid,
    #[serde(default = "default_parameter_name")]
    pub name: String,
    #[serde(default = "default_one")]
    pub value: f64,
    #[serde(default = "default_parameter_min")]
    pub minimum: f64,
    #[serde(default = "default_parameter_max")]
    pub maximum: f64,
    #[serde(default = "default_parameter_step")]
    pub step: f64,
}

fn default_parameter_name() -> String {
    "a".into()
}
fn default_one() -> f64 {
    1.0
}
fn default_parameter_min() -> f64 {
    -5.0
}
fn default_parameter_max() -> f64 {
    5.0
}
fn default_parameter_step() -> f64 {
    0.1
}

impl Default for GraphParameter {
    fn default() -> Self {
        Self {
            id: new_id(),
            name: "a".into(),
            value: 1.0,
            minimum: -5.0,
            maximum: 5.0,
            step: 0.1,
        }
    }
}

impl GraphParameter {
    pub fn clamp(&mut self) {
        if !self.minimum.is_finite() {
            self.minimum = -5.0;
        }
        if !self.maximum.is_finite() {
            self.maximum = 5.0;
        }
        if self.maximum < self.minimum {
            std::mem::swap(&mut self.minimum, &mut self.maximum);
        }
        if self.maximum - self.minimum < 1e-9 {
            self.maximum = self.minimum + 1.0;
        }
        if !self.step.is_finite() || self.step <= 0.0 {
            self.step = (self.maximum - self.minimum) / 100.0;
        }
        if !self.value.is_finite() {
            self.value = self.minimum;
        }
        self.value = self.value.clamp(self.minimum, self.maximum);
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ImplicitRelation {
    #[serde(default = "new_id")]
    pub id: Uuid,
    #[serde(default = "default_implicit_equation")]
    pub equation: String,
    #[serde(default = "default_implicit_color")]
    #[serde(alias = "color_hex")]
    pub color_hex: String,
    #[serde(default = "default_true")]
    #[serde(alias = "is_visible")]
    pub is_visible: bool,
}

impl Default for ImplicitRelation {
    fn default() -> Self {
        Self {
            id: new_id(),
            equation: default_implicit_equation(),
            color_hex: default_implicit_color(),
            is_visible: true,
        }
    }
}

fn default_implicit_equation() -> String {
    "x^2 + y^2 = 25".into()
}
fn default_implicit_color() -> String {
    ChartData::PALETTE[1].to_string()
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ParametricCurve {
    #[serde(default = "new_id")]
    pub id: Uuid,
    #[serde(default = "default_parametric_label")]
    pub label: String,
    #[serde(default = "default_parametric_x")]
    #[serde(alias = "x_expression")]
    pub x_expression: String,
    #[serde(default = "default_parametric_y")]
    #[serde(alias = "y_expression")]
    pub y_expression: String,
    #[serde(default = "default_zero")]
    #[serde(alias = "t_min")]
    pub t_min: f64,
    #[serde(default = "default_tau")]
    #[serde(alias = "t_max")]
    pub t_max: f64,
    #[serde(default = "default_parametric_color")]
    #[serde(alias = "color_hex")]
    pub color_hex: String,
    #[serde(default = "default_true")]
    #[serde(alias = "is_visible")]
    pub is_visible: bool,
}

impl Default for ParametricCurve {
    fn default() -> Self {
        Self {
            id: new_id(),
            label: default_parametric_label(),
            x_expression: default_parametric_x(),
            y_expression: default_parametric_y(),
            t_min: default_zero(),
            t_max: default_tau(),
            color_hex: default_parametric_color(),
            is_visible: true,
        }
    }
}

fn default_parametric_label() -> String {
    "p".into()
}
fn default_parametric_x() -> String {
    "cos(t)".into()
}
fn default_parametric_y() -> String {
    "sin(t)".into()
}
fn default_zero() -> f64 {
    0.0
}
fn default_tau() -> f64 {
    std::f64::consts::TAU
}
fn default_parametric_color() -> String {
    ChartData::PALETTE[2].to_string()
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PolarCurve {
    #[serde(default = "new_id")]
    pub id: Uuid,
    #[serde(default = "default_polar_label")]
    pub label: String,
    #[serde(default = "default_polar_expression")]
    pub expression: String,
    #[serde(default = "default_zero")]
    #[serde(alias = "theta_min")]
    pub theta_min: f64,
    #[serde(default = "default_tau")]
    #[serde(alias = "theta_max")]
    pub theta_max: f64,
    #[serde(default = "default_polar_color")]
    #[serde(alias = "color_hex")]
    pub color_hex: String,
    #[serde(default = "default_true")]
    #[serde(alias = "is_visible")]
    pub is_visible: bool,
}

impl Default for PolarCurve {
    fn default() -> Self {
        Self {
            id: new_id(),
            label: default_polar_label(),
            expression: default_polar_expression(),
            theta_min: default_zero(),
            theta_max: default_tau(),
            color_hex: default_polar_color(),
            is_visible: true,
        }
    }
}

fn default_polar_label() -> String {
    "r".into()
}
fn default_polar_expression() -> String {
    "1 + cos(x)".into()
}
fn default_polar_color() -> String {
    ChartData::PALETTE[3].to_string()
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GraphAnnotation {
    #[serde(default = "new_id")]
    pub id: Uuid,
    #[serde(default)]
    pub text: String,
    #[serde(default)]
    pub x: f64,
    #[serde(default)]
    pub y: f64,
    #[serde(default = "default_annotation_color")]
    #[serde(alias = "color_hex")]
    pub color_hex: String,
}

fn default_annotation_color() -> String {
    ChartData::PALETTE[4].to_string()
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GeometryPoint {
    #[serde(default = "new_id")]
    pub id: Uuid,
    #[serde(default = "default_point_name")]
    pub name: String,
    #[serde(default)]
    pub x: f64,
    #[serde(default)]
    pub y: f64,
    #[serde(default = "default_true")]
    #[serde(alias = "is_movable")]
    pub is_movable: bool,
}

fn default_point_name() -> String {
    "A".into()
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GeometrySegment {
    #[serde(default = "new_id")]
    pub id: Uuid,
    #[serde(rename = "startID", alias = "start_id")]
    pub start_id: Uuid,
    #[serde(rename = "endID", alias = "end_id")]
    pub end_id: Uuid,
    #[serde(default = "default_graph_color")]
    #[serde(alias = "color_hex")]
    pub color_hex: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GeometryCircle {
    #[serde(default = "new_id")]
    pub id: Uuid,
    #[serde(rename = "centerID", alias = "center_id")]
    pub center_id: Uuid,
    #[serde(rename = "throughID", alias = "through_id")]
    pub through_id: Uuid,
    #[serde(default = "default_implicit_color")]
    #[serde(alias = "color_hex")]
    pub color_hex: String,
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GeometryConstruction {
    #[serde(default = "new_id")]
    pub id: Uuid,
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub points: Vec<GeometryPoint>,
    #[serde(default)]
    pub segments: Vec<GeometrySegment>,
    #[serde(default)]
    pub circles: Vec<GeometryCircle>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GraphData {
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub functions: Vec<GraphFunction>,
    #[serde(default)]
    pub parameters: Vec<GraphParameter>,
    #[serde(default)]
    pub viewport: GraphViewport,
    #[serde(default)]
    #[serde(alias = "home_viewport")]
    pub home_viewport: GraphViewport,
    #[serde(default = "default_true")]
    #[serde(alias = "shows_grid")]
    pub shows_grid: bool,
    #[serde(default = "default_true")]
    #[serde(alias = "shows_axes")]
    pub shows_axes: bool,
    #[serde(default = "default_true")]
    #[serde(alias = "shows_key_points")]
    pub shows_key_points: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(alias = "implicit_relations")]
    pub implicit_relations: Option<Vec<ImplicitRelation>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(alias = "parametric_curves")]
    pub parametric_curves: Option<Vec<ParametricCurve>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(alias = "polar_curves")]
    pub polar_curves: Option<Vec<PolarCurve>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub annotations: Option<Vec<GraphAnnotation>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub constructions: Option<Vec<GeometryConstruction>>,
}

impl Default for GraphData {
    fn default() -> Self {
        Self {
            title: "Function graph".into(),
            functions: vec![GraphFunction::default()],
            parameters: Vec::new(),
            viewport: GraphViewport::standard(),
            home_viewport: GraphViewport::standard(),
            shows_grid: true,
            shows_axes: true,
            shows_key_points: true,
            implicit_relations: None,
            parametric_curves: None,
            polar_curves: None,
            annotations: None,
            constructions: None,
        }
    }
}

impl GraphData {
    pub fn palette(index: usize) -> &'static str {
        ChartData::PALETTE[index % ChartData::PALETTE.len()]
    }

    pub fn starter() -> Self {
        Self {
            title: "Function graph".into(),
            functions: vec![GraphFunction {
                label: "f".into(),
                expression: "x^2".into(),
                ..Default::default()
            }],
            viewport: GraphViewport {
                x_min: -6.0,
                x_max: 6.0,
                y_min: -2.0,
                y_max: 10.0,
            },
            home_viewport: GraphViewport {
                x_min: -6.0,
                x_max: 6.0,
                y_min: -2.0,
                y_max: 10.0,
            },
            ..Default::default()
        }
    }

    pub fn calculus_starter() -> Self {
        Self {
            title: "Calculus".into(),
            functions: vec![GraphFunction {
                label: "f".into(),
                expression: "x^3 - 3x".into(),
                ..Default::default()
            }],
            viewport: GraphViewport::calculus(),
            home_viewport: GraphViewport::calculus(),
            ..Default::default()
        }
    }

    pub fn trigonometric_starter() -> Self {
        Self {
            title: "Trigonometry".into(),
            functions: vec![
                GraphFunction {
                    label: "f".into(),
                    expression: "sin(x)".into(),
                    ..Default::default()
                },
                GraphFunction {
                    label: "g".into(),
                    expression: "cos(x)".into(),
                    color_hex: Self::palette(1).into(),
                    ..Default::default()
                },
            ],
            viewport: GraphViewport::trigonometric(),
            home_viewport: GraphViewport::trigonometric(),
            ..Default::default()
        }
    }

    pub fn parameter_values(&self) -> std::collections::BTreeMap<String, f64> {
        self.parameters
            .iter()
            .filter(|p| !p.name.is_empty())
            .map(|p| (p.name.clone(), p.value))
            .collect()
    }

    pub fn visible_functions(&self) -> impl Iterator<Item = &GraphFunction> {
        self.functions.iter().filter(|f| f.is_visible)
    }

    pub fn normalize(&mut self) {
        if !self.viewport.x_span().is_finite() || self.viewport.x_span() <= 0.0 {
            self.viewport = GraphViewport::standard();
        }
        self.viewport = self.viewport.normalized();
        self.home_viewport = self.home_viewport.normalized();

        let mut seen = std::collections::BTreeSet::new();
        for index in 0..self.parameters.len() {
            self.parameters[index].clamp();
            let name = self.parameters[index].name.trim().to_string();
            let reserved = ["x", "e", "pi", "π", "tau", "τ", "phi", "φ"];
            if name.is_empty() || reserved.contains(&name.as_str()) || !seen.insert(name.clone()) {
                let mut candidate = 'a';
                let mut suffix = 0;
                while seen.contains(&candidate.to_string()) {
                    candidate = char::from_u32(candidate as u32 + 1).unwrap_or('a');
                    suffix += 1;
                    if suffix > 20 {
                        break;
                    }
                }
                let mut new_name = candidate.to_string();
                let mut counter = 2;
                while seen.contains(&new_name) {
                    new_name = format!("{candidate}{counter}");
                    counter += 1;
                }
                self.parameters[index].name = new_name;
                seen.insert(self.parameters[index].name.clone());
            }
        }

        for index in 0..self.functions.len() {
            if self.functions[index].label.trim().is_empty() {
                self.functions[index].label = "f".into();
            }
            if self.functions[index].color_hex.trim().is_empty() {
                self.functions[index].color_hex = Self::palette(index).into();
            }
            if self.functions[index].expression.trim().is_empty() {
                self.functions[index].expression = "x".into();
            }
        }
        if self.title.trim().is_empty() {
            self.title = "Function graph".into();
        }
        if let Some(relations) = &mut self.implicit_relations {
            for (index, relation) in relations.iter_mut().enumerate() {
                relation.equation = relation.equation.trim().to_string();
                if relation.color_hex.trim().is_empty() {
                    relation.color_hex = Self::palette(index).into();
                }
            }
        }
        if let Some(curves) = &mut self.parametric_curves {
            for curve in curves.iter_mut() {
                if !curve.t_min.is_finite() {
                    curve.t_min = 0.0;
                }
                if !curve.t_max.is_finite() || curve.t_max <= curve.t_min {
                    curve.t_max = curve.t_min + std::f64::consts::TAU;
                }
            }
        }
        if let Some(curves) = &mut self.polar_curves {
            for curve in curves.iter_mut() {
                if !curve.theta_min.is_finite() {
                    curve.theta_min = 0.0;
                }
                if !curve.theta_max.is_finite() || curve.theta_max <= curve.theta_min {
                    curve.theta_max = curve.theta_min + std::f64::consts::TAU;
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Items and documents
// ---------------------------------------------------------------------------

#[derive(Clone, Debug, PartialEq, Deserialize)]
#[allow(non_camel_case_types)]
pub enum ItemKind {
    paragraph(ParagraphData),
    drawing(DrawingData),
    chart(ChartData),
    graph(GraphData),
    image(ImageData),
    textBox(TextBoxData),
}

/// Swift's synthesized `Codable` wraps an enum's associated value in `_0`.
struct ItemPayload<'a, T: Serialize>(&'a T);

impl<T: Serialize> Serialize for ItemPayload<'_, T> {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        use serde::ser::SerializeStruct;
        let mut state = serializer.serialize_struct("ItemPayload", 1)?;
        state.serialize_field("_0", self.0)?;
        state.end()
    }
}

impl Serialize for ItemKind {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        use serde::ser::SerializeMap;
        let mut map = serializer.serialize_map(Some(1))?;
        match self {
            ItemKind::paragraph(data) => map.serialize_entry("paragraph", &ItemPayload(data))?,
            ItemKind::drawing(data) => map.serialize_entry("drawing", &ItemPayload(data))?,
            ItemKind::chart(data) => map.serialize_entry("chart", &ItemPayload(data))?,
            ItemKind::graph(data) => map.serialize_entry("graph", &ItemPayload(data))?,
            ItemKind::image(data) => map.serialize_entry("image", &ItemPayload(data))?,
            ItemKind::textBox(data) => map.serialize_entry("textBox", &ItemPayload(data))?,
        }
        map.end()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CanvasAnchor {
    #[serde(rename = "paragraphID", alias = "paragraph_id")]
    pub paragraph_id: Uuid,
    #[serde(default)]
    #[serde(alias = "offset_y")]
    pub offset_y: f64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CanvasItem {
    #[serde(default = "new_id")]
    pub id: Uuid,
    #[serde(default)]
    pub x: f64,
    #[serde(default)]
    pub y: f64,
    #[serde(default)]
    pub width: f64,
    #[serde(default)]
    pub height: f64,
    #[serde(deserialize_with = "deserialize_item_kind")]
    pub kind: ItemKind,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub anchor: Option<CanvasAnchor>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(rename = "groupID", alias = "group_id")]
    pub group_id: Option<Uuid>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub locked: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub layer: Option<i32>,
}

impl CanvasItem {
    pub fn paragraph(markdown: impl Into<String>, x: f64, y: f64, width: f64) -> Self {
        Self {
            id: new_id(),
            x,
            y,
            width,
            height: 52.0,
            kind: ItemKind::paragraph(ParagraphData::new(markdown)),
            anchor: None,
            group_id: None,
            locked: None,
            layer: None,
        }
    }

    pub fn chart(data: ChartData, x: f64, y: f64, width: f64, height: f64) -> Self {
        Self {
            id: new_id(),
            x,
            y,
            width,
            height,
            kind: ItemKind::chart(data),
            anchor: None,
            group_id: None,
            locked: None,
            layer: None,
        }
    }

    pub fn graph(data: GraphData, x: f64, y: f64, width: f64, height: f64) -> Self {
        Self {
            id: new_id(),
            x,
            y,
            width,
            height,
            kind: ItemKind::graph(data),
            anchor: None,
            group_id: None,
            locked: None,
            layer: None,
        }
    }

    pub fn image(data: ImageData, x: f64, y: f64, width: f64, height: f64) -> Self {
        Self {
            id: new_id(),
            x,
            y,
            width,
            height,
            kind: ItemKind::image(data),
            anchor: None,
            group_id: None,
            locked: None,
            layer: None,
        }
    }

    pub fn drawing(data: DrawingData) -> Self {
        let (x, y, width, height) = data.bounds();
        Self {
            id: new_id(),
            x,
            y,
            width,
            height,
            kind: ItemKind::drawing(data),
            anchor: None,
            group_id: None,
            locked: None,
            layer: None,
        }
    }

    pub fn text_box(data: TextBoxData, x: f64, y: f64, width: f64, height: f64) -> Self {
        Self {
            id: new_id(),
            x,
            y,
            width,
            height,
            kind: ItemKind::textBox(data),
            anchor: None,
            group_id: None,
            locked: None,
            layer: None,
        }
    }

    pub fn paragraph_data(&self) -> Option<&ParagraphData> {
        match &self.kind {
            ItemKind::paragraph(data) => Some(data),
            _ => None,
        }
    }

    pub fn paragraph_data_mut(&mut self) -> Option<&mut ParagraphData> {
        match &mut self.kind {
            ItemKind::paragraph(data) => Some(data),
            _ => None,
        }
    }

    pub fn chart_data(&self) -> Option<&ChartData> {
        match &self.kind {
            ItemKind::chart(data) => Some(data),
            _ => None,
        }
    }

    pub fn chart_data_mut(&mut self) -> Option<&mut ChartData> {
        match &mut self.kind {
            ItemKind::chart(data) => Some(data),
            _ => None,
        }
    }

    pub fn graph_data(&self) -> Option<&GraphData> {
        match &self.kind {
            ItemKind::graph(data) => Some(data),
            _ => None,
        }
    }

    pub fn graph_data_mut(&mut self) -> Option<&mut GraphData> {
        match &mut self.kind {
            ItemKind::graph(data) => Some(data),
            _ => None,
        }
    }

    pub fn image_data(&self) -> Option<&ImageData> {
        match &self.kind {
            ItemKind::image(data) => Some(data),
            _ => None,
        }
    }

    pub fn text_box_data(&self) -> Option<&TextBoxData> {
        match &self.kind {
            ItemKind::textBox(data) => Some(data),
            _ => None,
        }
    }

    pub fn text_box_data_mut(&mut self) -> Option<&mut TextBoxData> {
        match &mut self.kind {
            ItemKind::textBox(data) => Some(data),
            _ => None,
        }
    }

    pub fn drawing_data(&self) -> Option<&DrawingData> {
        match &self.kind {
            ItemKind::drawing(data) => Some(data),
            _ => None,
        }
    }

    pub fn drawing_data_mut(&mut self) -> Option<&mut DrawingData> {
        match &mut self.kind {
            ItemKind::drawing(data) => Some(data),
            _ => None,
        }
    }

    pub fn is_paragraph(&self) -> bool {
        matches!(&self.kind, ItemKind::paragraph(_))
    }

    pub fn is_drawing(&self) -> bool {
        matches!(&self.kind, ItemKind::drawing(_))
    }

    pub fn can_anchor(&self) -> bool {
        matches!(
            &self.kind,
            ItemKind::image(_) | ItemKind::chart(_) | ItemKind::graph(_)
        )
    }

    pub fn is_floating(&self) -> bool {
        self.can_anchor() || self.is_drawing() || matches!(&self.kind, ItemKind::textBox(_))
    }

    pub fn is_locked(&self) -> bool {
        self.locked == Some(true)
    }

    pub fn max_x(&self) -> f64 {
        self.x + self.width
    }

    pub fn max_y(&self) -> f64 {
        self.y + self.height
    }

    pub fn kind_name(&self) -> &'static str {
        match &self.kind {
            ItemKind::paragraph(_) => "Text",
            ItemKind::drawing(_) => "Ink",
            ItemKind::chart(_) => "Chart",
            ItemKind::graph(_) => "Graph",
            ItemKind::image(_) => "Image",
            ItemKind::textBox(_) => "Text box",
        }
    }
}

/// Legacy documents sometimes wrapped associated values in `_0`. Accept both.
fn deserialize_item_kind<'de, D: Deserializer<'de>>(deserializer: D) -> Result<ItemKind, D::Error> {
    let value = serde_json::Value::deserialize(deserializer)?;
    let object = value
        .as_object()
        .ok_or_else(|| serde::de::Error::custom("item kind must be an object"))?;
    let (key, inner) = object
        .iter()
        .next()
        .ok_or_else(|| serde::de::Error::custom("empty item kind"))?;
    let inner = inner.get("_0").unwrap_or(inner);
    match key.as_str() {
        "paragraph" => serde_json::from_value(inner.clone())
            .map(ItemKind::paragraph)
            .map_err(serde::de::Error::custom),
        "drawing" => serde_json::from_value(inner.clone())
            .map(ItemKind::drawing)
            .map_err(serde::de::Error::custom),
        "chart" => serde_json::from_value(inner.clone())
            .map(ItemKind::chart)
            .map_err(serde::de::Error::custom),
        "graph" => serde_json::from_value(inner.clone())
            .map(ItemKind::graph)
            .map_err(serde::de::Error::custom),
        "image" => serde_json::from_value(inner.clone())
            .map(ItemKind::image)
            .map_err(serde::de::Error::custom),
        "textBox" => serde_json::from_value(inner.clone())
            .map(ItemKind::textBox)
            .map_err(serde::de::Error::custom),
        other => Err(serde::de::Error::custom(format!(
            "unknown item kind {other}"
        ))),
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CanvasDocument {
    #[serde(default = "new_id")]
    pub id: Uuid,
    #[serde(default)]
    pub title: String,
    #[serde(default = "Utc::now", with = "iso8601")]
    #[serde(alias = "created_at")]
    pub created_at: DateTime<Utc>,
    #[serde(default = "Utc::now", with = "iso8601")]
    #[serde(alias = "updated_at")]
    pub updated_at: DateTime<Utc>,
    #[serde(default)]
    pub items: Vec<CanvasItem>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub frontmatter: Option<std::collections::BTreeMap<String, String>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(alias = "is_favorite")]
    pub is_favorite: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(alias = "is_pinned")]
    pub is_pinned: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(alias = "page_size")]
    pub page_size: Option<CanvasPageSize>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[serde(alias = "template_name")]
    pub template_name: Option<String>,
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        with = "optional_iso8601"
    )]
    #[serde(alias = "last_opened_at")]
    pub last_opened_at: Option<DateTime<Utc>>,
}

pub mod optional_iso8601 {
    use super::*;

    pub fn serialize<S: Serializer>(
        date: &Option<DateTime<Utc>>,
        serializer: S,
    ) -> Result<S::Ok, S::Error> {
        match date {
            Some(date) => iso8601::serialize(date, serializer),
            None => serializer.serialize_none(),
        }
    }

    pub fn deserialize<'de, D: Deserializer<'de>>(
        deserializer: D,
    ) -> Result<Option<DateTime<Utc>>, D::Error> {
        let value = Option::<serde_json::Value>::deserialize(deserializer)?;
        match value {
            None | Some(serde_json::Value::Null) => Ok(None),
            Some(serde_json::Value::String(text)) => {
                if let Ok(date) = DateTime::parse_from_rfc3339(&text) {
                    return Ok(Some(date.with_timezone(&Utc)));
                }
                if let Ok(date) = chrono::NaiveDateTime::parse_from_str(&text, "%Y-%m-%dT%H:%M:%S")
                {
                    return Ok(Some(date.and_utc()));
                }
                Err(serde::de::Error::custom("invalid timestamp"))
            }
            _ => Err(serde::de::Error::custom("invalid timestamp")),
        }
    }
}

impl Default for CanvasDocument {
    fn default() -> Self {
        Self {
            id: new_id(),
            title: "Untitled".into(),
            created_at: Utc::now(),
            updated_at: Utc::now(),
            items: Vec::new(),
            frontmatter: None,
            is_favorite: None,
            is_pinned: None,
            page_size: None,
            template_name: None,
            last_opened_at: None,
        }
    }
}

impl CanvasDocument {
    pub fn resolved_page_size(&self) -> CanvasPageSize {
        self.page_size.unwrap_or_default()
    }

    pub fn favorite(&self) -> bool {
        self.is_favorite == Some(true)
    }

    pub fn pinned(&self) -> bool {
        self.is_pinned == Some(true)
    }

    pub fn blank() -> Self {
        Self {
            items: vec![CanvasItem::paragraph(
                "",
                PageMetrics::MARGIN,
                96.0,
                PageMetrics::COLUMN_WIDTH,
            )],
            title: "Untitled".into(),
            ..Default::default()
        }
    }

    pub fn paragraphs(&self) -> Vec<&CanvasItem> {
        self.items
            .iter()
            .filter(|item| item.is_paragraph())
            .collect()
    }

    pub fn paragraphs_sorted(&self) -> Vec<&CanvasItem> {
        let mut paragraphs = self.paragraphs();
        paragraphs.sort_by(|a, b| {
            if (a.y - b.y).abs() > 12.0 {
                a.y.partial_cmp(&b.y).unwrap_or(std::cmp::Ordering::Equal)
            } else {
                a.x.partial_cmp(&b.x).unwrap_or(std::cmp::Ordering::Equal)
            }
        });
        paragraphs
    }

    pub fn drawing_items(&self) -> Vec<&CanvasItem> {
        self.items.iter().filter(|item| item.is_drawing()).collect()
    }

    pub fn floating_items(&self) -> Vec<&CanvasItem> {
        self.items
            .iter()
            .filter(|item| item.is_floating())
            .collect()
    }

    pub fn max_content_y(&self) -> f64 {
        self.items
            .iter()
            .map(|item| item.max_y())
            .fold(0.0, f64::max)
    }

    pub fn item(&self, id: Uuid) -> Option<&CanvasItem> {
        self.items.iter().find(|item| item.id == id)
    }

    pub fn item_mut(&mut self, id: Uuid) -> Option<&mut CanvasItem> {
        self.items.iter_mut().find(|item| item.id == id)
    }

    /// Erase part of a freehand ink stroke, or the whole non-freehand shape.
    /// Returns true when the document changed.
    pub fn erase_drawing(&mut self, id: Uuid, point: Vec2, tolerance: f64) -> bool {
        let Some(index) = self.items.iter().position(|item| item.id == id) else {
            return false;
        };
        let Some(drawing) = self.items[index].drawing_data().cloned() else {
            return false;
        };
        if !drawing.tool.is_freehand() {
            self.items.remove(index);
            return true;
        }
        let runs = drawing.split_at(point, tolerance);
        let original = &self.items[index];
        let x = original.x;
        let y = original.y;
        let anchor = original.anchor;
        let group_id = original.group_id;
        let locked = original.locked;
        let layer = original.layer;
        self.items.remove(index);
        for (offset, run) in runs.into_iter().enumerate() {
            let mut item = CanvasItem::drawing(run);
            item.x = x;
            item.y = y;
            item.anchor = anchor;
            item.group_id = group_id;
            item.locked = locked;
            item.layer = layer;
            self.items.insert(index + offset, item);
        }
        true
    }

    pub fn remove_item(&mut self, id: Uuid) {
        self.items.retain(|item| item.id != id);
        self.updated_at = Utc::now();
    }

    pub fn frontmatter_value(&self, key: &str) -> Option<&str> {
        let frontmatter = self.frontmatter.as_ref()?;
        if let Some(value) = frontmatter.get(key) {
            return Some(value);
        }
        frontmatter
            .iter()
            .find(|(candidate, _)| candidate.eq_ignore_ascii_case(key))
            .map(|(_, value)| value.as_str())
    }

    pub fn tags(&self) -> Vec<String> {
        let mut result = std::collections::BTreeSet::new();
        for key in ["tags", "tag"] {
            if let Some(values) = self.frontmatter_value(key) {
                for tag in values
                    .split([',', ' ', '\n', '\t'])
                    .filter(|s| !s.is_empty())
                {
                    let clean = tag.trim_matches(|c: char| {
                        c == '#' || c == '[' || c == ']' || c == '"' || c == '\''
                    });
                    if !clean.is_empty() {
                        result.insert(clean.to_lowercase());
                    }
                }
            }
        }
        for item in &self.items {
            if let Some(paragraph) = item.paragraph_data() {
                result.extend(crate::markdown::extract_tags(&paragraph.markdown));
            } else if let Some(text_box) = item.text_box_data() {
                result.extend(crate::markdown::extract_tags(&text_box.text));
            }
        }
        result.into_iter().collect()
    }

    pub fn suggested_title(&self) -> Option<String> {
        let mut ordered = self.paragraphs();
        ordered.sort_by(|a, b| {
            if (a.y - b.y).abs() > 12.0 {
                a.y.partial_cmp(&b.y).unwrap_or(std::cmp::Ordering::Equal)
            } else {
                a.x.partial_cmp(&b.x).unwrap_or(std::cmp::Ordering::Equal)
            }
        });
        for item in ordered {
            if let Some(paragraph) = item.paragraph_data() {
                if let Some(title) = crate::markdown::title_candidate(&paragraph.markdown) {
                    return Some(title);
                }
            }
        }
        if let Some(chart) = self.items.iter().find_map(|item| item.chart_data()) {
            if !chart.title.is_empty() {
                return Some(chart.title.clone());
            }
        }
        if let Some(graph) = self.items.iter().find_map(|item| item.graph_data()) {
            if !graph.title.is_empty() {
                return Some(graph.title.clone());
            }
        }
        None
    }

    pub fn markdown_export(&self) -> String {
        let mut ordered: Vec<(usize, &CanvasItem)> = self
            .items
            .iter()
            .enumerate()
            .filter(|(_, item)| {
                item.is_paragraph()
                    || item.chart_data().is_some()
                    || item.graph_data().is_some()
                    || item.image_data().is_some()
                    || item.text_box_data().is_some()
            })
            .collect();
        ordered.sort_by(|(left_index, left), (right_index, right)| {
            if (left.y - right.y).abs() > 24.0 {
                left.y
                    .partial_cmp(&right.y)
                    .unwrap_or(std::cmp::Ordering::Equal)
            } else if (left.x - right.x).abs() > 24.0 {
                left.x
                    .partial_cmp(&right.x)
                    .unwrap_or(std::cmp::Ordering::Equal)
            } else {
                left_index.cmp(right_index)
            }
        });

        let mut pieces = Vec::new();
        for (_, item) in ordered {
            if let Some(paragraph) = item.paragraph_data() {
                let text = paragraph.markdown.trim();
                if !text.is_empty() {
                    pieces.push(text.to_string());
                }
            } else if let Some(image) = item.image_data() {
                pieces.push(format!("![[{}]]", image.file_name));
            } else if let Some(text_box) = item.text_box_data() {
                let text = text_box.text.trim();
                if !text.is_empty() {
                    pieces.push(text.to_string());
                }
            } else if let Some(chart) = item.chart_data() {
                let title = if chart.title.is_empty() {
                    "Untitled chart"
                } else {
                    &chart.title
                };
                pieces.push(format!(
                    "> Chart — **{title}** _{}_",
                    chart.kind.display_name()
                ));
            } else if let Some(graph) = item.graph_data() {
                let title = if graph.title.is_empty() {
                    "Function graph"
                } else {
                    &graph.title
                };
                let expressions: Vec<String> = graph
                    .visible_functions()
                    .map(|f| format!("{}(x) = {}", f.display_label(), f.expression))
                    .collect();
                let mut caption = format!("> Graph — **{title}**");
                if !expressions.is_empty() {
                    caption.push_str(&format!(" _{}_", expressions.join("; ")));
                }
                pieces.push(caption);
            }
        }

        let mut output = String::new();
        if let Some(frontmatter) = &self.frontmatter {
            if !frontmatter.is_empty() {
                output.push_str("---\n");
                for (key, value) in frontmatter {
                    output.push_str(&format!("{key}: {value}\n"));
                }
                output.push_str("---\n\n");
            }
        }
        output.push_str(&pieces.join("\n\n"));
        output.push('\n');
        output
    }

    pub fn word_count(&self) -> usize {
        self.items
            .iter()
            .map(|item| {
                let text = if let Some(paragraph) = item.paragraph_data() {
                    crate::markdown::plain_text(&paragraph.markdown)
                } else if let Some(text_box) = item.text_box_data() {
                    text_box.text.clone()
                } else {
                    String::new()
                };
                text.split_whitespace().count()
            })
            .sum()
    }

    /// The initial text column if a document has no paragraphs.
    pub fn ensure_paragraph(&mut self) -> Uuid {
        if let Some(existing) = self.items.iter().find(|item| item.is_paragraph()) {
            return existing.id;
        }
        let item = CanvasItem::paragraph("", PageMetrics::MARGIN, 96.0, PageMetrics::COLUMN_WIDTH);
        let id = item.id;
        self.items.push(item);
        id
    }
}

// ---------------------------------------------------------------------------
// Welcome note
// ---------------------------------------------------------------------------

pub fn welcome_document() -> CanvasDocument {
    let mut document = CanvasDocument {
        title: "Welcome to Inkdown".into(),
        ..Default::default()
    };
    let intro = "# Welcome to Inkdown\n\nA mathematical writing workspace for Linux. Everything on this page is ordinary Markdown stored in a readable `.inkdown` file.\n\n- [x] Type in the page\n- [ ] Press **Ctrl+N** for a new note\n- [ ] Press **Ctrl+S** to save now\n\n> [!tip] Live preview\n> Click a block to edit its Markdown; click away to see it typeset.";
    let math = "## Mathematics\n\nInline formulas such as $e^{i\\pi} + 1 = 0$ sit inside prose, while display formulas are centred:\n\n$$\\int_{0}^{\\infty} e^{-x^2}\\,dx = \\frac{\\sqrt{\\pi}}{2}$$";
    let table_markdown = "| Quantity | Value |\n| --- | ---: |\n| Notes | 1 |\n| Charts | 15 |\n\n## Charts and graphs\n\nUse the **Insert** menu to add one of fourteen chart types or a live function graph.";
    document.items = vec![
        CanvasItem {
            id: new_id(),
            x: PageMetrics::MARGIN,
            y: 96.0,
            width: PageMetrics::COLUMN_WIDTH,
            height: 60.0,
            kind: ItemKind::paragraph(ParagraphData::new(intro)),
            anchor: None,
            group_id: None,
            locked: None,
            layer: None,
        },
        CanvasItem {
            id: new_id(),
            x: PageMetrics::MARGIN,
            y: 280.0,
            width: PageMetrics::COLUMN_WIDTH,
            height: 90.0,
            kind: ItemKind::paragraph(ParagraphData::new(math)),
            anchor: None,
            group_id: None,
            locked: None,
            layer: None,
        },
        CanvasItem {
            id: new_id(),
            x: PageMetrics::MARGIN,
            y: 450.0,
            width: PageMetrics::COLUMN_WIDTH,
            height: 80.0,
            kind: ItemKind::paragraph(ParagraphData::new(table_markdown)),
            anchor: None,
            group_id: None,
            locked: None,
            layer: None,
        },
    ];
    document
}

#[cfg(test)]
mod eraser_tests {
    use super::*;

    fn stroke() -> DrawingData {
        DrawingData {
            tool: DrawingTool::Pen,
            points: (0..10)
                .map(|index| Vec2::new(index as f64 * 10.0, 0.0))
                .collect(),
            start: Vec2::new(0.0, 0.0),
            end: Vec2::new(90.0, 0.0),
            line_width: 2.0,
            ..Default::default()
        }
    }

    #[test]
    fn erasing_the_middle_leaves_two_runs() {
        let runs = stroke().split_at(Vec2::new(45.0, 0.0), 3.0);
        assert_eq!(runs.len(), 2);
        assert_eq!(runs[0].points.last().unwrap().x, 30.0);
        assert_eq!(runs[1].points.first().unwrap().x, 60.0);
    }

    #[test]
    fn erasing_the_end_leaves_one_run() {
        let runs = stroke().split_at(Vec2::new(90.0, 0.0), 2.0);
        assert_eq!(runs.len(), 1);
        assert_eq!(runs[0].points.last().unwrap().x, 80.0);
    }

    #[test]
    fn shapes_are_removed_whole() {
        let mut document = CanvasDocument::default();
        let drawing = DrawingData {
            tool: DrawingTool::Rectangle,
            start: Vec2::new(10.0, 10.0),
            end: Vec2::new(80.0, 60.0),
            ..Default::default()
        };
        let item = CanvasItem::drawing(drawing);
        let id = item.id;
        document.items.push(item);
        assert!(document.erase_drawing(id, Vec2::new(10.0, 10.0), 2.0));
        assert!(document.items.is_empty());
    }

    #[test]
    fn freehand_document_keeps_surviving_runs() {
        let mut document = CanvasDocument::default();
        let item = CanvasItem::drawing(stroke());
        let id = item.id;
        document.items.push(item);
        assert!(document.erase_drawing(id, Vec2::new(45.0, 0.0), 3.0));
        assert_eq!(document.items.len(), 2);
        assert!(document.items.iter().all(|item| item.is_drawing()));
    }
}

#[cfg(test)]
mod format_tests {
    use super::*;

    const CANONICAL: &str = r##"{
        "id": "11111111-1111-4111-8111-111111111111",
        "title": "Canonical",
        "createdAt": "2026-01-02T03:04:05Z",
        "updatedAt": "2026-01-02T03:04:05Z",
        "isFavorite": true,
        "pageSize": "a4",
        "items": [
            {
                "id": "22222222-2222-4222-8222-222222222222",
                "x": 96, "y": 74, "width": 602, "height": 52,
                "kind": { "paragraph": { "_0": { "markdown": "# Hi", "fontSize": 18 } } }
            },
            {
                "id": "33333333-3333-4333-8333-333333333333",
                "x": 300, "y": 100, "width": 200, "height": 150,
                "kind": { "image": { "_0": { "fileName": "hero.png", "altText": "Hero" } } },
                "anchor": { "paragraphID": "22222222-2222-4222-8222-222222222222", "offsetY": 12 },
                "groupID": "44444444-4444-4444-8444-444444444444"
            },
            {
                "id": "55555555-5555-4555-8555-555555555555",
                "x": 300, "y": 100, "width": 200, "height": 150,
                "kind": { "image": { "file_name": "legacy.png", "alt_text": "Legacy" } },
                "anchor": { "paragraph_id": "22222222-2222-4222-8222-222222222222", "offset_y": 5 }
            },
            {
                "id": "66666666-6666-4666-8666-666666666666",
                "x": 100, "y": 200, "width": 280, "height": 190,
                "kind": { "chart": { "_0": {
                    "title": "C",
                    "kind": "line",
                    "labels": ["A"],
                    "series": [
                        { "id": "77777777-7777-4777-8777-777777777777", "name": "S", "values": [1], "colorHex": "#2F6B4F" }
                    ],
                    "showLegend": true,
                    "secondarySeriesIDs": ["77777777-7777-4777-8777-777777777777"],
                    "sourceTableID": "22222222-2222-4222-8222-222222222222",
                    "xAxisLabel": "X",
                    "yAxisLabel": "Y"
                } } }
            }
        ]
    }"##;

    #[test]
    fn reads_canonical_swift_encoded_documents() {
        let document: CanvasDocument = serde_json::from_str(CANONICAL).unwrap();
        assert_eq!(document.title, "Canonical");
        assert_eq!(document.favorite(), true);
        assert_eq!(document.resolved_page_size(), CanvasPageSize::A4);
        assert_eq!(document.items.len(), 4);
        assert_eq!(
            document.paragraphs()[0].paragraph_data().unwrap().font_size,
            18.0
        );

        let image = document.items[1].image_data().unwrap();
        assert_eq!(image.file_name, "hero.png");
        assert_eq!(image.alt_text, "Hero");
        let anchor = document.items[1].anchor.unwrap();
        assert_eq!(anchor.paragraph_id, document.items[0].id);
        assert_eq!(anchor.offset_y, 12.0);
        assert!(document.items[1].group_id.is_some());

        // Older Linux files used snake_case fields and an unwrapped payload.
        let legacy = document.items[2].image_data().unwrap();
        assert_eq!(legacy.file_name, "legacy.png");
        assert_eq!(legacy.alt_text, "Legacy");
        assert_eq!(document.items[2].anchor.unwrap().offset_y, 5.0);

        let chart = document.items[3].chart_data().unwrap();
        assert_eq!(chart.series[0].color_hex, "#2F6B4F");
        assert_eq!(chart.secondary_series_ids.as_ref().unwrap().len(), 1);
        assert_eq!(chart.source_table_id, Some(document.items[0].id));
        assert_eq!(chart.x_axis_label.as_deref(), Some("X"));
        assert_eq!(chart.y_axis_label.as_deref(), Some("Y"));
    }

    #[test]
    fn writes_the_same_camel_case_shape_as_the_mac_app() {
        let document: CanvasDocument = serde_json::from_str(CANONICAL).unwrap();
        let encoded = serde_json::to_value(&document).unwrap();

        assert_eq!(
            encoded["items"][0]["kind"]["paragraph"]["_0"]["fontSize"]
                .as_f64()
                .unwrap(),
            18.0
        );
        assert_eq!(
            encoded["items"][1]["kind"]["image"]["_0"]["fileName"],
            "hero.png"
        );
        assert_eq!(
            encoded["items"][1]["anchor"]["paragraphID"]
                .as_str()
                .unwrap(),
            document.items[0].id.to_string()
        );
        assert_eq!(
            encoded["items"][1]["groupID"].as_str().unwrap(),
            document.items[1].group_id.unwrap().to_string()
        );
        assert_eq!(
            encoded["items"][3]["kind"]["chart"]["_0"]["series"][0]["colorHex"],
            "#2F6B4F"
        );
        assert_eq!(
            encoded["items"][3]["kind"]["chart"]["_0"]["secondarySeriesIDs"]
                .as_array()
                .unwrap()
                .len(),
            1
        );
        assert_eq!(
            encoded["items"][3]["kind"]["chart"]["_0"]["sourceTableID"]
                .as_str()
                .unwrap(),
            document.items[0].id.to_string()
        );
        assert_eq!(encoded["isFavorite"], true);
        assert_eq!(encoded["pageSize"], "a4");
    }
}

//! Editor panels shown in floating windows.

use eframe::egui::{self, Color32, FontId, Pos2, Rect, Sense, Stroke, Ui, Vec2};
use inkdown_core::chart::MarkdownTable;
use inkdown_core::markdown::{self, Block};
use inkdown_core::models::{
    ChartData, ChartKind, ChartTrendKind, ChartTrendLine, GraphData, GraphFunction, GraphParameter,
    ImplicitRelation, ParametricCurve, PolarCurve,
};
use inkdown_core::note_graph::{GraphEdge, NoteGraph};
use uuid::Uuid;

use crate::theme::{hex, to_hex, Palette};
use crate::{chart_view, graph_view};

pub struct ChartDraft {
    pub item_id: Uuid,
    pub chart: ChartData,
    pub labels_text: String,
    pub values_text: Vec<String>,
    pub table_text: String,
}

impl ChartDraft {
    pub fn new(item_id: Uuid, chart: ChartData) -> Self {
        let labels_text = chart.labels.join("\n");
        let values_text = chart
            .series
            .iter()
            .map(|series| {
                series
                    .values
                    .iter()
                    .map(|value| inkdown_core::math::format_number(*value))
                    .collect::<Vec<_>>()
                    .join(", ")
            })
            .collect();
        Self { item_id, chart, labels_text, values_text, table_text: String::new() }
    }

    /// Replace the dataset from a Markdown table while keeping the chart type
    /// and title the author picked in the editor.
    pub fn set_chart(&mut self, mut chart: ChartData) {
        chart.kind = self.chart.kind;
        chart.title = self.chart.title.clone();
        self.labels_text = chart.labels.join("\n");
        self.values_text = chart
            .series
            .iter()
            .map(|series| {
                series
                    .values
                    .iter()
                    .map(|value| inkdown_core::math::format_number(*value))
                    .collect::<Vec<_>>()
                    .join(", ")
            })
            .collect();
        self.chart = chart;
    }

    pub fn sync(&mut self) {
        self.chart.labels = self
            .labels_text
            .lines()
            .map(|line| line.trim().to_string())
            .filter(|line| !line.is_empty())
            .collect();
        while self.values_text.len() < self.chart.series.len() {
            self.values_text.push(String::new());
        }
        self.values_text.truncate(self.chart.series.len());
        for (index, series) in self.chart.series.iter_mut().enumerate() {
            let text = self.values_text.get(index).cloned().unwrap_or_default();
            series.values = text
                .split([',', '\n', ';', '\t'])
                .map(str::trim)
                .filter(|part| !part.is_empty())
                .map(inkdown_core::chart::numeric_value)
                .collect();
        }
        self.chart.normalize();
    }
}

pub fn chart_editor(ui: &mut Ui, draft: &mut ChartDraft, palette: &Palette) -> bool {
    let mut changed = false;
    egui::Grid::new("chart-top").num_columns(2).spacing([10.0, 8.0]).show(ui, |ui| {
        ui.label("Title");
        changed |= ui.text_edit_singleline(&mut draft.chart.title).changed();
        ui.end_row();
        ui.label("Type");
        egui::ComboBox::from_id_salt("chart-kind")
            .selected_text(draft.chart.kind.display_name())
            .show_ui(ui, |ui| {
                for kind in ChartKind::ALL {
                    if ui
                        .selectable_label(draft.chart.kind == kind, kind.display_name())
                        .clicked()
                    {
                        draft.chart.kind = kind;
                        changed = true;
                    }
                }
            });
        ui.end_row();
        ui.label("Legend");
        changed |= ui.checkbox(&mut draft.chart.show_legend, "Show legend").changed();
        ui.end_row();
    });

    let kind = draft.chart.kind;
    ui.add_space(6.0);
    ui.horizontal(|ui| {
        if kind.supports_logarithmic_x() {
            let mut log_x = draft.chart.uses_logarithmic_x();
            if ui.checkbox(&mut log_x, "Log X").changed() {
                draft.chart.logarithmic_x = Some(log_x);
                changed = true;
            }
        }
        if kind.supports_logarithmic_y() {
            let mut log_y = draft.chart.uses_logarithmic_y();
            if ui.checkbox(&mut log_y, "Log Y").changed() {
                draft.chart.logarithmic_y = Some(log_y);
                changed = true;
            }
        }
        if kind.supports_error_bars() {
            let mut enabled = draft.chart.error_bars.is_some();
            if ui.checkbox(&mut enabled, "Error bars").changed() {
                draft.chart.error_bars = enabled.then(|| {
                    draft
                        .chart
                        .series
                        .iter()
                        .map(|series| inkdown_core::models::ChartErrorBar {
                            series_id: series.id,
                            lower: vec![0.0; draft.chart.labels.len()],
                            upper: vec![0.0; draft.chart.labels.len()],
                        })
                        .collect()
                });
                changed = true;
            }
        }
        if kind.supports_trend_line() {
            let mut enabled = draft.chart.trend_line.is_some();
            if ui.checkbox(&mut enabled, "Trend").changed() {
                draft.chart.trend_line = enabled.then_some(ChartTrendLine {
                    kind: ChartTrendKind::Linear,
                    series_index: 0,
                });
                changed = true;
            }
        }
    });
    if let Some(trend) = &mut draft.chart.trend_line {
        ui.horizontal(|ui| {
            ui.label("Trend type");
            egui::ComboBox::from_id_salt("trend-kind")
                .selected_text(match trend.kind {
                    ChartTrendKind::Linear => "Linear",
                    ChartTrendKind::Quadratic => "Quadratic",
                    ChartTrendKind::Exponential => "Exponential",
                })
                .show_ui(ui, |ui| {
                    for (kind, label) in [
                        (ChartTrendKind::Linear, "Linear"),
                        (ChartTrendKind::Quadratic, "Quadratic"),
                        (ChartTrendKind::Exponential, "Exponential"),
                    ] {
                        if ui.selectable_label(trend.kind == kind, label).clicked() {
                            trend.kind = kind;
                            changed = true;
                        }
                    }
                });
            ui.label("series");
            let mut index = trend.series_index;
            if ui
                .add(egui::DragValue::new(&mut index).range(0..=draft.chart.series.len().saturating_sub(1)))
                .changed()
            {
                trend.series_index = index;
                changed = true;
            }
        });
    }

    ui.add_space(8.0);
    ui.label(egui::RichText::new("Categories (one per line)").small().color(palette.muted));
    if ui
        .add(egui::TextEdit::multiline(&mut draft.labels_text).desired_rows(3).desired_width(f32::INFINITY))
        .changed()
    {
        changed = true;
    }

    ui.add_space(8.0);
    ui.collapsing("Bind to a Markdown table", |ui| {
        ui.label(
            egui::RichText::new("Paste a Markdown table; the first row becomes categories and each following column a series.")
                .small()
                .color(palette.muted),
        );
        ui.add(
            egui::TextEdit::multiline(&mut draft.table_text)
                .desired_rows(4)
                .desired_width(f32::INFINITY)
                .hint_text("| Month | Sales |\n| --- | ---: |\n| Jan | 12 |"),
        );
        ui.horizontal(|ui| {
            if ui.button("Use table").clicked() {
                if let Some(imported) =
                    chart_from_markdown_table(&draft.table_text, &draft.chart.title)
                {
                    draft.set_chart(imported);
                    changed = true;
                }
            }
            ui.label(
                egui::RichText::new("Existing series are replaced.")
                    .small()
                    .color(palette.muted),
            );
        });
    });

    ui.add_space(8.0);
    ui.horizontal(|ui| {
        ui.label(egui::RichText::new("Series").strong());
        if ui.small_button("+ Series").clicked() {
            let name = format!("Series {}", draft.chart.series.len() + 1);
            draft.chart.series.push(inkdown_core::models::ChartSeries::new(
                name,
                Vec::new(),
                ChartData::PALETTE[draft.chart.series.len() % ChartData::PALETTE.len()],
            ));
            draft.values_text.push(String::new());
            changed = true;
        }
    });

    let mut remove_series = None;
    let series_count = draft.chart.series.len();
    let label_count = draft.chart.labels.len();
    for index in 0..series_count {
        let series = &mut draft.chart.series[index];
        ui.horizontal(|ui| {
            changed |= ui
                .add(egui::TextEdit::singleline(&mut series.name).desired_width(120.0))
                .changed();
            let parsed = hex(&series.color_hex);
            let mut color = [parsed.r(), parsed.g(), parsed.b()];
            if ui.color_edit_button_srgb(&mut color).changed() {
                series.color_hex = to_hex(Color32::from_rgb(color[0], color[1], color[2]));
                changed = true;
            }
            if series.values.len() != label_count {
                ui.label(
                    egui::RichText::new(format!(
                        "{} values / {} categories",
                        series.values.len(),
                        label_count
                    ))
                    .small()
                    .color(palette.danger),
                );
            }
            if series_count > 1 && ui.small_button("×").clicked() {
                remove_series = Some(index);
            }
        });
        if let Some(text) = draft.values_text.get_mut(index) {
            if ui
                .add(
                    egui::TextEdit::singleline(text)
                        .desired_width(f32::INFINITY)
                        .hint_text("12, 18, 9, 24"),
                )
                .changed()
            {
                changed = true;
            }
        }
    }
    if let Some(index) = remove_series {
        draft.chart.series.remove(index);
        if index < draft.values_text.len() {
            draft.values_text.remove(index);
        }
        changed = true;
    }

    ui.add_space(8.0);
    ui.collapsing("Axes", |ui| {
        egui::Grid::new("axes").num_columns(2).show(ui, |ui| {
            ui.label("X label");
            let mut label = draft.chart.x_axis_label.clone().unwrap_or_default();
            if ui.text_edit_singleline(&mut label).changed() {
                draft.chart.x_axis_label = (!label.trim().is_empty()).then_some(label);
                changed = true;
            }
            ui.end_row();
            ui.label("Y label");
            let mut label = draft.chart.y_axis_label.clone().unwrap_or_default();
            if ui.text_edit_singleline(&mut label).changed() {
                draft.chart.y_axis_label = (!label.trim().is_empty()).then_some(label);
                changed = true;
            }
            ui.end_row();
        });
        let mut use_y = draft.chart.y_axis_range.is_some();
        if ui.checkbox(&mut use_y, "Fixed Y range").changed() {
            draft.chart.y_axis_range = use_y.then_some(inkdown_core::models::ChartAxisRange { min: 0.0, max: 10.0 });
            changed = true;
        }
        if let Some(range) = &mut draft.chart.y_axis_range {
            ui.horizontal(|ui| {
                ui.label("min");
                ui.add(egui::DragValue::new(&mut range.min).speed(0.1));
                ui.label("max");
                ui.add(egui::DragValue::new(&mut range.max).speed(0.1));
            });
        }
    });

    draft.sync();

    ui.add_space(10.0);
    let preview_height = 220.0;
    let (rect, _) = ui.allocate_exact_size(
        Vec2::new(ui.available_width(), preview_height),
        Sense::hover(),
    );
    ui.painter().rect(
        rect,
        egui::CornerRadius::same(6),
        palette.paper,
        Stroke::new(1.0_f32, palette.border),
        egui::StrokeKind::Inside,
    );
    chart_view::draw(ui.painter(), rect.shrink(6.0), &draft.chart, palette, &Default::default());

    changed
}

pub fn graph_editor(ui: &mut Ui, graph: &mut GraphData, palette: &Palette) -> bool {
    let mut changed = false;
    egui::Grid::new("graph-top").num_columns(2).show(ui, |ui| {
        ui.label("Title");
        changed |= ui.text_edit_singleline(&mut graph.title).changed();
        ui.end_row();
    });
    ui.add_space(6.0);
    ui.horizontal(|ui| {
        if ui.small_button("+ Function").clicked() {
            graph.functions.push(GraphFunction {
                label: next_label(graph.functions.len()),
                expression: "x".into(),
                color_hex: GraphData::palette(graph.functions.len()).into(),
                ..Default::default()
            });
            changed = true;
        }
        if ui.small_button("+ Parameter").clicked() {
            graph.parameters.push(GraphParameter {
                name: format!("a{}", graph.parameters.len() + 1),
                ..Default::default()
            });
            changed = true;
        }
        if ui.small_button("Reset view").clicked() {
            graph.viewport = graph.home_viewport;
            changed = true;
        }
        if ui.small_button("Fit Y").clicked() {
            graph_view::fit_to_functions(graph);
            changed = true;
        }
    });

    ui.add_space(8.0);
    ui.label(egui::RichText::new("Functions").strong());
    let mut remove_function = None;
    let function_count = graph.functions.len();
    for (index, function) in graph.functions.iter_mut().enumerate() {
        ui.horizontal(|ui| {
            changed |= ui
                .add(egui::TextEdit::singleline(&mut function.label).desired_width(34.0))
                .changed();
            changed |= ui
                .add(
                    egui::TextEdit::singleline(&mut function.expression)
                        .desired_width(ui.available_width() - 150.0)
                        .hint_text("sin(x)"),
                )
                .changed();
            let parsed = hex(&function.color_hex);
            let mut color = [parsed.r(), parsed.g(), parsed.b()];
            if ui.color_edit_button_srgb(&mut color).changed() {
                function.color_hex = to_hex(Color32::from_rgb(color[0], color[1], color[2]));
                changed = true;
            }
            changed |= ui.checkbox(&mut function.is_visible, "").changed();
            changed |= ui.checkbox(&mut function.shows_derivative, "f′").changed();
            if function_count > 1 && ui.small_button("×").clicked() {
                remove_function = Some(index);
            }
        });
    }
    if let Some(index) = remove_function {
        graph.functions.remove(index);
        changed = true;
    }

    ui.add_space(8.0);
    ui.label(egui::RichText::new("Parameters").strong());
    let mut remove_parameter = None;
    for (index, parameter) in graph.parameters.iter_mut().enumerate() {
        ui.horizontal(|ui| {
            changed |= ui
                .add(egui::TextEdit::singleline(&mut parameter.name).desired_width(50.0))
                .changed();
            changed |= ui
                .add(egui::DragValue::new(&mut parameter.value).speed(parameter.step))
                .changed();
            ui.label("min");
            changed |= ui.add(egui::DragValue::new(&mut parameter.minimum).speed(0.1)).changed();
            ui.label("max");
            changed |= ui.add(egui::DragValue::new(&mut parameter.maximum).speed(0.1)).changed();
            if ui.small_button("×").clicked() {
                remove_parameter = Some(index);
            }
        });
    }
    if let Some(index) = remove_parameter {
        graph.parameters.remove(index);
        changed = true;
    }

    ui.add_space(8.0);
    ui.collapsing("Implicit, parametric and polar", |ui| {
        if ui.small_button("+ Implicit relation").clicked() {
            graph.implicit_relations.get_or_insert_with(Vec::new).push(ImplicitRelation {
                equation: "x^2 + y^2 = 9".into(),
                ..Default::default()
            });
        }
        if let Some(relations) = &mut graph.implicit_relations {
            let mut remove = None;
            for (index, relation) in relations.iter_mut().enumerate() {
                ui.horizontal(|ui| {
                    ui.add(
                        egui::TextEdit::singleline(&mut relation.equation)
                            .desired_width(ui.available_width() - 70.0),
                    );
                    ui.checkbox(&mut relation.is_visible, "");
                    if ui.small_button("×").clicked() {
                        remove = Some(index);
                    }
                });
            }
            if let Some(index) = remove {
                relations.remove(index);
            }
        }
        if ui.small_button("+ Parametric curve").clicked() {
            graph.parametric_curves.get_or_insert_with(Vec::new).push(ParametricCurve::default());
        }
        if let Some(curves) = &mut graph.parametric_curves {
            let mut remove = None;
            for (index, curve) in curves.iter_mut().enumerate() {
                ui.horizontal(|ui| {
                    ui.label("x=");
                    ui.add(egui::TextEdit::singleline(&mut curve.x_expression).desired_width(90.0));
                    ui.label("y=");
                    ui.add(egui::TextEdit::singleline(&mut curve.y_expression).desired_width(90.0));
                    ui.label("t:");
                    ui.add(egui::DragValue::new(&mut curve.t_min).speed(0.1));
                    ui.add(egui::DragValue::new(&mut curve.t_max).speed(0.1));
                    if ui.small_button("×").clicked() {
                        remove = Some(index);
                    }
                });
            }
            if let Some(index) = remove {
                curves.remove(index);
            }
        }
        if ui.small_button("+ Polar curve").clicked() {
            graph.polar_curves.get_or_insert_with(Vec::new).push(PolarCurve::default());
        }
        if let Some(curves) = &mut graph.polar_curves {
            let mut remove = None;
            for (index, curve) in curves.iter_mut().enumerate() {
                ui.horizontal(|ui| {
                    ui.label("r=");
                    ui.add(egui::TextEdit::singleline(&mut curve.expression).desired_width(140.0));
                    if ui.small_button("×").clicked() {
                        remove = Some(index);
                    }
                });
            }
            if let Some(index) = remove {
                curves.remove(index);
            }
        }
    });

    ui.add_space(8.0);
    ui.collapsing("Viewport", |ui| {
        egui::Grid::new("viewport").num_columns(2).show(ui, |ui| {
            ui.label("x min");
            ui.add(egui::DragValue::new(&mut graph.viewport.x_min).speed(0.1));
            ui.end_row();
            ui.label("x max");
            ui.add(egui::DragValue::new(&mut graph.viewport.x_max).speed(0.1));
            ui.end_row();
            ui.label("y min");
            ui.add(egui::DragValue::new(&mut graph.viewport.y_min).speed(0.1));
            ui.end_row();
            ui.label("y max");
            ui.add(egui::DragValue::new(&mut graph.viewport.y_max).speed(0.1));
            ui.end_row();
        });
        ui.horizontal(|ui| {
            if ui.button("Standard").clicked() {
                graph.viewport = inkdown_core::models::GraphViewport::standard();
            }
            if ui.button("Trigonometric").clicked() {
                graph.viewport = inkdown_core::models::GraphViewport::trigonometric();
            }
            if ui.button("Calculus").clicked() {
                graph.viewport = inkdown_core::models::GraphViewport::calculus();
            }
        });
    });

    ui.add_space(8.0);
    let width = ui.available_width();
    graph_view::widget(ui, graph, palette, 260.0_f32.min(width));
    graph.normalize();
    changed
}

fn next_label(index: usize) -> String {
    ["f", "g", "h", "p", "q", "r"]
        .get(index % 6)
        .copied()
        .unwrap_or("f")
        .to_string()
}

pub fn chart_from_markdown_table(source: &str, title: &str) -> Option<ChartData> {
    let table = MarkdownTable::from_markdown(source)?;
    Some(chart_view::chart_from_table(&table, title))
}

pub fn outline(document: &inkdown_core::models::CanvasDocument) -> Vec<(usize, String, Uuid)> {
    let mut headings = Vec::new();
    for item in document.paragraphs_sorted() {
        let Some(paragraph) = item.paragraph_data() else { continue };
        for block in markdown::parse(&paragraph.markdown) {
            if let Block::Heading { level, text } = block {
                headings.push((level, markdown::inline_plain_text(&text), item.id));
            }
        }
    }
    headings
}

pub fn note_graph_view(
    ui: &mut Ui,
    graph: &NoteGraph,
    palette: &Palette,
    show_groups: bool,
) -> Option<usize> {
    let (rect, response) = ui.allocate_exact_size(ui.available_size(), Sense::click());
    let painter = ui.painter_at(rect);
    painter.rect_filled(rect, 8.0, palette.paper);
    let mut groups: std::collections::BTreeMap<String, Color32> = std::collections::BTreeMap::new();
    for node in &graph.nodes {
        if !node.group.is_empty() {
            let index = groups.len();
            groups.entry(node.group.clone()).or_insert_with(|| palette.series(index));
        }
    }
    for GraphEdge { from, to } in &graph.edges {
        let (Some(a), Some(b)) = (graph.nodes.get(*from), graph.nodes.get(*to)) else { continue };
        painter.line_segment(
            [
                Pos2::new(a.x as f32, a.y as f32),
                Pos2::new(b.x as f32, b.y as f32),
            ],
            Stroke::new(1.0_f32, palette.border),
        );
    }
    let mut clicked = None;
    for (index, node) in graph.nodes.iter().enumerate() {
        let position = Pos2::new(node.x as f32, node.y as f32);
        let radius = 5.0 + (node.degree as f32).sqrt() * 1.8;
        let color = if show_groups && !node.group.is_empty() {
            groups.get(&node.group).copied().unwrap_or(palette.accent)
        } else {
            palette.accent
        };
        let node_response = ui.interact(
            Rect::from_center_size(position, Vec2::splat(radius * 2.0 + 6.0)),
            egui::Id::new(("note-node", index)),
            Sense::click(),
        );
        painter.circle(
            position,
            radius,
            color.gamma_multiply(0.85),
            Stroke::new(1.5_f32, palette.paper),
        );
        painter.text(
            position + Vec2::new(0.0, radius + 3.0),
            egui::Align2::CENTER_TOP,
            &node.title,
            FontId::proportional(10.5),
            palette.muted,
        );
        if node_response.clicked() {
            clicked = Some(index);
        }
    }
    if graph.nodes.is_empty() {
        painter.text(
            rect.center(),
            egui::Align2::CENTER_CENTER,
            "No notes to graph yet",
            FontId::proportional(13.0),
            palette.muted,
        );
    }
    let _ = response;
    clicked
}

//! CSV import and Markdown-table to chart binding.

use crate::markdown::{parse, Alignment, Block};
use crate::models::{ChartData, ChartSeries};

#[derive(Clone, Debug, PartialEq)]
pub struct MarkdownTable {
    pub headers: Vec<String>,
    pub alignments: Vec<Alignment>,
    pub rows: Vec<Vec<String>>,
}

impl MarkdownTable {
    pub fn column_count(&self) -> usize {
        self.headers.len().max(1)
    }

    pub fn from_markdown(source: &str) -> Option<Self> {
        parse(source).into_iter().find_map(|block| match block {
            Block::Table { headers, alignments, rows, .. } => Some(Self { headers, alignments, rows }),
            _ => None,
        })
    }
}

/// Decodes CSV bytes, preferring UTF-8 (with or without a BOM), then UTF-16.
pub fn decode_csv(data: &[u8]) -> String {
    // UTF-16 must be checked first: ASCII UTF-16 is also valid UTF-8 because
    // every other byte is a NUL, which would otherwise survive into headers.
    if let Some(rest) = data.strip_prefix(&[0xFF, 0xFE]) {
        return decode_utf16(rest, true);
    }
    if let Some(rest) = data.strip_prefix(&[0xFE, 0xFF]) {
        return decode_utf16(rest, false);
    }
    let data = data.strip_prefix(&[0xEF, 0xBB, 0xBF]).unwrap_or(data);
    if data.len() >= 4 {
        let pairs = data.len() / 2;
        let even_nuls = data.iter().step_by(2).filter(|byte| **byte == 0).count();
        let odd_nuls = data.iter().skip(1).step_by(2).filter(|byte| **byte == 0).count();
        if even_nuls == 0 && odd_nuls * 2 >= pairs {
            return decode_utf16(data, true);
        }
        if odd_nuls == 0 && even_nuls * 2 >= pairs {
            return decode_utf16(data, false);
        }
    }
    if let Ok(text) = std::str::from_utf8(data) {
        return text.to_string();
    }
    data.iter().map(|byte| *byte as char).collect()
}

fn decode_utf16(data: &[u8], little_endian: bool) -> String {
    let units: Vec<u16> = data
        .chunks_exact(2)
        .map(|pair| {
            if little_endian {
                u16::from_le_bytes([pair[0], pair[1]])
            } else {
                u16::from_be_bytes([pair[0], pair[1]])
            }
        })
        .collect();
    String::from_utf16_lossy(&units)
}

/// Parses a rectangular CSV table; the first row is the header and the first
/// column holds category labels.
pub fn parse_csv(source: &str) -> Option<MarkdownTable> {
    let rows = parse_rows(source);
    if rows.len() < 2 || rows[0].len() < 2 {
        return None;
    }
    let headers = rows[0].clone();
    let width = headers.len();
    let rows = rows[1..]
        .iter()
        .map(|row| {
            let mut row = row.clone();
            row.resize(width, String::new());
            row
        })
        .collect();
    Some(MarkdownTable {
        headers,
        alignments: vec![Alignment::Left; width],
        rows,
    })
}

fn parse_rows(source: &str) -> Vec<Vec<String>> {
    let normalized = source.replace("\r\n", "\n").replace('\r', "\n");
    let mut rows = Vec::new();
    let mut row = Vec::new();
    let mut field = String::new();
    let mut quoted = false;
    let mut characters = normalized.chars().peekable();

    while let Some(character) = characters.next() {
        if quoted {
            if character == '"' {
                if characters.peek() == Some(&'"') {
                    characters.next();
                    field.push('"');
                } else {
                    quoted = false;
                }
            } else {
                field.push(character);
            }
            continue;
        }
        match character {
            '"' => quoted = true,
            ',' => {
                row.push(field.trim().to_string());
                field.clear();
            }
            '\n' => {
                row.push(field.trim().to_string());
                field.clear();
                if !(row.len() == 1 && row[0].is_empty()) {
                    rows.push(std::mem::take(&mut row));
                } else {
                    row.clear();
                }
            }
            other => field.push(other),
        }
    }
    if !field.is_empty() || !row.is_empty() {
        row.push(field.trim().to_string());
        rows.push(row);
    }
    rows
}

pub fn numeric_value(text: &str) -> f64 {
    let clean = text
        .trim()
        .replace(',', "")
        .replace(['$', '€', '£'], "");
    if let Ok(value) = clean.parse::<f64>() {
        return value;
    }
    if let Some(percent) = clean.strip_suffix('%') {
        if let Ok(value) = percent.trim().parse::<f64>() {
            return value / 100.0;
        }
    }
    0.0
}

pub fn chart_from_table(table: &MarkdownTable, title: &str) -> ChartData {
    let labels: Vec<String> = table
        .rows
        .iter()
        .map(|row| row.first().cloned().unwrap_or_default().trim().to_string())
        .collect();
    let series = (1..table.column_count())
        .map(|column| {
            let name = table
                .headers
                .get(column)
                .filter(|name| !name.trim().is_empty())
                .cloned()
                .unwrap_or_else(|| format!("Series {column}"));
            let values = table
                .rows
                .iter()
                .map(|row| numeric_value(row.get(column).map(String::as_str).unwrap_or("")))
                .collect();
            ChartSeries::new(
                name,
                values,
                ChartData::PALETTE[(column - 1) % ChartData::PALETTE.len()],
            )
        })
        .collect();
    let mut chart = ChartData {
        title: title.to_string(),
        kind: crate::models::ChartKind::Line,
        labels,
        series,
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
    };
    chart.normalize();
    chart
}

/// Refreshes a table-bound chart, preserving kind, colours and expressions.
pub fn update_chart_from_table(chart: &ChartData, table: &MarkdownTable) -> ChartData {
    let mut updated = chart.clone();
    updated.labels = table
        .rows
        .iter()
        .map(|row| row.first().cloned().unwrap_or_default().trim().to_string())
        .collect();
    let mut series = Vec::new();
    for column in 1..table.column_count() {
        let existing = chart.series.get(column - 1);
        let name = table
            .headers
            .get(column)
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| format!("Series {column}"));
        series.push(ChartSeries {
            id: existing.map(|s| s.id).unwrap_or_else(crate::models::new_id),
            name,
            values: table
                .rows
                .iter()
                .map(|row| numeric_value(row.get(column).map(String::as_str).unwrap_or("")))
                .collect(),
            color_hex: existing
                .map(|s| s.color_hex.clone())
                .unwrap_or_else(|| ChartData::PALETTE[(column - 1) % ChartData::PALETTE.len()].into()),
            expressions: existing.and_then(|s| s.expressions.clone()),
        });
    }
    updated.series = series;
    updated.normalize();
    updated
}

pub fn marks_from_csv(source: &str, title: &str) -> Option<ChartData> {
    parse_csv(source).map(|table| chart_from_table(&table, title))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_quoted_csv() {
        let table = parse_csv("Name,Value\n\"A, one\",\"1,200\"\nB,50%").unwrap();
        assert_eq!(table.rows.len(), 2);
        assert_eq!(table.rows[0][0], "A, one");
        assert_eq!(numeric_value(&table.rows[0][1]), 1200.0);
        assert!((numeric_value(&table.rows[1][1]) - 0.5).abs() < 1e-9);
    }

    #[test]
    fn decodes_utf16_csv_without_mistaking_it_for_utf8() {
        let bom_less_le = [b'A', 0, b',', 0, b'B', 0, b'\n', 0, b'1', 0, b',', 0, b'2', 0];
        assert_eq!(decode_csv(&bom_less_le), "A,B\n1,2");
        let mut le = vec![0xFF, 0xFE];
        le.extend_from_slice(&bom_less_le);
        assert_eq!(decode_csv(&le), "A,B\n1,2");
        let be = [
            0xFE, 0xFF, 0, b'A', 0, b',', 0, b'B', 0, b'\n', 0, b'1', 0, b',', 0, b'2',
        ];
        assert_eq!(decode_csv(&be), "A,B\n1,2");
        assert_eq!(decode_csv("A,B\n1,2".as_bytes()), "A,B\n1,2");
    }

    #[test]
    fn marks_follow_columns() {
        let chart = marks_from_csv("Label,Deep,Admin\nMon,2,1\nTue,3,2", "Focus").unwrap();
        assert_eq!(chart.labels, vec!["Mon", "Tue"]);
        assert_eq!(chart.series.len(), 2);
        assert_eq!(chart.series[0].values, vec![2.0, 3.0]);
    }

    #[test]
    fn table_binding_updates() {
        let table = MarkdownTable::from_markdown("| A | B |\n| --- | --- |\n| x | 1 |\n| y | 2 |").unwrap();
        let chart = chart_from_table(&table, "Test");
        assert_eq!(chart.labels, vec!["x", "y"]);
        assert_eq!(chart.series[0].values, vec![1.0, 2.0]);
    }
}

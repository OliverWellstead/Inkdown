//! The note graph: nodes are notes, edges are `[[wiki links]]`.

use crate::models::CanvasDocument;
use std::collections::BTreeMap;
use uuid::Uuid;

#[derive(Clone, Debug)]
pub struct GraphNode {
    pub id: Uuid,
    pub title: String,
    pub group: String,
    pub x: f64,
    pub y: f64,
    pub vx: f64,
    pub vy: f64,
    pub degree: usize,
}

#[derive(Clone, Debug)]
pub struct GraphEdge {
    pub from: usize,
    pub to: usize,
}

#[derive(Clone, Debug, Default)]
pub struct NoteGraph {
    pub nodes: Vec<GraphNode>,
    pub edges: Vec<GraphEdge>,
}

pub fn wiki_links(source: &str) -> Vec<String> {
    let mut links = Vec::new();
    let chars: Vec<char> = source.chars().collect();
    let mut index = 0;
    while index + 1 < chars.len() {
        if chars[index] == '[' && chars[index + 1] == '[' {
            if let Some(end) = (index + 2..chars.len().saturating_sub(1))
                .find(|i| chars[*i] == ']' && chars[*i + 1] == ']')
            {
                let inner: String = chars[index + 2..end].iter().collect();
                let target = inner.split('|').next().unwrap_or(&inner);
                let target = target.split('#').next().unwrap_or(target).trim();
                if !target.is_empty() {
                    links.push(target.to_string());
                }
                index = end + 2;
                continue;
            }
        }
        index += 1;
    }
    links
}

pub fn build(documents: &[CanvasDocument]) -> NoteGraph {
    let mut graph = NoteGraph::default();
    let mut lookup: BTreeMap<String, usize> = BTreeMap::new();

    for document in documents {
        let index = graph.nodes.len();
        let title = if document.title.trim().is_empty() {
            "Untitled".to_string()
        } else {
            document.title.clone()
        };
        lookup.entry(title.to_lowercase()).or_insert(index);
        graph.nodes.push(GraphNode {
            id: document.id,
            title,
            group: document.tags().into_iter().next().unwrap_or_default(),
            x: 0.0,
            y: 0.0,
            vx: 0.0,
            vy: 0.0,
            degree: 0,
        });
    }

    for (source_index, document) in documents.iter().enumerate() {
        let mut targets = Vec::new();
        for item in &document.items {
            if let Some(paragraph) = item.paragraph_data() {
                targets.extend(wiki_links(&paragraph.markdown));
            } else if let Some(text_box) = item.text_box_data() {
                targets.extend(wiki_links(&text_box.text));
            }
        }
        for target in targets {
            let Some(&target_index) = lookup.get(&target.to_lowercase()) else { continue };
            if target_index == source_index {
                continue;
            }
            if graph.edges.iter().any(|edge| {
                (edge.from == source_index && edge.to == target_index)
                    || (edge.from == target_index && edge.to == source_index)
            }) {
                continue;
            }
            graph.edges.push(GraphEdge { from: source_index, to: target_index });
            graph.nodes[source_index].degree += 1;
            graph.nodes[target_index].degree += 1;
        }
    }
    graph
}

/// Deterministic force layout. Positions are computed once per node/edge/size
/// change by the caller, never inside a paint callback.
pub fn layout(graph: &mut NoteGraph, width: f64, height: f64) {
    let count = graph.nodes.len();
    if count == 0 {
        return;
    }
    let width = width.max(120.0);
    let height = height.max(120.0);
    let center_x = width / 2.0;
    let center_y = height / 2.0;

    for (index, node) in graph.nodes.iter_mut().enumerate() {
        let angle = index as f64 / count as f64 * std::f64::consts::TAU;
        let radius = (width.min(height) * 0.32) * (0.55 + 0.45 * ((index * 37) % 10) as f64 / 10.0);
        node.x = center_x + angle.cos() * radius;
        node.y = center_y + angle.sin() * radius;
        node.vx = 0.0;
        node.vy = 0.0;
    }

    let iterations = 120.min(60 + count as usize);
    for _ in 0..iterations {
        for i in 0..count {
            let (xi, yi) = (graph.nodes[i].x, graph.nodes[i].y);
            let mut force_x = 0.0;
            let mut force_y = 0.0;
            for j in 0..count {
                if i == j {
                    continue;
                }
                let dx = xi - graph.nodes[j].x;
                let dy = yi - graph.nodes[j].y;
                let distance = (dx * dx + dy * dy).sqrt().max(1.0);
                let strength = 2200.0 / (distance * distance);
                force_x += dx / distance * strength;
                force_y += dy / distance * strength;
            }
            // Centre gravity keeps disconnected notes visible.
            force_x += (center_x - xi) * 0.002;
            force_y += (center_y - yi) * 0.002;
            graph.nodes[i].vx = (graph.nodes[i].vx + force_x) * 0.85;
            graph.nodes[i].vy = (graph.nodes[i].vy + force_y) * 0.85;
        }
        for edge in &graph.edges {
            let (a, b) = (edge.from.min(edge.to), edge.from.max(edge.to));
            if a == b {
                continue;
            }
            let dx = graph.nodes[b].x - graph.nodes[a].x;
            let dy = graph.nodes[b].y - graph.nodes[a].y;
            let distance = (dx * dx + dy * dy).sqrt().max(1.0);
            let desired = (width.min(height) * 0.22).max(60.0);
            let strength = (distance - desired) * 0.0025;
            let fx = dx / distance * strength;
            let fy = dy / distance * strength;
            graph.nodes[a].vx += fx;
            graph.nodes[a].vy += fy;
            graph.nodes[b].vx -= fx;
            graph.nodes[b].vy -= fy;
        }
        let margin = 26.0;
        for node in &mut graph.nodes {
            node.x = (node.x + node.vx).clamp(margin, width - margin);
            node.y = (node.y + node.vy).clamp(margin, height - margin);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::{CanvasItem, ParagraphData};

    fn note(title: &str, text: &str) -> CanvasDocument {
        let mut document = CanvasDocument {
            title: title.into(),
            ..Default::default()
        };
        document.items.push(CanvasItem {
            id: crate::models::new_id(),
            x: 0.0,
            y: 0.0,
            width: 600.0,
            height: 40.0,
            kind: crate::models::ItemKind::paragraph(ParagraphData::new(text)),
            anchor: None,
            group_id: None,
            locked: None,
            layer: None,
        });
        document
    }

    #[test]
    fn extracts_wiki_links() {
        assert_eq!(wiki_links("See [[Alpha]] and [[Beta|b]] and [[Gamma#Part]]").len(), 3);
        assert_eq!(wiki_links("[[Gamma#Part]]")[0], "Gamma");
    }

    #[test]
    fn links_notes_by_title() {
        let documents = vec![note("Alpha", "Links to [[Beta]]"), note("Beta", "Nothing")];
        let graph = build(&documents);
        assert_eq!(graph.nodes.len(), 2);
        assert_eq!(graph.edges.len(), 1);
        assert_eq!(graph.nodes[0].degree, 1);
    }

    #[test]
    fn layout_stays_inside_bounds() {
        let documents = vec![note("Alpha", "[[Beta]]"), note("Beta", "[[Alpha]]")];
        let mut graph = build(&documents);
        layout(&mut graph, 500.0, 400.0);
        for node in &graph.nodes {
            assert!(node.x >= 0.0 && node.x <= 500.0);
            assert!(node.y >= 0.0 && node.y <= 400.0);
        }
    }
}

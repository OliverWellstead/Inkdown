//! A native layout for the Mermaid flowchart subset used by Inkdown notes.
//!
//! The macOS edition renders Mermaid through JavaScript. The Linux edition has
//! no web runtime, so it parses `graph`/`flowchart` declarations and lays the
//! boxes and arrows out itself. Unsupported diagram kinds return `None`, which
//! lets the page show the source instead of pretending to render it.

use std::collections::HashMap;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Direction {
    TopDown,
    BottomUp,
    LeftRight,
    RightLeft,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NodeShape {
    Rectangle,
    Rounded,
    Stadium,
    Diamond,
}

#[derive(Clone, Debug, PartialEq)]
pub struct FlowNode {
    pub id: String,
    pub label: String,
    pub shape: NodeShape,
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

#[derive(Clone, Debug, PartialEq)]
pub struct FlowEdge {
    pub from: String,
    pub to: String,
    pub label: String,
    pub dotted: bool,
    pub thick: bool,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Flowchart {
    pub direction: Direction,
    pub nodes: Vec<FlowNode>,
    pub edges: Vec<FlowEdge>,
    pub width: f64,
    pub height: f64,
}

impl Flowchart {
    pub fn node(&self, id: &str) -> Option<&FlowNode> {
        self.nodes.iter().find(|node| node.id == id)
    }
}

const PADDING: f64 = 24.0;
const GAP: f64 = 46.0;

/// Parse and lay out a Mermaid `graph`/`flowchart` block. Direction defaults
/// to top-down. The first line may also be just `graph`.
pub fn layout(source: &str) -> Option<Flowchart> {
    let mut direction = Direction::TopDown;
    let mut seen_header = false;
    let mut nodes: Vec<FlowNode> = Vec::new();
    let mut edges: Vec<FlowEdge> = Vec::new();
    let mut index: HashMap<String, usize> = HashMap::new();

    for raw in source.lines() {
        let line = raw.trim();
        if line.is_empty() || line.starts_with("%%") {
            continue;
        }
        let lower = line.to_ascii_lowercase();
        if lower.starts_with("graph ") || lower == "graph" || lower.starts_with("flowchart") {
            seen_header = true;
            direction = if lower.contains(" lr") {
                Direction::LeftRight
            } else if lower.contains(" rl") {
                Direction::RightLeft
            } else if lower.contains(" bt") {
                Direction::BottomUp
            } else {
                Direction::TopDown
            };
            continue;
        }
        if !seen_header {
            return None;
        }
        if lower.starts_with("subgraph")
            || lower.starts_with("end")
            || lower.starts_with("classdef")
            || lower.starts_with("class ")
            || lower.starts_with("style ")
            || lower.starts_with("linkstyle")
            || lower.starts_with("click ")
        {
            continue;
        }
        parse_line(line, &mut nodes, &mut index, &mut edges)?;
    }
    if !seen_header || nodes.is_empty() {
        return None;
    }

    layout_nodes(&mut nodes, &edges, direction);
    let width = nodes
        .iter()
        .map(|node| node.x + node.width)
        .fold(0.0_f64, f64::max)
        + PADDING;
    let height = nodes
        .iter()
        .map(|node| node.y + node.height)
        .fold(0.0_f64, f64::max)
        + PADDING;
    Some(Flowchart {
        direction,
        nodes,
        edges,
        width,
        height,
    })
}

fn parse_line(
    line: &str,
    nodes: &mut Vec<FlowNode>,
    index: &mut HashMap<String, usize>,
    edges: &mut Vec<FlowEdge>,
) -> Option<()> {
    let mut segments: Vec<&str> = Vec::new();
    let mut connectors: Vec<(bool, bool, String)> = Vec::new();
    let mut start = 0usize;
    let mut i = 0usize;
    let bytes = line.as_bytes();
    let mut depth = 0i32;
    while i < bytes.len() {
        match bytes[i] {
            b'[' | b'(' | b'{' => depth += 1,
            b']' | b')' | b'}' => depth = (depth - 1).max(0),
            _ => {}
        }
        if depth == 0 {
            if let Some((length, dotted, thick)) = connector_at(&line[i..]) {
                segments.push(line[start..i].trim());
                let mut label = String::new();
                let mut next = i + length;
                let rest = line[next..].trim_start();
                if rest.starts_with('|') {
                    if let Some(end) = rest[1..].find('|') {
                        label = rest[1..1 + end].trim().to_string();
                        next = line.len() - rest.len() + 1 + end + 1;
                    }
                }
                connectors.push((dotted, thick, label));
                i = next;
                start = next;
                continue;
            }
        }
        // Advance a whole character: `line` may contain non-ASCII labels and
        // slicing at a byte offset inside one would panic.
        i += line[i..].chars().next().map(char::len_utf8).unwrap_or(1);
    }
    segments.push(line[start..].trim());
    if segments.is_empty() {
        return Some(());
    }

    let mut previous: Option<String> = None;
    for (position, segment) in segments.iter().enumerate() {
        if segment.is_empty() {
            continue;
        }
        let id = add_node(segment, nodes, index)?;
        if let Some(previous) = previous.take() {
            let (dotted, thick, label) = connectors
                .get(position.saturating_sub(1))
                .cloned()
                .unwrap_or((false, false, String::new()));
            edges.push(FlowEdge {
                from: previous,
                to: id.clone(),
                label,
                dotted,
                thick,
            });
        }
        previous = Some(id);
    }
    if let Some(previous) = previous {
        let _ = previous;
    }
    Some(())
}

/// Returns connector length and style for the start of `source`.
fn connector_at(source: &str) -> Option<(usize, bool, bool)> {
    for (pattern, dotted, thick) in [
        ("-.->", true, false),
        ("<-->", false, false),
        ("-->", false, false),
        ("==>", false, true),
        ("---", false, false),
        ("--", false, false),
        ("==", false, true),
        ("-.-", true, false),
    ] {
        if source.starts_with(pattern) {
            return Some((pattern.len(), dotted, thick));
        }
    }
    None
}

fn add_node(
    segment: &str,
    nodes: &mut Vec<FlowNode>,
    index: &mut HashMap<String, usize>,
) -> Option<String> {
    let segment = segment.trim().trim_end_matches(';');
    if segment.is_empty() {
        return None;
    }
    let (id, label, shape) = split_node(segment);
    if id.is_empty() {
        return None;
    }
    if let Some(existing) = index.get(&id).copied() {
        if label.is_some() {
            nodes[existing].label = label.unwrap_or_else(|| nodes[existing].label.clone());
            nodes[existing].shape = shape;
        }
        return Some(id);
    }
    let label = label.unwrap_or_else(|| id.clone());
    let shape = if label.is_empty() {
        NodeShape::Rectangle
    } else {
        shape
    };
    let width = (label.chars().count() as f64 * 8.0 + 30.0).clamp(76.0, 240.0);
    let height = if shape == NodeShape::Diamond {
        54.0
    } else {
        40.0
    };
    index.insert(id.clone(), nodes.len());
    nodes.push(FlowNode {
        id: id.clone(),
        label,
        shape,
        x: 0.0,
        y: 0.0,
        width,
        height,
    });
    Some(id)
}

fn split_node(segment: &str) -> (String, Option<String>, NodeShape) {
    let open = segment.find(['[', '(', '{']);
    let Some(open) = open else {
        return (segment.trim().to_string(), None, NodeShape::Rectangle);
    };
    let id = segment[..open].trim().to_string();
    let rest = &segment[open..];
    let (open_len, close, shape) = if rest.starts_with("([") {
        (2, "])", NodeShape::Stadium)
    } else if rest.starts_with("((") {
        (2, "))", NodeShape::Stadium)
    } else if rest.starts_with("{{") {
        (2, "}}", NodeShape::Diamond)
    } else if rest.starts_with("[/") || rest.starts_with("[\\") {
        (
            2,
            if rest.starts_with("[/") { "/]" } else { "\\]" },
            NodeShape::Rectangle,
        )
    } else if rest.starts_with('[') {
        (1, "]", NodeShape::Rectangle)
    } else if rest.starts_with('(') {
        (1, ")", NodeShape::Rounded)
    } else if rest.starts_with('{') {
        (1, "}", NodeShape::Diamond)
    } else {
        (1, "]", NodeShape::Rectangle)
    };
    let inner = rest[open_len..].trim_end();
    let inner = inner
        .strip_suffix(close)
        .or_else(|| inner.strip_suffix(']'))
        .or_else(|| inner.strip_suffix(')'))
        .or_else(|| inner.strip_suffix('}'))
        .unwrap_or(inner)
        .trim();
    let label = inner
        .trim_matches('"')
        .replace("<br>", " ")
        .replace("<br/>", " ")
        .trim()
        .to_string();
    (id, Some(label), shape)
}

fn layout_nodes(nodes: &mut [FlowNode], edges: &[FlowEdge], direction: Direction) {
    let count = nodes.len();
    let index: HashMap<&str, usize> = nodes
        .iter()
        .enumerate()
        .map(|(position, node)| (node.id.as_str(), position))
        .collect();
    let mut indegree = vec![0usize; count];
    let mut outgoing: Vec<Vec<usize>> = vec![Vec::new(); count];
    for edge in edges {
        let (Some(&from), Some(&to)) = (index.get(edge.from.as_str()), index.get(edge.to.as_str()))
        else {
            continue;
        };
        if from == to {
            continue;
        }
        outgoing[from].push(to);
        indegree[to] += 1;
    }
    let mut ranks = vec![0usize; count];
    let mut queue: Vec<usize> = (0..count)
        .filter(|position| indegree[*position] == 0)
        .collect();
    let mut processed = vec![false; count];
    while let Some(position) = queue.pop() {
        if processed[position] {
            continue;
        }
        processed[position] = true;
        for &next in &outgoing[position] {
            ranks[next] = ranks[next].max(ranks[position] + 1);
            indegree[next] -= 1;
            if indegree[next] == 0 {
                queue.push(next);
            }
        }
    }
    // Nodes inside a cycle never reach indegree zero; keep them on the first
    // rank rather than inventing an arbitrarily deep staircase.
    let mut layers: Vec<Vec<usize>> = Vec::new();
    for position in 0..count {
        let rank = if processed[position] {
            ranks[position]
        } else {
            0
        };
        if layers.len() <= rank {
            layers.resize(rank + 1, Vec::new());
        }
        layers[rank].push(position);
    }
    let lateral = matches!(direction, Direction::LeftRight | Direction::RightLeft);
    let layer_sizes: Vec<(f64, f64)> = layers
        .iter()
        .map(|layer| {
            layer
                .iter()
                .fold((0.0_f64, 0.0_f64), |(width, height), position| {
                    (
                        width + nodes[*position].width,
                        height.max(nodes[*position].height),
                    )
                })
        })
        .collect();
    let widest_layer = layer_sizes
        .iter()
        .map(|size| size.0)
        .fold(0.0_f64, f64::max)
        .max(1.0);

    if lateral {
        let column_heights: Vec<f64> = layers
            .iter()
            .map(|layer| {
                layer
                    .iter()
                    .map(|position| nodes[*position].height)
                    .sum::<f64>()
                    + (layer.len().saturating_sub(1)) as f64 * 28.0
            })
            .collect();
        let tallest = column_heights.iter().copied().fold(0.0_f64, f64::max);
        let mut x = PADDING;
        for (rank, layer) in layers.iter().enumerate() {
            let mut y = PADDING + (tallest - column_heights[rank]).max(0.0) / 2.0;
            for position in layer {
                nodes[*position].x = x;
                nodes[*position].y = y;
                y += nodes[*position].height + 28.0;
            }
            x += layer
                .iter()
                .map(|position| nodes[*position].width)
                .fold(0.0_f64, f64::max)
                + 72.0;
        }
        if matches!(direction, Direction::RightLeft) {
            let right = nodes
                .iter()
                .map(|node| node.x + node.width)
                .fold(0.0_f64, f64::max);
            for node in nodes.iter_mut() {
                node.x = right - node.x - node.width;
            }
        }
    } else {
        let mut y = PADDING;
        for (rank, layer) in layers.iter().enumerate() {
            let row_width: f64 = layer
                .iter()
                .map(|position| nodes[*position].width)
                .sum::<f64>()
                + (layer.len().saturating_sub(1)) as f64 * GAP;
            let mut x = PADDING + (widest_layer - row_width).max(0.0) / 2.0;
            for position in layer {
                nodes[*position].x = x;
                nodes[*position].y = y;
                x += nodes[*position].width + GAP;
            }
            y += layer_sizes[rank].1 + 66.0;
        }
        if matches!(direction, Direction::BottomUp) {
            let bottom = nodes
                .iter()
                .map(|node| node.y + node.height)
                .fold(0.0_f64, f64::max);
            for node in nodes.iter_mut() {
                node.y = bottom - node.y - node.height;
            }
        }
    }
}

/// The anchor on a node where an edge leaves or arrives, depending on the
/// diagram direction.
pub fn edge_points(diagram: &Flowchart, edge: &FlowEdge) -> Option<((f64, f64), (f64, f64))> {
    let from = diagram.node(&edge.from)?;
    let to = diagram.node(&edge.to)?;
    let points = match diagram.direction {
        Direction::TopDown => (
            (from.x + from.width / 2.0, from.y + from.height),
            (to.x + to.width / 2.0, to.y),
        ),
        Direction::BottomUp => (
            (from.x + from.width / 2.0, from.y),
            (to.x + to.width / 2.0, to.y + to.height),
        ),
        Direction::LeftRight => (
            (from.x + from.width, from.y + from.height / 2.0),
            (to.x, to.y + to.height / 2.0),
        ),
        Direction::RightLeft => (
            (from.x, from.y + from.height / 2.0),
            (to.x + to.width, to.y + to.height / 2.0),
        ),
    };
    Some(points)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_labels_shapes_and_edges() {
        let source =
            "flowchart TD\n  A[Start] --> B{Ready?}\n  B -->|yes| C([Done])\n  B -.-> D(Rework)\n";
        let diagram = layout(source).unwrap();
        assert_eq!(diagram.nodes.len(), 4);
        assert_eq!(diagram.node("A").unwrap().label, "Start");
        assert_eq!(diagram.node("B").unwrap().shape, NodeShape::Diamond);
        assert_eq!(diagram.node("C").unwrap().shape, NodeShape::Stadium);
        assert_eq!(diagram.edges.len(), 3);
        assert_eq!(diagram.edges[1].label, "yes");
        assert!(diagram.edges[2].dotted);
    }

    #[test]
    fn ranks_top_down() {
        let source = "graph TD\nA --> B --> C\nA --> C";
        let diagram = layout(source).unwrap();
        assert!(diagram.node("A").unwrap().y < diagram.node("B").unwrap().y);
        assert!(diagram.node("B").unwrap().y < diagram.node("C").unwrap().y);
    }

    #[test]
    fn ranks_left_right() {
        let source = "graph LR\nA --> B";
        let diagram = layout(source).unwrap();
        assert!(diagram.node("A").unwrap().x < diagram.node("B").unwrap().x);
    }

    #[test]
    fn cycles_do_not_run_away() {
        let source = "graph TD\nA --> B\nB --> A";
        let diagram = layout(source).unwrap();
        assert!(diagram.width.is_finite() && diagram.height.is_finite());
        assert!(diagram.nodes.len() == 2);
    }

    #[test]
    fn non_ascii_labels_parse() {
        let diagram = layout("graph TD\n  A[Café ☕] --> B[Grüße]").unwrap();
        assert_eq!(diagram.node("A").unwrap().label, "Café ☕");
        assert_eq!(diagram.node("B").unwrap().label, "Grüße");
    }

    #[test]
    fn unsupported_diagrams_are_rejected() {
        assert!(layout("sequenceDiagram\nA->>B: Hello").is_none());
    }

    #[test]
    fn nodes_do_not_overlap_within_a_rank() {
        let source = "graph TD\nA[One] --> B[Left]\nA --> C[Right]";
        let diagram = layout(source).unwrap();
        let b = diagram.node("B").unwrap();
        let c = diagram.node("C").unwrap();
        assert!(b.x < c.x);
        assert!(b.x + b.width <= c.x);
    }
}

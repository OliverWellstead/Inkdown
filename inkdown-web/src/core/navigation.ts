// Ported from InkdownCore/NoteGraph.swift and NoteGraphLayout.swift.
// Wiki links become edges; a deterministic force layout positions the SVG.

import { wikiLinks } from "./markdown";
import { documentMarkdown, documentTags, type CanvasDocument } from "./types";

export interface GraphNode {
  id: string;
  title: string;
  folder: string;
  tags: string[];
  favorite: boolean;
}

export interface GraphEdge {
  id: string;
  source: string;
  target: string;
}

export interface NoteGraph {
  nodes: GraphNode[];
  edges: GraphEdge[];
}

export interface PositionedNode extends GraphNode {
  x: number;
  y: number;
  vx: number;
  vy: number;
}

export function buildNoteGraph(
  documents: CanvasDocument[],
  folderFor: (id: string) => string = () => "",
): NoteGraph {
  const nodes: GraphNode[] = documents.map((document) => ({
    id: document.id,
    title: document.title,
    folder: folderFor(document.id),
    tags: documentTags(document),
    favorite: document.isFavorite === true,
  }));

  const byTitle = new Map<string, string[]>();
  const byFolderAndTitle = new Map<string, string[]>();
  for (const document of documents) {
    const title = document.title.trim().toLowerCase();
    if (!title) continue;
    byTitle.set(title, [...(byTitle.get(title) ?? []), document.id]);
    const folder = folderFor(document.id).replace(/^\/|\/$/g, "").toLowerCase();
    if (folder) {
      const key = `${folder}/${title}`;
      byFolderAndTitle.set(key, [...(byFolderAndTitle.get(key) ?? []), document.id]);
    }
  }

  const edges: GraphEdge[] = [];
  const seen = new Set<string>();
  for (const document of documents) {
    const body = documentMarkdown(document);
    for (const rawTarget of wikiLinks(body)) {
      const target = rawTarget.split("#")[0].trim().toLowerCase();
      if (!target) continue;
      const candidates = byFolderAndTitle.get(target) ?? byTitle.get(target) ?? [];
      for (const targetId of candidates) {
        if (targetId === document.id) continue;
        const id = `${document.id}-${targetId}-${target}`;
        if (seen.has(id)) continue;
        seen.add(id);
        edges.push({ id, source: document.id, target: targetId });
      }
    }
  }

  return { nodes, edges };
}

/** Deterministic force-directed layout, cached by the caller per note set. */
export function layoutNoteGraph(
  graph: NoteGraph,
  width: number,
  height: number,
  iterations = 140,
): PositionedNode[] {
  const nodes: PositionedNode[] = graph.nodes.map((node, index) => {
    const angle = (index / Math.max(1, graph.nodes.length)) * Math.PI * 2;
    const radius = Math.min(width, height) * 0.32;
    return {
      ...node,
      x: width / 2 + Math.cos(angle) * radius,
      y: height / 2 + Math.sin(angle) * radius * 0.82,
      vx: 0,
      vy: 0,
    };
  });
  if (nodes.length <= 1) return nodes;

  const byId = new Map(nodes.map((node) => [node.id, node]));
  const connectionCount = new Map<string, number>();
  for (const edge of graph.edges) {
    connectionCount.set(edge.source, (connectionCount.get(edge.source) ?? 0) + 1);
    connectionCount.set(edge.target, (connectionCount.get(edge.target) ?? 0) + 1);
  }

  const area = width * height;
  const ideal = Math.sqrt(area / Math.max(1, nodes.length)) * 0.7;
  const maxNodes = 260;
  const active = nodes.slice(0, maxNodes);

  for (let iteration = 0; iteration < iterations; iteration += 1) {
    const cooling = 1 - iteration / iterations;
    // Repulsion.
    for (let first = 0; first < active.length; first += 1) {
      for (let second = first + 1; second < active.length; second += 1) {
        const a = active[first];
        const b = active[second];
        let dx = a.x - b.x;
        let dy = a.y - b.y;
        let distance = Math.hypot(dx, dy);
        if (distance < 0.01) {
          dx = (first - second) * 0.1 + 0.1;
          dy = 0.1;
          distance = Math.hypot(dx, dy);
        }
        const force = ((ideal * ideal) / (distance * distance)) * 1.4;
        const fx = (dx / distance) * force;
        const fy = (dy / distance) * force;
        a.vx += fx;
        a.vy += fy;
        b.vx -= fx;
        b.vy -= fy;
      }
    }
    // Attraction along links.
    for (const edge of graph.edges) {
      const a = byId.get(edge.source);
      const b = byId.get(edge.target);
      if (!a || !b) continue;
      const dx = b.x - a.x;
      const dy = b.y - a.y;
      const distance = Math.max(0.01, Math.hypot(dx, dy));
      const force = (distance / ideal) * 0.05;
      const fx = (dx / distance) * force;
      const fy = (dy / distance) * force;
      a.vx += fx;
      a.vy += fy;
      b.vx -= fx;
      b.vy -= fy;
    }
    // Gravity and integration.
    for (const node of active) {
      const pull = 0.012 + (connectionCount.get(node.id) ?? 0) * 0.002;
      node.vx += (width / 2 - node.x) * pull;
      node.vy += (height / 2 - node.y) * pull;
      const limit = 18 * cooling;
      node.vx = Math.max(-limit, Math.min(limit, node.vx));
      node.vy = Math.max(-limit, Math.min(limit, node.vy));
      node.x = Math.max(34, Math.min(width - 34, node.x + node.vx));
      node.y = Math.max(34, Math.min(height - 34, node.y + node.vy));
      node.vx *= 0.55;
      node.vy *= 0.55;
    }
  }

  return nodes;
}

const GROUP_PALETTE = [
  "#2F6B4F", "#3D6B8C", "#A3543F", "#7D5A6B",
  "#8A7A32", "#2C7A7B", "#6B5CA5", "#9A5B32",
];

export function nodeColor(node: GraphNode): string {
  const group = node.tags[0];
  if (!group) return node.favorite ? "#C08A3E" : "#8C8578";
  let hash = 0;
  for (let index = 0; index < group.length; index += 1) {
    hash = (hash * 31 + group.charCodeAt(index)) >>> 0;
  }
  return GROUP_PALETTE[hash % GROUP_PALETTE.length];
}

// Ported from InkdownCore/DocumentExport.swift, adapted for the web edition.
// Exports are script-free and offline: charts and graphs stay as inline SVG,
// images stay inline as data URLs, and math is preserved as TeX source.

import { chartSVG } from "./chart";
import { drawingSVG } from "./render";
import { graphSVG } from "./graph";
import { escapeHTML } from "./inline";
import { headings, plainText } from "./markdown";
import { renderMarkdownHTML } from "./render";
import { sanitizeHTML } from "./sanitize";
import {
  type CanvasDocument,
  type CanvasItem,
  documentMarkdown,
  documentTags,
  encodeDocument,
  figureItems,
  markdownExport,
} from "./types";
import type { NoteRecord } from "../store";

export type ExportFormat = "md" | "html" | "inkdown" | "txt";

export const EXPORT_FORMATS: { id: ExportFormat; label: string; extension: string }[] = [
  { id: "md", label: "Markdown (.md)", extension: "md" },
  { id: "html", label: "Standalone HTML (.html)", extension: "html" },
  { id: "inkdown", label: "Inkdown document (.inkdown)", extension: "inkdown" },
  { id: "txt", label: "Plain text (.txt)", extension: "txt" },
];

export function exportNote(note: NoteRecord, format: ExportFormat): { content: string; mime: string; extension: string } {
  switch (format) {
    case "html":
      return {
        content: noteHTML(note),
        mime: "text/html;charset=utf-8",
        extension: "html",
      };
    case "inkdown":
      return {
        content: noteInkdown(note),
        mime: "application/json;charset=utf-8",
        extension: "inkdown",
      };
    case "txt":
      return {
        content: noteText(note),
        mime: "text/plain;charset=utf-8",
        extension: "txt",
      };
    case "md":
    default:
      return {
        content: noteMarkdown(note),
        mime: "text/markdown;charset=utf-8",
        extension: "md",
      };
  }
}

export function noteMarkdown(note: NoteRecord): string {
  return markdownExport(note.document);
}

export function noteText(note: NoteRecord): string {
  const pieces: string[] = [note.document.title];
  const body = documentMarkdown(note.document).trim();
  if (body) pieces.push(plainText(body));
  for (const item of figureItems(note.document)) {
    pieces.push(figureText(item, note));
  }
  return `${pieces.filter(Boolean).join("\n\n")}\n`;
}

export function noteInkdown(note: NoteRecord): string {
  const document = JSON.parse(encodeDocument(note.document)) as Record<string, unknown>;
  if (Object.keys(note.assets).length) document.assets = note.assets;
  return JSON.stringify(document, null, 2);
}

export function noteHTML(note: NoteRecord): string {
  const document = note.document;
  const body = documentMarkdown(document);
  const prose = renderMarkdownHTML(body, {
    math: "literal",
    assetUrl: (name) => note.assets[name],
  });
  const figures = figureItems(document)
    .map((item) => figureHTML(item, note))
    .join("");
  const tags = documentTags(document)
    .map((tag) => `<span class="tag">#${escapeHTML(tag)}</span>`)
    .join(" ");
  const toc = tableOfContents(body);
  const updated = new Date(document.updatedAt).toLocaleString();
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data: blob:; media-src data: blob:; font-src data:; object-src 'none'; script-src 'none'; base-uri 'none'; form-action 'none'">
<meta name="generator" content="Inkdown Web">
<title>${escapeHTML(document.title)}</title>
<style>
:root { color-scheme: light dark; --paper: #fbfaf7; --ink: #26241f; --muted: #7a746a; --line: #ded9cf; --accent: #2f6b4f; --accent-ink: #9b5a2c; --soft: #f1ede4; }
@media (prefers-color-scheme: dark) { :root { --paper: #141512; --ink: #ece8df; --muted: #a29a8c; --line: #35342f; --accent: #7dce9f; --accent-ink: #e0a578; --soft: #1f211d; } }
* { box-sizing: border-box; }
body { margin: 0 auto; max-width: 820px; padding: 54px 40px 96px; background: var(--paper); color: var(--ink); font: 17px/1.68 "Iowan Old Style", "Palatino Linotype", Palatino, Georgia, serif; }
header.note-head { border-bottom: 1px solid var(--line); margin-bottom: 34px; padding-bottom: 16px; }
header.note-head h1 { font-size: 34px; line-height: 1.15; letter-spacing: -0.02em; margin: 0 0 8px; }
.meta { color: var(--muted); font-size: 13px; }
.tag { display: inline-block; font: 12px ui-monospace, SFMono-Regular, Menlo, monospace; color: var(--accent-ink); background: var(--soft); border-radius: 10px; padding: 2px 8px; margin-right: 4px; }
h1, h2, h3, h4, h5, h6 { line-height: 1.25; margin: 1.6em 0 0.55em; }
h1 { font-size: 32px; } h2 { font-size: 25px; } h3 { font-size: 20px; } h4 { font-size: 17px; }
p { margin: 0.8em 0; }
a { color: var(--accent-ink); text-underline-offset: 2px; }
blockquote { margin: 1em 0; padding: 4px 0 4px 18px; border-left: 3px solid var(--line); color: var(--muted); }
ul, ol { padding-left: 1.6em; }
li { margin: 0.25em 0; }
code { font: 0.88em ui-monospace, SFMono-Regular, Menlo, monospace; background: var(--soft); padding: 1px 4px; border-radius: 3px; }
pre { overflow-x: auto; background: var(--soft); border: 1px solid var(--line); border-radius: 8px; padding: 14px; font-size: 14px; }
pre code { background: none; padding: 0; }
.code-head { display: none; }
.table-wrap { overflow-x: auto; }
table { border-collapse: collapse; width: 100%; margin: 1em 0; font-size: 15px; }
th, td { border: 1px solid var(--line); padding: 7px 10px; text-align: left; vertical-align: top; }
th { background: var(--soft); }
hr { border: 0; border-top: 1px solid var(--line); margin: 2em 0; }
.callout { display: flex; gap: 12px; margin: 1.2em 0; padding: 13px 16px; border-left: 3px solid var(--accent); background: color-mix(in srgb, var(--accent) 8%, var(--paper)); border-radius: 0 8px 8px 0; }
.callout-icon { display: none; }
.callout-title { font-weight: 700; margin-bottom: 4px; }
.callout-text p:first-child { margin-top: 0; } .callout-text p:last-child { margin-bottom: 0; }
details.callout { display: block; }
details.callout summary { cursor: default; font-weight: 700; }
.properties { font-size: 14px; }
.properties th { width: 22%; }
.text-box { border-left: 3px solid var(--accent); background: color-mix(in srgb, var(--accent) 6%, var(--paper)); padding: 10px 14px; margin: 1.3em 0; white-space: pre-wrap; }
.markdown-image, .canvas-card { margin: 1.5em 0; }
.markdown-image img, .image-card img { display: block; max-width: 100%; height: auto; border: 1px solid var(--line); border-radius: 8px; background: #fff; }
figcaption { color: var(--muted); font-size: 13px; margin-top: 6px; }
.canvas-card { border: 1px solid var(--line); border-radius: 12px; padding: 16px; background: color-mix(in srgb, var(--ink) 2%, var(--paper)); }
.card-head { display: flex; justify-content: space-between; gap: 16px; align-items: flex-start; }
.card-title { font-size: 17px; margin: 0 0 2px; }
.card-meta { color: var(--muted); font-size: 12.5px; }
.card-action { display: none; }
.chart-svg, .graph-svg { width: 100%; height: auto; display: block; margin-top: 8px; }
.axis-label { fill: var(--muted); font: 11px ui-monospace, SFMono-Regular, Menlo, monospace; }
.axis-title { fill: var(--muted); font: 11px ui-monospace, SFMono-Regular, Menlo, monospace; letter-spacing: 0.04em; }
.grid-line { stroke: var(--line); stroke-width: 0.8; opacity: 0.65; }
.axis-line { stroke: var(--line); stroke-width: 1; }
.chart-empty, .graph-error { fill: var(--muted); font: 13px ui-monospace, monospace; }
.legend-label, .pie-label, .graph-point-label, .chart-annotation { fill: var(--ink); font: 11px ui-monospace, SFMono-Regular, Menlo, monospace; }
.pie-label { fill: #fff; font-weight: 700; }
.graph-grid { stroke: var(--line); stroke-width: 0.8; opacity: 0.55; }
.graph-axis { stroke: var(--muted); stroke-width: 1.1; opacity: 0.8; }
.graph-frame { stroke: var(--line); stroke-width: 1; }
.graph-summary { color: var(--muted); font-size: 12.5px; margin-top: 6px; }
.graph-errors, .mermaid-error { color: #a3543f; font-size: 12.5px; margin-top: 6px; }
.graph-parameters { display: flex; flex-wrap: wrap; gap: 12px 22px; margin-top: 10px; }
.graph-parameter { display: flex; align-items: center; gap: 8px; font: 12px ui-monospace, monospace; color: var(--muted); }
.graph-parameter input { accent-color: var(--parameter-color, var(--accent)); width: 120px; }
.ink-svg { width: 100%; height: auto; max-height: 220px; display: block; background: transparent; }
.toc { border: 1px solid var(--line); border-radius: 10px; padding: 14px 18px; margin: 1.4em 0 2em; font-size: 14px; }
.toc strong { display: block; margin-bottom: 6px; }
.toc a { display: block; margin: 3px 0; text-decoration: none; }
.toc .level-2 { margin-left: 14px; } .toc .level-3 { margin-left: 28px; } .toc .level-4, .toc .level-5, .toc .level-6 { margin-left: 42px; }
.math-inline, .math-display { font: 0.92em ui-monospace, SFMono-Regular, Menlo, monospace; color: var(--muted); }
.math-display { text-align: center; margin: 1.2em 0; overflow-x: auto; }
.footnote { font-size: 13px; color: var(--muted); border-top: 1px solid var(--line); padding-top: 6px; margin-top: 1em; }
.mermaid-block pre { white-space: pre-wrap; }
.footer-note { margin-top: 48px; padding-top: 14px; border-top: 1px solid var(--line); color: var(--muted); font-size: 12px; }
@media print { body { max-width: none; padding: 0; } .toc { break-after: page; } a { color: inherit; text-decoration: none; } }
</style>
</head>
<body>
<header class="note-head">
<h1>${escapeHTML(document.title)}</h1>
<div class="meta">Inkdown Web · updated ${escapeHTML(updated)} · ${documentTags(document).length ? `${documentTags(document).length} tags` : "no tags"}</div>
<div>${tags}</div>
</header>
<main>
${toc}
${prose}
${figures}
</main>
<footer class="footer-note">Exported from Inkdown Web. This file is standalone: no scripts, remote fonts, or network requests. Math is preserved as TeX source.</footer>
</body>
</html>`;
}

function tableOfContents(markdown: string): string {
  const entries = headings(markdown);
  if (entries.length < 3) return "";
  const links = entries
    .map(
      (entry) =>
        `<a class="level-${entry.level}" href="#${escapeHTML(entry.id)}">${escapeHTML(entry.title)}</a>`,
    )
    .join("");
  return `<nav class="toc"><strong>Contents</strong>${links}</nav>`;
}

function figureHTML(item: CanvasItem, note: NoteRecord): string {
  switch (item.kind.type) {
    case "chart": {
      const chart = item.kind.data;
      return `<figure class="canvas-card chart-card">
        <div class="card-head"><div><h2 class="card-title">${escapeHTML(chart.title || "Untitled chart")}</h2>
        <div class="card-meta">${escapeHTML(chart.kind)}</div></div></div>
        ${chartSVG(chart)}
      </figure>`;
    }
    case "graph": {
      const graph = item.kind.data;
      return `<figure class="canvas-card graph-card">
        <div class="card-head"><div><h2 class="card-title">${escapeHTML(graph.title || "Function graph")}</h2>
        <div class="card-meta">${graph.functions.filter((fn) => fn.isVisible).map((fn) => `${escapeHTML(fn.label)}(x) = ${escapeHTML(fn.expression)}`).join(" · ")}</div></div></div>
        ${graphSVG(graph, item.id)}
      </figure>`;
    }
    case "image": {
      const url = note.assets[item.kind.data.fileName];
      if (!url) return `<p class="meta">Image “${escapeHTML(item.kind.data.fileName)}” was not embedded in this export.</p>`;
      return `<figure class="canvas-card image-card"><img src="${escapeHTML(url)}" alt="${escapeHTML(item.kind.data.altText)}"><figcaption>${escapeHTML(item.kind.data.altText || item.kind.data.fileName)}</figcaption></figure>`;
    }
    case "textBox":
      return `<aside class="canvas-card text-box">${escapeHTML(item.kind.data.text).replace(/\n/g, "<br>")}</aside>`;
    case "drawing":
      return `<figure class="canvas-card ink-card">${drawingSVG(item.kind.data)}<figcaption>Ink drawing</figcaption></figure>`;
    case "paragraph":
      return "";
  }
}

function figureText(item: CanvasItem, _note: NoteRecord): string {
  switch (item.kind.type) {
    case "chart":
      return `Chart — ${item.kind.data.title || "Untitled chart"} (${item.kind.data.kind})`;
    case "graph": {
      const expressions = item.kind.data.functions
        .filter((fn) => fn.isVisible)
        .map((fn) => `${fn.label}(x) = ${fn.expression}`);
      return `Graph — ${item.kind.data.title || "Function graph"}${expressions.length ? ` (${expressions.join("; ")})` : ""}`;
    }
    case "image":
      return `Image — ${item.kind.data.altText || item.kind.data.fileName}`;
    case "textBox":
      return item.kind.data.text;
    case "drawing":
      return `Ink — ${item.kind.data.tool}`;
    case "paragraph":
      return "";
  }
}

export function safeFilename(title: string, extension: string): string {
  const base = title
    .trim()
    .replace(/[\\/:*?"<>|]+/g, "-")
    .replace(/\s+/g, " ")
    .slice(0, 80)
    .trim()
    .replace(/^-+|-+$/g, "");
  return `${base || "Untitled"}.${extension}`;
}

export function downloadFile(filename: string, content: string, mime: string): void {
  const blob = new Blob([content], { type: mime });
  const url = URL.createObjectURL(blob);
  const anchor = document.createElement("a");
  anchor.href = url;
  anchor.download = filename;
  anchor.rel = "noopener";
  document.body.append(anchor);
  anchor.click();
  anchor.remove();
  setTimeout(() => URL.revokeObjectURL(url), 4000);
}

export function sanitizeImportedHTML(html: string): string {
  return sanitizeHTML(html);
}

export function exportWordCount(document: CanvasDocument): number {
  return plainText(documentMarkdown(document)).split(/\s+/).filter(Boolean).length;
}

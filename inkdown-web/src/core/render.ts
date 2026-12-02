// Block renderer matching the macOS Markdown preview. Math and Mermaid are
// hydrated after insertion so the initial HTML stays cheap and inert.

import { chartSVG } from "./chart";
import { graphParameterMarkup, graphSVG, sampleGraph } from "./graph";
import { escapeHTML, renderInline, safeUrl } from "./inline";
import { type Block, parseMarkdown, plainInline, slug } from "./markdown";
import { sanitizeHTML } from "./sanitize";
import {
  type CanvasDocument,
  type CanvasItem,
  type ChartData,
  type DrawingData,
  type GraphData,
  documentMarkdown,
  figureItems,
} from "./types";

export interface RenderOptions {
  assetUrl?: (name: string) => string | undefined;
  math?: "placeholder" | "literal";
}

export function renderMarkdownHTML(source: string, options: RenderOptions = {}): string {
  return renderBlocks(parseMarkdown(source), options, new Map(), { value: 0 });
}

function renderBlocks(
  blocks: Block[],
  options: RenderOptions,
  seen: Map<string, number>,
  taskCounter: { value: number },
): string {
  return blocks.map((block) => renderBlock(block, options, seen, taskCounter)).join("\n");
}

function renderBlock(
  block: Block,
  options: RenderOptions,
  seen: Map<string, number>,
  taskCounter: { value: number },
): string {
  switch (block.type) {
    case "frontmatter": {
      const rows = Object.keys(block.values)
        .sort()
        .map(
          (key) =>
            `<tr><th scope="row">${escapeHTML(key)}</th><td>${renderInline(block.values[key], options)}</td></tr>`,
        )
        .join("");
      return `<table class="properties"><tbody>${rows}</tbody></table>`;
    }
    case "heading": {
      const title = plainInline(block.text);
      const base = slug(title);
      const count = seen.get(base) ?? 0;
      seen.set(base, count + 1);
      const id = count === 0 ? base : `${base}-${count}`;
      const level = Math.min(6, Math.max(1, block.level));
      return `<h${level} id="${escapeHTML(id)}">${renderInline(block.text, options)}</h${level}>`;
    }
    case "paragraph":
      return `<p>${renderInline(block.text, options)}</p>`;
    case "quote":
      return `<blockquote>${renderInline(block.text, options)}</blockquote>`;
    case "bulletList":
    case "orderedList": {
      const ordered = block.type === "orderedList";
      const items = block.items
        .map((item) => {
          const indent = Math.max(0, item.level) * 1.35;
          if (item.checked !== undefined) {
            const index = taskCounter.value;
            taskCounter.value += 1;
            return `<li class="task-item" style="margin-left:${indent}em" data-task-index="${index}">
              <button class="task-checkbox${item.checked ? " is-checked" : ""}" type="button" data-task-index="${index}" aria-checked="${item.checked}" role="checkbox" aria-label="Toggle task">${item.checked ? "✓" : ""}</button>
              <span class="task-text">${renderInline(item.text, options)}</span>
            </li>`;
          }
          const number = ordered ? `<span class="list-number" aria-hidden="true">${countItem(block.items, item)}</span>` : "";
          return `<li class="list-item" style="margin-left:${indent}em">${number}${renderInline(item.text, options)}</li>`;
        })
        .join("");
      return `<${ordered ? "ol" : "ul"} class="markdown-list${ordered ? " is-ordered" : ""}" style="list-style:${ordered ? "none" : "disc"}">${items}</${ordered ? "ol" : "ul"}>`;
    }
    case "code": {
      const language = block.language ? escapeHTML(block.language) : "text";
      return `<div class="code-block">
        <div class="code-head"><span class="code-language">${language}</span><button type="button" class="code-copy" data-copy-code>Copy</button></div>
        <pre><code${block.language ? ` class="language-${escapeHTML(block.language)}"` : ""}>${escapeHTML(block.content)}</code></pre>
      </div>`;
    }
    case "rule":
      return "<hr>";
    case "math": {
      if (options.math === "literal") {
        return `<div class="math-display math-literal">${escapeHTML(`\\[${block.latex}\\]`)}</div>`;
      }
      return `<div class="math-display" data-latex="${escapeHTML(block.latex)}">${escapeHTML(`\\[${block.latex}\\]`)}</div>`;
    }
    case "table": {
      const header = block.headers
        .map((cell, index) => `<th style="text-align:${block.alignments[index] ?? "left"}">${renderInline(cell, options)}</th>`)
        .join("");
      const rows = block.rows
        .map(
          (row) =>
            `<tr>${row
              .map(
                (cell, index) =>
                  `<td style="text-align:${block.alignments[index] ?? "left"}">${renderInline(cell, options)}</td>`,
              )
              .join("")}</tr>`,
        )
        .join("");
      return `<div class="table-wrap"><table><thead><tr>${header}</tr></thead><tbody>${rows}</tbody></table></div>`;
    }
    case "image": {
      const source = imageSource(block.source, options);
      if (!source) return `<span class="missing-image">${escapeHTML(block.alt || "Image not available")}</span>`;
      return `<figure class="markdown-image"><img src="${escapeHTML(source)}" alt="${escapeHTML(block.alt)}" loading="lazy"><figcaption>${escapeHTML(block.alt)}</figcaption></figure>`;
    }
    case "html":
      return `<div class="raw-html">${sanitizeHTML(block.html)}</div>`;
    case "mermaid": {
      return `<div class="mermaid-block" data-mermaid="${escapeHTML(block.source)}"><pre class="mermaid-source">${escapeHTML(block.source)}</pre></div>`;
    }
    case "embed": {
      const embed = block.embed;
      const name = embed.target.split("/").pop() ?? embed.target;
      const url = options.assetUrl?.(name);
      if (embed.kind === "image" && url) {
        return `<figure class="markdown-image"><img src="${escapeHTML(url)}" alt="${escapeHTML(embed.displayTitle)}" loading="lazy"><figcaption>${escapeHTML(embed.displayTitle)}</figcaption></figure>`;
      }
      if (embed.kind === "audio" && url) {
        return `<div class="media-embed"><audio controls src="${escapeHTML(url)}"></audio><div class="media-title">${escapeHTML(embed.displayTitle)}</div></div>`;
      }
      if (embed.kind === "video" && url) {
        return `<div class="media-embed"><video controls src="${escapeHTML(url)}"></video><div class="media-title">${escapeHTML(embed.displayTitle)}</div></div>`;
      }
      if (embed.kind === "note" || !url) {
        return `<a class="wikilink embed-link" href="#note/${encodeURIComponent(embed.target)}" data-wikilink="${escapeHTML(embed.target)}">▧ ${escapeHTML(embed.displayTitle)}</a>`;
      }
      return `<div class="file-embed"><span class="file-icon">▧</span><span>${escapeHTML(embed.displayTitle)}</span><span class="file-meta">${escapeHTML(embed.kind.toUpperCase())}</span></div>`;
    }
    case "callout": {
      const kind = block.kind.toLowerCase();
      const icons: Record<string, string> = {
        note: "✎", info: "ⓘ", tip: "✦", success: "✓", warning: "⚠", danger: "⌁",
        quote: "❝", example: "▸", question: "?", todo: "☐",
      };
      const title = block.title || kind.charAt(0).toUpperCase() + kind.slice(1);
      const icon = icons[kind] ?? "◆";
      // Nested content shares the task counter so a checkbox inside a callout
      // keeps a unique index instead of colliding with the note's first task.
      const bodyHTML = renderBlocks(parseMarkdown(block.text), options, new Map(), taskCounter);
      const body = `<div class="callout-icon" aria-hidden="true">${icon}</div>
        <div class="callout-body"><div class="callout-title">${renderInline(title, options)}</div>
        <div class="callout-text">${bodyHTML}</div></div>`;
      if (block.collapsed !== undefined) {
        return `<details class="callout callout-${kind}" data-callout="${kind}"${block.collapsed === false ? " open" : ""}><summary>${icon} ${escapeHTML(title)}</summary><div class="callout-text">${bodyHTML}</div></details>`;
      }
      return `<div class="callout callout-${kind}" data-callout="${kind}">${body}</div>`;
    }
    case "footnote":
      return `<div class="footnote" id="fn-${escapeHTML(block.id)}"><span class="footnote-id">${escapeHTML(block.id)}</span>${renderInline(block.text, options)}</div>`;
  }
}

function countItem(items: { text: string }[], target: { text: string }): number {
  // A stable number for ordered rows; the renderer keeps the source order.
  return items.indexOf(target) + 1;
}

function imageSource(raw: string, options: RenderOptions): string | null {
  const cleaned = raw.trim();
  const name = cleaned.replace(/^images\//, "").split(" ")[0];
  const asset = options.assetUrl?.(name);
  if (asset) return asset;
  return safeUrl(cleaned);
}

// MARK: - Document preview

export function renderDocumentHTML(document: CanvasDocument, options: RenderOptions = {}): string {
  const prose = renderMarkdownHTML(documentMarkdown(document), options);
  const figures = figureItems(document).map((item) => renderFigure(item, options));
  if (!prose && !figures.length) {
    return `<div class="empty-note"><p>This note is empty.</p><p class="muted">Start typing in Write or Split mode.</p></div>`;
  }
  return `<div class="note-prose">${prose}</div>${figures.length ? `<div class="note-figures">${figures.join("")}</div>` : ""}`;
}

export function renderFigure(item: CanvasItem, options: RenderOptions = {}): string {
  switch (item.kind.type) {
    case "chart":
      return chartCard(item.id, item.kind.data);
    case "graph":
      return graphCard(item.id, item.kind.data);
    case "image": {
      const url = options.assetUrl?.(item.kind.data.fileName);
      return `<figure class="canvas-card image-card" data-item-id="${escapeHTML(item.id)}">
        ${url ? `<img src="${escapeHTML(url)}" alt="${escapeHTML(item.kind.data.altText)}" loading="lazy">` : `<div class="missing-image">Image “${escapeHTML(item.kind.data.fileName)}” is not available in this note.</div>`}
        <figcaption>${escapeHTML(item.kind.data.altText || item.kind.data.fileName)}</figcaption>
      </figure>`;
    }
    case "textBox":
      return `<aside class="canvas-card text-box" data-item-id="${escapeHTML(item.id)}">
        <div class="text-box-label">Text box</div>
        <div class="text-box-content" style="font-size:${Math.max(11, item.kind.data.fontSize)}px">${escapeHTML(item.kind.data.text).replace(/\n/g, "<br>")}</div>
      </aside>`;
    case "drawing":
      return `<figure class="canvas-card ink-card" data-item-id="${escapeHTML(item.id)}">
        <div class="ink-canvas">${drawingSVG(item.kind.data)}</div>
        <figcaption>Ink · ${escapeHTML(toolName(item.kind.data.tool))}</figcaption>
      </figure>`;
    case "paragraph":
      return "";
  }
}

function chartCard(itemId: string, chart: ChartData): string {
  return `<section class="canvas-card chart-card" data-item-id="${escapeHTML(itemId)}" data-chart-id="${escapeHTML(itemId)}">
    <header class="card-head">
      <div><h3 class="card-title">${escapeHTML(chart.title || "Untitled chart")}</h3>
      <div class="card-meta">${escapeHTML(kindName(chart.kind))} · ${chart.series.length} series</div></div>
      <button type="button" class="card-action" data-edit-item="${escapeHTML(itemId)}">Edit</button>
    </header>
    ${chartSVG(chart)}
  </section>`;
}

function graphCard(itemId: string, graph: GraphData): string {
  const sample = sampleGraph(graph);
  const roots = sample.keyPoints.filter((point) => point.kind === "root").length;
  const intersections = sample.keyPoints.filter((point) => point.kind === "intersection").length;
  const summary: string[] = [];
  if (roots) summary.push(`${roots} root${roots === 1 ? "" : "s"}`);
  if (intersections) summary.push(`${intersections} intersection${intersections === 1 ? "" : "s"}`);
  return `<section class="canvas-card graph-card" data-item-id="${escapeHTML(itemId)}" data-graph-id="${escapeHTML(itemId)}">
    <header class="card-head">
      <div><h3 class="card-title">${escapeHTML(graph.title || "Function graph")}</h3>
      <div class="card-meta">${escapeHTML(graph.functions.filter((fn) => fn.isVisible).map((fn) => `${fn.label}(x) = ${fn.expression}`).join(" · ") || "No visible functions")}</div></div>
      <button type="button" class="card-action" data-edit-item="${escapeHTML(itemId)}">Edit</button>
    </header>
    ${graphSVG(graph, itemId)}
    ${graphParameterMarkup(graph, itemId)}
    ${summary.length ? `<div class="graph-summary">${summary.join(" · ")}</div>` : ""}
    ${sample.errors.length ? `<div class="graph-errors">${sample.errors.slice(0, 3).map((error) => `<div>${escapeHTML(error)}</div>`).join("")}</div>` : ""}
  </section>`;
}

export function drawingSVG(drawing: DrawingData): string {
  const bounds = drawingBounds(drawing);
  const parts: string[] = [
    `<svg viewBox="${bounds.x} ${bounds.y} ${bounds.width} ${bounds.height}" class="ink-svg" role="img" aria-label="Ink ${escapeHTML(toolName(drawing.tool))}">`,
  ];
  const stroke = escapeHTML(drawing.colorHex);
  const opacity = drawing.tool === "highlighter" ? 0.42 : 1;
  const width = Math.max(0.5, drawing.lineWidth);
  if (drawing.tool === "pen" || drawing.tool === "highlighter") {
    if (drawing.points.length > 1) {
      const path = drawing.points
        .map((point, index) => `${index === 0 ? "M" : "L"}${point.x},${point.y}`)
        .join("");
      parts.push(
        `<path d="${path}" fill="none" stroke="${stroke}" stroke-width="${width}" stroke-linecap="round" stroke-linejoin="round" opacity="${opacity}"/>`,
      );
    } else if (drawing.points.length === 1) {
      parts.push(
        `<circle cx="${drawing.points[0].x}" cy="${drawing.points[0].y}" r="${width / 2}" fill="${stroke}" opacity="${opacity}"/>`,
      );
    }
  } else if (drawing.tool === "line" || drawing.tool === "arrow") {
    const marker = drawing.tool === "arrow"
      ? ` marker-end="url(#arrow-${escapeHTML(drawing.tool)})"`
      : "";
    if (drawing.tool === "arrow") {
      parts.push(
        `<defs><marker id="arrow-${escapeHTML(drawing.tool)}" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="${stroke}"/></marker></defs>`,
      );
    }
    parts.push(
      `<line x1="${drawing.start.x}" y1="${drawing.start.y}" x2="${drawing.end.x}" y2="${drawing.end.y}" stroke="${stroke}" stroke-width="${width}" stroke-linecap="round"${marker}/>`,
    );
  } else if (drawing.tool === "rectangle") {
    const x = Math.min(drawing.start.x, drawing.end.x);
    const y = Math.min(drawing.start.y, drawing.end.y);
    const w = Math.abs(drawing.end.x - drawing.start.x);
    const h = Math.abs(drawing.end.y - drawing.start.y);
    parts.push(
      `<rect x="${x}" y="${y}" width="${w}" height="${h}" fill="${drawing.filled ? stroke : "none"}" stroke="${stroke}" stroke-width="${width}"/>`,
    );
  } else if (drawing.tool === "ellipse") {
    const cx = (drawing.start.x + drawing.end.x) / 2;
    const cy = (drawing.start.y + drawing.end.y) / 2;
    const rx = Math.abs(drawing.end.x - drawing.start.x) / 2;
    const ry = Math.abs(drawing.end.y - drawing.start.y) / 2;
    parts.push(
      `<ellipse cx="${cx}" cy="${cy}" rx="${rx}" ry="${ry}" fill="${drawing.filled ? stroke : "none"}" stroke="${stroke}" stroke-width="${width}"/>`,
    );
  } else if (drawing.tool === "diamond") {
    const cx = (drawing.start.x + drawing.end.x) / 2;
    const cy = (drawing.start.y + drawing.end.y) / 2;
    const hw = Math.abs(drawing.end.x - drawing.start.x) / 2;
    const hh = Math.abs(drawing.end.y - drawing.start.y) / 2;
    const points = `${cx},${cy - hh} ${cx + hw},${cy} ${cx},${cy + hh} ${cx - hw},${cy}`;
    parts.push(
      `<polygon points="${points}" fill="${drawing.filled ? stroke : "none"}" stroke="${stroke}" stroke-width="${width}"/>`,
    );
  }
  parts.push("</svg>");
  return parts.join("");
}

function drawingBounds(drawing: DrawingData): { x: number; y: number; width: number; height: number } {
  const xs: number[] = [drawing.start.x, drawing.end.x];
  const ys: number[] = [drawing.start.y, drawing.end.y];
  for (const point of drawing.points) {
    xs.push(point.x);
    ys.push(point.y);
  }
  const padding = Math.max(4, drawing.lineWidth + 4);
  const minX = Math.min(...xs) - padding;
  const minY = Math.min(...ys) - padding;
  const maxX = Math.max(...xs) + padding;
  const maxY = Math.max(...ys) + padding;
  return {
    x: minX,
    y: minY,
    width: Math.max(8, maxX - minX),
    height: Math.max(8, maxY - minY),
  };
}

function toolName(tool: DrawingData["tool"]): string {
  return {
    pen: "Pen", highlighter: "Highlighter", line: "Line", arrow: "Arrow",
    rectangle: "Rectangle", ellipse: "Ellipse", diamond: "Diamond",
  }[tool];
}

function kindName(kind: ChartData["kind"]): string {
  return {
    line: "Line chart", smoothLine: "Smooth line chart", stepLine: "Step line chart",
    area: "Area chart", stackedArea: "Stacked area chart", bar: "Bar chart",
    stackedBar: "Stacked bar chart", horizontalBar: "Horizontal bar chart",
    scatter: "Scatter plot", pie: "Pie chart", donut: "Donut chart",
    histogram: "Histogram", boxPlot: "Box plot", dotPlot: "Dot plot",
  }[kind];
}

// MARK: - Hydration

let mermaidInitialized = false;
let mermaidCounter = 0;

export async function hydratePreview(container: HTMLElement): Promise<void> {
  const mathNodes = Array.from(container.querySelectorAll<HTMLElement>("[data-latex]"));
  if (mathNodes.length) {
    const katex = (await import("katex")).default;
    for (const node of mathNodes) {
      const latex = node.dataset.latex ?? "";
      try {
        katex.render(latex, node, {
          displayMode: node.classList.contains("math-display"),
          throwOnError: false,
          strict: "ignore",
          trust: false,
          output: "htmlAndMathml",
        });
        node.classList.add("katex-rendered");
      } catch {
        node.classList.add("katex-failed");
      }
    }
  }

  const mermaidNodes = Array.from(container.querySelectorAll<HTMLElement>("[data-mermaid]"));
  if (mermaidNodes.length) {
    try {
      const mermaid = (await import("mermaid")).default;
      if (!mermaidInitialized) {
        mermaid.initialize({
          startOnLoad: false,
          securityLevel: "strict",
          theme: document.documentElement.dataset.theme === "dark" ? "dark" : "default",
          fontFamily: "inherit",
        });
        mermaidInitialized = true;
      }
      for (const node of mermaidNodes) {
        const source = node.dataset.mermaid ?? "";
        try {
          mermaidCounter += 1;
          const { svg } = await mermaid.render(`inkdown-mermaid-${mermaidCounter}`, source);
          node.innerHTML = svg;
          node.classList.add("mermaid-rendered");
        } catch (error) {
          node.innerHTML = `<div class="mermaid-error">Mermaid could not render this diagram.</div><pre>${escapeHTML(source)}</pre>`;
          void error;
        }
      }
    } catch {
      // Mermaid failed to load; the source stays visible as a code block.
    }
  }
}

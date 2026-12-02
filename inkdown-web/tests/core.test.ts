import { beforeEach, describe, expect, it, vi } from "vitest";
import { decodeEntities, parseMarkdown, extractTags, wikiLinks, togglingTask, headings, plainInline, removingComments } from "../src/core/markdown";
import { renderInline, safeUrl } from "../src/core/inline";
import { sanitizeHTML } from "../src/core/sanitize";
import { renderMarkdownHTML, renderDocumentHTML } from "../src/core/render";
import { evaluateExpression, expressionError } from "../src/core/math";
import { chartSVG, prepareChart } from "../src/core/chart";
import { sampleGraph, graphSVG, implicitSegments } from "../src/core/graph";
import { diffLines, diffSummary } from "../src/core/textdiff";
import { blankDocument, decodeDocument, documentMarkdown, documentTags, encodeDocument, newId, normalizeChart, setDocumentMarkdown, starterChart, starterGraph, suggestedTitle } from "../src/core/types";
import { InkdownStore, chartItem } from "../src/store";
import { noteHTML, noteInkdown, noteMarkdown, noteText } from "../src/core/export";

function isWellFormed(text: string): boolean {
  for (let index = 0; index < text.length; index += 1) {
    const code = text.charCodeAt(index);
    if (code >= 0xd800 && code <= 0xdbff) {
      const next = text.charCodeAt(index + 1);
      if (!(next >= 0xdc00 && next <= 0xdfff)) return false;
      index += 1;
    } else if (code >= 0xdc00 && code <= 0xdfff) {
      return false;
    }
  }
  return true;
}

describe("Markdown parser", () => {
  it("keeps meaningful trailing hashes in headings", () => {
    const blocks = parseMarkdown("### C#\n\n## Use F#\n\n## Title ##");
    const headingsOnly = blocks.filter((block) => block.type === "heading");
    expect(headingsOnly.map((block) => (block.type === "heading" ? block.text : ""))).toEqual([
      "C#",
      "Use F#",
      "Title",
    ]);
  });

  it("parses frontmatter without lowercasing keys", () => {
    const blocks = parseMarkdown("---\nTitle: Semester 2\ntags: [study, physics]\n---\n\n# Lecture");
    const frontmatter = blocks[0];
    expect(frontmatter?.type).toBe("frontmatter");
    if (frontmatter?.type === "frontmatter") {
      expect(frontmatter.values.Title).toBe("Semester 2");
      expect(frontmatter.values.tags).toBe("study, physics");
    }
  });

  it("removes paired Obsidian comments but keeps an unmatched marker", () => {
    expect(removingComments("before %% hidden %% after")).toBe("before  after");
    expect(removingComments("a lone %% marker")).toBe("a lone %% marker");
  });

  it("parses lists, tasks, tables, callouts, math, and Mermaid", () => {
    const source = [
      "- one",
      "- [x] done",
      "- [ ] open",
      "",
      "| A | B |",
      "| :- | -: |",
      "| 1 | 2 |",
      "",
      "> [!warning] Careful",
      "> Body",
      "",
      "$$",
      "x^2",
      "$$",
      "",
      "```mermaid",
      "flowchart LR",
      "  A --> B",
      "```",
    ].join("\n");
    const blocks = parseMarkdown(source);
    expect(blocks.some((block) => block.type === "bulletList")).toBe(true);
    const table = blocks.find((block) => block.type === "table");
    expect(table && table.type === "table" ? table.rows : []).toEqual([["1", "2"]]);
    const callout = blocks.find((block) => block.type === "callout");
    expect(callout && callout.type === "callout" ? [callout.kind, callout.title] : []).toEqual(["warning", "Careful"]);
    expect(blocks.some((block) => block.type === "math" && block.latex === "x^2")).toBe(true);
    expect(blocks.some((block) => block.type === "mermaid")).toBe(true);
  });

  it("expands reference links outside code", () => {
    const blocks = parseMarkdown('[a][id] and `[id]`\n\n[id]: https://example.com "T"');
    const paragraph = blocks.find((block) => block.type === "paragraph");
    const text = paragraph && paragraph.type === "paragraph" ? paragraph.text : "";
    expect(text).toContain('[a](https://example.com "T")');
    expect(text).toContain("`[id]`");
  });

  it("toggles bullet and numbered tasks", () => {
    expect(togglingTask("- [ ] one\n1. [x] two", 0)).toBe("- [x] one\n1. [x] two");
    expect(togglingTask("- [ ] one\n1. [x] two", 1)).toBe("- [ ] one\n1. [ ] two");
  });

  it("extracts tags and wiki links without anchors", () => {
    const tags = extractTags("#real [[Note#Details]] [x](#anchor) C# #fff");
    expect([...tags]).toEqual(["real"]);
    expect(wikiLinks("[[Note#Heading|Alias]] and ![[image.png]]")).toEqual(["Note#Heading"]);
  });

  it("builds heading ids and plain text", () => {
    expect(headings("## Hello World\n\n## Hello World")).toEqual([
      { id: "hello-world", level: 2, title: "Hello World" },
      { id: "hello-world-1", level: 2, title: "Hello World" },
    ]);
    expect(plainInline("**bold** $x^2$ `code` [link](https://x)")).toBe("bold x^2 code link");
  });
});

describe("Inline renderer and sanitiser", () => {
  it("renders emphasis, code, math, wiki links, and tags", () => {
    const html = renderInline("**bold** *italic* `code` $x^2$ [[Note|Alias]] #tag");
    expect(html).toContain("<strong>bold</strong>");
    expect(html).toContain("<em>italic</em>");
    expect(html).toContain("<code>code</code>");
    expect(html).toContain('data-latex="x^2"');
    expect(html).toContain('data-wikilink="Note"');
    expect(html).toContain('data-tag="tag"');
  });

  it("drops dangerous link destinations", () => {
    expect(safeUrl("javascript:alert(1)")).toBeNull();
    expect(safeUrl("data:text/html;base64,AAA")).toBeNull();
    expect(renderInline("[click](javascript:alert(1))")).toBe("click");
    expect(renderInline("[site](https://example.com)")).toContain('href="https://example.com"');
  });

  it("strips scripts, event handlers, and unsafe frames", () => {
    const clean = sanitizeHTML('<script>alert(1)</script><p onclick="alert(2)">Hi</p><iframe src="https://x"></iframe>');
    expect(clean).toBe("<p>Hi</p>");
  });

  it("renders raw HTML blocks through the sanitiser", () => {
    const html = renderMarkdownHTML('<div><b>Safe</b><img src="x" onerror="alert(1)"></div>');
    expect(html).toContain("<b>Safe</b>");
    expect(html).not.toContain("onerror");
  });
});

describe("Mathematics", () => {
  it("evaluates precedence and implicit multiplication", () => {
    expect(evaluateExpression("2 + 3 * 4")).toBe(14);
    expect(evaluateExpression("a x^2", 3, { a: 2 })).toBe(18);
    expect(evaluateExpression("2e")).toBeCloseTo(2 * Math.E);
    expect(evaluateExpression("5!")).toBe(120);
  });

  it("supports conditionals and functions", () => {
    expect(evaluateExpression("x < 0 ? -x : x", -3)).toBe(3);
    expect(evaluateExpression("sin(pi / 2)")).toBeCloseTo(1);
    expect(evaluateExpression("root(3, 27)")).toBeCloseTo(3);
  });

  it("reports invalid expressions", () => {
    expect(expressionError("foo(")).toBeTruthy();
    expect(expressionError("x^2")).toBeNull();
  });
});

describe("Charts", () => {
  it("prepares labels and series", () => {
    const chart = normalizeChart({ labels: ["A", "B"], series: [{ id: newId(), name: "S", values: [1], colorHex: "#000000" }] });
    const prepared = prepareChart(chart);
    expect(prepared.count).toBe(2);
    expect(prepared.series[0].values).toEqual([1, 0]);
  });

  it("renders every chart type without NaN", () => {
    const kinds = ["line", "smoothLine", "stepLine", "area", "stackedArea", "bar", "stackedBar", "horizontalBar", "scatter", "pie", "donut", "histogram", "boxPlot", "dotPlot"] as const;
    for (const kind of kinds) {
      const chart = starterChart(kind);
      const svg = chartSVG(chart);
      expect(svg).toContain("<svg");
      expect(svg).not.toContain("NaN");
      expect(svg).not.toContain("undefined");
    }
  });

  it("shows an empty state for a chart with no values", () => {
    const chart = { ...starterChart("line"), labels: [], series: [] };
    expect(chartSVG(chart)).toContain("Add values");
  });

  it("draws a single-slice donut as a full ring", () => {
    const chart = starterChart("donut");
    chart.labels = ["Only"];
    chart.series = [{ id: "s1", name: "Only", values: [4], colorHex: "#2F6B4F" }];
    const path = /<path d="([^"]+)"/.exec(chartSVG(chart))?.[1] ?? "";
    expect(path.match(/M/g) ?? []).toHaveLength(2);
    expect(path.match(/A/g) ?? []).toHaveLength(4);
  });

  it("keeps emoji intact when truncating long labels", () => {
    const chart = starterChart("line");
    chart.labels = ["\u{1F600}".repeat(13)];
    chart.series = [{ id: "s1", name: "Only", values: [2], colorHex: "#2F6B4F" }];
    expect(isWellFormed(chartSVG(chart))).toBe(true);
  });
});

describe("Function graphs", () => {
  it("finds roots and intersections", () => {
    const graph = starterGraph();
    graph.functions = [
      { id: newId(), label: "f", expression: "x^2 - 4", colorHex: "#2F6B4F", isVisible: true, showsDerivative: false },
      { id: newId(), label: "g", expression: "2 x", colorHex: "#3D6B8C", isVisible: true, showsDerivative: false },
    ];
    graph.viewport = { xMin: -5, xMax: 5, yMin: -6, yMax: 8 };
    const sample = sampleGraph(graph);
    expect(sample.errors).toEqual([]);
    const roots = sample.keyPoints.filter((point) => point.kind === "root").map((point) => point.point.x);
    expect(roots.some((x) => Math.abs(x - 2) < 1e-6)).toBe(true);
    expect(roots.some((x) => Math.abs(x + 2) < 1e-6)).toBe(true);
    const intersections = sample.keyPoints.filter((point) => point.kind === "intersection").map((point) => point.point.x);
    expect(intersections.some((x) => Math.abs(x - (1 + Math.sqrt(5))) < 1e-6)).toBe(true);
    expect(intersections.some((x) => Math.abs(x - (1 - Math.sqrt(5))) < 1e-6)).toBe(true);
    expect(sample.curves.length).toBeGreaterThan(0);
    expect(graphSVG(graph, "test")).toContain("<svg");
  });

  it("traces implicit equations", () => {
    const segments = implicitSegments("x^2 + y^2 = 4", { xMin: -3, xMax: 3, yMin: -3, yMax: 3 });
    expect(segments.length).toBeGreaterThan(10);
    for (const point of segments.flat()) {
      expect(Math.abs(point.x * point.x + point.y * point.y - 4)).toBeLessThan(0.15);
    }
  });

  it("reports broken functions", () => {
    const graph = starterGraph();
    graph.functions = [{ id: newId(), label: "f", expression: "nope(", colorHex: "#000", isVisible: true, showsDerivative: false }];
    const sample = sampleGraph(graph);
    expect(sample.errors.length).toBe(1);
    expect(graphSVG(graph)).toContain("graph-error");
  });
});

describe("Documents and export", () => {
  it("reads the first meaningful line as the title", () => {
    const document = blankDocument();
    setDocumentMarkdown(document, "\n\n## Meeting notes\n\nBody.");
    expect(suggestedTitle(document)).toBe("Meeting notes");
    expect(documentMarkdown(document)).toContain("## Meeting notes");
  });

  it("round-trips the macOS .inkdown JSON shape", () => {
    const document = blankDocument("Codec");
    setDocumentMarkdown(document, "# Codec\n\nBody.");
    const chart = starterChart("pie");
    chart.title = "Share";
    const chartBlock = chartItem(chart);
    document.items.push(chartBlock);

    const raw = JSON.parse(encodeDocument(document)) as { items: Array<Record<string, unknown>>; title: string };
    expect(raw.title).toBe("Codec");
    const paragraphKind = raw.items[0].kind as { paragraph: { _0: { markdown: string } } };
    const chartKind = raw.items[1].kind as { chart: { _0: { kind: string; title: string } } };
    expect(paragraphKind.paragraph._0.markdown).toBe("# Codec\n\nBody.");
    expect(chartKind.chart._0.kind).toBe("pie");
    expect(chartKind.chart._0.title).toBe("Share");

    const decoded = decodeDocument(raw);
    expect(decoded?.title).toBe("Codec");
    expect(decoded?.items).toHaveLength(2);
    expect(decoded?.items[1].kind.type).toBe("chart");
    if (decoded?.items[1].kind.type === "chart") {
      expect(decoded.items[1].kind.data.title).toBe("Share");
    }
  });

  it("accepts both wrapped and flat Mac kind payloads", () => {
    const wrapped = decodeDocument({ id: "A", title: "Wrapped", items: [{ id: "i", kind: { paragraph: { _0: { markdown: "Wrapped" } } } }] });
    const flat = decodeDocument({ id: "B", title: "Flat", items: [{ id: "i", kind: { paragraph: { markdown: "Flat" } } }] });
    expect(wrapped?.items[0].kind.type === "paragraph" && wrapped.items[0].kind.data.markdown).toBe("Wrapped");
    expect(flat?.items[0].kind.type === "paragraph" && flat.items[0].kind.data.markdown).toBe("Flat");
  });

  it("collects tags from prose", () => {
    const document = blankDocument();
    setDocumentMarkdown(document, "# Topic\n\nTagged #study and #math.");
    expect(documentTags(document)).toEqual(["math", "study"]);
  });

  it("exports script-free standalone HTML with charts inline", () => {
    const document = blankDocument("Export test");
    setDocumentMarkdown(document, "# Title\n\n**Bold** and <script>alert(1)</script>");
    document.items.push({
      id: newId(),
      x: 0,
      y: 0,
      width: 600,
      height: 300,
      kind: { type: "chart", data: starterChart("bar") },
    });
    const note = { document, assets: {}, folder: "", versions: [], autoTitle: false };
    const html = noteHTML(note);
    expect(html).toContain("<!doctype html>");
    expect(html).toContain('script-src \'none\'');
    expect(html).not.toMatch(/<script/i);
    expect(html).toContain("<strong>Bold</strong>");
    expect(html).toContain("&lt;script&gt;");
    expect(html).toContain("<svg");
    expect(noteMarkdown(note)).toContain("> Chart");
    expect(noteText(note)).toContain("Chart —");
    expect(noteInkdown(note)).toContain('"paragraph"');
  });
});

describe("Diff and library", () => {
  it("diffs lines", () => {
    const lines = diffLines("a\nb", "a\nc");
    expect(diffSummary(lines)).toEqual({ added: 1, removed: 1 });
  });

  class MemoryStorage {
    private map = new Map<string, string>();
    getItem(key: string) { return this.map.get(key) ?? null; }
    setItem(key: string, value: string) { this.map.set(key, value); }
    removeItem(key: string) { this.map.delete(key); }
    clear() { this.map.clear(); }
    key(index: number) { return [...this.map.keys()][index] ?? null; }
    get length() { return this.map.size; }
  }

  beforeEach(() => {
    vi.stubGlobal("localStorage", new MemoryStorage());
  });

  it("seeds a welcome note and creates searchable notes", () => {
    const store = new InkdownStore();
    expect(store.activeNotes().length).toBe(1);
    const note = store.createNote();
    store.updateBody(note.document.id, "# Library\n\nAlpha #research");
    const updated = store.get(note.document.id);
    expect(updated?.document.title).toBe("Library");
    expect(documentTags(updated!.document)).toContain("research");
    expect(store.search("alpha").length).toBe(1);
  });

  it("trashes, restores, and deletes notes", () => {
    const store = new InkdownStore();
    const note = store.createNote({ title: "Disposable" });
    store.trash(note.document.id);
    expect(store.get(note.document.id)?.trashedAt).toBeTruthy();
    store.restore(note.document.id);
    expect(store.get(note.document.id)?.trashedAt).toBeUndefined();
    store.deleteForever(note.document.id);
    expect(store.get(note.document.id)).toBeUndefined();
  });

  it("keeps version history and restores snapshots", () => {
    const store = new InkdownStore();
    const note = store.createNote();
    store.updateBody(note.document.id, "# First");
    store.saveVersion(note.document.id, "First draft");
    const version = store.get(note.document.id)!.versions[0];
    expect(version.label).toBe("First draft");
    store.updateBody(note.document.id, "# Second");
    store.restoreVersion(note.document.id, version.id);
    expect(documentMarkdown(store.get(note.document.id)!.document)).toBe("# First");
    expect(store.get(note.document.id)!.versions.length).toBeGreaterThan(1);
  });

  it("moves notes between folders and searches backlinks", () => {
    const store = new InkdownStore();
    const folder = store.createFolder("Study / Physics");
    expect(folder).toBe("Study/Physics");
    const target = store.createNote({ title: "Target" });
    store.moveToFolder(target.document.id, folder!);
    const source = store.createNote();
    store.updateBody(source.document.id, "See [[Target]] for details.");
    expect(store.backlinks(target.document.id).map((note) => note.document.id)).toContain(source.document.id);
    expect(store.noteByWikiTarget("Target")?.document.id).toBe(target.document.id);
  });

  it("round-trips .inkdown documents and assets", () => {
    const store = new InkdownStore();
    const note = store.createNote({ title: "Round trip" });
    store.updateBody(note.document.id, "# Round trip\n\nBody.");
    store.addAsset(note.document.id, "photo.png", "data:image/png;base64,AAAA");
    const encoded = noteInkdown(store.get(note.document.id)!);
    const second = new InkdownStore();
    const imported = second.importInkdown(encoded, "round-trip.inkdown");
    expect(imported?.document.title).toBe("Round trip");
    expect(imported?.assets["photo.png"]).toBe("data:image/png;base64,AAAA");
  });

  it("toggles the task that was actually clicked", () => {
    const fenced = "```\n- [ ] example\n```\n\n- [ ] first\n\n- [ ] second";
    const updated = togglingTask(fenced, 0)!;
    expect(updated).toContain("- [ ] example");
    expect(updated).toContain("- [x] first");
    expect(updated).toContain("- [ ] second");

    const callout = "- [ ] top\n\n> [!note]\n> - [ ] inside\n\n- [ ] after";
    const html = renderMarkdownHTML(callout);
    const indexes = [...new Set([...html.matchAll(/data-task-index="(\d+)"/g)].map((match) => Number(match[1])))];
    expect(indexes).toEqual([0, 1, 2]);
    const toggled = togglingTask(callout, 1)!;
    expect(toggled).toContain("- [ ] top");
    expect(toggled).toContain("- [x] inside");
    expect(toggled).toContain("- [ ] after");
  });

  it("keeps malformed numeric entities instead of throwing", () => {
    expect(decodeEntities("&#999999999; and &#x110000;")).toBe("&#999999999; and &#x110000;");
    expect(decodeEntities("caf&#233;")).toBe("café");
  });

  it("rejects link schemes split by control characters", () => {
    expect(safeUrl("java\nscript:alert(1)")).toBeNull();
    expect(safeUrl("java\tscript:alert(1)")).toBeNull();
    expect(safeUrl("https://example.com/")).toBe("https://example.com/");
    expect(sanitizeHTML('<a href="java\nscript:alert(1)">x</a>')).not.toContain("script:");
  });

  it("renders figures and tasks into the preview", () => {
    const document = blankDocument("Preview");
    setDocumentMarkdown(document, "- [ ] Task one\n\n# Heading");
    document.items.push({
      id: newId(), x: 0, y: 0, width: 600, height: 300,
      kind: { type: "graph", data: starterGraph() },
    });
    const html = renderDocumentHTML(document);
    expect(html).toContain("task-checkbox");
    expect(html).toContain("graph-card");
    expect(html).toContain('id="heading"');
  });
});

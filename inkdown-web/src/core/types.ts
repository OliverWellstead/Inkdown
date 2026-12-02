// Ported from InkdownCore/CanvasModels.swift, GraphModels.swift, and ChartDataTools.swift.
//
// The web edition keeps the same object model as the macOS canvas: a note is a
// list of positioned items, with prose stored as Markdown paragraph items. The
// browser reads and writes the same `.inkdown` JSON, so a note can move between
// the web app and the Mac app.

export type UUID = string;
export type IsoDate = string;

export interface Vec2 {
  x: number;
  y: number;
}

export const PAGE = {
  width: 794,
  height: 1123,
  margin: 96,
  columnWidth: 794 - 96 * 2,
  contentTop: 74,
} as const;

export type PageSize = "a4" | "letter" | "a3" | "infinite";

export interface ParagraphData {
  markdown: string;
  fontSize: number;
}

export interface ImageData {
  fileName: string;
  altText: string;
}

export interface TextBoxData {
  text: string;
  fontSize: number;
}

export type DrawingTool =
  | "pen"
  | "highlighter"
  | "line"
  | "arrow"
  | "rectangle"
  | "ellipse"
  | "diamond";

export interface DrawingData {
  tool: DrawingTool;
  points: Vec2[];
  start: Vec2;
  end: Vec2;
  colorHex: string;
  lineWidth: number;
  filled: boolean;
}

export type ChartKind =
  | "line"
  | "smoothLine"
  | "stepLine"
  | "area"
  | "stackedArea"
  | "bar"
  | "stackedBar"
  | "horizontalBar"
  | "scatter"
  | "pie"
  | "donut"
  | "histogram"
  | "boxPlot"
  | "dotPlot";

export const CHART_KINDS: { id: ChartKind; name: string }[] = [
  { id: "line", name: "Line" },
  { id: "smoothLine", name: "Smooth line" },
  { id: "stepLine", name: "Step line" },
  { id: "area", name: "Area" },
  { id: "stackedArea", name: "Stacked area" },
  { id: "bar", name: "Bar" },
  { id: "stackedBar", name: "Stacked bar" },
  { id: "horizontalBar", name: "Horizontal bar" },
  { id: "scatter", name: "Scatter" },
  { id: "pie", name: "Pie" },
  { id: "donut", name: "Donut" },
  { id: "histogram", name: "Histogram" },
  { id: "boxPlot", name: "Box plot" },
  { id: "dotPlot", name: "Dot plot" },
];

export const CHART_PALETTE = [
  "#2F6B4F",
  "#3D6B8C",
  "#A3543F",
  "#7D5A6B",
  "#8A7A32",
  "#2C7A7B",
  "#6B5CA5",
  "#9A5B32",
];

export interface ChartSeries {
  id: UUID;
  name: string;
  values: number[];
  colorHex: string;
  expressions?: string[];
}

export interface ChartAxisRange {
  min: number;
  max: number;
}

export interface ChartErrorBar {
  seriesID: UUID;
  lower: number[];
  upper: number[];
}

export interface ChartAnnotation {
  id: UUID;
  text: string;
  seriesIndex: number;
  pointIndex: number;
}

export type ChartTrendKind = "linear" | "quadratic" | "exponential";

export interface ChartTrendLine {
  kind: ChartTrendKind;
  seriesIndex: number;
}

export interface ChartData {
  title: string;
  kind: ChartKind;
  labels: string[];
  series: ChartSeries[];
  showLegend: boolean;
  logarithmicX?: boolean;
  logarithmicY?: boolean;
  xAxisRange?: ChartAxisRange;
  yAxisRange?: ChartAxisRange;
  secondarySeriesIDs?: UUID[];
  errorBars?: ChartErrorBar[];
  annotations?: ChartAnnotation[];
  trendLine?: ChartTrendLine;
  sourceTableID?: UUID;
  liveSource?: boolean;
  xAxisLabel?: string;
  yAxisLabel?: string;
}

export interface GraphViewport {
  xMin: number;
  xMax: number;
  yMin: number;
  yMax: number;
}

export interface GraphFunction {
  id: UUID;
  label: string;
  expression: string;
  colorHex: string;
  isVisible: boolean;
  showsDerivative: boolean;
}

export interface GraphParameter {
  id: UUID;
  name: string;
  value: number;
  minimum: number;
  maximum: number;
  step: number;
}

export interface ImplicitRelation {
  id: UUID;
  equation: string;
  colorHex: string;
  isVisible: boolean;
}

export interface ParametricCurve {
  id: UUID;
  label: string;
  xExpression: string;
  yExpression: string;
  tMin: number;
  tMax: number;
  colorHex: string;
  isVisible: boolean;
}

export interface PolarCurve {
  id: UUID;
  label: string;
  expression: string;
  thetaMin: number;
  thetaMax: number;
  colorHex: string;
  isVisible: boolean;
}

export interface GraphAnnotation {
  id: UUID;
  text: string;
  x: number;
  y: number;
  colorHex: string;
}

export interface GraphData {
  title: string;
  functions: GraphFunction[];
  parameters: GraphParameter[];
  viewport: GraphViewport;
  implicitRelations?: ImplicitRelation[];
  parametricCurves?: ParametricCurve[];
  polarCurves?: PolarCurve[];
  annotations?: GraphAnnotation[];
}

export type ItemKind =
  | { type: "paragraph"; data: ParagraphData }
  | { type: "image"; data: ImageData }
  | { type: "textBox"; data: TextBoxData }
  | { type: "drawing"; data: DrawingData }
  | { type: "chart"; data: ChartData }
  | { type: "graph"; data: GraphData };

export interface CanvasAnchor {
  paragraphID: UUID;
  offsetY: number;
}

export interface CanvasItem {
  id: UUID;
  x: number;
  y: number;
  width: number;
  height: number;
  kind: ItemKind;
  anchor?: CanvasAnchor;
  groupID?: UUID;
  locked?: boolean;
  layer?: number;
}

export interface CanvasDocument {
  id: UUID;
  title: string;
  createdAt: IsoDate;
  updatedAt: IsoDate;
  items: CanvasItem[];
  frontmatter?: Record<string, string>;
  isFavorite?: boolean;
  isPinned?: boolean;
  pageSize?: PageSize;
  templateName?: string;
  lastOpenedAt?: IsoDate;
}

// MARK: - Identifiers

export function newId(): UUID {
  const cryptoObject = globalThis.crypto as Crypto | undefined;
  const uuid = cryptoObject?.randomUUID?.();
  if (uuid) return uuid.toUpperCase();
  // RFC 4122 v4 fallback for contexts without crypto.randomUUID.
  const bytes = new Uint8Array(16);
  if (cryptoObject) {
    cryptoObject.getRandomValues(bytes);
  } else {
    for (let i = 0; i < bytes.length; i += 1) bytes[i] = Math.floor(Math.random() * 256);
  }
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`.toUpperCase();
}

export function nowIso(): IsoDate {
  return new Date().toISOString();
}

// MARK: - Constructors

export function blankParagraph(markdown = ""): CanvasItem {
  return {
    id: newId(),
    x: PAGE.margin,
    y: 96,
    width: PAGE.columnWidth,
    height: 52,
    kind: { type: "paragraph", data: { markdown, fontSize: 16 } },
  };
}

export function blankDocument(title = "Untitled"): CanvasDocument {
  const stamp = nowIso();
  return {
    id: newId(),
    title,
    createdAt: stamp,
    updatedAt: stamp,
    items: [blankParagraph("")],
    pageSize: "a4",
  };
}

export function starterChart(kind: ChartKind = "line"): ChartData {
  return {
    title: "Weekly focus",
    kind,
    labels: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"],
    series: [
      {
        id: newId(),
        name: "Deep work",
        values: [3.2, 4.1, 2.8, 5.2, 4.4, 2.1, 1.4],
        colorHex: CHART_PALETTE[0],
      },
      {
        id: newId(),
        name: "Admin",
        values: [1.1, 1.6, 2.2, 0.8, 1.4, 0.6, 0.4],
        colorHex: "#6B9E78",
      },
    ],
    showLegend: true,
  };
}

export function starterGraph(): GraphData {
  return {
    title: "Function graph",
    functions: [
      {
        id: newId(),
        label: "f",
        expression: "x^2",
        colorHex: CHART_PALETTE[0],
        isVisible: true,
        showsDerivative: false,
      },
    ],
    parameters: [],
    viewport: { xMin: -6, xMax: 6, yMin: -4, yMax: 8 },
  };
}

// MARK: - Document accessors

export function isParagraph(item: CanvasItem): boolean {
  return item.kind.type === "paragraph";
}

export function readingOrder(items: CanvasItem[]): CanvasItem[] {
  return items
    .map((item, index) => ({ item, index }))
    .sort((a, b) => {
      if (Math.abs(a.item.y - b.item.y) > 24) return a.item.y - b.item.y;
      if (Math.abs(a.item.x - b.item.x) > 24) return a.item.x - b.item.x;
      return a.index - b.index;
    })
    .map(({ item }) => item);
}

export function documentMarkdown(document: CanvasDocument): string {
  return readingOrder(document.items)
    .filter((item) => item.kind.type === "paragraph")
    .map((item) => (item.kind as { type: "paragraph"; data: ParagraphData }).data.markdown)
    .filter((text) => text.trim().length > 0)
    .join("\n\n");
}

/**
 * The web editor edits the note as one continuous Markdown body. Paragraph
 * items are collapsed into the first one, keeping the canvas coordinates of
 * that first paragraph so the note still opens sensibly on macOS.
 */
export function setDocumentMarkdown(document: CanvasDocument, markdown: string): void {
  const paragraphs = readingOrder(document.items).filter((item) => item.kind.type === "paragraph");
  const anchor = paragraphs[0];
  if (anchor) {
    (anchor.kind as { type: "paragraph"; data: ParagraphData }).data.markdown = markdown;
  } else {
    const item = blankParagraph(markdown);
    document.items.unshift(item);
  }
  const keep = new Set(paragraphs.length > 0 ? [paragraphs[0].id] : [document.items[0].id]);
  document.items = document.items.filter((item) => item.kind.type !== "paragraph" || keep.has(item.id));
  document.updatedAt = nowIso();
}

export function figureItems(document: CanvasDocument): CanvasItem[] {
  return readingOrder(document.items).filter((item) => item.kind.type !== "paragraph");
}

export function documentHasFigures(document: CanvasDocument): boolean {
  return document.items.some((item) => item.kind.type !== "paragraph");
}

export function documentTags(document: CanvasDocument): string[] {
  const tags = new Set<string>();
  const frontmatter = document.frontmatter ?? {};
  for (const key of ["tags", "tag"]) {
    const value = Object.keys(frontmatter).find((candidate) => candidate.toLowerCase() === key);
    if (!value) continue;
    for (const tag of (frontmatter[value] ?? "").split(/[\s,]+/)) {
      const clean = tag.replace(/^[#[\]"']+|[#[\]"']+$/g, "");
      if (clean) tags.add(clean.toLowerCase());
    }
  }
  const pairs: [string, string][] = [];
  for (const item of document.items) {
    if (item.kind.type === "paragraph") pairs.push(["paragraph", item.kind.data.markdown]);
    if (item.kind.type === "textBox") pairs.push(["textBox", item.kind.data.text]);
  }
  for (const [, source] of pairs) {
    for (const tag of extractTags(source)) tags.add(tag);
  }
  return [...tags].sort();
}

export function wordCount(document: CanvasDocument): number {
  let count = 0;
  for (const item of document.items) {
    const text =
      item.kind.type === "paragraph"
        ? plainText(item.kind.data.markdown)
        : item.kind.type === "textBox"
          ? item.kind.data.text
          : "";
    count += text.split(/\s+/).filter(Boolean).length;
  }
  return count;
}

export function suggestedTitle(document: CanvasDocument): string | null {
  for (const item of readingOrder(document.items)) {
    if (item.kind.type !== "paragraph") continue;
    const candidate = titleCandidate(item.kind.data.markdown);
    if (candidate) return candidate;
  }
  const chart = document.items.find((item) => item.kind.type === "chart");
  if (chart && chart.kind.type === "chart" && chart.kind.data.title.trim()) {
    return chart.kind.data.title.trim();
  }
  const graph = document.items.find((item) => item.kind.type === "graph");
  if (graph && graph.kind.type === "graph" && graph.kind.data.title.trim()) {
    return graph.kind.data.title.trim();
  }
  return null;
}

export function markdownExport(document: CanvasDocument): string {
  const pieces: string[] = [];
  for (const item of readingOrder(document.items)) {
    switch (item.kind.type) {
      case "paragraph": {
        const text = item.kind.data.markdown.trim();
        if (text) pieces.push(text);
        break;
      }
      case "textBox": {
        const text = item.kind.data.text.trim();
        if (text) pieces.push(text);
        break;
      }
      case "image":
        pieces.push(`![[${item.kind.data.fileName}]]`);
        break;
      case "chart": {
        const chart = item.kind.data;
        let caption = `> Chart — **${chart.title || "Untitled chart"}** _${chartKindName(chart.kind)}_`;
        if (chart.sourceTableID) caption += "";
        pieces.push(caption);
        break;
      }
      case "graph": {
        const graph = item.kind.data;
        let caption = `> Graph — **${graph.title || "Function graph"}**`;
        const expressions = graph.functions
          .filter((fn) => fn.isVisible)
          .map((fn) => `${fn.label || "f"}(x) = ${fn.expression}`);
        if (expressions.length) caption += ` _${expressions.join("; ")}_`;
        pieces.push(caption);
        break;
      }
      case "drawing":
        break;
    }
  }
  let output = "";
  if (document.frontmatter && Object.keys(document.frontmatter).length) {
    output += "---\n";
    for (const key of Object.keys(document.frontmatter).sort()) {
      output += `${key}: ${document.frontmatter[key] ?? ""}\n`;
    }
    output += "---\n\n";
  }
  return `${output}${pieces.join("\n\n")}\n`;
}

export function chartKindName(kind: ChartKind): string {
  return CHART_KINDS.find((entry) => entry.id === kind)?.name ?? kind;
}

// MARK: - macOS JSON compatibility

export function encodeItemKind(kind: ItemKind): unknown {
  switch (kind.type) {
    case "paragraph":
      return { paragraph: { _0: kind.data } };
    case "image":
      return { image: { _0: kind.data } };
    case "textBox":
      return { textBox: { _0: kind.data } };
    case "drawing":
      return { drawing: { _0: kind.data } };
    case "chart":
      return { chart: { _0: kind.data } };
    case "graph":
      return { graph: { _0: kind.data } };
  }
}

export function decodeItemKind(raw: unknown): ItemKind | null {
  if (!raw || typeof raw !== "object") return null;
  const record = raw as Record<string, unknown>;
  const pick = (name: string): unknown => {
    const value = record[name];
    if (value && typeof value === "object" && "_0" in (value as Record<string, unknown>)) {
      return (value as Record<string, unknown>)._0;
    }
    return value;
  };
  if (record.paragraph) {
    const data = pick("paragraph") as Partial<ParagraphData> | undefined;
    return {
      type: "paragraph",
      data: { markdown: String(data?.markdown ?? ""), fontSize: finite(data?.fontSize, 16) },
    };
  }
  if (record.image) {
    const data = pick("image") as Partial<ImageData> | undefined;
    return {
      type: "image",
      data: { fileName: String(data?.fileName ?? ""), altText: String(data?.altText ?? "") },
    };
  }
  if (record.textBox) {
    const data = pick("textBox") as Partial<TextBoxData> | undefined;
    return {
      type: "textBox",
      data: { text: String(data?.text ?? ""), fontSize: finite(data?.fontSize, 16) },
    };
  }
  if (record.drawing) {
    const data = (pick("drawing") ?? {}) as Partial<DrawingData>;
    return {
      type: "drawing",
      data: {
        tool: (["pen", "highlighter", "line", "arrow", "rectangle", "ellipse", "diamond"] as DrawingTool[]).includes(
          data.tool as DrawingTool,
        )
          ? (data.tool as DrawingTool)
          : "pen",
        points: Array.isArray(data.points)
          ? data.points.map((point) => ({ x: finite(point?.x, 0), y: finite(point?.y, 0) }))
          : [],
        start: data.start ? { x: finite(data.start.x, 0), y: finite(data.start.y, 0) } : { x: 0, y: 0 },
        end: data.end ? { x: finite(data.end.x, 0), y: finite(data.end.y, 0) } : { x: 0, y: 0 },
        colorHex: String(data.colorHex ?? "#25221C"),
        lineWidth: finite(data.lineWidth, 2),
        filled: Boolean(data.filled),
      },
    };
  }
  if (record.chart) {
    return { type: "chart", data: normalizeChart(pick("chart") as Partial<ChartData>) };
  }
  if (record.graph) {
    return { type: "graph", data: normalizeGraph(pick("graph") as Partial<GraphData>) };
  }
  return null;
}

export function encodeDocument(document: CanvasDocument): string {
  return JSON.stringify(
    {
      id: document.id,
      title: document.title,
      createdAt: document.createdAt,
      updatedAt: document.updatedAt,
      items: document.items.map((item) => ({
        id: item.id,
        x: item.x,
        y: item.y,
        width: item.width,
        height: item.height,
        kind: encodeItemKind(item.kind),
        ...(item.anchor ? { anchor: item.anchor } : {}),
        ...(item.groupID ? { groupID: item.groupID } : {}),
        ...(item.locked ? { locked: item.locked } : {}),
        ...(item.layer !== undefined ? { layer: item.layer } : {}),
      })),
      ...(document.frontmatter && Object.keys(document.frontmatter).length
        ? { frontmatter: document.frontmatter }
        : {}),
      ...(document.isFavorite ? { isFavorite: true } : {}),
      ...(document.isPinned ? { isPinned: true } : {}),
      ...(document.pageSize ? { pageSize: document.pageSize } : {}),
      ...(document.templateName ? { templateName: document.templateName } : {}),
      ...(document.lastOpenedAt ? { lastOpenedAt: document.lastOpenedAt } : {}),
    },
    null,
    2,
  );
}

export function decodeDocument(raw: unknown): CanvasDocument | null {
  if (!raw) return null;
  let value = raw;
  if (typeof raw === "string") {
    try {
      value = JSON.parse(raw);
    } catch {
      return null;
    }
  }
  if (!value || typeof value !== "object") return null;
  const record = value as Record<string, unknown>;
  if (!Array.isArray(record.items)) return null;
  const items: CanvasItem[] = [];
  for (const entry of record.items) {
    if (!entry || typeof entry !== "object") continue;
    const itemRecord = entry as Record<string, unknown>;
    const kind = decodeItemKind(itemRecord.kind);
    if (!kind) continue;
    items.push({
      id: typeof itemRecord.id === "string" ? itemRecord.id : newId(),
      x: finite(itemRecord.x, PAGE.margin),
      y: finite(itemRecord.y, 96),
      width: finite(itemRecord.width, PAGE.columnWidth),
      height: finite(itemRecord.height, 52),
      kind,
      ...(itemRecord.anchor && typeof itemRecord.anchor === "object"
        ? { anchor: itemRecord.anchor as CanvasAnchor }
        : {}),
      ...(typeof itemRecord.groupID === "string" ? { groupID: itemRecord.groupID } : {}),
      ...(itemRecord.locked === true ? { locked: true } : {}),
      ...(typeof itemRecord.layer === "number" ? { layer: itemRecord.layer } : {}),
    });
  }
  if (!items.length) items.push(blankParagraph(""));
  const frontmatter =
    record.frontmatter && typeof record.frontmatter === "object"
      ? Object.fromEntries(
          Object.entries(record.frontmatter as Record<string, unknown>).map(([key, entry]) => [
            key,
            String(entry ?? ""),
          ]),
        )
      : undefined;
  const pageSize = ["a4", "letter", "a3", "infinite"].includes(String(record.pageSize))
    ? (record.pageSize as PageSize)
    : "a4";
  return {
    id: typeof record.id === "string" ? record.id : newId(),
    title: typeof record.title === "string" && record.title.trim() ? String(record.title) : "Untitled",
    createdAt: isDate(record.createdAt) ? String(record.createdAt) : nowIso(),
    updatedAt: isDate(record.updatedAt) ? String(record.updatedAt) : nowIso(),
    items,
    ...(frontmatter ? { frontmatter } : {}),
    ...(record.isFavorite === true ? { isFavorite: true } : {}),
    ...(record.isPinned === true ? { isPinned: true } : {}),
    pageSize,
    ...(typeof record.templateName === "string" ? { templateName: record.templateName } : {}),
    ...(isDate(record.lastOpenedAt) ? { lastOpenedAt: String(record.lastOpenedAt) } : {}),
  };
}

function isDate(value: unknown): boolean {
  return typeof value === "string" && !Number.isNaN(Date.parse(value));
}

function finite(value: unknown, fallback: number): number {
  return typeof value === "number" && Number.isFinite(value) ? value : fallback;
}

// MARK: - Chart and graph normalisation (ported from CanvasModels/GraphModels)

export function normalizeChart(raw: Partial<ChartData> | undefined): ChartData {
  const kind = CHART_KINDS.some((entry) => entry.id === raw?.kind) ? (raw?.kind as ChartKind) : "line";
  const labels = Array.isArray(raw?.labels) ? raw.labels.map(String) : [];
  const series = (Array.isArray(raw?.series) ? raw.series : []).map((entry, index) => {
    const values = Array.isArray(entry?.values) ? entry.values.map((value) => finite(value, 0)) : [];
    while (values.length < labels.length) values.push(0);
    values.length = Math.max(labels.length, values.length);
    return {
      id: typeof entry?.id === "string" ? entry.id : newId(),
      name: entry?.name?.trim() || `Series ${index + 1}`,
      values,
      colorHex: typeof entry?.colorHex === "string" ? entry.colorHex : CHART_PALETTE[index % CHART_PALETTE.length],
      ...(Array.isArray(entry?.expressions) ? { expressions: entry.expressions.map(String) } : {}),
    };
  });
  const chart: ChartData = {
    title: raw?.title?.trim() || "Untitled chart",
    kind,
    labels,
    series,
    showLegend: raw?.showLegend !== false,
    ...(raw?.logarithmicX !== undefined ? { logarithmicX: Boolean(raw.logarithmicX) } : {}),
    ...(raw?.logarithmicY !== undefined ? { logarithmicY: Boolean(raw.logarithmicY) } : {}),
    ...(raw?.xAxisRange ? { xAxisRange: normalizedRange(raw.xAxisRange) } : {}),
    ...(raw?.yAxisRange ? { yAxisRange: normalizedRange(raw.yAxisRange) } : {}),
    ...(raw?.secondarySeriesIDs ? { secondarySeriesIDs: raw.secondarySeriesIDs.filter((id) => series.some((s) => s.id === id)) } : {}),
    ...(raw?.errorBars ? { errorBars: raw.errorBars } : {}),
    ...(raw?.annotations ? { annotations: raw.annotations } : {}),
    ...(raw?.trendLine ? { trendLine: raw.trendLine } : {}),
    ...(raw?.sourceTableID ? { sourceTableID: raw.sourceTableID } : {}),
    ...(raw?.liveSource !== undefined ? { liveSource: Boolean(raw.liveSource) } : {}),
    ...(raw?.xAxisLabel ? { xAxisLabel: String(raw.xAxisLabel) } : {}),
    ...(raw?.yAxisLabel ? { yAxisLabel: String(raw.yAxisLabel) } : {}),
  };
  if (chart.trendLine && (chart.trendLine.seriesIndex < 0 || chart.trendLine.seriesIndex >= chart.series.length)) {
    delete chart.trendLine;
  }
  return chart;
}

function normalizedRange(range: ChartAxisRange): ChartAxisRange {
  let min = finite(range?.min, 0);
  let max = finite(range?.max, 1);
  if (max <= min) max = min + 1;
  return { min, max };
}

export function normalizeGraph(raw: Partial<GraphData> | undefined): GraphData {
  const palette = CHART_PALETTE;
  const viewport = (raw?.viewport ?? {}) as Partial<GraphViewport>;
  let xMin = finite(viewport.xMin, -10);
  let xMax = finite(viewport.xMax, 10);
  let yMin = finite(viewport.yMin, -6);
  let yMax = finite(viewport.yMax, 6);
  if (xMax <= xMin) xMax = xMin + 1;
  if (yMax <= yMin) yMax = yMin + 1;
  const functions = (Array.isArray(raw?.functions) ? raw.functions : []).map((entry, index) => ({
    id: typeof entry?.id === "string" ? entry.id : newId(),
    label: entry?.label?.trim() || "f",
    expression: typeof entry?.expression === "string" ? entry.expression : "",
    colorHex: typeof entry?.colorHex === "string" ? entry.colorHex : palette[index % palette.length],
    isVisible: entry?.isVisible !== false,
    showsDerivative: entry?.showsDerivative === true,
  }));
  if (!functions.length) {
    functions.push({ id: newId(), label: "f", expression: "x^2", colorHex: palette[0], isVisible: true, showsDerivative: false });
  }
  const parameters = (Array.isArray(raw?.parameters) ? raw.parameters : []).map((entry) => {
    let minimum = finite(entry?.minimum, -5);
    let maximum = finite(entry?.maximum, 5);
    if (maximum < minimum) [minimum, maximum] = [maximum, minimum];
    if (maximum - minimum < 1e-9) maximum = minimum + 1;
    let step = finite(entry?.step, (maximum - minimum) / 100);
    if (step <= 0) step = (maximum - minimum) / 100;
    return {
      id: typeof entry?.id === "string" ? entry.id : newId(),
      name: entry?.name?.trim() || "a",
      value: Math.min(Math.max(finite(entry?.value, minimum), minimum), maximum),
      minimum,
      maximum,
      step,
    };
  });
  return {
    title: raw?.title?.trim() || "Function graph",
    functions,
    parameters,
    viewport: { xMin, xMax, yMin, yMax },
    ...(Array.isArray(raw?.implicitRelations)
      ? {
          implicitRelations: raw.implicitRelations.map((entry, index) => ({
            id: typeof entry?.id === "string" ? entry.id : newId(),
            equation: String(entry?.equation ?? "").trim(),
            colorHex: entry?.colorHex || palette[index % palette.length],
            isVisible: entry?.isVisible !== false,
          })),
        }
      : {}),
    ...(Array.isArray(raw?.parametricCurves)
      ? {
          parametricCurves: raw.parametricCurves.map((entry, index) => ({
            id: typeof entry?.id === "string" ? entry.id : newId(),
            label: entry?.label?.trim() || "p",
            xExpression: String(entry?.xExpression ?? "cos(t)"),
            yExpression: String(entry?.yExpression ?? "sin(t)"),
            tMin: finite(entry?.tMin, 0),
            tMax: finite(entry?.tMax, Math.PI * 2),
            colorHex: entry?.colorHex || palette[(index + 2) % palette.length],
            isVisible: entry?.isVisible !== false,
          })),
        }
      : {}),
    ...(Array.isArray(raw?.polarCurves)
      ? {
          polarCurves: raw.polarCurves.map((entry, index) => ({
            id: typeof entry?.id === "string" ? entry.id : newId(),
            label: entry?.label?.trim() || "r",
            expression: String(entry?.expression ?? "1 + cos(x)"),
            thetaMin: finite(entry?.thetaMin, 0),
            thetaMax: finite(entry?.thetaMax, Math.PI * 2),
            colorHex: entry?.colorHex || palette[(index + 3) % palette.length],
            isVisible: entry?.isVisible !== false,
          })),
        }
      : {}),
    ...(Array.isArray(raw?.annotations) ? { annotations: raw.annotations } : {}),
  };
}

// Imported late to keep the model module free of parser details at load time.
import { extractTags, plainText, titleCandidate } from "./markdown";

import { chartSVG } from "../core/chart";
import { graphErrors, graphSVG } from "../core/graph";
import { normalizeChart, normalizeGraph, documentMarkdown, newId } from "../core/types";
import type { ChartData, ChartKind, GraphData } from "../core/types";
import { documentMarkdown as bodyOf } from "../core/types";
import { diffLines, diffSummary } from "../core/textdiff";
import { buildNoteGraph, layoutNoteGraph, nodeColor } from "../core/navigation";
import type { NoteRecord } from "../store";
import type { Command, DialogHost } from "./types";
import { debounce, escapeHtml, formatBytes, formatFullDate, highlight } from "./dom";
import { icon } from "./icons";

let disposeActive: (() => void) | null = null;

export function closeModal(): void {
  document.querySelector(".modal-backdrop")?.remove();
  if (disposeActive) {
    disposeActive();
    disposeActive = null;
  }
}

interface ModalOptions {
  title: string;
  subtitle?: string;
  body: string;
  footer?: string;
  wide?: boolean;
  editor?: boolean;
}

interface ModalHandle {
  overlay: HTMLElement;
  dialog: HTMLElement;
  body: HTMLElement;
  footer: HTMLElement;
  close: () => void;
}

function openModal(host: DialogHost, options: ModalOptions): ModalHandle {
  void host;
  closeModal();
  const previousFocus = document.activeElement as HTMLElement | null;
  const overlay = document.createElement("div");
  overlay.className = "modal-backdrop";
  overlay.innerHTML = `<div class="modal${options.wide ? " modal-wide" : ""}${options.editor ? " modal-editor" : ""}" role="dialog" aria-modal="true" aria-labelledby="modal-title">
    <header class="modal-head">
      <div><h2 id="modal-title">${escapeHtml(options.title)}</h2>${options.subtitle ? `<p class="modal-subtitle">${escapeHtml(options.subtitle)}</p>` : ""}</div>
      <button type="button" class="icon-button" data-modal-close aria-label="Close">${icon("close", 16)}</button>
    </header>
    <div class="modal-body">${options.body}</div>
    ${options.footer ? `<footer class="modal-foot">${options.footer}</footer>` : ""}
  </div>`;
  document.body.append(overlay);
  const dialog = overlay.querySelector<HTMLElement>(".modal") as HTMLElement;
  const body = overlay.querySelector<HTMLElement>(".modal-body") as HTMLElement;
  const footer = overlay.querySelector<HTMLElement>(".modal-foot") as HTMLElement ?? document.createElement("footer");

  const close = () => {
    overlay.remove();
    if (disposeActive) {
      disposeActive();
      disposeActive = null;
    }
    previousFocus?.focus();
  };

  const onKey = (event: KeyboardEvent) => {
    if (event.key === "Escape") {
      event.preventDefault();
      close();
    }
  };
  const onBackdrop = (event: MouseEvent) => {
    if (event.target === overlay) close();
  };
  const onClose = (event: MouseEvent) => {
    if ((event.target as Element).closest("[data-modal-close]")) close();
  };
  document.addEventListener("keydown", onKey);
  overlay.addEventListener("mousedown", onBackdrop);
  overlay.addEventListener("click", onClose);

  disposeActive = () => {
    document.removeEventListener("keydown", onKey);
    overlay.removeEventListener("mousedown", onBackdrop);
    overlay.removeEventListener("click", onClose);
  };

  requestAnimationFrame(() => {
    const focusable = overlay.querySelector<HTMLElement>("input, textarea, select, button:not([data-modal-close])");
    focusable?.focus();
  });

  return { overlay, dialog, body, footer, close };
}

// MARK: - Prompt and confirm

export function openPrompt(
  host: DialogHost,
  options: {
    title: string;
    label: string;
    placeholder?: string;
    value?: string;
    confirmLabel?: string;
    onSubmit: (value: string) => void;
  },
): void {
  const modal = openModal(host, {
    title: options.title,
    body: `<form class="prompt-form" id="prompt-form">
      <label class="field"><span>${escapeHtml(options.label)}</span>
      <input id="prompt-input" type="text" value="${escapeHtml(options.value ?? "")}" placeholder="${escapeHtml(options.placeholder ?? "")}" autocomplete="off"></label>
    </form>`,
    footer: `<button type="button" class="secondary-button" data-modal-close>Cancel</button>
      <button type="submit" form="prompt-form" class="primary-button">${escapeHtml(options.confirmLabel ?? "Save")}</button>`,
  });
  const form = modal.overlay.querySelector<HTMLFormElement>("#prompt-form");
  const input = modal.overlay.querySelector<HTMLInputElement>("#prompt-input");
  form?.addEventListener("submit", (event) => {
    event.preventDefault();
    const value = input?.value.trim() ?? "";
    modal.close();
    options.onSubmit(value);
  });
}

export function openConfirm(
  host: DialogHost,
  options: {
    title: string;
    message: string;
    confirmLabel?: string;
    danger?: boolean;
    onConfirm: () => void;
  },
): void {
  const modal = openModal(host, {
    title: options.title,
    body: `<p class="confirm-message">${escapeHtml(options.message)}</p>`,
    footer: `<button type="button" class="secondary-button" data-modal-close>Cancel</button>
      <button type="button" class="${options.danger ? "danger-button" : "primary-button"}" id="confirm-action">${escapeHtml(options.confirmLabel ?? "Confirm")}</button>`,
  });
  modal.overlay.querySelector("#confirm-action")?.addEventListener("click", () => {
    modal.close();
    options.onConfirm();
  });
}

// MARK: - Chart editor

export function openChartEditor(host: DialogHost, noteId: string, itemId: string): void {
  const note = host.store.get(noteId);
  if (!note) return;
  const item = note.document.items.find((entry) => entry.id === itemId);
  if (!item || item.kind.type !== "chart") return;
  let chart = JSON.parse(JSON.stringify(item.kind.data)) as ChartData;

  const modal = openModal(host, {
    title: "Edit chart",
    subtitle: "Fourteen chart types, CSV import, and live preview.",
    body: `<div class="editor-layout">
      <div class="editor-form" id="chart-form">${chartFormHTML(chart)}</div>
      <div class="editor-preview"><div class="preview-label">Preview</div><div id="chart-live-preview"></div></div>
    </div>`,
    footer: `<button type="button" class="danger-text" id="chart-delete">${icon("trash", 14)} Delete block</button>
      <span class="foot-spacer"></span>
      <button type="button" class="secondary-button" data-modal-close>Cancel</button>
      <button type="button" class="primary-button" id="chart-save">Save chart</button>`,
    wide: true,
    editor: true,
  });

  const form = () => modal.overlay.querySelector<HTMLElement>("#chart-form");
  const preview = () => modal.overlay.querySelector<HTMLElement>("#chart-live-preview");

  const updatePreview = () => {
    const target = preview();
    if (target) target.innerHTML = chartSVG(chart);
    modal.overlay.querySelectorAll<HTMLElement>(".series-row").forEach((row) => {
      row.classList.toggle("is-invalid", false);
    });
  };

  const rerenderForm = () => {
    const target = form();
    if (target) target.innerHTML = chartFormHTML(chart);
    updatePreview();
  };

  modal.dialog.addEventListener("input", (event) => {
    const target = event.target as HTMLElement;
    if (target.id === "chart-title") chart.title = (target as HTMLInputElement).value;
    else if (target.id === "chart-kind") {
      chart.kind = (target as HTMLSelectElement).value as ChartKind;
      rerenderForm();
      return;
    }
    else if (target.id === "chart-labels") chart.labels = parseLabels((target as HTMLTextAreaElement).value);
    else if (target.id === "chart-legend") chart.showLegend = (target as HTMLInputElement).checked;
    else if (target.id === "chart-x-label") chart.xAxisLabel = (target as HTMLInputElement).value || undefined;
    else if (target.id === "chart-y-label") chart.yAxisLabel = (target as HTMLInputElement).value || undefined;
    else if (target.id === "chart-log-x") chart.logarithmicX = (target as HTMLInputElement).checked;
    else if (target.id === "chart-log-y") chart.logarithmicY = (target as HTMLInputElement).checked;
    else if (target.id === "chart-trend") {
      const value = (target as HTMLSelectElement).value;
      if (value === "none") delete chart.trendLine;
      else chart.trendLine = { kind: value as "linear" | "quadratic" | "exponential", seriesIndex: chart.trendLine?.seriesIndex ?? 0 };
    }
    else if (target.id === "chart-y-min" || target.id === "chart-y-max") {
      const minInput = modal.overlay.querySelector<HTMLInputElement>("#chart-y-min");
      const maxInput = modal.overlay.querySelector<HTMLInputElement>("#chart-y-max");
      const min = Number(minInput?.value);
      const max = Number(maxInput?.value);
      if (Number.isFinite(min) && Number.isFinite(max) && min < max) chart.yAxisRange = { min, max };
      else delete chart.yAxisRange;
    }
    else if (target.dataset.seriesField) {
      const row = target.closest<HTMLElement>(".series-row");
      const index = Number(row?.dataset.seriesIndex ?? "-1");
      const series = chart.series[index];
      if (series) {
        const field = target.dataset.seriesField;
        const input = target as HTMLInputElement;
        if (field === "name") series.name = input.value;
        if (field === "values") series.values = parseNumbers(input.value);
        if (field === "color") series.colorHex = input.value;
      }
    }
    updatePreview();
  });

  modal.dialog.addEventListener("click", (event) => {
    const target = event.target as HTMLElement;
    if (target.closest("[data-add-series]")) {
      chart.series.push({
        id: newId(),
        name: `Series ${chart.series.length + 1}`,
        values: chart.labels.map(() => 0),
        colorHex: SERIES_COLORS[chart.series.length % SERIES_COLORS.length],
      });
      rerenderForm();
      return;
    }
    const remove = target.closest<HTMLElement>("[data-remove-series]");
    if (remove) {
      chart.series.splice(Number(remove.dataset.removeSeries), 1);
      rerenderForm();
      return;
    }
    if (target.closest("[data-import-csv]")) {
      const csv = modal.overlay.querySelector<HTMLTextAreaElement>("#chart-csv")?.value ?? "";
      const parsed = parseCSV(csv);
      if (parsed.length < 2 || parsed[0].length < 2) {
        host.notify("Paste a CSV with a header row and at least one data column.", "error");
        return;
      }
      const headers = parsed[0];
      const rows = parsed.slice(1).filter((row) => row.some((cell) => cell.trim()));
      chart.labels = rows.map((row) => row[0] ?? "");
      chart.series = headers.slice(1).map((name, index) => ({
        id: newId(),
        name: name || `Series ${index + 1}`,
        values: rows.map((row) => Number(row[index + 1]) || 0),
        colorHex: SERIES_COLORS[index % SERIES_COLORS.length],
      }));
      rerenderForm();
      host.notify(`Imported ${chart.series.length} series.`, "success");
      return;
    }
    if (target.closest("#chart-save")) {
      host.store.updateItem(noteId, itemId, (entry) => {
        entry.kind = { type: "chart", data: normalizeChart(chart) };
      });
      modal.close();
      host.refresh();
      host.notify("Chart saved.", "success");
      return;
    }
    if (target.closest("#chart-delete")) {
      openConfirm(host, {
        title: "Delete this chart?",
        message: "The chart block and its data will be removed from the note.",
        confirmLabel: "Delete chart",
        danger: true,
        onConfirm: () => {
          host.store.removeItem(noteId, itemId);
          modal.close();
          host.refresh();
        },
      });
    }
  });

  updatePreview();
}

function chartFormHTML(chart: ChartData): string {
  const logXSupported = chart.kind === "histogram";
  const logYSupported = chart.kind !== "pie" && chart.kind !== "donut";
  return `<label class="field"><span>Title</span><input id="chart-title" type="text" value="${escapeHtml(chart.title)}"></label>
    <div class="field-grid">
      <label class="field"><span>Chart type</span><select id="chart-kind">
        ${CHART_KIND_OPTIONS.map((option) => `<option value="${option.id}"${option.id === chart.kind ? " selected" : ""}>${escapeHtml(option.name)}</option>`).join("")}
      </select></label>
      <label class="field"><span>Labels</span><textarea id="chart-labels" rows="2" placeholder="Mon, Tue, Wed">${escapeHtml(chart.labels.join(", "))}</textarea></label>
    </div>
    <div class="section-line"><span>Series</span><button type="button" class="mini-button" data-add-series>${icon("plus", 12)} Add series</button></div>
    <div class="series-list">
      ${chart.series.map((series, index) => `<div class="series-row" data-series-index="${index}">
        <input class="series-name" data-series-field="name" value="${escapeHtml(series.name)}" aria-label="Series name ${index + 1}">
        <input class="series-values" data-series-field="values" value="${escapeHtml(series.values.join(", "))}" aria-label="Series values ${index + 1}" placeholder="1, 2, 3">
        <input class="series-color" data-series-field="color" type="color" value="${escapeHtml(normalizeHex(series.colorHex))}" aria-label="Series colour ${index + 1}">
        <button type="button" class="mini-button" data-remove-series="${index}" aria-label="Remove series ${index + 1}">${icon("trash", 12)}</button>
      </div>`).join("") || `<p class="form-empty">Add a series to plot values.</p>`}
    </div>
    <div class="field-grid">
      <label class="field"><span>X axis label</span><input id="chart-x-label" type="text" value="${escapeHtml(chart.xAxisLabel ?? "")}"></label>
      <label class="field"><span>Y axis label</span><input id="chart-y-label" type="text" value="${escapeHtml(chart.yAxisLabel ?? "")}"></label>
    </div>
    <div class="field-grid">
      <label class="field"><span>Y minimum</span><input id="chart-y-min" type="number" value="${chart.yAxisRange?.min ?? ""}" placeholder="auto"></label>
      <label class="field"><span>Y maximum</span><input id="chart-y-max" type="number" value="${chart.yAxisRange?.max ?? ""}" placeholder="auto"></label>
    </div>
    <div class="check-grid">
      <label class="check"><input id="chart-legend" type="checkbox"${chart.showLegend ? " checked" : ""}> Show legend</label>
      <label class="check${logXSupported ? "" : " is-disabled"}"><input id="chart-log-x" type="checkbox"${chart.logarithmicX ? " checked" : ""}${logXSupported ? "" : " disabled"}> Log X${logXSupported ? "" : " (histogram only)"}</label>
      <label class="check${logYSupported ? "" : " is-disabled"}"><input id="chart-log-y" type="checkbox"${chart.logarithmicY ? " checked" : ""}${logYSupported ? "" : " disabled"}> Log Y</label>
    </div>
    <div class="field-grid">
      <label class="field"><span>Trend line</span><select id="chart-trend">
        <option value="none"${chart.trendLine ? "" : " selected"}>None</option>
        <option value="linear"${chart.trendLine?.kind === "linear" ? " selected" : ""}>Linear</option>
        <option value="quadratic"${chart.trendLine?.kind === "quadratic" ? " selected" : ""}>Quadratic</option>
        <option value="exponential"${chart.trendLine?.kind === "exponential" ? " selected" : ""}>Exponential</option>
      </select></label>
      <div class="field"><span>Live data</span><button type="button" class="secondary-button small" data-import-csv>Import CSV</button></div>
    </div>
    <details class="editor-details">
      <summary>Paste CSV data</summary>
      <textarea id="chart-csv" rows="5" placeholder="Week,Deep work,Admin&#10;Mon,3.2,1.1&#10;Tue,4.1,1.6"></textarea>
      <p class="hint">The first row is the header. The first column becomes the category labels; every other column becomes a series.</p>
    </details>`;
}

const CHART_KIND_OPTIONS = [
  { id: "line", name: "Line" }, { id: "smoothLine", name: "Smooth line" },
  { id: "stepLine", name: "Step line" }, { id: "area", name: "Area" },
  { id: "stackedArea", name: "Stacked area" }, { id: "bar", name: "Bar" },
  { id: "stackedBar", name: "Stacked bar" }, { id: "horizontalBar", name: "Horizontal bar" },
  { id: "scatter", name: "Scatter" }, { id: "pie", name: "Pie" },
  { id: "donut", name: "Donut" }, { id: "histogram", name: "Histogram" },
  { id: "boxPlot", name: "Box plot" }, { id: "dotPlot", name: "Dot plot" },
];

const SERIES_COLORS = ["#2F6B4F", "#3D6B8C", "#A3543F", "#7D5A6B", "#8A7A32", "#2C7A7B", "#6B5CA5", "#9A5B32"];

function normalizeHex(value: string): string {
  return /^#[0-9a-fA-F]{6}$/.test(value) ? value : "#2F6B4F";
}

function parseLabels(text: string): string[] {
  if (text.includes("\n")) return text.split("\n").map((line) => line.trim()).filter(Boolean);
  return text.split(",").map((line) => line.trim());
}

function parseNumbers(text: string): number[] {
  return text
    .split(/[,\s;]+/)
    .map((part) => part.trim())
    .filter(Boolean)
    .map((part) => {
      const value = Number(part);
      return Number.isFinite(value) ? value : 0;
    });
}

function parseCSV(text: string): string[][] {
  const rows: string[][] = [];
  let row: string[] = [];
  let cell = "";
  let quoted = false;
  for (let index = 0; index < text.length; index += 1) {
    const character = text[index];
    if (quoted) {
      if (character === '"' && text[index + 1] === '"') {
        cell += '"';
        index += 1;
      } else if (character === '"') {
        quoted = false;
      } else {
        cell += character;
      }
    } else if (character === '"') {
      quoted = true;
    } else if (character === ",") {
      row.push(cell.trim());
      cell = "";
    } else if (character === "\n") {
      row.push(cell.trim());
      rows.push(row);
      row = [];
      cell = "";
    } else if (character !== "\r") {
      cell += character;
    }
  }
  if (cell || row.length) {
    row.push(cell.trim());
    rows.push(row);
  }
  return rows.filter((entry) => entry.some((value) => value.length));
}

// MARK: - Graph editor

export function openGraphEditor(host: DialogHost, noteId: string, itemId: string): void {
  const note = host.store.get(noteId);
  if (!note) return;
  const item = note.document.items.find((entry) => entry.id === itemId);
  if (!item || item.kind.type !== "graph") return;
  let graph = JSON.parse(JSON.stringify(item.kind.data)) as GraphData;

  const modal = openModal(host, {
    title: "Edit function graph",
    subtitle: "Functions, parameters, implicit curves, and a live preview.",
    body: `<div class="editor-layout">
      <div class="editor-form" id="graph-form">${graphFormHTML(graph)}</div>
      <div class="editor-preview"><div class="preview-label">Preview</div><div id="graph-live-preview"></div><div id="graph-live-errors" class="graph-errors"></div></div>
    </div>`,
    footer: `<button type="button" class="danger-text" id="graph-delete">${icon("trash", 14)} Delete block</button>
      <span class="foot-spacer"></span>
      <button type="button" class="secondary-button" data-modal-close>Cancel</button>
      <button type="button" class="primary-button" id="graph-save">Save graph</button>`,
    wide: true,
    editor: true,
  });

  const form = () => modal.overlay.querySelector<HTMLElement>("#graph-form");
  const preview = () => modal.overlay.querySelector<HTMLElement>("#graph-live-preview");
  const errorTarget = () => modal.overlay.querySelector<HTMLElement>("#graph-live-errors");

  const updatePreview = () => {
    const target = preview();
    if (target) target.innerHTML = graphSVG(graph, "editor-preview");
    const errors = errorTarget();
    if (errors) {
      const messages = graphErrors(graph).slice(0, 4);
      errors.innerHTML = messages.map((message) => `<div>${escapeHtml(message)}</div>`).join("");
    }
  };

  const rerenderForm = () => {
    const target = form();
    if (target) target.innerHTML = graphFormHTML(graph);
    updatePreview();
  };

  modal.dialog.addEventListener("input", (event) => {
    const target = event.target as HTMLElement;
    if (target.id === "graph-title") {
      graph.title = (target as HTMLInputElement).value;
      updatePreview();
      return;
    }
    if (target.dataset.viewport) {
      const field = target.dataset.viewport as keyof GraphData["viewport"];
      graph.viewport = { ...graph.viewport, [field]: Number((target as HTMLInputElement).value) };
      updatePreview();
      return;
    }
    const collection = target.dataset.collection as "functions" | "parameters" | "implicitRelations" | "parametricCurves" | "polarCurves" | undefined;
    if (collection) {
      const index = Number(target.dataset.index ?? "-1");
      const field = target.dataset.field ?? "";
      const list = graph[collection] as unknown as Record<string, unknown>[] | undefined;
      const entry = list?.[index];
      if (entry) {
        const input = target as HTMLInputElement | HTMLSelectElement;
        if (input instanceof HTMLInputElement && input.type === "checkbox") {
          entry[field] = input.checked;
        } else if (["value", "minimum", "maximum", "step", "tMin", "tMax", "thetaMin", "thetaMax"].includes(field)) {
          entry[field] = Number(input.value);
        } else {
          entry[field] = input.value;
        }
        updatePreview();
      }
    }
  });

  modal.dialog.addEventListener("change", (event) => {
    const target = event.target as HTMLElement;
    if (target.id === "graph-preset") {
      const preset = (target as HTMLSelectElement).value;
      graph.viewport = presetViewport(preset);
      rerenderForm();
    }
  });

  modal.dialog.addEventListener("click", (event) => {
    const target = event.target as HTMLElement;
    const add = target.closest<HTMLElement>("[data-add-collection]");
    if (add) {
      switch (add.dataset.addCollection) {
        case "functions":
          graph.functions.push({ id: newId(), label: `f${graph.functions.length + 1}`, expression: "x", colorHex: SERIES_COLORS[graph.functions.length % SERIES_COLORS.length], isVisible: true, showsDerivative: false });
          break;
        case "parameters":
          graph.parameters.push({ id: newId(), name: nextParameterName(graph), value: 1, minimum: -5, maximum: 5, step: 0.1 });
          break;
        case "implicitRelations":
          graph.implicitRelations = [...(graph.implicitRelations ?? []), { id: newId(), equation: "x^2 + y^2 = 25", colorHex: SERIES_COLORS[1], isVisible: true }];
          break;
        case "parametricCurves":
          graph.parametricCurves = [...(graph.parametricCurves ?? []), { id: newId(), label: "p", xExpression: "cos(t)", yExpression: "sin(t)", tMin: 0, tMax: Math.PI * 2, colorHex: SERIES_COLORS[2], isVisible: true }];
          break;
        case "polarCurves":
          graph.polarCurves = [...(graph.polarCurves ?? []), { id: newId(), label: "r", expression: "1 + cos(x)", thetaMin: 0, thetaMax: Math.PI * 2, colorHex: SERIES_COLORS[3], isVisible: true }];
          break;
      }
      rerenderForm();
      return;
    }
    const remove = target.closest<HTMLElement>("[data-remove-entry]");
    if (remove) {
      const collection = remove.dataset.collection as "functions" | "parameters" | "implicitRelations" | "parametricCurves" | "polarCurves";
      const index = Number(remove.dataset.index);
      if (collection === "functions") graph.functions.splice(index, 1);
      if (collection === "parameters") graph.parameters.splice(index, 1);
      if (collection === "implicitRelations" && graph.implicitRelations) graph.implicitRelations.splice(index, 1);
      if (collection === "parametricCurves" && graph.parametricCurves) graph.parametricCurves.splice(index, 1);
      if (collection === "polarCurves" && graph.polarCurves) graph.polarCurves.splice(index, 1);
      rerenderForm();
      return;
    }
    if (target.closest("#graph-save")) {
      host.store.updateItem(noteId, itemId, (entry) => {
        entry.kind = { type: "graph", data: normalizeGraph(graph) };
      });
      modal.close();
      host.refresh();
      host.notify("Graph saved.", "success");
      return;
    }
    if (target.closest("#graph-delete")) {
      openConfirm(host, {
        title: "Delete this graph?",
        message: "The graph block and its functions will be removed from the note.",
        confirmLabel: "Delete graph",
        danger: true,
        onConfirm: () => {
          host.store.removeItem(noteId, itemId);
          modal.close();
          host.refresh();
        },
      });
    }
  });

  updatePreview();
}

function graphFormHTML(graph: GraphData): string {
  const viewport = graph.viewport;
  return `<label class="field"><span>Title</span><input id="graph-title" type="text" value="${escapeHtml(graph.title)}"></label>
    <div class="section-line"><span>View window</span><select id="graph-preset" class="inline-select">
      <option value="standard">Standard</option><option value="trig">Trigonometric</option>
      <option value="unit">Unit circle</option><option value="calculus">Calculus</option>
    </select></div>
    <div class="field-grid four">
      <label class="field"><span>x min</span><input type="number" step="any" data-viewport="xMin" value="${viewport.xMin}"></label>
      <label class="field"><span>x max</span><input type="number" step="any" data-viewport="xMax" value="${viewport.xMax}"></label>
      <label class="field"><span>y min</span><input type="number" step="any" data-viewport="yMin" value="${viewport.yMin}"></label>
      <label class="field"><span>y max</span><input type="number" step="any" data-viewport="yMax" value="${viewport.yMax}"></label>
    </div>
    <div class="section-line"><span>Functions</span><button type="button" class="mini-button" data-add-collection="functions">${icon("plus", 12)} Add</button></div>
    <div class="entry-list">
      ${graph.functions.map((fn, index) => `<div class="entry-row function-entry">
        <input class="entry-label" data-collection="functions" data-index="${index}" data-field="label" value="${escapeHtml(fn.label)}" aria-label="Function label">
        <input class="entry-expression" data-collection="functions" data-index="${index}" data-field="expression" value="${escapeHtml(fn.expression)}" aria-label="Expression" placeholder="x^2">
        <input type="color" data-collection="functions" data-index="${index}" data-field="colorHex" value="${escapeHtml(normalizeHex(fn.colorHex))}" aria-label="Colour">
        <label class="check compact" title="Visible"><input type="checkbox" data-collection="functions" data-index="${index}" data-field="isVisible"${fn.isVisible ? " checked" : ""}> Show</label>
        <label class="check compact" title="Derivative"><input type="checkbox" data-collection="functions" data-index="${index}" data-field="showsDerivative"${fn.showsDerivative ? " checked" : ""}> f′</label>
        <button type="button" class="mini-button" data-remove-entry data-collection="functions" data-index="${index}" aria-label="Remove function">${icon("trash", 12)}</button>
      </div>`).join("")}
    </div>
    <div class="section-line"><span>Parameters</span><button type="button" class="mini-button" data-add-collection="parameters">${icon("plus", 12)} Add</button></div>
    <div class="entry-list">
      ${graph.parameters.map((parameter, index) => `<div class="entry-row parameter-entry">
        <input class="entry-label" data-collection="parameters" data-index="${index}" data-field="name" value="${escapeHtml(parameter.name)}" aria-label="Parameter name">
        <input type="number" step="any" data-collection="parameters" data-index="${index}" data-field="value" value="${parameter.value}" aria-label="Value" title="Value">
        <input type="number" step="any" data-collection="parameters" data-index="${index}" data-field="minimum" value="${parameter.minimum}" aria-label="Minimum" title="Min">
        <input type="number" step="any" data-collection="parameters" data-index="${index}" data-field="maximum" value="${parameter.maximum}" aria-label="Maximum" title="Max">
        <input type="number" step="any" data-collection="parameters" data-index="${index}" data-field="step" value="${parameter.step}" aria-label="Step" title="Step">
        <button type="button" class="mini-button" data-remove-entry data-collection="parameters" data-index="${index}" aria-label="Remove parameter">${icon("trash", 12)}</button>
      </div>`).join("") || `<p class="form-empty">No parameters. Add one to turn a value into a slider.</p>`}
    </div>
    <details class="editor-details">
      <summary>Implicit, parametric, and polar curves</summary>
      <div class="section-line"><span>Implicit equations</span><button type="button" class="mini-button" data-add-collection="implicitRelations">${icon("plus", 12)} Add</button></div>
      ${(graph.implicitRelations ?? []).map((relation, index) => `<div class="entry-row">
        <input class="entry-expression" data-collection="implicitRelations" data-index="${index}" data-field="equation" value="${escapeHtml(relation.equation)}" aria-label="Equation" placeholder="x^2 + y^2 = 25">
        <input type="color" data-collection="implicitRelations" data-index="${index}" data-field="colorHex" value="${escapeHtml(normalizeHex(relation.colorHex))}" aria-label="Colour">
        <label class="check compact"><input type="checkbox" data-collection="implicitRelations" data-index="${index}" data-field="isVisible"${relation.isVisible ? " checked" : ""}> Show</label>
        <button type="button" class="mini-button" data-remove-entry data-collection="implicitRelations" data-index="${index}" aria-label="Remove equation">${icon("trash", 12)}</button>
      </div>`).join("")}
      <div class="section-line"><span>Parametric curves</span><button type="button" class="mini-button" data-add-collection="parametricCurves">${icon("plus", 12)} Add</button></div>
      ${(graph.parametricCurves ?? []).map((curve, index) => `<div class="entry-row param-entry">
        <input class="entry-label" data-collection="parametricCurves" data-index="${index}" data-field="label" value="${escapeHtml(curve.label)}" aria-label="Curve label">
        <input data-collection="parametricCurves" data-index="${index}" data-field="xExpression" value="${escapeHtml(curve.xExpression)}" aria-label="x expression" placeholder="cos(t)">
        <input data-collection="parametricCurves" data-index="${index}" data-field="yExpression" value="${escapeHtml(curve.yExpression)}" aria-label="y expression" placeholder="sin(t)">
        <input type="number" step="any" data-collection="parametricCurves" data-index="${index}" data-field="tMin" value="${curve.tMin}" aria-label="t minimum">
        <input type="number" step="any" data-collection="parametricCurves" data-index="${index}" data-field="tMax" value="${curve.tMax}" aria-label="t maximum">
        <input type="color" data-collection="parametricCurves" data-index="${index}" data-field="colorHex" value="${escapeHtml(normalizeHex(curve.colorHex))}" aria-label="Colour">
        <label class="check compact"><input type="checkbox" data-collection="parametricCurves" data-index="${index}" data-field="isVisible"${curve.isVisible ? " checked" : ""}> Show</label>
        <button type="button" class="mini-button" data-remove-entry data-collection="parametricCurves" data-index="${index}" aria-label="Remove curve">${icon("trash", 12)}</button>
      </div>`).join("")}
      <div class="section-line"><span>Polar curves</span><button type="button" class="mini-button" data-add-collection="polarCurves">${icon("plus", 12)} Add</button></div>
      ${(graph.polarCurves ?? []).map((curve, index) => `<div class="entry-row param-entry">
        <input class="entry-label" data-collection="polarCurves" data-index="${index}" data-field="label" value="${escapeHtml(curve.label)}" aria-label="Curve label">
        <input class="entry-expression" data-collection="polarCurves" data-index="${index}" data-field="expression" value="${escapeHtml(curve.expression)}" aria-label="Polar expression" placeholder="1 + cos(x)">
        <input type="number" step="any" data-collection="polarCurves" data-index="${index}" data-field="thetaMin" value="${curve.thetaMin}" aria-label="θ minimum">
        <input type="number" step="any" data-collection="polarCurves" data-index="${index}" data-field="thetaMax" value="${curve.thetaMax}" aria-label="θ maximum">
        <input type="color" data-collection="polarCurves" data-index="${index}" data-field="colorHex" value="${escapeHtml(normalizeHex(curve.colorHex))}" aria-label="Colour">
        <label class="check compact"><input type="checkbox" data-collection="polarCurves" data-index="${index}" data-field="isVisible"${curve.isVisible ? " checked" : ""}> Show</label>
        <button type="button" class="mini-button" data-remove-entry data-collection="polarCurves" data-index="${index}" aria-label="Remove curve">${icon("trash", 12)}</button>
      </div>`).join("")}
    </details>
    <p class="hint">Expressions use x, t, or θ and the parameters above: for example <code>a x^2</code> or <code>sin(b x)</code>. Graph cards in the note can be panned by dragging and zoomed with the wheel.</p>`;
}

function presetViewport(preset: string): GraphData["viewport"] {
  switch (preset) {
    case "trig": return { xMin: -Math.PI * 2, xMax: Math.PI * 2, yMin: -3, yMax: 3 };
    case "unit": return { xMin: -2, xMax: 2, yMin: -2, yMax: 2 };
    case "calculus": return { xMin: -5, xMax: 5, yMin: -4, yMax: 6 };
    default: return { xMin: -10, xMax: 10, yMin: -6, yMax: 6 };
  }
}

function nextParameterName(graph: GraphData): string {
  const used = new Set(graph.parameters.map((parameter) => parameter.name));
  for (const character of "abcdefghijklmnopqrstuvwxyz") {
    if (character !== "x" && !used.has(character)) return character;
  }
  return "a";
}

// MARK: - Version history

export function openVersionHistory(host: DialogHost, noteId: string): void {
  const note = host.store.get(noteId);
  if (!note) return;
  let selectedId: string | null = note.versions[0]?.id ?? null;
  const modal = openModal(host, {
    title: "Version history",
    subtitle: `${note.versions.length} saved version${note.versions.length === 1 ? "" : "s"} · snapshots are kept in this browser`,
    body: `<div class="history-layout">
      <div class="history-side">
        <form class="history-save" id="history-save-form">
          <input id="history-label" type="text" placeholder="Name this version (optional)" aria-label="Version label">
          <button type="submit" class="secondary-button small">${icon("history", 13)} Save version</button>
        </form>
        <div class="version-list" id="version-list"></div>
      </div>
      <div class="history-diff" id="history-diff"></div>
    </div>`,
    footer: `<span class="hint">Restoring keeps the current state as a new version.</span><span class="foot-spacer"></span>
      <button type="button" class="secondary-button" data-modal-close>Close</button>
      <button type="button" class="primary-button" id="history-restore" disabled>Restore selected</button>`,
    wide: true,
    editor: true,
  });

  const list = () => modal.overlay.querySelector<HTMLElement>("#version-list");
  const diff = () => modal.overlay.querySelector<HTMLElement>("#history-diff");
  const restore = () => modal.overlay.querySelector<HTMLButtonElement>("#history-restore");

  const render = () => {
    const current = note.versions;
    if (list()) {
      list()!.innerHTML = current.length
        ? current.map((version) => `<button class="version-row${version.id === selectedId ? " is-active" : ""}" data-version-id="${escapeHtml(version.id)}">
            <span class="version-label">${escapeHtml(version.label ?? "Autosave")}</span>
            <span class="version-date">${escapeHtml(formatFullDate(version.savedAt))}</span>
            <span class="version-meta">${bodyOf(version.document).split(/\s+/).filter(Boolean).length} words</span>
          </button>`).join("")
        : `<p class="form-empty">No versions yet. Save one above, or keep typing; autosaves create history when the content changes.</p>`;
    }
    const selected = current.find((version) => version.id === selectedId);
    if (restore()) restore()!.disabled = !selected;
    if (!diff()) return;
    if (!selected) {
      diff()!.innerHTML = `<div class="diff-empty">Select a version to see what changed.</div>`;
      return;
    }
    const before = bodyOf(selected.document);
    const after = bodyOf(note.document);
    const lines = diffLines(before, after);
    const summary = diffSummary(lines);
    diff()!.innerHTML = `<div class="diff-head">
      <div><strong>${escapeHtml(selected.label ?? "Autosave")}</strong><span class="muted"> · ${escapeHtml(formatFullDate(selected.savedAt))}</span></div>
      <div class="diff-stats"><span class="diff-added">+${summary.added}</span><span class="diff-removed">−${summary.removed}</span></div>
    </div>
    <div class="diff-lines">${lines.map((line) => `<div class="diff-line is-${line.kind}"><span class="diff-sign">${line.kind === "added" ? "+" : line.kind === "removed" ? "−" : " "}</span><span>${escapeHtml(line.text) || " "}</span></div>`).join("")}</div>`;
  };

  modal.dialog.addEventListener("click", (event) => {
    const target = event.target as HTMLElement;
    const versionRow = target.closest<HTMLElement>("[data-version-id]");
    if (versionRow) {
      selectedId = versionRow.dataset.versionId ?? null;
      render();
      return;
    }
    if (target.closest("#history-restore") && selectedId) {
      const version = note.versions.find((entry) => entry.id === selectedId);
      openConfirm(host, {
        title: "Restore this version?",
        message: `The note will be replaced with the version from ${version ? formatFullDate(version.savedAt) : "this snapshot"}. The current text is kept as a new version first.`,
        confirmLabel: "Restore version",
        onConfirm: () => {
          host.store.restoreVersion(noteId, selectedId!);
          modal.close();
          host.refresh();
          host.notify("Version restored.", "success");
        },
      });
    }
  });

  modal.overlay.querySelector<HTMLFormElement>("#history-save-form")?.addEventListener("submit", (event) => {
    event.preventDefault();
    const input = modal.overlay.querySelector<HTMLInputElement>("#history-label");
    host.store.saveVersion(noteId, input?.value || undefined);
    if (input) input.value = "";
    selectedId = note.versions[0]?.id ?? selectedId;
    render();
    host.notify("Version saved.", "success");
  });

  render();
}

// MARK: - Settings

export function openSettingsDialog(host: DialogHost): void {
  const settings = host.store.settings;
  const modal = openModal(host, {
    title: "Settings",
    subtitle: "Display and local storage",
    body: `<div class="settings-layout">
      <section class="settings-section">
        <h3>Appearance</h3>
        <div class="field"><span>Theme</span>
          <div class="segmented" role="group" aria-label="Theme">
            <button data-theme-choice="system" class="${settings.theme === "system" ? "is-active" : ""}">System</button>
            <button data-theme-choice="light" class="${settings.theme === "light" ? "is-active" : ""}">Light</button>
            <button data-theme-choice="dark" class="${settings.theme === "dark" ? "is-active" : ""}">Dark</button>
          </div>
        </div>
        <label class="field"><span>Prose size <output id="prose-size-value">${settings.proseSize}px</output></span>
          <input id="setting-prose-size" type="range" min="15" max="23" step="1" value="${settings.proseSize}">
        </label>
        <label class="field"><span>Reading width <output id="reading-width-value">${settings.readingWidth}px</output></span>
          <input id="setting-reading-width" type="range" min="580" max="920" step="10" value="${settings.readingWidth}">
        </label>
        <div class="check-grid">
          <label class="check"><input id="setting-sidebar" type="checkbox"${settings.showSidebar ? " checked" : ""}> Show sidebar</label>
          <label class="check"><input id="setting-outline" type="checkbox"${settings.showOutline ? " checked" : ""}> Show outline by default</label>
        </div>
      </section>
      <section class="settings-section">
        <h3>Storage</h3>
        <p class="hint">Notes, images, and versions live in this browser's local storage. Export notes you want to keep outside the browser.</p>
        <p class="storage-line" id="storage-line">Calculating…</p>
        <button class="secondary-button small" id="settings-export-backup">${icon("download", 14)} Export library backup</button>
      </section>
      <section class="settings-section">
        <h3>Keyboard</h3>
        <dl class="shortcut-list">
          <dt><kbd>⌘K</kbd></dt><dd>Command palette</dd>
          <dt><kbd>⌘N</kbd></dt><dd>New note</dd>
          <dt><kbd>⌘S</kbd></dt><dd>Save a version</dd>
          <dt><kbd>⌘F</kbd></dt><dd>Find and replace in the note</dd>
          <dt><kbd>⌘M</kbd></dt><dd>Wrap the selection in inline math</dd>
          <dt><kbd>⌘B</kbd> / <kbd>⌘I</kbd></dt><dd>Bold / italic</dd>
        </dl>
      </section>
    </div>`,
    footer: `<span class="hint">Settings are saved with the library.</span><span class="foot-spacer"></span>
      <button type="button" class="primary-button" data-modal-close>Done</button>`,
    wide: true,
  });

  const storageLine = modal.overlay.querySelector<HTMLElement>("#storage-line");
  void (async () => {
    try {
      const estimate = await navigator.storage?.estimate?.();
      const used = estimate?.usage ?? 0;
      const quota = estimate?.quota ?? 0;
      const librarySize = new Blob([localStorage.getItem("inkdown-web-v1") ?? ""]).size;
      if (storageLine) {
        storageLine.textContent = `Library ${formatBytes(librarySize)}${quota ? ` · browser usage ${formatBytes(used)} of ${formatBytes(quota)}` : ""}`;
      }
    } catch {
      if (storageLine) storageLine.textContent = "Storage details are unavailable in this browser.";
    }
  })();

  modal.dialog.addEventListener("click", (event) => {
    const target = event.target as HTMLElement;
    const themeButton = target.closest<HTMLElement>("[data-theme-choice]");
    if (themeButton) {
      const theme = themeButton.dataset.themeChoice as "system" | "light" | "dark";
      host.store.updateSettings({ theme });
      host.refresh();
      modal.overlay.querySelectorAll("[data-theme-choice]").forEach((button) => {
        button.classList.toggle("is-active", (button as HTMLElement).dataset.themeChoice === theme);
      });
      return;
    }
    if (target.closest("#settings-export-backup")) {
      const backup = {
        exportedAt: new Date().toISOString(),
        app: "inkdown-web",
        notes: host.store.notes,
        folders: host.store.folders,
      };
      const blob = new Blob([JSON.stringify(backup, null, 2)], { type: "application/json" });
      const url = URL.createObjectURL(blob);
      const anchor = document.createElement("a");
      anchor.href = url;
      anchor.download = `inkdown-backup-${new Date().toISOString().slice(0, 10)}.json`;
      document.body.append(anchor);
      anchor.click();
      anchor.remove();
      setTimeout(() => URL.revokeObjectURL(url), 3000);
      host.notify("Library backup downloaded.", "success");
    }
  });

  modal.dialog.addEventListener("input", (event) => {
    const target = event.target as HTMLInputElement;
    if (target.id === "setting-prose-size") {
      const value = Number(target.value);
      host.store.updateSettings({ proseSize: value });
      document.documentElement.style.setProperty("--prose-size", `${value}px`);
      const output = modal.overlay.querySelector("#prose-size-value");
      if (output) output.textContent = `${value}px`;
    }
    if (target.id === "setting-reading-width") {
      const value = Number(target.value);
      host.store.updateSettings({ readingWidth: value });
      document.documentElement.style.setProperty("--reading-width", `${value}px`);
      const output = modal.overlay.querySelector("#reading-width-value");
      if (output) output.textContent = `${value}px`;
    }
  });

  modal.dialog.addEventListener("change", (event) => {
    const target = event.target as HTMLInputElement;
    if (target.id === "setting-sidebar") {
      host.store.updateSettings({ showSidebar: target.checked });
      host.refresh();
    }
    if (target.id === "setting-outline") {
      host.store.updateSettings({ showOutline: target.checked });
      host.refresh();
    }
  });
}

// MARK: - Search and replace

export function openSearchDialog(host: DialogHost): void {
  const modal = openModal(host, {
    title: "Search all notes",
    subtitle: "Search titles, text, tags, and folders. Replace across the whole library.",
    body: `<label class="search-dialog-field">${icon("search", 16)}<input id="global-search" type="search" placeholder="Search every note…" autocomplete="off" aria-label="Search every note"></label>
      <div class="replace-row">
        <label class="field"><span>Replace with</span><input id="global-replace" type="text" placeholder="Replacement text" autocomplete="off"></label>
        <button class="secondary-button" id="global-replace-all" disabled>Replace all</button>
      </div>
      <p class="search-status" id="search-status" aria-live="polite">Type to search.</p>
      <div class="search-results" id="search-results"></div>`,
    wide: true,
  });

  const input = modal.overlay.querySelector<HTMLInputElement>("#global-search");
  const replace = modal.overlay.querySelector<HTMLInputElement>("#global-replace");
  const results = modal.overlay.querySelector<HTMLElement>("#search-results");
  const status = modal.overlay.querySelector<HTMLElement>("#search-status");
  const replaceAllButton = modal.overlay.querySelector<HTMLButtonElement>("#global-replace-all");
  let currentResults: { note: NoteRecord; snippet: string; matches: number }[] = [];

  const run = debounce(() => {
    const query = input?.value ?? "";
    currentResults = host.store.search(query);
    if (status) {
      const total = currentResults.reduce((sum, result) => sum + result.matches, 0);
      status.textContent = query.trim()
        ? `${currentResults.length} note${currentResults.length === 1 ? "" : "s"} · ${total} match${total === 1 ? "" : "es"}`
        : "Type to search.";
    }
    if (replaceAllButton) replaceAllButton.disabled = !currentResults.length || !(replace?.value ?? "").length;
    if (results) {
      results.innerHTML = currentResults
        .slice(0, 50)
        .map(
          (result) => `<button class="search-result" data-search-note="${escapeHtml(result.note.document.id)}">
            <div class="search-result-head"><span>${escapeHtml(result.note.document.title)}</span><span class="search-result-meta">${result.note.folder || "Unfiled"} · ${result.matches}</span></div>
            <div class="search-result-snippet">${highlight(result.snippet, query)}</div>
          </button>`,
        )
        .join("");
    }
  }, 120);

  input?.addEventListener("input", run);
  replace?.addEventListener("input", run);

  results?.addEventListener("click", (event) => {
    const button = (event.target as Element).closest<HTMLElement>("[data-search-note]");
    if (button) {
      const id = button.dataset.searchNote ?? "";
      modal.close();
      host.openNote(id);
    }
  });

  modal.dialog.addEventListener("click", (event) => {
    if ((event.target as Element).closest("#global-replace-all")) {
      const query = input?.value ?? "";
      const replacement = replace?.value ?? "";
      if (!query) return;
      const pattern = new RegExp(query.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "gi");
      let changedNotes = 0;
      let replacements = 0;
      for (const note of host.store.activeNotes()) {
        const body = documentMarkdown(note.document);
        const matches = body.match(pattern)?.length ?? 0;
        if (!matches) continue;
        replacements += matches;
        changedNotes += 1;
        host.store.updateBody(note.document.id, body.replace(pattern, replacement), { persist: false });
      }
      host.store.persist();
      if (status) status.textContent = `Replaced ${replacements} occurrence${replacements === 1 ? "" : "s"} in ${changedNotes} note${changedNotes === 1 ? "" : "s"}.`;
      host.refresh();
      host.notify(`Replaced ${replacements} occurrence${replacements === 1 ? "" : "s"}.`, "success");
      run();
    }
  });

  input?.focus();
}

// MARK: - Note graph

export function openNoteGraph(host: DialogHost): void {
  const notes = host.store.activeNotes();
  const graph = buildNoteGraph(
    notes.map((note) => note.document),
    (id) => host.store.get(id)?.folder ?? "",
  );
  const width = 980;
  const height = 600;
  const positioned = layoutNoteGraph(graph, width, height);
  const modal = openModal(host, {
    title: "Note graph",
    subtitle: `${graph.nodes.length} notes · ${graph.edges.length} wiki-link${graph.edges.length === 1 ? "" : "s"} · click a node to open it`,
    body: graph.nodes.length
      ? `<div class="graph-view"><svg viewBox="0 0 ${width} ${height}" class="note-graph" role="img" aria-label="Note link graph">
          ${graph.edges.map((edge) => {
            const source = positioned.find((node) => node.id === edge.source);
            const target = positioned.find((node) => node.id === edge.target);
            if (!source || !target) return "";
            return `<line x1="${source.x.toFixed(1)}" y1="${source.y.toFixed(1)}" x2="${target.x.toFixed(1)}" y2="${target.y.toFixed(1)}" class="note-graph-edge"/>`;
          }).join("")}
          ${positioned.map((node) => `<g class="note-graph-node" data-graph-node="${escapeHtml(node.id)}" tabindex="0" role="button" aria-label="Open ${escapeHtml(node.title)}">
            <title>${escapeHtml(node.title)}${node.tags.length ? ` · #${escapeHtml(node.tags[0])}` : ""}</title>
            <circle cx="${node.x.toFixed(1)}" cy="${node.y.toFixed(1)}" r="${node.favorite ? 9 : 7}" fill="${nodeColor(node)}"/>
            <text x="${node.x.toFixed(1)}" y="${(node.y + 20).toFixed(1)}" text-anchor="middle" class="note-graph-label">${escapeHtml(truncate(node.title, 24))}</text>
          </g>`).join("")}
        </svg></div>`
      : `<div class="diff-empty">Create a note and link to another with <code>[[Note title]]</code> to grow the graph.</div>`,
    footer: `<span class="hint">Nodes are coloured by their first tag. Favourites are larger.</span><span class="foot-spacer"></span><button type="button" class="secondary-button" data-modal-close>Close</button>`,
    wide: true,
    editor: true,
  });
  const open = (id: string) => {
    if (!id) return;
    modal.close();
    host.openNote(id);
  };
  modal.dialog.addEventListener("click", (event) => {
    const node = (event.target as Element).closest<HTMLElement>("[data-graph-node]");
    if (node) open(node.dataset.graphNode ?? "");
  });
  modal.dialog.addEventListener("keydown", (event) => {
    if (event.key !== "Enter" && event.key !== " ") return;
    const node = (event.target as Element).closest<HTMLElement>("[data-graph-node]");
    if (node) {
      event.preventDefault();
      open(node.dataset.graphNode ?? "");
    }
  });
}

// MARK: - Command palette

export function openCommandPalette(host: DialogHost, commands: Command[]): void {
  const modal = openModal(host, {
    title: "Command palette",
    body: `<label class="palette-field">${icon("search", 16)}<input id="palette-input" type="text" placeholder="Type a command or note title…" autocomplete="off" aria-label="Command"></label>
      <div class="palette-list" id="palette-list" role="listbox" aria-label="Commands"></div>`,
  });
  const input = modal.overlay.querySelector<HTMLInputElement>("#palette-input");
  const list = modal.overlay.querySelector<HTMLElement>("#palette-list");
  let filtered = commands.slice(0, 30);
  let selected = 0;

  const render = () => {
    if (!list) return;
    list.innerHTML = filtered.length
      ? filtered.map((command, index) => `<button class="palette-row${index === selected ? " is-selected" : ""}" data-command-id="${escapeHtml(command.id)}" role="option" aria-selected="${index === selected}">
          <span>${escapeHtml(command.label)}</span>${command.hint ? `<span class="palette-hint">${escapeHtml(command.hint)}</span>` : ""}
        </button>`).join("")
      : `<p class="palette-empty">No commands match.</p>`;
  };

  const filter = () => {
    const query = (input?.value ?? "").trim().toLowerCase();
    filtered = commands
      .filter((command) => {
        const haystack = `${command.label} ${command.hint ?? ""} ${command.keywords ?? ""}`.toLowerCase();
        return !query || haystack.includes(query);
      })
      .slice(0, 30);
    selected = 0;
    render();
  };

  const execute = (command: Command | undefined) => {
    if (!command) return;
    modal.close();
    command.run();
  };

  input?.addEventListener("input", filter);
  input?.addEventListener("keydown", (event) => {
    if (event.key === "ArrowDown") {
      event.preventDefault();
      selected = Math.min(filtered.length - 1, selected + 1);
      render();
    } else if (event.key === "ArrowUp") {
      event.preventDefault();
      selected = Math.max(0, selected - 1);
      render();
    } else if (event.key === "Enter") {
      event.preventDefault();
      execute(filtered[selected]);
    }
  });
  list?.addEventListener("click", (event) => {
    const row = (event.target as Element).closest<HTMLElement>("[data-command-id]");
    if (!row) return;
    execute(commands.find((command) => command.id === row.dataset.commandId));
  });

  render();
  input?.focus();
}

// MARK: - Folder actions

export function openFolderMenu(host: DialogHost, folder: string): void {
  const modal = openModal(host, {
    title: folder,
    subtitle: `${host.store.folderNotes(folder).length} notes in this folder`,
    body: `<div class="folder-menu-list">
      <button class="folder-menu-item" id="folder-rename">${icon("pen", 15)} Rename folder</button>
      <button class="folder-menu-item" id="folder-subfolder">${icon("folder", 15)} New subfolder</button>
      <button class="folder-menu-item" id="folder-export">${icon("download", 15)} Export notes as Markdown</button>
      <button class="folder-menu-item danger" id="folder-delete">${icon("trash", 15)} Delete folder</button>
    </div>`,
    footer: `<button type="button" class="secondary-button" data-modal-close>Cancel</button>`,
  });

  const exportFolder = () => {
    const notes = host.store.folderNotes(folder);
    if (!notes.length) return;
    const content = notes
      .map((note) => `# ${note.document.title}\n\n${documentMarkdown(note.document)}`)
      .join("\n\n---\n\n");
    const blob = new Blob([content], { type: "text/markdown;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const anchor = document.createElement("a");
    anchor.href = url;
    anchor.download = `${folder.replace(/[\\/:*?"<>|]+/g, "-")}.md`;
    document.body.append(anchor);
    anchor.click();
    anchor.remove();
    setTimeout(() => URL.revokeObjectURL(url), 3000);
    host.notify(`Exported ${notes.length} notes.`, "success");
  };

  modal.dialog.addEventListener("click", (event) => {
    const target = event.target as HTMLElement;
    if (target.closest("#folder-rename")) {
      modal.close();
      openPrompt(host, {
        title: "Rename folder",
        label: "New folder name",
        value: folder,
        confirmLabel: "Rename",
        onSubmit: (value) => {
          host.store.renameFolder(folder, value);
          host.setFilter({ kind: "folder", value: value.trim() });
          host.notify("Folder renamed.", "success");
        },
      });
    }
    if (target.closest("#folder-subfolder")) {
      modal.close();
      openPrompt(host, {
        title: "New subfolder",
        label: "Subfolder name",
        confirmLabel: "Create",
        onSubmit: (value) => {
          const created = host.store.createFolder(`${folder}/${value}`);
          if (created) {
            host.setFilter({ kind: "folder", value: created });
            host.notify("Folder created.", "success");
          }
        },
      });
    }
    if (target.closest("#folder-export")) exportFolder();
    if (target.closest("#folder-delete")) {
      modal.close();
      openConfirm(host, {
        title: "Delete folder?",
        message: "The folder will be removed. Its notes stay in the library and move to Unfiled.",
        confirmLabel: "Delete folder",
        danger: true,
        onConfirm: () => {
          host.store.deleteFolder(folder);
          host.setFilter({ kind: "all" });
          host.notify("Folder deleted; notes moved to Unfiled.", "success");
        },
      });
    }
  });
}

// MARK: - Small helpers

function truncate(text: string, length: number): string {
  const characters = Array.from(text);
  return characters.length > length ? `${characters.slice(0, length - 1).join("")}…` : text;
}


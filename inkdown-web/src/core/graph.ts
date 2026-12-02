// Ported from InkdownCore/GraphModels.swift and
// Inkdown/Rendering/GraphRenderer.swift: sampling, discontinuity handling,
// implicit marching squares, roots/intersections, and an SVG plot.

import { escapeHTML } from "./inline";
import { cachedExpression, type CompiledExpression } from "./math";
import type { GraphData, GraphViewport, Vec2 } from "./types";

export interface GraphCurve {
  id: string;
  functionID: string;
  colorHex: string;
  isDerivative: boolean;
  points: Vec2[];
}

export type KeyPointKind = "root" | "intersection" | "yIntercept";

export interface GraphKeyPoint {
  id: string;
  point: Vec2;
  kind: KeyPointKind;
  functionIDs: string[];
}

export interface GraphSample {
  curves: GraphCurve[];
  keyPoints: GraphKeyPoint[];
  errors: string[];
}

const PARAMETER_COLORS = ["#2F6B4F", "#3D6B8C", "#A3543F", "#7D5A6B"];

export function parameterValues(graph: GraphData): Record<string, number> {
  const values: Record<string, number> = {};
  for (const parameter of graph.parameters) values[parameter.name] = parameter.value;
  return values;
}

export function graphErrors(graph: GraphData): string[] {
  const errors: string[] = [];
  for (const fn of graph.functions) {
    if (!fn.isVisible) continue;
    const compiled = cachedExpression(fn.expression);
    if (compiled.error) errors.push(`${fn.label || "f"}(x): ${compiled.error.message}`);
  }
  for (const relation of graph.implicitRelations ?? []) {
    if (!relation.isVisible) continue;
    const sides = relation.equation.split("=");
    if (sides.length !== 2) {
      errors.push(`${relation.equation}: use one “=”`);
      continue;
    }
    for (const side of sides) {
      const compiled = cachedExpression(side);
      if (compiled.error) errors.push(`${relation.equation}: ${compiled.error.message}`);
    }
  }
  for (const curve of graph.parametricCurves ?? []) {
    if (!curve.isVisible) continue;
    for (const source of [curve.xExpression, curve.yExpression]) {
      const compiled = cachedExpression(source);
      if (compiled.error) errors.push(`${curve.label || "p"}(t): ${compiled.error.message}`);
    }
  }
  for (const curve of graph.polarCurves ?? []) {
    if (!curve.isVisible) continue;
    const compiled = cachedExpression(curve.expression);
    if (compiled.error) errors.push(`r(θ): ${compiled.error.message}`);
  }
  return errors;
}

export function sampleGraph(graph: GraphData, sampleCount = 720): GraphSample {
  const viewport = normalizedViewport(graph.viewport);
  const parameters = parameterValues(graph);
  const count = Math.max(120, sampleCount);
  const curves: GraphCurve[] = [];
  const errors = graphErrors(graph);

  for (const fn of graph.functions) {
    if (!fn.isVisible) continue;
    const compiled = cachedExpression(fn.expression);
    if (!compiled.expression) continue;
    const runs = sampleFunction(compiled.expression, viewport, parameters, count);
    runs.forEach((run, index) => {
      curves.push({
        id: `${fn.id}-${index}`,
        functionID: fn.id,
        colorHex: fn.colorHex,
        isDerivative: false,
        points: run,
      });
    });
    if (fn.showsDerivative) {
      const derivativeRuns = sampleFunction(
        {
          source: fn.expression,
          evaluate: (x?: number, values: Record<string, number> = {}) => {
            if (x === undefined) return NaN;
            const step = Math.max(1e-6, Math.abs(x) * 1e-5);
            const lower = compiled.expression!.evaluate(x - step, values);
            const upper = compiled.expression!.evaluate(x + step, values);
            return (upper - lower) / (2 * step);
          },
        },
        viewport,
        parameters,
        count,
      );
      derivativeRuns.forEach((run, index) => {
        curves.push({
          id: `${fn.id}-d${index}`,
          functionID: fn.id,
          colorHex: fn.colorHex,
          isDerivative: true,
          points: run,
        });
      });
    }
  }

  for (const relation of graph.implicitRelations ?? []) {
    if (!relation.isVisible) continue;
    const segments = implicitSegments(relation.equation, viewport, parameters, 52);
    segments.forEach((segment, index) => {
      curves.push({
        id: `${relation.id}-i${index}`,
        functionID: relation.id,
        colorHex: relation.colorHex,
        isDerivative: false,
        points: segment,
      });
    });
  }

  for (const curve of graph.parametricCurves ?? []) {
    if (!curve.isVisible) continue;
    const xExpression = cachedExpression(curve.xExpression).expression;
    const yExpression = cachedExpression(curve.yExpression).expression;
    if (!xExpression || !yExpression) continue;
    const points: Vec2[] = [];
    const steps = count;
    for (let step = 0; step <= steps; step += 1) {
      const t = curve.tMin + ((curve.tMax - curve.tMin) * step) / steps;
      const values = { ...parameters, t };
      points.push({ x: xExpression.evaluate(undefined, values), y: yExpression.evaluate(undefined, values) });
    }
    polylineRuns(points, viewport).forEach((run, index) => {
      curves.push({
        id: `${curve.id}-p${index}`,
        functionID: curve.id,
        colorHex: curve.colorHex,
        isDerivative: false,
        points: run,
      });
    });
  }

  for (const curve of graph.polarCurves ?? []) {
    if (!curve.isVisible) continue;
    const expression = cachedExpression(curve.expression).expression;
    if (!expression) continue;
    const points: Vec2[] = [];
    const steps = count;
    for (let step = 0; step <= steps; step += 1) {
      const theta = curve.thetaMin + ((curve.thetaMax - curve.thetaMin) * step) / steps;
      const radius = expression.evaluate(theta, { ...parameters, x: theta, theta });
      points.push({ x: radius * Math.cos(theta), y: radius * Math.sin(theta) });
    }
    polylineRuns(points, viewport).forEach((run, index) => {
      curves.push({
        id: `${curve.id}-r${index}`,
        functionID: curve.id,
        colorHex: curve.colorHex,
        isDerivative: false,
        points: run,
      });
    });
  }

  return { curves, keyPoints: findKeyPoints(graph, viewport, parameters), errors };
}

function sampleFunction(
  expression: CompiledExpression,
  viewport: GraphViewport,
  parameters: Record<string, number>,
  count: number,
): Vec2[][] {
  const runs: Vec2[][] = [];
  let current: Vec2[] = [];
  let previousY: number | null = null;
  const span = viewport.yMax - viewport.yMin;
  for (let step = 0; step <= count; step += 1) {
    const x = viewport.xMin + ((viewport.xMax - viewport.xMin) * step) / count;
    const y = expression.evaluate(x, parameters);
    if (!Number.isFinite(y)) {
      if (current.length) runs.push(current);
      current = [];
      previousY = null;
      continue;
    }
    if (previousY !== null && Math.abs(y - previousY) > span * 2.5) {
      if (current.length) runs.push(current);
      current = [];
    }
    current.push({ x, y });
    previousY = y;
  }
  if (current.length) runs.push(current);
  return runs.filter((run) => run.length > 1);
}

function polylineRuns(points: Vec2[], viewport: GraphViewport): Vec2[][] {
  const runs: Vec2[][] = [];
  let current: Vec2[] = [];
  const span = Math.max(viewport.xMax - viewport.xMin, viewport.yMax - viewport.yMin);
  for (const point of points) {
    if (!Number.isFinite(point.x) || !Number.isFinite(point.y)) {
      if (current.length) runs.push(current);
      current = [];
      continue;
    }
    const previous = current[current.length - 1];
    if (previous && Math.hypot(point.x - previous.x, point.y - previous.y) > span * 2.5) {
      if (current.length) runs.push(current);
      current = [];
    }
    current.push(point);
  }
  if (current.length) runs.push(current);
  return runs.filter((run) => run.length > 1);
}

export function implicitSegments(
  equation: string,
  viewport: GraphViewport,
  parameters: Record<string, number> = {},
  gridCount = 52,
): Vec2[][] {
  const parts = equation.split("=");
  if (parts.length !== 2) return [];
  const left = cachedExpression(parts[0]).expression;
  const right = cachedExpression(parts[1]).expression;
  if (!left || !right) return [];
  const residual = (x: number, y: number) =>
    left.evaluate(undefined, { ...parameters, x, y }) - right.evaluate(undefined, { ...parameters, x, y });

  const count = Math.max(12, gridCount);
  const dx = (viewport.xMax - viewport.xMin) / count;
  const dy = (viewport.yMax - viewport.yMin) / count;
  const values: number[][] = [];
  for (let row = 0; row <= count; row += 1) {
    const y = viewport.yMin + dy * row;
    const line: number[] = [];
    for (let column = 0; column <= count; column += 1) {
      line.push(residual(viewport.xMin + dx * column, y));
    }
    values.push(line);
  }

  const segments: Vec2[][] = [];
  const crossing = (a: Vec2, b: Vec2, va: number, vb: number): Vec2 | null => {
    if (!Number.isFinite(va) || !Number.isFinite(vb)) return null;
    if ((va < 0 && vb < 0) || (va > 0 && vb > 0) || va === vb) return null;
    const t = va / (va - vb);
    return { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t };
  };

  for (let row = 0; row < count; row += 1) {
    for (let column = 0; column < count; column += 1) {
      const x0 = viewport.xMin + dx * column;
      const x1 = x0 + dx;
      const y0 = viewport.yMin + dy * row;
      const y1 = y0 + dy;
      const corners: Vec2[] = [
        { x: x0, y: y0 },
        { x: x1, y: y0 },
        { x: x1, y: y1 },
        { x: x0, y: y1 },
      ];
      const cornerValues = [
        values[row][column],
        values[row][column + 1],
        values[row + 1][column + 1],
        values[row + 1][column],
      ];
      const points: Vec2[] = [];
      for (let edge = 0; edge < 4; edge += 1) {
        const next = (edge + 1) % 4;
        const point = crossing(corners[edge], corners[next], cornerValues[edge], cornerValues[next]);
        if (point) points.push(point);
      }
      if (points.length === 2) {
        segments.push(points);
      } else if (points.length === 4) {
        segments.push([points[0], points[1]]);
        segments.push([points[2], points[3]]);
      }
    }
  }
  return segments;
}

function findKeyPoints(
  graph: GraphData,
  viewport: GraphViewport,
  parameters: Record<string, number>,
): GraphKeyPoint[] {
  const points: GraphKeyPoint[] = [];
  const functions = graph.functions
    .filter((fn) => fn.isVisible)
    .map((fn) => ({ fn, compiled: cachedExpression(fn.expression).expression }))
    .filter((entry): entry is { fn: (typeof graph.functions)[number]; compiled: CompiledExpression } => Boolean(entry.compiled));

  const steps = 480;
  for (const { fn, compiled } of functions) {
    let previousX = viewport.xMin;
    let previousY = compiled.evaluate(previousX, parameters);
    for (let step = 1; step <= steps; step += 1) {
      const x = viewport.xMin + ((viewport.xMax - viewport.xMin) * step) / steps;
      const y = compiled.evaluate(x, parameters);
      if (Number.isFinite(previousY) && Number.isFinite(y) && (previousY * y < 0 || y === 0)) {
        const root = y === 0 ? x : bisect(compiled, previousX, x, parameters);
        if (Number.isFinite(root)) {
          points.push({
            id: `${fn.id}-root-${step}`,
            point: { x: root, y: 0 },
            kind: "root",
            functionIDs: [fn.id],
          });
        }
      }
      previousX = x;
      previousY = y;
    }
    const intercept = compiled.evaluate(0, parameters);
    if (Number.isFinite(intercept)) {
      points.push({
        id: `${fn.id}-y`,
        point: { x: 0, y: intercept },
        kind: "yIntercept",
        functionIDs: [fn.id],
      });
    }
  }

  for (let first = 0; first < functions.length; first += 1) {
    for (let second = first + 1; second < functions.length; second += 1) {
      const a = functions[first];
      const b = functions[second];
      let previousX = viewport.xMin;
      let previous = a.compiled.evaluate(previousX, parameters) - b.compiled.evaluate(previousX, parameters);
      for (let step = 1; step <= steps; step += 1) {
        const x = viewport.xMin + ((viewport.xMax - viewport.xMin) * step) / steps;
        const value = a.compiled.evaluate(x, parameters) - b.compiled.evaluate(x, parameters);
        if (Number.isFinite(previous) && Number.isFinite(value) && previous * value < 0) {
          let low = previousX;
          let high = x;
          let lowValue = previous;
          for (let iteration = 0; iteration < 42; iteration += 1) {
            const middle = (low + high) / 2;
            const middleValue =
              a.compiled.evaluate(middle, parameters) - b.compiled.evaluate(middle, parameters);
            if (lowValue * middleValue <= 0) {
              high = middle;
            } else {
              low = middle;
              lowValue = middleValue;
            }
          }
          const root = (low + high) / 2;
          points.push({
            id: `${a.fn.id}-${b.fn.id}-${step}`,
            point: { x: root, y: a.compiled.evaluate(root, parameters) },
            kind: "intersection",
            functionIDs: [a.fn.id, b.fn.id],
          });
        }
        previousX = x;
        previous = value;
      }
    }
  }

  // De-duplicate markers that would overlap, and cap the number of labels.
  const deduped: GraphKeyPoint[] = [];
  for (const point of points) {
    if (!Number.isFinite(point.point.x) || !Number.isFinite(point.point.y)) continue;
    if (
      point.point.y < viewport.yMin - 1e-9 ||
      point.point.y > viewport.yMax + 1e-9 ||
      point.point.x < viewport.xMin - 1e-9 ||
      point.point.x > viewport.xMax + 1e-9
    ) {
      continue;
    }
    const duplicate = deduped.some(
      (existing) =>
        existing.kind === point.kind &&
        Math.hypot(existing.point.x - point.point.x, existing.point.y - point.point.y) <
          1e-6 * Math.max(1, viewport.xMax - viewport.xMin),
    );
    if (!duplicate) deduped.push(point);
    if (deduped.length >= 60) break;
  }
  return deduped;
}

function bisect(
  expression: CompiledExpression,
  low: number,
  high: number,
  parameters: Record<string, number>,
): number {
  let lowValue = expression.evaluate(low, parameters);
  for (let iteration = 0; iteration < 48; iteration += 1) {
    const middle = (low + high) / 2;
    const value = expression.evaluate(middle, parameters);
    if (!Number.isFinite(value)) return NaN;
    if (lowValue * value <= 0) {
      high = middle;
    } else {
      low = middle;
      lowValue = value;
    }
  }
  return (low + high) / 2;
}

// MARK: - SVG

const SVG_WIDTH = 720;
const SVG_HEIGHT = 420;

export function graphSVG(graph: GraphData, graphId = "graph"): string {
  const sample = sampleGraph(graph);
  const viewport = normalizedViewport(graph.viewport);
  const plot = { x: 58, y: 24, w: SVG_WIDTH - 58 - 26, h: SVG_HEIGHT - 24 - 48 };
  const x = (value: number) => plot.x + ((value - viewport.xMin) / (viewport.xMax - viewport.xMin)) * plot.w;
  const y = (value: number) => plot.y + (1 - (value - viewport.yMin) / (viewport.yMax - viewport.yMin)) * plot.h;
  const clipId = `graph-clip-${graphId.replace(/[^A-Za-z0-9_-]/g, "")}`;
  const parts: string[] = [
    `<svg class="graph-svg" viewBox="0 0 ${SVG_WIDTH} ${SVG_HEIGHT}" role="img" aria-label="${escapeHTML(graph.title || "Function graph")}" data-graph-svg="${escapeHTML(graphId)}">`,
    `<title>${escapeHTML(graph.title || "Function graph")}</title>`,
    `<defs><clipPath id="${clipId}"><rect x="${plot.x}" y="${plot.y}" width="${plot.w}" height="${plot.h}"/></clipPath></defs>`,
  ];

  for (const tick of ticks(viewport.xMin, viewport.xMax)) {
    const px = x(tick.value);
    parts.push(`<line x1="${px}" y1="${plot.y}" x2="${px}" y2="${plot.y + plot.h}" class="${tick.zero ? "graph-axis" : "graph-grid"}"/>`);
    parts.push(`<text x="${px}" y="${plot.y + plot.h + 20}" text-anchor="middle" class="axis-label">${escapeHTML(tick.label)}</text>`);
  }
  for (const tick of ticks(viewport.yMin, viewport.yMax)) {
    const py = y(tick.value);
    parts.push(`<line x1="${plot.x}" y1="${py}" x2="${plot.x + plot.w}" y2="${py}" class="${tick.zero ? "graph-axis" : "graph-grid"}"/>`);
    parts.push(`<text x="${plot.x - 10}" y="${py + 4}" text-anchor="end" class="axis-label">${escapeHTML(tick.label)}</text>`);
  }
  parts.push(`<rect x="${plot.x}" y="${plot.y}" width="${plot.w}" height="${plot.h}" fill="none" class="graph-frame"/>`);

  parts.push(`<g clip-path="url(#${clipId})">`);
  for (const curve of sample.curves) {
    if (curve.points.length < 2) continue;
    const path = curve.points
      .map((point, index) => `${index === 0 ? "M" : "L"}${x(point.x).toFixed(2)},${y(point.y).toFixed(2)}`)
      .join("");
    const dash = curve.isDerivative ? ' stroke-dasharray="5 4" opacity="0.75"' : "";
    parts.push(
      `<path d="${path}" fill="none" stroke="${curve.colorHex}" stroke-width="2.2" stroke-linejoin="round" stroke-linecap="round"${dash}/>`,
    );
  }
  parts.push("</g>");

  sample.keyPoints.slice(0, 24).forEach((point) => {
    const px = x(point.point.x);
    const py = y(point.point.y);
    const color = point.kind === "intersection" ? "#A3543F" : point.kind === "root" ? "#2F6B4F" : "#3D6B8C";
    parts.push(`<circle cx="${px}" cy="${py}" r="3.4" fill="${color}" stroke="var(--paper)" stroke-width="1.4"/>`);
    parts.push(
      `<text x="${px + 7}" y="${py - 7}" class="graph-point-label">${escapeHTML(formatPoint(point.point))}</text>`,
    );
  });

  if (sample.errors.length) {
    parts.push(
      `<text x="${plot.x + plot.w / 2}" y="${plot.y + plot.h / 2}" text-anchor="middle" class="graph-error">${escapeHTML(sample.errors[0])}</text>`,
    );
  }

  parts.push("</svg>");
  return parts.join("");
}

export function graphParameterMarkup(graph: GraphData, graphId: string): string {
  if (!graph.parameters.length) return "";
  const rows = graph.parameters.map((parameter, index) => {
    const color = PARAMETER_COLORS[index % PARAMETER_COLORS.length];
    return `<label class="graph-parameter" style="--parameter-color:${color}">
      <span class="parameter-name">${escapeHTML(parameter.name)}</span>
      <input type="range" min="${parameter.minimum}" max="${parameter.maximum}" step="${parameter.step}" value="${parameter.value}" data-graph-param="${index}" data-graph-id="${escapeHTML(graphId)}" aria-label="Parameter ${escapeHTML(parameter.name)}">
      <output>${escapeHTML(formatPoint({ x: parameter.value, y: 0 }).split(",")[0].replace("(", ""))}</output>
    </label>`;
  });
  return `<div class="graph-parameters">${rows.join("")}</div>`;
}

function ticks(min: number, max: number): { value: number; label: string; zero: boolean }[] {
  const span = max - min;
  if (!Number.isFinite(span) || span <= 0) return [];
  const rawStep = span / 7;
  const magnitude = 10 ** Math.floor(Math.log10(rawStep));
  const normalized = rawStep / magnitude;
  const step = (normalized <= 1 ? 1 : normalized <= 2 ? 2 : normalized <= 5 ? 5 : 10) * magnitude;
  const result: { value: number; label: string; zero: boolean }[] = [];
  const start = Math.ceil(min / step) * step;
  for (let value = start; value <= max + step * 1e-6 && result.length < 20; value += step) {
    const clean = Math.abs(value) < step * 1e-8 ? 0 : value;
    result.push({ value: clean, label: formatTick(clean, step), zero: clean === 0 });
  }
  return result;
}

function formatTick(value: number, step: number): string {
  const decimals = Math.max(0, Math.min(6, -Math.floor(Math.log10(step)) + (step < 1 ? 0 : 0)));
  if (Math.abs(value) >= 10000 || (Math.abs(value) < 0.001 && value !== 0)) {
    return value.toExponential(1);
  }
  return Number(value.toFixed(decimals)).toString();
}

function formatPoint(point: Vec2): string {
  const format = (value: number) => {
    if (Math.abs(value) >= 1000 || (Math.abs(value) < 0.001 && value !== 0)) {
      return value.toExponential(1);
    }
    return Number(value.toFixed(3)).toString();
  };
  return `(${format(point.x)}, ${format(point.y)})`;
}

function normalizedViewport(viewport: GraphViewport): GraphViewport {
  let { xMin, xMax, yMin, yMax } = viewport;
  if (![xMin, xMax, yMin, yMax].every(Number.isFinite)) {
    xMin = -10; xMax = 10; yMin = -6; yMax = 6;
  }
  if (xMax <= xMin) xMax = xMin + 1;
  if (yMax <= yMin) yMax = yMin + 1;
  return { xMin, xMax, yMin, yMax };
}

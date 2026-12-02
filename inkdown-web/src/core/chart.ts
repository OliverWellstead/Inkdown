// Ported from Inkdown/Rendering/ChartRenderer.swift. Fourteen chart types are
// drawn as responsive SVG so notes stay crisp at any zoom and print cleanly.

import { escapeHTML } from "./inline";
import { evaluateExpression } from "./math";
import {
  CHART_PALETTE,
  type ChartAxisRange,
  type ChartData,
  type ChartKind,
  type ChartSeries,
  chartKindName,
} from "./types";

const WIDTH = 720;
const HEIGHT = 430;

interface Point {
  x: number;
  y: number;
}

export function evaluatedValues(series: ChartSeries, count: number, labels: number): number[] {
  return Array.from({ length: count }, (_, index) => {
    let value = series.values[index] ?? 0;
    if (series.expressions?.[index]?.trim()) {
      const result = evaluateExpression(series.expressions[index], index + 1, {
        x: index + 1,
        i: index,
        n: labels,
      });
      if (Number.isFinite(result)) value = result;
    }
    return Number.isFinite(value) ? value : 0;
  });
}

export interface PreparedChart {
  chart: ChartData;
  series: ChartSeries[];
  labels: string[];
  count: number;
}

export function prepareChart(chart: ChartData): PreparedChart {
  const labels = chart.labels.length
    ? chart.labels.slice()
    : chart.series[0]?.values.map((_, index) => String(index + 1)) ?? [];
  const count = Math.max(labels.length, ...chart.series.map((series) => series.values.length), 0);
  while (labels.length < count) labels.push(String(labels.length + 1));
  const series = chart.series.map((entry) => ({
    ...entry,
    values: evaluatedValues(entry, count, labels.length),
  }));
  return { chart: { ...chart, labels, series }, series, labels, count };
}

export function chartHasContent(chart: ChartData): boolean {
  return chart.series.some((series) => series.values.some((value) => Number.isFinite(value)));
}

export function chartSVG(input: ChartData): string {
  const prepared = prepareChart(input);
  const { chart, labels, count } = prepared;
  const title = chart.title || "Untitled chart";
  const legend = chart.showLegend && chart.series.length > 0 && chart.kind !== "pie" && chart.kind !== "donut";

  if (!count || !chartHasContent(chart)) {
    return `<svg class="chart-svg" viewBox="0 0 ${WIDTH} ${HEIGHT}" role="img" aria-label="${escapeHTML(title)}">
      <rect x="0" y="0" width="${WIDTH}" height="${HEIGHT}" fill="none"/>
      <text x="${WIDTH / 2}" y="${HEIGHT / 2}" text-anchor="middle" class="chart-empty">Add values to see this chart</text>
    </svg>`;
  }

  if (chart.kind === "pie" || chart.kind === "donut") {
    return pieChart(chart, labels, title);
  }

  const top = legend ? 54 : 26;
  const left = 64;
  const right = chart.secondarySeriesIDs?.length ? 72 : 28;
  const bottom = 64;
  const plot = { x: left, y: top, w: WIDTH - left - right, h: HEIGHT - top - bottom };

  const parts: string[] = [];
  parts.push(`<svg class="chart-svg" viewBox="0 0 ${WIDTH} ${HEIGHT}" role="img" aria-label="${escapeHTML(title)}">`);
  parts.push(`<title>${escapeHTML(title)}</title>`);

  if (chart.kind === "horizontalBar") {
    parts.push(cartesianChart(chart, labels, count, plot, "horizontal"));
  } else if (chart.kind === "boxPlot") {
    parts.push(boxPlot(chart, plot));
  } else {
    parts.push(cartesianChart(chart, labels, count, plot, "vertical"));
  }

  if (legend) parts.push(legendMarkup(chart, labels.length));
  parts.push("</svg>");
  return parts.join("");
}

function cartesianChart(
  chart: ChartData,
  labels: string[],
  count: number,
  plot: { x: number; y: number; w: number; h: number },
  orientation: "vertical" | "horizontal",
): string {
  const parts: string[] = [];
  const secondaryIds = new Set(chart.secondarySeriesIDs ?? []);
  const primary = chart.series.filter((series) => !secondaryIds.has(series.id));
  const secondary = chart.series.filter((series) => secondaryIds.has(series.id));

  const stacked = chart.kind === "stackedBar" || chart.kind === "stackedArea";
  const cumulative = Array.from({ length: count }, () => 0);

  const valueCandidates: number[] = [0];
  for (const series of primary) {
    for (let index = 0; index < count; index += 1) {
      let value = series.values[index] ?? 0;
      if (stacked) {
        cumulative[index] += value;
        value = cumulative[index];
      }
      valueCandidates.push(value);
    }
  }
  for (const series of chart.series) {
    valueCandidates.push(...series.values);
    for (const bar of chart.errorBars ?? []) {
      if (bar.seriesID === series.id) valueCandidates.push(...bar.lower, ...bar.upper);
    }
  }

  const range = axisRange(valueCandidates, chart.yAxisRange, chart.logarithmicY === true);
  const scaleY = (value: number) => valueToY(value, range, plot, chart.logarithmicY === true);
  const baseline = scaleY(clampToRange(0, range, chart.logarithmicY === true));

  let secondaryRange: ChartAxisRange | null = null;
  if (secondary.length) {
    const candidates = [0, ...secondary.flatMap((series) => series.values)];
    secondaryRange = axisRange(candidates, undefined, false);
  }
  const scaleSecondary = (value: number) =>
    valueToY(value, secondaryRange ?? { min: 0, max: 1 }, plot, false);

  const band = plot.w / Math.max(1, count);
  const categoryX = (index: number) =>
    chart.kind === "bar" || chart.kind === "stackedBar"
      ? plot.x + band * (index + 0.5)
      : count === 1
        ? plot.x + plot.w / 2
        : plot.x + (index / (count - 1)) * plot.w;

  if (orientation === "horizontal") {
    parts.push(horizontalGrid(chart, labels, count, plot, range));
  } else {
    parts.push(verticalGrid(chart, labels, count, plot, range, categoryX));
  }

  // Areas and stacked areas sit under lines and bars.
  if (chart.kind === "area" || chart.kind === "stackedArea") {
    if (chart.kind === "stackedArea") {
      let below = Array.from({ length: count }, () => 0);
      chart.series.forEach((series, seriesIndex) => {
        const tops = Array.from({ length: count }, (_, index) => {
          const value = series.values[index] ?? 0;
          below[index] += value;
          return below[index];
        });
        const upper = tops.map((value, index) => `${categoryX(index)},${scaleY(value)}`);
        const lower = below
          .slice()
          .map((value, index) => ({ value: value - (series.values[index] ?? 0), index }))
          .reverse()
          .map(({ value, index }) => `${categoryX(index)},${scaleY(value)}`);
        parts.push(
          `<path d="M${upper.join("L")}L${lower.join("L")}Z" fill="${series.colorHex}" fill-opacity="0.28" stroke="none"/>`,
        );
        parts.push(
          `<path d="M${upper.join("L")}" fill="none" stroke="${series.colorHex}" stroke-width="2" stroke-linejoin="round"/>`,
        );
        void seriesIndex;
      });
    } else {
      for (const series of primary) {
        const points = series.values.map((value, index) => [categoryX(index), scaleY(value)] as const);
        const path = `M${points.map(([x, y]) => `${x},${y}`).join("L")}L${categoryX(count - 1)},${baseline}L${categoryX(0)},${baseline}Z`;
        parts.push(`<path d="${path}" fill="${series.colorHex}" fill-opacity="0.22" stroke="none"/>`);
        parts.push(
          `<path d="M${points.map(([x, y]) => `${x},${y}`).join("L")}" fill="none" stroke="${series.colorHex}" stroke-width="2" stroke-linejoin="round"/>`,
        );
      }
    }
  }

  // Bars.
  if (chart.kind === "bar" || chart.kind === "stackedBar" || chart.kind === "histogram") {
    const seriesCount = Math.max(1, primary.length);
    const groupWidth = band * 0.72;
    const barWidth = chart.kind === "stackedBar" ? groupWidth : groupWidth / seriesCount;
    const stacks = Array.from({ length: count }, () => 0);
    primary.forEach((series, seriesIndex) => {
      series.values.forEach((value, index) => {
        const x = chart.kind === "stackedBar"
          ? categoryX(index) - groupWidth / 2
          : categoryX(index) - groupWidth / 2 + barWidth * seriesIndex;
        let start = 0;
        let end = value;
        if (chart.kind === "stackedBar") {
          start = stacks[index];
          end = start + value;
          stacks[index] = end;
        }
        const y = scaleY(Math.max(start, end));
        const height = Math.abs(scaleY(start) - scaleY(end));
        parts.push(
          `<rect x="${x.toFixed(2)}" y="${y.toFixed(2)}" width="${Math.max(1, barWidth - 1).toFixed(2)}" height="${Math.max(0.5, height).toFixed(2)}" rx="2" fill="${series.colorHex}"/>`,
        );
      });
    });
  }

  // Horizontal bars.
  if (chart.kind === "horizontalBar") {
    const bandHeight = plot.h / Math.max(1, count);
    const groupHeight = bandHeight * 0.72;
    const barHeight = groupHeight / Math.max(1, primary.length);
    primary.forEach((series, seriesIndex) => {
      series.values.forEach((value, index) => {
        const zeroX = valueToX(0, range, plot, false);
        const valueX = valueToX(value, range, plot, chart.logarithmicX === true);
        const y = plot.y + bandHeight * index + (bandHeight - groupHeight) / 2 + barHeight * seriesIndex;
        parts.push(
          `<rect x="${Math.min(zeroX, valueX).toFixed(2)}" y="${y.toFixed(2)}" width="${Math.max(1, Math.abs(valueX - zeroX)).toFixed(2)}" height="${Math.max(1, barHeight - 1).toFixed(2)}" rx="2" fill="${series.colorHex}"/>`,
        );
      });
    });
  }

  // Lines, steps, and dots.
  if (
    chart.kind === "line" ||
    chart.kind === "smoothLine" ||
    chart.kind === "stepLine" ||
    chart.kind === "scatter" ||
    chart.kind === "dotPlot"
  ) {
    for (const series of primary) {
      const points: Point[] = series.values.map((value, index) => ({
        x: categoryX(index),
        y: scaleY(value),
      }));
      if (chart.kind === "smoothLine") {
        parts.push(
          `<path d="${smoothPath(points)}" fill="none" stroke="${series.colorHex}" stroke-width="2.2" stroke-linejoin="round"/>`,
        );
      } else if (chart.kind === "stepLine") {
        const steps: string[] = [];
        points.forEach((point, index) => {
          if (index === 0) steps.push(`M${point.x},${point.y}`);
          else {
            steps.push(`H${point.x}`);
            steps.push(`V${point.y}`);
          }
        });
        parts.push(
          `<path d="${steps.join("")}" fill="none" stroke="${series.colorHex}" stroke-width="2.2" stroke-linejoin="round"/>`,
        );
      } else if (chart.kind !== "scatter" && chart.kind !== "dotPlot") {
        parts.push(
          `<path d="M${points.map((point) => `${point.x},${point.y}`).join("L")}" fill="none" stroke="${series.colorHex}" stroke-width="2.2" stroke-linejoin="round"/>`,
        );
      }
      if (chart.kind === "scatter" || chart.kind === "dotPlot") {
        for (const point of points) {
          parts.push(`<circle cx="${point.x}" cy="${point.y}" r="${chart.kind === "dotPlot" ? 5 : 4}" fill="${series.colorHex}" fill-opacity="0.85"/>`);
        }
      }
    }
  }

  // Secondary series use the right-hand scale and a dashed stroke.
  if (secondary.length) {
    for (const series of secondary) {
      const points = series.values.map((value, index) => ({
        x: categoryX(index),
        y: scaleSecondary(value),
      }));
      parts.push(
        `<path d="M${points.map((point) => `${point.x},${point.y}`).join("L")}" fill="none" stroke="${series.colorHex}" stroke-width="2" stroke-dasharray="5 4"/>`,
      );
      for (const point of points) {
        parts.push(`<circle cx="${point.x}" cy="${point.y}" r="2.6" fill="${series.colorHex}"/>`);
      }
    }
    if (secondaryRange) parts.push(secondaryAxis(plot, secondaryRange));
  }

  // Trend line for the selected primary series.
  if (chart.trendLine) {
    const series = chart.series[chart.trendLine.seriesIndex];
    const values = trendValues(series?.values ?? [], chart.trendLine.kind);
    if (values.length) {
      const points = values.map((value, index) => ({
        x: categoryX(index),
        y: scaleY(value),
      }));
      parts.push(
        `<path d="M${points.map((point) => `${point.x},${point.y}`).join("L")}" fill="none" stroke="${chart.series[chart.trendLine.seriesIndex]?.colorHex ?? "#666"}" stroke-width="1.6" stroke-dasharray="7 5" opacity="0.8"/>`,
      );
    }
  }

  // Error bars.
  for (const bar of chart.errorBars ?? []) {
    const series = chart.series.find((entry) => entry.id === bar.seriesID);
    if (!series) continue;
    for (let index = 0; index < count; index += 1) {
      const lower = bar.lower[index];
      const upper = bar.upper[index];
      if (!Number.isFinite(lower) || !Number.isFinite(upper)) continue;
      const x = categoryX(index);
      const y1 = scaleY(lower);
      const y2 = scaleY(upper);
      parts.push(
        `<path d="M${x},${y1}V${y2}M${x - 4},${y1}H${x + 4}M${x - 4},${y2}H${x + 4}" stroke="${series.colorHex}" stroke-width="1.2" fill="none"/>`,
      );
    }
  }

  // Point annotations.
  for (const annotation of chart.annotations ?? []) {
    const series = chart.series[annotation.seriesIndex];
    const value = series?.values[annotation.pointIndex];
    if (value === undefined) continue;
    const x = categoryX(annotation.pointIndex);
    const y = scaleY(value);
    parts.push(`<circle cx="${x}" cy="${y}" r="3" fill="${series.colorHex}"/>`);
    parts.push(
      `<text x="${x + 6}" y="${y - 6}" class="chart-annotation">${escapeHTML(annotation.text)}</text>`,
    );
  }

  if (chart.kind === "horizontalBar") {
    parts.push(xAxisTicks(range, plot, chart.logarithmicX === true));
  }

  return parts.join("");
}

function verticalGrid(
  chart: ChartData,
  labels: string[],
  count: number,
  plot: { x: number; y: number; w: number; h: number },
  range: ChartAxisRange,
  categoryX: (index: number) => number,
): string {
  const parts: string[] = [];
  const ticks = axisTicks(range, 5, chart.logarithmicY === true);
  for (const tick of ticks) {
    const y = valueToY(tick, range, plot, chart.logarithmicY === true);
    parts.push(`<line x1="${plot.x}" y1="${y}" x2="${plot.x + plot.w}" y2="${y}" class="grid-line"/>`);
    parts.push(
      `<text x="${plot.x - 10}" y="${y + 4}" text-anchor="end" class="axis-label">${escapeHTML(formatNumber(tick))}</text>`,
    );
  }
  parts.push(`<line x1="${plot.x}" y1="${plot.y}" x2="${plot.x}" y2="${plot.y + plot.h}" class="axis-line"/>`);
  parts.push(`<line x1="${plot.x}" y1="${plot.y + plot.h}" x2="${plot.x + plot.w}" y2="${plot.y + plot.h}" class="axis-line"/>`);

  const step = Math.max(1, Math.ceil(count / 9));
  labels.forEach((label, index) => {
    if (index % step !== 0 && index !== count - 1) return;
    const x = categoryX(index);
    parts.push(
      `<text x="${x}" y="${plot.y + plot.h + 22}" text-anchor="middle" class="axis-label">${escapeHTML(truncate(label, 12))}</text>`,
    );
  });

  if (chart.xAxisLabel) {
    parts.push(
      `<text x="${plot.x + plot.w / 2}" y="${plot.y + plot.h + 50}" text-anchor="middle" class="axis-title">${escapeHTML(chart.xAxisLabel)}</text>`,
    );
  }
  if (chart.yAxisLabel) {
    const x = 16;
    const y = plot.y + plot.h / 2;
    parts.push(
      `<text x="${x}" y="${y}" transform="rotate(-90 ${x} ${y})" text-anchor="middle" class="axis-title">${escapeHTML(chart.yAxisLabel)}</text>`,
    );
  }
  return parts.join("");
}

function horizontalGrid(
  chart: ChartData,
  labels: string[],
  count: number,
  plot: { x: number; y: number; w: number; h: number },
  range: ChartAxisRange,
): string {
  const parts: string[] = [];
  const ticks = axisTicks(range, 5, chart.logarithmicX === true);
  for (const tick of ticks) {
    const x = valueToX(tick, range, plot, chart.logarithmicX === true);
    parts.push(`<line x1="${x}" y1="${plot.y}" x2="${x}" y2="${plot.y + plot.h}" class="grid-line"/>`);
  }
  parts.push(xAxisTicks(range, plot, chart.logarithmicX === true));

  const bandHeight = plot.h / Math.max(1, count);
  const step = Math.max(1, Math.ceil(count / 10));
  labels.forEach((label, index) => {
    if (index % step !== 0 && index !== count - 1) return;
    const y = plot.y + bandHeight * (index + 0.5);
    parts.push(
      `<text x="${plot.x - 10}" y="${y + 4}" text-anchor="end" class="axis-label">${escapeHTML(truncate(label, 14))}</text>`,
    );
  });
  if (chart.xAxisLabel) {
    parts.push(
      `<text x="${plot.x + plot.w / 2}" y="${plot.y + plot.h + 50}" text-anchor="middle" class="axis-title">${escapeHTML(chart.xAxisLabel)}</text>`,
    );
  }
  if (chart.yAxisLabel) {
    const x = 16;
    const y = plot.y + plot.h / 2;
    parts.push(
      `<text x="${x}" y="${y}" transform="rotate(-90 ${x} ${y})" text-anchor="middle" class="axis-title">${escapeHTML(chart.yAxisLabel)}</text>`,
    );
  }
  return parts.join("");
}

function xAxisTicks(range: ChartAxisRange, plot: { x: number; y: number; w: number; h: number }, log: boolean): string {
  const parts: string[] = [];
  for (const tick of axisTicks(range, 6, log)) {
    const x = valueToX(tick, range, plot, log);
    parts.push(
      `<text x="${x}" y="${plot.y + plot.h + 22}" text-anchor="middle" class="axis-label">${escapeHTML(formatNumber(tick))}</text>`,
    );
  }
  parts.push(`<line x1="${plot.x}" y1="${plot.y}" x2="${plot.x}" y2="${plot.y + plot.h}" class="axis-line"/>`);
  parts.push(`<line x1="${plot.x}" y1="${plot.y + plot.h}" x2="${plot.x + plot.w}" y2="${plot.y + plot.h}" class="axis-line"/>`);
  return parts.join("");
}

function secondaryAxis(plot: { x: number; y: number; w: number; h: number }, range: ChartAxisRange): string {
  const parts: string[] = [];
  for (const tick of axisTicks(range, 4, false)) {
    const y = valueToY(tick, range, plot, false);
    parts.push(
      `<text x="${plot.x + plot.w + 10}" y="${y + 4}" text-anchor="start" class="axis-label axis-secondary">${escapeHTML(formatNumber(tick))}</text>`,
    );
  }
  parts.push(
    `<line x1="${plot.x + plot.w}" y1="${plot.y}" x2="${plot.x + plot.w}" y2="${plot.y + plot.h}" class="axis-line axis-secondary"/>`,
  );
  return parts.join("");
}

function boxPlot(chart: ChartData, plot: { x: number; y: number; w: number; h: number }): string {
  const all = chart.series.flatMap((series) => series.values).filter(Number.isFinite);
  if (!all.length) return "";
  const range = axisRange(all, chart.yAxisRange, false);
  const parts: string[] = [];
  for (const tick of axisTicks(range, 5, false)) {
    const y = valueToY(tick, range, plot, false);
    parts.push(`<line x1="${plot.x}" y1="${y}" x2="${plot.x + plot.w}" y2="${y}" class="grid-line"/>`);
    parts.push(`<text x="${plot.x - 10}" y="${y + 4}" text-anchor="end" class="axis-label">${escapeHTML(formatNumber(tick))}</text>`);
  }
  const band = plot.w / Math.max(1, chart.series.length);
  chart.series.forEach((series, index) => {
    const values = series.values.filter(Number.isFinite).sort((a, b) => a - b);
    if (!values.length) return;
    const q1 = quantile(values, 0.25);
    const median = quantile(values, 0.5);
    const q3 = quantile(values, 0.75);
    const iqr = q3 - q1;
    const low = Math.max(values[0], q1 - iqr * 1.5);
    const high = Math.min(values[values.length - 1], q3 + iqr * 1.5);
    const cx = plot.x + band * (index + 0.5);
    const half = Math.min(36, band * 0.3);
    const yLow = valueToY(low, range, plot, false);
    const yHigh = valueToY(high, range, plot, false);
    const yQ1 = valueToY(q1, range, plot, false);
    const yQ3 = valueToY(q3, range, plot, false);
    const yMedian = valueToY(median, range, plot, false);
    parts.push(`<line x1="${cx}" y1="${yHigh}" x2="${cx}" y2="${yLow}" stroke="${series.colorHex}" stroke-width="1.5"/>`);
    parts.push(`<line x1="${cx - half * 0.5}" y1="${yHigh}" x2="${cx + half * 0.5}" y2="${yHigh}" stroke="${series.colorHex}" stroke-width="1.5"/>`);
    parts.push(`<line x1="${cx - half * 0.5}" y1="${yLow}" x2="${cx + half * 0.5}" y2="${yLow}" stroke="${series.colorHex}" stroke-width="1.5"/>`);
    parts.push(
      `<rect x="${cx - half}" y="${yQ3}" width="${half * 2}" height="${Math.max(1, yQ1 - yQ3)}" fill="${series.colorHex}" fill-opacity="0.2" stroke="${series.colorHex}" stroke-width="1.5" rx="3"/>`,
    );
    parts.push(`<line x1="${cx - half}" y1="${yMedian}" x2="${cx + half}" y2="${yMedian}" stroke="${series.colorHex}" stroke-width="2.2"/>`);
    parts.push(
      `<text x="${cx}" y="${plot.y + plot.h + 22}" text-anchor="middle" class="axis-label">${escapeHTML(truncate(series.name, 14))}</text>`,
    );
  });
  parts.push(`<line x1="${plot.x}" y1="${plot.y + plot.h}" x2="${plot.x + plot.w}" y2="${plot.y + plot.h}" class="axis-line"/>`);
  return parts.join("");
}

function pieChart(chart: ChartData, labels: string[], title: string): string {
  const series = chart.series[0];
  const values = series?.values ?? [];
  const positive = values.map((value) => (Number.isFinite(value) && value > 0 ? value : 0));
  const total = positive.reduce((sum, value) => sum + value, 0);
  const parts: string[] = [
    `<svg class="chart-svg" viewBox="0 0 ${WIDTH} ${HEIGHT}" role="img" aria-label="${escapeHTML(title)}">`,
    `<title>${escapeHTML(title)}</title>`,
  ];
  if (!total) {
    parts.push(`<text x="${WIDTH / 2}" y="${HEIGHT / 2}" text-anchor="middle" class="chart-empty">Add values to see this chart</text></svg>`);
    return parts.join("");
  }

  const donut = chart.kind === "donut";
  const cx = 250;
  const cy = HEIGHT / 2 + 8;
  const outer = 136;
  const inner = donut ? 78 : 0;
  let angle = -Math.PI / 2;

  positive.forEach((value, index) => {
    if (!value) return;
    const sweep = (value / total) * Math.PI * 2;
    const color = CHART_PALETTE[index % CHART_PALETTE.length];
    const path = donut
      ? donutArc(cx, cy, outer, inner, angle, angle + sweep)
      : arc(cx, cy, outer, angle, angle + sweep);
    parts.push(`<path d="${path}" fill="${color}" stroke="var(--paper)" stroke-width="1.5"/>`);
    if (sweep > 0.22) {
      const mid = angle + sweep / 2;
      const labelRadius = donut ? (outer + inner) / 2 : outer * 0.66;
      parts.push(
        `<text x="${(cx + Math.cos(mid) * labelRadius).toFixed(2)}" y="${(cy + Math.sin(mid) * labelRadius).toFixed(2)}" text-anchor="middle" dominant-baseline="middle" class="pie-label">${Math.round((value / total) * 100)}%</text>`,
      );
    }
    angle += sweep;
  });

  if (chart.showLegend) {
    const startX = 440;
    let y = cy - Math.min(labels.length, 10) * 11;
    labels.slice(0, 10).forEach((label, index) => {
      const color = CHART_PALETTE[index % CHART_PALETTE.length];
      const value = values[index] ?? 0;
      parts.push(`<rect x="${startX}" y="${y - 9}" width="10" height="10" rx="2" fill="${color}"/>`);
      parts.push(
        `<text x="${startX + 18}" y="${y}" class="legend-label">${escapeHTML(truncate(label, 18))} · ${escapeHTML(formatNumber(value))}</text>`,
      );
      y += 22;
    });
  }
  parts.push("</svg>");
  return parts.join("");
}

function legendMarkup(chart: ChartData, _count: number): string {
  const entries = chart.series;
  const shown = entries.slice(0, 6);
  let x = 64;
  let y = 30;
  const parts: string[] = [];
  for (const series of shown) {
    const label = truncate(series.name, 16);
    const width = 18 + label.length * 6.2;
    if (x + width > WIDTH - 24) {
      x = 64;
      y += 20;
    }
    parts.push(`<rect x="${x}" y="${y - 9}" width="10" height="10" rx="2" fill="${series.colorHex}"/>`);
    parts.push(`<text x="${x + 16}" y="${y}" class="legend-label">${escapeHTML(label)}</text>`);
    x += width;
  }
  if (entries.length > shown.length) {
    parts.push(`<text x="${x}" y="${y}" class="legend-label">+${entries.length - shown.length}</text>`);
  }
  return parts.join("");
}

// MARK: - Scales and geometry

function axisRange(values: number[], explicit: ChartAxisRange | undefined, log: boolean): ChartAxisRange {
  if (explicit && Number.isFinite(explicit.min) && Number.isFinite(explicit.max) && explicit.max > explicit.min) {
    return { min: explicit.min, max: explicit.max };
  }
  let min = Number.POSITIVE_INFINITY;
  let max = Number.NEGATIVE_INFINITY;
  for (const value of values) {
    if (!Number.isFinite(value)) continue;
    min = Math.min(min, value);
    max = Math.max(max, value);
  }
  if (!Number.isFinite(min) || !Number.isFinite(max)) return { min: 0, max: 1 };
  if (log) {
    const positive = values.filter((value) => value > 0);
    min = Math.min(0.1, ...positive);
    max = Math.max(1, ...positive);
  } else {
    min = Math.min(0, min);
    max = Math.max(0, max);
  }
  if (max - min < 1e-9) {
    max = min + 1;
  }
  const pad = (max - min) * 0.06;
  return { min: min - (log ? 0 : pad), max: max + pad };
}

function valueToY(value: number, range: ChartAxisRange, plot: { y: number; h: number }, log: boolean): number {
  if (log) {
    const floorValue = 1e-12;
    const min = Math.log10(Math.max(floorValue, range.min));
    const max = Math.log10(Math.max(floorValue * 10, range.max));
    const t = (Math.log10(Math.max(floorValue, value)) - min) / (max - min || 1);
    return plot.y + plot.h - t * plot.h;
  }
  const t = (value - range.min) / (range.max - range.min || 1);
  return plot.y + plot.h - t * plot.h;
}

function valueToX(value: number, range: ChartAxisRange, plot: { x: number; w: number }, log: boolean): number {
  if (log) {
    const floorValue = 1e-12;
    const min = Math.log10(Math.max(floorValue, range.min));
    const max = Math.log10(Math.max(floorValue * 10, range.max));
    const t = (Math.log10(Math.max(floorValue, value)) - min) / (max - min || 1);
    return plot.x + t * plot.w;
  }
  const t = (value - range.min) / (range.max - range.min || 1);
  return plot.x + t * plot.w;
}

function clampToRange(value: number, range: ChartAxisRange, log: boolean): number {
  if (log) return Math.max(1e-12, value);
  return Math.min(Math.max(value, range.min), range.max);
}

function axisTicks(range: ChartAxisRange, count: number, log: boolean): number[] {
  if (log && range.min > 0) {
    const start = Math.floor(Math.log10(range.min));
    const end = Math.ceil(Math.log10(range.max));
    const ticks: number[] = [];
    for (let power = start; power <= end; power += 1) {
      const value = 10 ** power;
      if (value >= range.min * 0.999 && value <= range.max * 1.001) ticks.push(value);
    }
    if (ticks.length > 8) return ticks.filter((_, index) => index % Math.ceil(ticks.length / 8) === 0);
    return ticks.length ? ticks : [range.min, range.max];
  }
  const span = range.max - range.min;
  if (!Number.isFinite(span) || span <= 0) return [range.min];
  const rawStep = span / Math.max(2, count);
  const magnitude = 10 ** Math.floor(Math.log10(rawStep));
  const normalized = rawStep / magnitude;
  const step = (normalized <= 1 ? 1 : normalized <= 2 ? 2 : normalized <= 5 ? 5 : 10) * magnitude;
  const ticks: number[] = [];
  const start = Math.ceil(range.min / step) * step;
  for (let value = start; value <= range.max + step * 0.001 && ticks.length < 24; value += step) {
    ticks.push(Math.abs(value) < step * 1e-9 ? 0 : value);
  }
  return ticks.length ? ticks : [range.min, range.max];
}

export function formatNumber(value: number): string {
  if (!Number.isFinite(value)) return "—";
  const abs = Math.abs(value);
  if (abs !== 0 && (abs >= 1_000_000 || abs < 0.001)) return value.toExponential(1);
  return value.toLocaleString("en-US", { maximumFractionDigits: 2 });
}

function truncate(text: string, length: number): string {
  const characters = Array.from(text);
  return characters.length > length ? `${characters.slice(0, length - 1).join("")}…` : text;
}

function quantile(sorted: number[], fraction: number): number {
  if (!sorted.length) return 0;
  const position = (sorted.length - 1) * fraction;
  const lower = Math.floor(position);
  const upper = Math.ceil(position);
  if (lower === upper) return sorted[lower];
  return sorted[lower] + (sorted[upper] - sorted[lower]) * (position - lower);
}

function smoothPath(points: Point[]): string {
  if (points.length < 2) return points.map((point) => `M${point.x},${point.y}`).join("");
  let path = `M${points[0].x},${points[0].y}`;
  for (let index = 0; index < points.length - 1; index += 1) {
    const previous = points[index - 1] ?? points[index];
    const current = points[index];
    const next = points[index + 1];
    const after = points[index + 2] ?? next;
    const control1 = {
      x: current.x + (next.x - previous.x) / 6,
      y: current.y + (next.y - previous.y) / 6,
    };
    const control2 = {
      x: next.x - (after.x - current.x) / 6,
      y: next.y - (after.y - current.y) / 6,
    };
    path += `C${control1.x.toFixed(2)},${control1.y.toFixed(2)} ${control2.x.toFixed(2)},${control2.y.toFixed(2)} ${next.x.toFixed(2)},${next.y.toFixed(2)}`;
  }
  return path;
}

function arc(cx: number, cy: number, radius: number, start: number, end: number): string {
  if (end - start >= Math.PI * 2 - 1e-6) {
    return `M${cx - radius},${cy}A${radius},${radius} 0 1 1 ${cx + radius},${cy}A${radius},${radius} 0 1 1 ${cx - radius},${cy}Z`;
  }
  const p1 = { x: cx + Math.cos(start) * radius, y: cy + Math.sin(start) * radius };
  const p2 = { x: cx + Math.cos(end) * radius, y: cy + Math.sin(end) * radius };
  const large = end - start > Math.PI ? 1 : 0;
  return `M${cx},${cy}L${p1.x},${p1.y}A${radius},${radius} 0 ${large} 1 ${p2.x},${p2.y}Z`;
}

function donutArc(
  cx: number,
  cy: number,
  outer: number,
  inner: number,
  start: number,
  end: number,
): string {
  if (end - start >= Math.PI * 2 - 1e-6) {
    // A full ring needs two arcs: a single arc whose endpoints coincide is
    // omitted by SVG renderers, leaving the donut blank.
    return (
      `M${cx},${cy - outer}A${outer},${outer} 0 1 1 ${cx},${cy + outer}A${outer},${outer} 0 1 1 ${cx},${cy - outer}Z` +
      `M${cx},${cy - inner}A${inner},${inner} 0 1 0 ${cx},${cy + inner}A${inner},${inner} 0 1 0 ${cx},${cy - inner}Z`
    );
  }
  const large = end - start > Math.PI ? 1 : 0;
  const o1 = { x: cx + Math.cos(start) * outer, y: cy + Math.sin(start) * outer };
  const o2 = { x: cx + Math.cos(end) * outer, y: cy + Math.sin(end) * outer };
  const i1 = { x: cx + Math.cos(end) * inner, y: cy + Math.sin(end) * inner };
  const i2 = { x: cx + Math.cos(start) * inner, y: cy + Math.sin(start) * inner };
  return `M${o1.x},${o1.y}A${outer},${outer} 0 ${large} 1 ${o2.x},${o2.y}L${i1.x},${i1.y}A${inner},${inner} 0 ${large} 0 ${i2.x},${i2.y}Z`;
}

/** Least-squares trend values, ported from ChartData.trendValues. */
export function trendValues(values: number[], kind: "linear" | "quadratic" | "exponential"): number[] {
  const n = values.length;
  if (n < 2) return values.slice();
  const xs = values.map((_, index) => index);
  const meanX = xs.reduce((sum, value) => sum + value, 0) / n;
  const meanY = values.reduce((sum, value) => sum + value, 0) / n;

  if (kind === "linear") {
    let numerator = 0;
    let denominator = 0;
    for (let index = 0; index < n; index += 1) {
      numerator += (xs[index] - meanX) * (values[index] - meanY);
      denominator += (xs[index] - meanX) ** 2;
    }
    const slope = denominator === 0 ? 0 : numerator / denominator;
    const intercept = meanY - slope * meanX;
    return xs.map((x) => intercept + slope * x);
  }

  if (kind === "quadratic") {
    let sx = 0, sx2 = 0, sx3 = 0, sx4 = 0, sy = 0, sxy = 0, sx2y = 0;
    for (let index = 0; index < n; index += 1) {
      const x = xs[index];
      const y = values[index];
      sx += x; sx2 += x * x; sx3 += x ** 3; sx4 += x ** 4;
      sy += y; sxy += x * y; sx2y += x * x * y;
    }
    const determinant = sx4 * (sx2 * n - sx * sx) - sx3 * (sx3 * n - sx * sx2) + sx2 * (sx3 * sx - sx2 * sx2);
    if (Math.abs(determinant) < 1e-12) return values.map(() => meanY);
    const dx = sx2y * (sx2 * n - sx * sx) - sx3 * (sxy * n - sx * sy) + sx2 * (sxy * sx - sx2 * sy);
    const dy = sx4 * (sxy * n - sx * sy) - sx2y * (sx3 * n - sx * sx2) + sx2 * (sx3 * sy - sxy * sx2);
    const dz = sx4 * (sx2 * sy - sx * sxy) - sx3 * (sx3 * sy - sx * sx2y) + sx2y * (sx3 * sxy - sx2 * sx2);
    return xs.map((x) => (dx / determinant) * x * x + (dy / determinant) * x + dz / determinant);
  }

  if (values.some((value) => value <= 0)) return values.map(() => meanY);
  const logs = values.map((value) => Math.log(value));
  const meanLog = logs.reduce((sum, value) => sum + value, 0) / n;
  let numerator = 0;
  let denominator = 0;
  for (let index = 0; index < n; index += 1) {
    numerator += (xs[index] - meanX) * (logs[index] - meanLog);
    denominator += (xs[index] - meanX) ** 2;
  }
  const slope = denominator === 0 ? 0 : numerator / denominator;
  const intercept = meanLog - slope * meanX;
  return xs.map((x) => Math.exp(intercept + slope * x));
}

export function chartSummary(chart: ChartData): string {
  return `${chartKindName(chart.kind)} chart “${chart.title}” with ${chart.series.length} series and ${chart.labels.length} categories`;
}

export function chooseChartKind(kind: ChartKind): ChartData {
  return {
    title: "Untitled chart",
    kind,
    labels: ["A", "B", "C"],
    series: [
      { id: "s1", name: "Series 1", values: [3, 5, 4], colorHex: CHART_PALETTE[0] },
    ],
    showLegend: true,
  };
}

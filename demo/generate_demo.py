#!/usr/bin/env python3
"""Build the Inkdown Feature Tour demo vault.

The .inkdown format is the macOS app's synthesized Codable JSON: camelCase
keys, externally tagged item enums with a `_0` payload, and ISO-8601 dates.
Run this from the repository root: python3 demo/generate_demo.py
"""

from __future__ import annotations

import json
import math
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parent
NS = uuid.UUID("0f3e2f0e-9c1a-4f2b-8f7d-2a6c5e1b4d30")


def uid(name: str) -> str:
    return str(uuid.uuid5(NS, name)).upper()


P1 = uid("paragraph-tour")
TABLE = uid("paragraph-data-table")
P2 = uid("paragraph-gallery")
COMPANION = uid("paragraph-companion")
DOC = uid("document-feature-tour")
DOC2 = uid("document-demo-companion")

PALETTE = [
    "#2F6B4F",
    "#3D6B8C",
    "#A3543F",
    "#7D5A6B",
    "#8A7A32",
    "#2C7A7B",
    "#6B5CA5",
    "#9A5B32",
]


def series(name: str, values: list[float], color: str, expressions: list[str] | None = None) -> dict:
    data = {
        "id": uid(f"series-{name}-{color}"),
        "name": name,
        "values": values,
        "colorHex": color,
    }
    if expressions is not None:
        data["expressions"] = expressions
    return data


def chart(
    key: str,
    title: str,
    kind: str,
    labels: list[str],
    chart_series: list[dict],
    *,
    show_legend: bool = True,
    **extra,
) -> dict:
    data = {
        "title": title,
        "kind": kind,
        "labels": labels,
        "series": chart_series,
        "showLegend": show_legend,
    }
    data.update(extra)
    return {"id": uid(f"chart-{key}"), "data": data}


def chart_item(key: str, data: dict, x: float, y: float, width: float, height: float, anchor: str, offset: float) -> dict:
    return {
        "id": uid(f"item-{key}"),
        "x": x,
        "y": y,
        "width": width,
        "height": height,
        "kind": {"chart": {"_0": data}},
        "anchor": {"paragraphID": anchor, "offsetY": offset},
    }


def image_item(key: str, name: str, alt: str, x: float, y: float, width: float, height: float, anchor: str, offset: float, *, locked: bool = False) -> dict:
    item = {
        "id": uid(f"item-{key}"),
        "x": x,
        "y": y,
        "width": width,
        "height": height,
        "kind": {"image": {"_0": {"fileName": name, "altText": alt}}},
        "anchor": {"paragraphID": anchor, "offsetY": offset},
    }
    if locked:
        item["locked"] = True
    return item


def graph_item(key: str, data: dict, x: float, y: float, width: float, height: float, offset: float) -> dict:
    return {
        "id": uid(f"item-{key}"),
        "x": x,
        "y": y,
        "width": width,
        "height": height,
        "kind": {"graph": {"_0": data}},
        "anchor": {"paragraphID": P1, "offsetY": offset},
    }


def drawing_bounds(tool: str, points: list[dict], start: dict, end: dict, line_width: float) -> tuple[float, float, float, float]:
    if tool in ("pen", "highlighter") and points:
        xs = [p["x"] for p in points]
        ys = [p["y"] for p in points]
        min_x, max_x, min_y, max_y = min(xs), max(xs), min(ys), max(ys)
    else:
        min_x, max_x = min(start["x"], end["x"]), max(start["x"], end["x"])
        min_y, max_y = min(start["y"], end["y"]), max(start["y"], end["y"])
    padding = max(line_width, 2.0) / 2.0 + 2.0
    return (
        min_x - padding,
        min_y - padding,
        max(max_x - min_x + padding * 2, 4),
        max(max_y - min_y + padding * 2, 4),
    )


def drawing_item(
    key: str,
    tool: str,
    *,
    points: list[dict] | None = None,
    start: dict | None = None,
    end: dict | None = None,
    color: str = "#25221C",
    width: float = 2.0,
    filled: bool = False,
    group: str | None = None,
    layer: int | None = None,
) -> dict:
    points = points or []
    start = start or {"x": 0, "y": 0}
    end = end or {"x": 0, "y": 0}
    bounds = drawing_bounds(tool, points, start, end, width)
    item = {
        "id": uid(f"item-{key}"),
        "x": round(bounds[0], 2),
        "y": round(bounds[1], 2),
        "width": round(bounds[2], 2),
        "height": round(bounds[3], 2),
        "kind": {
            "drawing": {
                "_0": {
                    "tool": tool,
                    "points": points,
                    "start": start,
                    "end": end,
                    "colorHex": color,
                    "lineWidth": width,
                    "filled": filled,
                }
            }
        },
    }
    if group:
        item["groupID"] = uid(f"group-{group}")
    if layer is not None:
        item["layer"] = layer
    return item


# ---------------------------------------------------------------------------
# Main prose. One continuous paragraph is the app's canonical reading flow;
# floats stay anchored to it so the text wraps around them as it reflows.
# ---------------------------------------------------------------------------

P1_MARKDOWN = r"""# The Inkdown Field Guide

*A hands-on tour of every object, style, and layout trick this notebook knows.*
**Version 0.1.1** · #demo #reference #canvas · %%This comment shows in the editor and disappears in reading mode.%%

Inkdown keeps this whole page — prose, ink, charts, graphs, images, tables, and mathematics — in one portable `.inkdown` file. Click any paragraph to edit it as it looks on the page; drag an illustration or chart and watch the text wrap around it. This note is deliberately dense so you can test selection, zoom, scrolling, search, export, and version history all in one place.[^use]

> [!note] How to use this field guide
> Read it once to see every feature, then test the things you normally do: resize the window, zoom the page, toggle light and dark paper, export to HTML and PDF, and edit a paragraph. The illustrations use different aspect ratios and widths on purpose.

## Inline styles

A single sentence can hold **bold**, *italic*, ***both at once***, ~~strikethrough~~, ==a highlighter mark==, `inline code`, a [web link](https://example.com), an autolink <https://example.com>, a wiki link such as [[Demo Companion]], inline mathematics $e^{i\pi} + 1 = 0$, a footnote reference,[^math] and a tag #inline. Escapes keep punctuation literal: \*not italic\* and \`not code\`.

Résumé, 日本語, emoji 🧭, and right-to-left مرحبا all sit in the same line without breaking the measure.

> [!tip] Hidden writing
> Wrap writing in %%double percent signs%% and it disappears in reading mode while staying editable. Useful for private notes to self.

## Headings, quotes, and rules

### Third-level heading
#### Fourth-level heading
##### Fifth-level heading
###### Sixth-level heading

All six heading levels share the page's type scale and stay in the document outline.

> A plain quote can contain **styled text**, a [link](https://example.com), and inline math $a^2 + b^2 = c^2$.
>
> > Nested quotes step inward, just like the renderer's block model.

---

## Lists and tasks

- Loose bullet with **emphasis**
- Second bullet
  - Nested bullet
    1. Nested ordered item
    2. Another one
- Final bullet

1. Ordered item one
2. Ordered item two
   - Mixed nested bullet
   - With a [link](https://example.com)
3. Ordered item three

- [x] Checked task
- [ ] Unchecked task
  - [ ] Nested unchecked task
- [x] Another completed task

## Callouts

> [!note] Note
> Neutral information, useful for context.

> [!tip] Tip
> A hint or shortcut that speeds up the work.

> [!warning] Warning
> Something that could surprise you if it is ignored.

> [!danger] Danger
> A destructive action. This style exists to test the palette's contrast.

> [!quote] Quote
> "The page is the interface." — a field guide proverb.

> [!todo]- To do (collapsed by default)
> - [ ] Confirm that lists inside callouts render
> - [x] Confirm that callouts can be collapsed in some editions

## Tables that align

| Element | Stored as | Scales with the page |
| :--- | :---: | ---: |
| Prose | Markdown | yes |
| Image | `ImageData` | yes |
| Chart | `ChartData` | yes |
| Ink | Vector strokes | yes |
| Graph | Functions + viewport | yes |

## Mathematics

Inline math sits in the line: $a^2 + b^2 = c^2$, $\frac{d}{dx}\sin x = \cos x$, and $\lim_{n\to\infty}(1 + \frac{1}{n})^n = e$.

A display block gets its own centred line:

$$
\int_{-\infty}^{\infty} e^{-x^2}\,dx = \sqrt{\pi}
$$

Matrices and cases work too:

$$
\mathbf{A} = \begin{pmatrix} a & b \\ c & d \end{pmatrix}, \qquad \det(\mathbf{A}) = ad - bc, \qquad f(x) = \begin{cases} x^2 & x \ge 0 \\ -x & x < 0 \end{cases}
$$

## Code in many languages

```swift
struct Note: Codable {
    var title: String
    var items: [CanvasItem]
}
```

```typescript
export function wordCount(markdown: string): number {
  return markdown.split(/\s+/).filter(Boolean).length;
}
```

```rust
fn heading_slug(text: &str) -> String {
    text.chars()
        .filter(|c| c.is_alphanumeric() || *c == ' ')
        .collect::<String>()
        .to_lowercase()
        .replace(' ', "-")
}
```

```python
def fib(n: int) -> int:
    a, b = 0, 1
    for _ in range(n):
        a, b = b, a + b
    return a
```

```bash
cargo test -p inkdown-core
npm run build
```

```json
{ "title": "Field Guide", "version": "0.1.1", "tags": ["demo", "canvas"] }
```

```
A fence without a language stays plain, preserved exactly as typed.
```

## Diagrams

```mermaid
graph TD
    A[Open a note] --> B{Edit text?}
    B -->|Yes| C[Reflow around floats]
    B -->|No| D[Read or export]
    C --> E[Autosave]
    D --> E
```

```mermaid
sequenceDiagram
    participant Writer
    participant Canvas
    participant Disk
    Writer->>Canvas: Type a paragraph
    Canvas->>Canvas: Measure with obstacles
    Canvas->>Disk: Autosave .inkdown
```

## Footnotes and block identifiers

Footnotes can carry several sentences and still resolve from anywhere in the note. This paragraph has a second reference[^layout] and ends with a block identifier. ^field-guide

[^use]: This note is part of the demo vault. Its images live in `images/` beside the note.
[^math]: Display math is typeset with the platform's math renderer; the source stays editable TeX.
[^layout]: Anchored objects keep their offset from a paragraph when text above them changes height.

## Images, embeds, and raw HTML

An Obsidian-style embed can set a width:

![[inkdown-geometric.jpg|160]]

A classic Markdown image can point into the same folder:

![A brass compass rose](images/inkdown-compass.jpg)

Raw HTML is isolated from the note: press <kbd>⌘</kbd> + <kbd>K</kbd> to search, or <kbd>⌘</kbd> + <kbd>F</kbd> to find in the page.

## Charts on the page

Double-click a chart to change its type and data. This line chart carries a trend line, error bars, a secondary axis, an annotation, and explicit axis labels.

The donut beside it has a single 100% slice: a full ring, not a blank circle.

The gallery below includes every kind: **line**, **smooth line**, **step line**, **area**, **stacked area**, **bar**, **stacked bar**, **horizontal bar**, **scatter**, **pie**, **donut**, **histogram**, **box plot**, and **dot plot**.

## Functions you can touch

Drag inside a graph to pan, pinch or scroll to zoom, and move a parameter slider to watch the curve change. Roots, intercepts, and intersections are marked as you go.

The second graph mixes implicit, parametric, and polar curves in one viewport. The third is a compass-and-straightedge construction built from points, segments, and a circle.

## Ink on top of the page

The highlighter sweep over the title, the pen underline, the arrow, the ellipse around the donut, the rectangle around the line chart, the diamond, and the margin line are all vector ink. Select a stroke to move it; press Delete to pull it back out. Ink scales with page zoom.

## Your turn

Scroll back to the top and change something. Rename the note, resize an illustration, switch the paper colour, or add a paragraph. Everything here is ordinary content — there is no special demo mode to turn off.

%% End of the field guide. %%
"""

TABLE_MARKDOWN = """| Month | Focus | Admin |
| :--- | ---: | ---: |
| Jan | 4 | 2 |
| Feb | 6 | 3 |
| Mar | 5 | 2 |
| Apr | 8 | 4 |
| May | 7 | 3 |
| Jun | 9 | 4 |"""

P2_MARKDOWN = r"""## Live data from the table above

The table is a standalone Markdown block. This chart is bound to it with **live source** on: change a number in the table and the chart updates. It is still an ordinary chart you can re-type, restyle, or detach.

## The chart gallery

Every chart kind is present below: line, smooth line, step line, area, stacked area, bar, stacked bar, horizontal bar, scatter, pie, donut, histogram, box plot, and dot plot. Each card is its own selectable object — drag one, resize it, or double-click to edit its data.

Each card also carries at least one advanced setting: a trend line, error bars, a secondary axis, an annotation, logarithmic axes, explicit ranges, or expression-driven values.
"""

# ---------------------------------------------------------------------------
# Charts
# ---------------------------------------------------------------------------

K = ["Jan", "Feb", "Mar", "Apr", "May", "Jun"]
W = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

focus = chart(
    "p1-line",
    "Focus and uncertainty",
    "line",
    W,
    [
        series("Deep work", [2.4, 3.8, 3.1, 5.4, 4.2, 2.7, 1.6], PALETTE[0]),
        series("Admin", [0.8, 1.4, 2.2, 1.3, 2.8, 1.9, 1.1], PALETTE[1]),
    ],
    secondarySeriesIDs=[uid(f"series-Admin-{PALETTE[1]}")],
    errorBars=[
        {
            "seriesID": uid(f"series-Deep work-{PALETTE[0]}"),
            "lower": [0.2, 0.3, 0.2, 0.4, 0.3, 0.2, 0.1],
            "upper": [0.4, 0.5, 0.3, 0.6, 0.4, 0.3, 0.2],
        }
    ],
    annotations=[{"id": uid("annotation-ship"), "text": "Ship day", "seriesIndex": 0, "pointIndex": 3}],
    trendLine={"kind": "linear", "seriesIndex": 0},
    xAxisLabel="Day",
    yAxisLabel="Hours",
    yAxisRange={"min": 0, "max": 7},
)["data"]

single_donut = chart(
    "p1-donut",
    "One hundred percent",
    "donut",
    ["Everything"],
    [series("All of it", [100], PALETTE[0])],
)["data"]

gallery_specs = [
    (
        "line",
        "Line — focus over a week",
        "line",
        K,
        [series("Focus", [4, 6, 5, 8, 7, 9], PALETTE[0]), series("Admin", [2, 3, 2, 4, 3, 4], PALETTE[1])],
        dict(trendLine={"kind": "quadratic", "seriesIndex": 0}, xAxisLabel="Month", yAxisLabel="Hours"),
    ),
    (
        "smooth",
        "Smooth line — temperature",
        "smoothLine",
        K,
        [series("Temperature", [4, 4, 4, 4, 4, 4], PALETTE[2], expressions=["4 + sin(i)"] * 6)],
        dict(annotations=[{"id": uid("annotation-peak"), "text": "Peak", "seriesIndex": 0, "pointIndex": 1}], yAxisLabel="°C"),
    ),
    (
        "step",
        "Step line — queue depth",
        "stepLine",
        K,
        [series("Waiting", [3, 3, 5, 4, 8, 6], PALETTE[3])],
        dict(),
    ),
    (
        "area",
        "Area — storage growth",
        "area",
        K,
        [series("Used", [20, 28, 35, 42, 50, 61], PALETTE[1])],
        dict(yAxisLabel="GB", trendLine={"kind": "exponential", "seriesIndex": 0}),
    ),
    (
        "stacked-area",
        "Stacked area — reading and writing",
        "stackedArea",
        K,
        [series("Reading", [3, 4, 5, 6, 7, 8], PALETTE[4]), series("Writing", [2, 3, 3, 4, 5, 5], PALETTE[5])],
        dict(),
    ),
    (
        "bar",
        "Bar — tasks by stage",
        "bar",
        ["Draft", "Edit", "Review", "Publish"],
        [series("Tasks", [12, 9, 7, 4], PALETTE[0])],
        dict(
            errorBars=[
                {
                    "seriesID": uid(f"series-Tasks-{PALETTE[0]}"),
                    "lower": [1, 1, 1, 0.5],
                    "upper": [2, 1.5, 1, 1],
                }
            ],
            trendLine={"kind": "linear", "seriesIndex": 0},
        ),
    ),
    (
        "stacked-bar",
        "Stacked bar — hours by day",
        "stackedBar",
        ["Mon", "Tue", "Wed"],
        [series("Deep", [3, 4, 5], PALETTE[0]), series("Shallow", [2, 2, 1], PALETTE[6]), series("Admin", [1, 1, 2], PALETTE[7])],
        dict(),
    ),
    (
        "horizontal-bar",
        "Horizontal bar — language fluency",
        "horizontalBar",
        ["Swift", "Rust", "TypeScript", "C#"],
        [series("Confidence", [8, 6, 7, 5], PALETTE[2])],
        dict(xAxisLabel="Score"),
    ),
    (
        "scatter",
        "Scatter — noise vs. sample",
        "scatter",
        [str(i) for i in range(1, 9)],
        [series("Noise", [1.2, 1.8, 2.4, 2.1, 3.3, 3.8, 4.6, 5.1], PALETTE[3])],
        dict(trendLine={"kind": "linear", "seriesIndex": 0}, xAxisLabel="Sample"),
    ),
    (
        "pie",
        "Pie — where the time goes",
        "pie",
        ["Prose", "Math", "Charts", "Ink"],
        [series("Hours", [40, 25, 20, 15], PALETTE[0])],
        dict(),
    ),
    (
        "donut",
        "Donut — a balanced week",
        "donut",
        ["Focus", "Explore", "Admin"],
        [series("Hours", [55, 30, 15], PALETTE[5])],
        dict(),
    ),
    (
        "histogram",
        "Histogram — response times",
        "histogram",
        ["0–10", "10–20", "20–30", "30–40", "40–50"],
        [series("Count", [4, 9, 14, 8, 3], PALETTE[1])],
        dict(logarithmicY=True, xAxisLabel="Milliseconds", yAxisLabel="Count"),
    ),
    (
        "box",
        "Box plot — three groups",
        "boxPlot",
        [f"S{i}" for i in range(1, 9)],
        [
            series("A", [2, 3, 3, 4, 5, 6, 8, 9], PALETTE[0]),
            series("B", [1, 2, 2, 3, 4, 5, 6, 7], PALETTE[2]),
            series("C", [3, 4, 5, 5, 6, 7, 9, 11], PALETTE[3]),
        ],
        dict(yAxisRange={"min": 0, "max": 12}),
    ),
    (
        "dot",
        "Dot plot — depths",
        "dotPlot",
        ["A", "B", "C", "D", "E", "F"],
        [series("Depth", [2, 3, 3, 4, 5, 6], PALETTE[4])],
        dict(showLegend=False),
    ),
]

gallery = []
for key, title, kind, labels, chart_series, extra in gallery_specs:
    gallery.append(chart(key, title, kind, labels, chart_series, **extra)["data"])

live = chart(
    "live-table",
    "Live from the table above",
    "line",
    ["Jan", "Feb", "Mar", "Apr", "May", "Jun"],
    [series("Focus", [4, 6, 5, 8, 7, 9], PALETTE[0]), series("Admin", [2, 3, 2, 4, 3, 4], PALETTE[1])],
    sourceTableID=TABLE,
    liveSource=True,
    xAxisLabel="Month",
    yAxisLabel="Hours",
)["data"]

# ---------------------------------------------------------------------------
# Graphs
# ---------------------------------------------------------------------------

graph_family = {
    "title": "A family of curves",
    "functions": [
        {
            "id": uid("graph-function-f"),
            "label": "f",
            "expression": "a*sin(x) + b",
            "colorHex": PALETTE[0],
            "isVisible": True,
            "showsDerivative": True,
        },
        {
            "id": uid("graph-function-g"),
            "label": "g",
            "expression": "cos(x)",
            "colorHex": PALETTE[1],
            "isVisible": True,
            "showsDerivative": False,
        },
    ],
    "parameters": [
        {
            "id": uid("graph-parameter-a"),
            "name": "a",
            "value": 1.5,
            "minimum": 0,
            "maximum": 3,
            "step": 0.1,
        },
        {
            "id": uid("graph-parameter-b"),
            "name": "b",
            "value": 0.5,
            "minimum": -2,
            "maximum": 2,
            "step": 0.1,
        },
    ],
    "viewport": {"xMin": -6.5, "xMax": 6.5, "yMin": -3, "yMax": 3},
    "homeViewport": {"xMin": -6.5, "xMax": 6.5, "yMin": -3, "yMax": 3},
    "showsGrid": True,
    "showsAxes": True,
    "showsKeyPoints": True,
    "annotations": [
        {
            "id": uid("graph-annotation-peak"),
            "text": "peak",
            "x": math.pi / 2,
            "y": 2.0,
            "colorHex": PALETTE[4],
        }
    ],
}

graph_curves = {
    "title": "Implicit, parametric, polar",
    "functions": [
        {
            "id": uid("graph-function-hidden"),
            "label": "h",
            "expression": "x/2",
            "colorHex": PALETTE[6],
            "isVisible": False,
            "showsDerivative": False,
        }
    ],
    "parameters": [],
    "viewport": {"xMin": -6, "xMax": 6, "yMin": -6, "yMax": 6},
    "homeViewport": {"xMin": -6, "xMax": 6, "yMin": -6, "yMax": 6},
    "showsGrid": True,
    "showsAxes": True,
    "showsKeyPoints": True,
    "implicitRelations": [
        {
            "id": uid("graph-implicit-circle"),
            "equation": "x^2 + y^2 = 25",
            "colorHex": PALETTE[2],
            "isVisible": True,
        },
        {
            "id": uid("graph-implicit-ellipse"),
            "equation": "x^2/16 + y^2/9 = 1",
            "colorHex": PALETTE[3],
            "isVisible": True,
        },
    ],
    "parametricCurves": [
        {
            "id": uid("graph-parametric"),
            "label": "L",
            "xExpression": "4*cos(3*t)",
            "yExpression": "4*sin(2*t)",
            "tMin": 0,
            "tMax": 2 * math.pi,
            "colorHex": PALETTE[0],
            "isVisible": True,
        }
    ],
    "polarCurves": [
        {
            "id": uid("graph-polar"),
            "label": "r",
            "expression": "3*cos(4*x)",
            "thetaMin": 0,
            "thetaMax": 2 * math.pi,
            "colorHex": PALETTE[5],
            "isVisible": True,
        }
    ],
}

point_a = uid("geometry-point-a")
point_b = uid("geometry-point-b")
point_c = uid("geometry-point-c")
point_o = uid("geometry-point-o")

graph_geometry = {
    "title": "Compass construction",
    "functions": [],
    "parameters": [],
    "viewport": {"xMin": -5, "xMax": 5, "yMin": -4, "yMax": 4},
    "homeViewport": {"xMin": -5, "xMax": 5, "yMin": -4, "yMax": 4},
    "showsGrid": True,
    "showsAxes": True,
    "showsKeyPoints": False,
    "constructions": [
        {
            "id": uid("geometry-construction"),
            "title": "Triangle and circle",
            "points": [
                {"id": point_a, "name": "A", "x": -3, "y": -2, "isMovable": True},
                {"id": point_b, "name": "B", "x": 3, "y": -2, "isMovable": True},
                {"id": point_c, "name": "C", "x": 0, "y": 3, "isMovable": True},
                {"id": point_o, "name": "O", "x": 0, "y": 0, "isMovable": True},
            ],
            "segments": [
                {"id": uid("geometry-segment-ab"), "startID": point_a, "endID": point_b, "colorHex": PALETTE[0]},
                {"id": uid("geometry-segment-bc"), "startID": point_b, "endID": point_c, "colorHex": PALETTE[0]},
                {"id": uid("geometry-segment-ca"), "startID": point_c, "endID": point_a, "colorHex": PALETTE[0]},
            ],
            "circles": [
                {"id": uid("geometry-circle"), "centerID": point_o, "throughID": point_a, "colorHex": PALETTE[2]},
            ],
        }
    ],
}

# ---------------------------------------------------------------------------
# Ink and annotations
# ---------------------------------------------------------------------------

highlight_points = [
    {"x": round(100 + (i / 36) * 248, 2), "y": round(110 + math.sin(i / 36 * math.pi * 2) * 2.4, 2)}
    for i in range(37)
]
pen_points = [
    {"x": 104 + i * 9, "y": round(130 + math.sin(i / 4) * 2.2, 2)} for i in range(22)
]

items: list[dict] = [
    {
        "id": P1,
        "x": 96,
        "y": 74,
        "width": 602,
        "height": 5600,
        "kind": {"paragraph": {"_0": {"markdown": P1_MARKDOWN, "fontSize": 16}}},
    },
    image_item("hero", "inkdown-hero.jpg", "A naturalist's desk with an open notebook", 96, 0, 602, 325, P1, 300),
    image_item("botanical", "inkdown-botanical.jpg", "Botanical fern study", 498, 0, 200, 269, P1, 660),
    image_item("geometric", "inkdown-geometric.jpg", "Bauhaus geometric composition", 96, 0, 170, 170, P1, 950),
    image_item("panorama", "inkdown-panorama.jpg", "Layered mountain valley in mist", 318, 0, 380, 163, P1, 1160),
    image_item("field-notes", "inkdown-field-notes.jpg", "Open field notebook with mountain sketches", 418, 0, 280, 208, P1, 1400),
    chart_item("p1-line", focus, 380, 0, 300, 230, P1, 1660),
    graph_item("graph-family", graph_family, 96, 0, 360, 300, 1940),
    chart_item("p1-donut", single_donut, 478, 0, 220, 220, P1, 2280),
    image_item("eucalyptus", "inkdown-eucalyptus.jpg", "Eucalyptus branch study", 96, 0, 110, 257, P1, 2550),
    graph_item("graph-curves", graph_curves, 96, 0, 350, 300, 2840),
    graph_item("graph-geometry", graph_geometry, 368, 0, 330, 300, 3180),
    image_item("compass", "inkdown-compass.jpg", "Brass compass rose", 606, 0, 92, 92, P1, 3520, locked=True),
    drawing_item(
        "highlighter",
        "highlighter",
        points=highlight_points,
        color="#C7B36A",
        width=18,
        layer=2,
    ),
    drawing_item(
        "pen-underline",
        "pen",
        points=pen_points,
        color="#A3543F",
        width=2.2,
    ),
    drawing_item(
        "arrow",
        "arrow",
        start={"x": 720, "y": 240},
        end={"x": 662, "y": 306},
        color="#2F6B4F",
        width=2.2,
    ),
    drawing_item(
        "ellipse",
        "ellipse",
        start={"x": 466, "y": 2342},
        end={"x": 712, "y": 2586},
        color="#4E8C6A",
        width=1.6,
    ),
    drawing_item(
        "rectangle",
        "rectangle",
        start={"x": 368, "y": 1722},
        end={"x": 692, "y": 1976},
        color="#3D6B8C",
        width=1.6,
    ),
    drawing_item(
        "diamond",
        "diamond",
        start={"x": 720, "y": 900},
        end={"x": 770, "y": 950},
        color="#A3543F",
        width=1.8,
        filled=True,
        group="margin-marks",
        layer=3,
    ),
    drawing_item(
        "margin-line",
        "line",
        start={"x": 40, "y": 700},
        end={"x": 40, "y": 900},
        color="#3D6B8C",
        width=2.5,
        group="margin-marks",
    ),
    {
        "id": uid("item-textbox"),
        "x": 430,
        "y": 8,
        "width": 250,
        "height": 56,
        "kind": {
            "textBox": {
                "_0": {
                    "text": "Text boxes float above the page — drag me, I never join the prose flow.",
                    "fontSize": 12,
                }
            }
        },
        "layer": 4,
    },
    {
        "id": TABLE,
        "x": 96,
        "y": 5900,
        "width": 602,
        "height": 240,
        "kind": {"paragraph": {"_0": {"markdown": TABLE_MARKDOWN, "fontSize": 16}}},
    },
    {
        "id": P2,
        "x": 96,
        "y": 6200,
        "width": 602,
        "height": 400,
        "kind": {"paragraph": {"_0": {"markdown": P2_MARKDOWN, "fontSize": 16}}},
    },
    chart_item("live", live, 380, 0, 300, 210, P2, 120),
]

for index, data in enumerate(gallery):
    row = index // 2
    column = index % 2
    x = 96 if column == 0 else 396
    offset = 420 + row * 215
    items.append(chart_item(f"gallery-{data['kind']}", data, x, 0, 280, 190, P2, offset))

# Anchored items are authored at paragraph-top + offset so the file also
# renders sensibly before the first reflow pass moves them into place.
for item in items:
    anchor = item.get("anchor")
    if anchor:
        paragraph_top = 74 if anchor["paragraphID"] == P1 else 6200
        item["y"] = paragraph_top + anchor["offsetY"]


document = {
    "id": DOC,
    "title": "Inkdown Feature Tour",
    "createdAt": "2026-12-02T09:00:00Z",
    "updatedAt": "2026-12-02T09:00:00Z",
    "items": items,
    "frontmatter": {
        "tags": "demo, reference, canvas",
        "author": "Inkdown",
        "created": "2026-12-02",
        "status": "Reference note",
    },
    "isFavorite": True,
    "isPinned": True,
    "pageSize": "a4",
}

companion_markdown = """# Demo Companion

This note exists so [[Inkdown Feature Tour]] has a backlink and the note graph has a second node. Search for #demo to find both notes.

> [!tip] Try the graph view
> The tour is the densely connected note; this one is the quiet neighbour. Open the note graph and drag the nodes apart.
"""

companion = {
    "id": DOC2,
    "title": "Demo Companion",
    "createdAt": "2026-12-02T09:00:00Z",
    "updatedAt": "2026-12-02T09:00:00Z",
    "items": [
        {
            "id": COMPANION,
            "x": 96,
            "y": 74,
            "width": 602,
            "height": 220,
            "kind": {"paragraph": {"_0": {"markdown": companion_markdown, "fontSize": 16}}},
        }
    ],
    "frontmatter": {"tags": "demo, companion"},
    "pageSize": "a4",
}


def write(path: Path, payload: dict) -> None:
    path.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def validate(payload: dict) -> None:
    ids = [payload["id"]]
    paragraph_ids = set()
    chart_series_ids = set()
    source_tables = []
    for item in payload["items"]:
        ids.append(item["id"])
        kind, body = next(iter(item["kind"].items()))
        data = body["_0"]
        if kind == "paragraph":
            paragraph_ids.add(item["id"])
            assert isinstance(data["markdown"], str)
            assert isinstance(data["fontSize"], (int, float))
        elif kind == "chart":
            assert len(data["labels"]) > 0, data["title"]
            for s in data["series"]:
                assert len(s["values"]) == len(data["labels"]), (data["title"], s["name"])
                assert len(s.get("expressions", [])) in (0, len(data["labels"]))
                chart_series_ids.add(s["id"])
            for bar in data.get("errorBars", []):
                assert bar["seriesID"] in chart_series_ids
                assert len(bar["lower"]) == len(data["labels"])
                assert len(bar["upper"]) == len(data["labels"])
            if data.get("sourceTableID"):
                source_tables.append(data["sourceTableID"])
        elif kind == "graph":
            for key in ("title", "functions", "parameters", "viewport", "homeViewport", "showsGrid", "showsAxes", "showsKeyPoints"):
                assert key in data, key
        elif kind == "image":
            assert data["fileName"], data
        elif kind == "drawing":
            assert data["tool"] in {"pen", "highlighter", "line", "arrow", "rectangle", "ellipse", "diamond"}
        elif kind == "textBox":
            assert data["text"]
        if item.get("anchor"):
            assert item["anchor"]["paragraphID"] in {i["id"] for i in payload["items"] if "paragraph" in i["kind"]}
    assert len(ids) == len(set(ids)), "duplicate item ids"
    for table_id in source_tables:
        assert table_id in paragraph_ids, "chart source table must be a paragraph item"
    for item in payload["items"]:
        if item.get("anchor"):
            assert item["anchor"]["paragraphID"] in paragraph_ids
            assert item["y"] == (74 if item["anchor"]["paragraphID"] in (P1, COMPANION) else 6200) + item["anchor"]["offsetY"]


validate(document)
validate(companion)

write(ROOT / "Inkdown Feature Tour.inkdown", document)
write(ROOT / "Demo Companion.inkdown", companion)

print(f"items: {len(items)}")
print(f"charts: {sum(1 for i in items if 'chart' in i['kind'])}")
print(f"graphs: {sum(1 for i in items if 'graph' in i['kind'])}")
print(f"images: {sum(1 for i in items if 'image' in i['kind'])}")
print(f"drawings: {sum(1 for i in items if 'drawing' in i['kind'])}")
print(f"paragraphs: {sum(1 for i in items if 'paragraph' in i['kind'])}")

# Inkdown Web

A local-first browser edition of Inkdown. Markdown, LaTeX, charts, and live
function graphs share one continuous note; everything is stored in this browser
and exported as ordinary files.

This edition ports the macOS core model and rendering rules, not a screenshot of
the app. It reads and writes the same `.inkdown` JSON document shape used by
`inkdown-mac`.

## Run

```bash
npm install
npm run dev       # development server
npm run build     # typecheck and build dist/
npm run preview   # serve the production build
npm test          # vitest: core parser/renderer/math/library and UI smoke tests
```

## What is ported

- **Document model** — `CanvasDocument`, paragraph/chart/graph/image/text-box/
  drawing items, page metrics, frontmatter, favourites, pins, and folders.
  `.inkdown` files round-trip with the macOS app, including pasted image assets.
- **Markdown grammar** — `MarkdownParser.swift` and `MarkdownCompatibility.swift`:
  ATX headings with CommonMark closing sequences, GFM tables, nested/mixed lists,
  task items, blockquotes, Obsidian callouts and comments, footnotes, reference
  links, wiki links and embeds, display/inline math, fenced code and Mermaid,
  raw HTML with an allowlist sanitiser, and frontmatter that preserves key case.
- **Inline rendering** — emphasis, highlight, superscript/subscript, code spans,
  math, autolinks, safe link schemes (`javascript:`/`data:text/html` rejected),
  and inline HTML rebuilding without event handlers.
- **Math engine** — `MathExpression.swift`: precedence, implicit multiplication,
  30+ functions, constants, ternaries, conditionals, factorials, and a 512-entry
  expression cache.
- **Charts** — all fourteen `ChartData` kinds, CSV import, labels/series,
  stacked variants, log axes where meaningful, trend lines, error bars,
  annotations, secondary axes, and a live preview in the editor.
- **Function graphs** — `GraphModels.swift`/`GraphPlotter`: sampled functions with
  discontinuity handling, derivatives, parameter sliders, implicit marching
  squares, parametric and polar curves, roots/intersections/y-intercepts, pan
  and wheel zoom.
- **Library** — browser-local notes, folders, tags, favourites, pins, trash,
  global search and replace, wiki-link graph with a force layout, and version
  history with a line diff and restore (the current state is preserved first).
- **Export** — Markdown, standalone script-free HTML with inline SVG figures,
  `.inkdown` JSON with assets, and plain text. HTML exports carry a restrictive
  CSP and never load remote scripts or fonts.

## Layout

```text
src/core/types.ts        .inkdown model, macOS JSON codec, normalisation
src/core/markdown.ts     block parser, tags, links, headings, plain text
src/core/inline.ts       inline HTML renderer and URL policy
src/core/sanitize.ts     raw-HTML allowlist sanitiser
src/core/render.ts       Markdown/document/figure preview and hydration
src/core/export.ts       Markdown/HTML/JSON/text export
src/core/math.ts         expression language for graphs and chart rows
src/core/chart.ts        14 chart types as SVG
src/core/graph.ts        sampling, key points, implicit curves, SVG
src/core/navigation.ts   note graph and force layout
src/core/textdiff.ts     version-history line diff
src/store.ts             localStorage library, trash, folders, versions
src/ui/app.ts            shell, sidebar, editor, preview, shortcuts
src/ui/dialogs.ts        chart/graph editors, history, settings, search, palette
src/ui/icons.ts          inline icon set
```

## Deliberate differences from the Mac app

- The Mac app's freeform canvas places ink, charts, and graphs at absolute page
  coordinates. The web edition keeps the data and reading order, but lays prose
  and figure cards into a responsive column. Ink drawings and text boxes are
  displayed, not authored; the pen/highlighter/lasso tools remain macOS-only.
- Notes and pasted images live in `localStorage`, with export/import for files.
  Filesystem folders, PDF export, and the Mac's native LaTeX typesetting are not
  reproduced. Math is rendered with KaTeX in the app and preserved as TeX source
  in exported HTML.
- The web editor edits the whole note body; imported multi-paragraph documents
  are shown as one continuous flow and saved back as one paragraph item.

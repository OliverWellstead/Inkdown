# Changelog

All notable changes to the web edition are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project uses
the same `.inkdown` document shape as the native apps.

## [Unreleased]

### Added

- [Web] Local-first browser library with notes, folders, tags, favourites, pins,
  trash, session tabs, and `localStorage` persistence under one versioned key.
- [Web] Markdown block and inline rendering ported from `MarkdownParser.swift`
  and `MarkdownCompatibility.swift`: headings with closing sequences, GFM
  tables, nested lists, tasks, callouts, comments, footnotes, reference links,
  wiki links/embeds, frontmatter, raw HTML sanitisation, math, code, and Mermaid.
- [Web] KaTeX and Mermaid hydration for the preview, with safe failure states
  and no remote assets.
- [Web] Expression engine ported from `MathExpression.swift`, including implicit
  multiplication, functions, constants, ternaries, conditionals, factorials, and
  the expression cache.
- [Web] All fourteen chart kinds with CSV import, labels, stacked variants,
  legend, trend lines, error bars, annotations, secondary axes, log scales, and
  a live editor preview.
- [Web] Function graphs with sampling, discontinuity handling, derivatives,
  parameter sliders, implicit equations via marching squares, parametric and
  polar curves, roots/intersections/intercepts, and pan/zoom.
- [Web] Note graph with force layout, wiki-link navigation, backlinks, outline,
  command palette, find and replace, image paste, and keyboard shortcuts.
- [Web] Version history with named snapshots, a line diff, and restore that keeps
  the current text as a new version.
- [Web] Markdown, script-free standalone HTML with inline SVG figures, `.inkdown`
  JSON with assets, and plain-text export.
- [Web] Vitest coverage for the parser, sanitiser, math, charts, graphs, export,
  library, and a jsdom UI smoke test for booting, editing, editors, and dialogs.

### Fixed

- [Web] Function roots are detected when a sample lands exactly on zero, and
  intersection labels use the correct bisected value.
- [Web] Inline links parse correctly after image-specific bracket handling was
  separated from ordinary links.

### Security

- [Web] Raw HTML is rebuilt from an allowlist; scripts, event handlers, frames,
  and unsafe URL schemes are removed. Exported HTML carries a restrictive CSP.

# Changelog

All notable changes to the Windows edition are recorded here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- [Windows] Native display-math layout for fractions, scripts, radicals,
  matrices, big operators, delimiters, accents, text, and display spacing,
  with a readable-Unicode fallback for unsupported commands.
- [Windows] Native Mermaid layout for flowcharts/graphs and sequence diagrams,
  with source-block fallback for other diagram types.
- [Windows] Open `.inkdown`, Markdown, and text files from the File menu,
  drag-and-drop, or a startup argument; import outside files into the vault.
- [Windows] Switch vaults in the current window and reload the library without
  relaunching.
- [Windows] Sidebar word-count preference and the Settings reading-width
  toggle.
- [Windows] PDF export text layer: prose is selectable and searchable while
  chart, graph, text-box, and ink visuals remain on the page image.
- [Windows] Chart editor per-series expressions, secondary-axis flags, error
  bars, annotations, and trend-series selection.
- [Windows] Graph annotations, a named geometry construction editor, and
  parametric/polar colour and visibility controls.
- [Windows] Ink lasso selection, group/ungroup transforms, 8-point snapping,
  eraser splitting, select-all, nudge, and group-aware delete.
- [Windows] Clickable PDF, audio, video, file, image, and note embed cards that
  open in the OS default application.
- [Windows] Automation names, a live status region, interface-text scaling,
  and Tab/Shift+Tab plus Enter/resize traversal for canvas objects.

### Fixed

- [Windows] PDF export no longer produces a purely raster page.
- [Windows] Switching vaults preserves the active window and session shell.

### Known limits

- Mermaid support covers flowcharts/graphs and sequence diagrams; class,
  state, ER, gantt, pie, journey, and Git diagrams fall back to source.
- Some advanced LaTeX commands fall back to readable Unicode instead of
  native layout.
- The accessibility and exact interface-scaling passes are not complete, and
  there are no Avalonia UI-level tests yet.
- Signed MSIX packaging, Explorer file association, and real Windows 10/11
  execution remain open. See `TODO.md`.

## [2.0.0] - 2026-12-01

### Added

- [Windows] Native C# 12 / .NET 8 / Avalonia 11 desktop application for
  Windows 10 and 11, packaged as a self-contained `win-x64` executable.
- [All] Read/write compatibility with macOS `.inkdown` vaults, including the
  Swift Codable item-payload envelope, uppercase UUIDs, ISO-8601 timestamps,
  omitted optional properties, anchors, layers, and page sizes.
- [Windows] Continuous paper page with in-place paragraph editing, title
  editing, reflowing prose, image floats, text boxes, drag, resize, locking,
  nudging, deletion, and page zoom.
- [Windows] Native Markdown layout: headings, lists, task lists, tables,
  callouts, fenced code, frontmatter, quotes, rules, images, reference links,
  comments, wiki links, footnotes, and inline styles.
- [All] Native math conversion for inline and display LaTeX, plus an
  expression evaluator used by graphs and parameters.
- [Windows] Chart editor with CSV import, fourteen chart kinds, series colours,
  axis ranges and labels, logarithmic axes, trend lines, live preview, and
  save/cancel.
- [Windows] Graph editor for functions, derivatives, parameters, implicit
  relations, parametric and polar curves, viewport presets, grid/axes/key-point
  toggles, and live preview.
- [Windows] Fourteen chart painters and a native graph painter with roots,
  intersections, pan, and zoom.
- [Windows] Ink layer with pen, highlighter, line, arrow, rectangle, ellipse,
  diamond, eraser, colour and width controls, persisted in the note.
- [Windows] Sidebar with title/body search, favourites, pins, folder and tag
  filters, note context menus, rename, duplicate, move, template saving, and
  trash.
- [Windows] Tabbed editing with autosave, undo/redo, session restore, and
  workspace state.
- [Windows] Whole-vault search with snippets, jump-to-match, and replace across
  every note.
- [Windows] Outline, linked mentions, unlinked mentions, unresolved links, and
  object/document information panels.
- [Windows] Version history with named milestones, line diff, retention, and
  restore with a pre-restore snapshot.
- [Windows] Templates and trash windows, daily notes, folder management, image
  import, image cleanup, and backup retention.
- [Windows] Markdown, self-contained script-free HTML, paginated PDF, and page
  PNG export. HTML embeds chart, graph, text-box, and ink visuals; canvas
  images are inlined.
- [Windows] Light, dark, and system themes, dyslexia reading aids, colour-vision
  palettes, page sizes, autosave delay, and delete confirmation settings.
- [Windows] Note graph window with clickable notes and wiki-link edges.
- [Windows] Cross-platform packaging scripts for `win-x64`, plus README, agent
  guidelines, changelog, and TODO.

### Fixed

- [All] Tags ignore wiki links, URL fragments, and hex colours.
- [All] Closing hashes in ATX headings are preserved.
- [All] Unclosed HTML comments remain literal text.
- [All] Reference links are expanded without touching fenced or inline code.
- [All] HTML export strips scripts, event handlers, and unsafe URL schemes and
  emits a restrictive CSP.
- [All] Graph roots and intersections are included when they land exactly on a
  sample point.
- [All] Backup timestamps retain the full 19-character Swift-compatible stamp.

### Known limits

- Full LaTeX typesetting, Mermaid layout, lasso/group/eraser splitting,
  annotation and error-bar editors, UI Automation, signed MSIX packaging,
  Explorer file association, and real Windows 10/11 execution remained open
  in this release. These are tracked in `TODO.md`.

# Changelog

## Unreleased

### Added

- Version history shows a line diff between a snapshot and the current note,
  with added and removed line counts.
- PDF export, from File ▸ Export ▸ PDF… or `Ctrl+P`. Pages use the macOS print
  geometry for A4, Letter and A3; prose, headings, lists, tables, callouts,
  highlighted code, frontmatter properties and page numbers are laid out in a
  paginated column.
- Charts of all fourteen types, function graphs, text boxes and ink are drawn
  into the PDF as vector graphics, and referenced images are embedded, so an
  export stays sharp and self-contained.
- Mathematics is written as readable linear text (`\frac{a}{b}` becomes
  `(a)/(b)`, `\int` becomes `integral`) because base-14 PDF fonts cannot
  typeset the app's native math layout. Characters outside WinAnsi fall back
  to ASCII names or `?`.

### Fixed

- A blank line between different list kinds no longer merges the first ordered
  item into a preceding bulleted list, so the exported numbering matches the
  page.

### Tests

- 20 new core tests: PDF document structure and xref offsets, pagination, page
  sizes, escaping and WinAnsi fallbacks, math linearisation, vector chart and
  ink operators, image XObjects and wiki embeds, placeholders, tables, the list
  fix, and version line diffs.

## 1.0.0 — 1 December 2026

First native Linux edition of Inkdown.

- Rust + egui application with X11 and Wayland support and no web runtime.
- Continuous page with editable title, in-place Markdown editing and native
  display/inline mathematics.
- Live function graphs: derivatives, parameters, implicit, parametric and polar
  curves, key points, pan and zoom.
- All fourteen chart types with log axes, error bars, trend lines, annotations
  and Markdown-table binding.
- Pen, highlighter, shape and eraser ink stored with the note.
- `.inkdown` vault format compatible with the macOS model: autosave, folders,
  favourites, pinning, tags, templates, images, backups and trash recovery.
- Version history with named snapshots and restore, global search/replace,
  outline, note graph, Markdown and sanitised HTML export.
- Light/dark paper, page zoom, interface scaling and colour-vision palettes.
- Desktop entry, scalable icon, AppStream metadata, AppImage build script and
  system installer.
- 44 core tests covering models, parsing, mathematics, graphs, charts, storage,
  versions, search, note graph and export security.

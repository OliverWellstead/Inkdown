# Inkdown for macOS — Rust + Slint (experimental)

A Rust rewrite of the Swift macOS edition, built with [Slint](https://slint.dev)
and a custom `tiny-skia` page renderer. It reads and writes the same `.inkdown`
vaults as the other editions and reuses the shared
`inkdown-linux/crates/inkdown-core` model, repository, search, version, graph,
chart, and export code.

This is a development port, not a replacement for the Swift app. See the
repository's `TODO.md` for the parity gaps.

## Build and run

Requirements: macOS 14 or newer and Rust 1.80 or newer.

```bash
cargo build --release
./target/release/inkdown-slint
```

The default vault is `~/Documents/Inkdown`. For an isolated test vault:

```bash
INKDOWN_VAULT=/tmp/inkdown-test \
INKDOWN_SETTINGS=/tmp/inkdown-test/settings.json \
./target/release/inkdown-slint
```

The app was build-checked and smoke-launched on macOS with an isolated vault.
There are no automated tests for this crate yet.

## What is wired

- **Library.** Note list, title and body search, folders, tags, favourites,
  pinned markers, trash with restore/permanent delete, new note, duplicate,
  delete, and vault switching.
- **Page.** Continuous bitmap page with Markdown, tables, callouts, fenced
  code, LaTeX-to-Unicode math, images, text boxes, charts, function graphs, and
  vector ink. Page zoom, light/dark paper, and click/drag selection, resize,
  lasso, locking, layering, and undo/redo are included.
- **Editing.** In-place paragraph and text-box editing with Markdown source,
  commit/cancel, title editing, and explicit save.
- **Ink.** Pen, highlighter, line, arrow, rectangle, ellipse, diamond, eraser,
  and lasso, with colour swatches and a width slider.
- **Charts and graphs.** Live-preview editors for chart kind, title, labels,
  series names and values, legend, functions, parameters, visibility,
  derivatives, and viewport, with Apply/Cancel.
- **Navigation.** Outline, backlinks, version history with snapshots and
  restore, and image insertion/replacement.
- **Export.** Markdown, self-contained HTML, and PDF through the shared core.

## Architecture

```text
ui/app.slint        Entire window, theme components, dialogs, and callbacks
src/main.rs         Slint entry point; wires the backend after window creation
src/app.rs          Backend state, note operations, editing, history, callbacks
src/theme.rs        Shared light/dark palette
src/render/
  mod.rs            Page composition and item hit rectangles
  scene.rs          Measured display list, text layout, rasterisation
  markdown.rs       Markdown blocks, tables, callouts, code, math fallback
  chart.rs          Fourteen chart painters
  graph.rs          Function sampling, derivatives, curves, key points
  ink.rs            Pen, highlighter, shape, and eraser drawing
  fonts.rs          fontdb/fontdue loading, metrics, glyph cache
  images.rs         Decoded image cache
```

Slint owns the window and chrome. The backend keeps `CanvasDocument` values in
memory and saves through `inkdown-core`; page changes produce a `tiny-skia`
pixmap that is handed to Slint as an image. Text is laid out in page coordinates
first, so the page height and object rectangles are known before the bitmap is
allocated. The bitmap is rasterised at 2× and displayed at page size, so zooming
stays crisp without re-laying out the page.

The UI never mutates documents directly. Slint callbacks call backend methods;
the backend updates the document, saves it, and pushes fresh rows, page images,
selections, and status text back into the window.

## Current limits

- Image Markup, the code workspace, templates, daily notes, the note graph,
  replace-all, colour-vision palettes, and full reading-aid typography are not
  implemented.
- Folder creation/rename/move, moving notes between folders, and pin toggling
  are not exposed.
- Chart editing lacks CSV import, log and secondary axes, error bars,
  annotations, trend lines, and axis ranges. Graph editing lacks implicit,
  parametric, and polar editors, grid/key-point toggles, and pan/zoom.
- There is no app bundle, code signing, notarisation, CI job, or automated test
  suite.

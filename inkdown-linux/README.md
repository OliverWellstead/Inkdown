# Inkdown for Linux

A native Linux edition of Inkdown: a mathematical writing workspace where
Markdown, display mathematics, live function graphs, charts, tables, images and
vector ink share one continuous, zoomable page. It is written in Rust with
[egui/eframe](https://github.com/emilk/egui) and renders with OpenGL. One binary
starts on X11 or Wayland without a GTK, Qt, Electron or JavaScript runtime.

The macOS app in `../inkdown-mac` is the reference for behaviour and for the
`.inkdown` file format. The core model, parser, expression engine, graph
sampling, chart binding, repository, version store, search, note graph and HTML
sanitisation are ported one-to-one; the user interface follows the macOS
single-page layout.

## What is implemented

| Area | Linux edition |
| --- | --- |
| Continuous page | Page paper, editable title, WYSIWYG blocks; click a block to edit its Markdown source, click away to typeset it |
| Markdown | Headings, paragraphs, emphasis, strong, strike, highlight, inline code, links, images, wiki links, blockquotes, callouts, fenced code, rules, task and ordered/bulleted lists, tables, frontmatter parsing |
| Mathematics | Inline `$…$` and display `$$…$$` through a native math layout engine: fractions, roots, superscripts/subscripts, sums/products/integrals, Greek letters and common operators |
| Function graphs | Multiple functions, derivatives, named parameter sliders, implicit relations (marching squares), parametric and polar curves, zoom/pan, fit-to-curves, roots/extrema/intersections |
| Charts | All 14 types: line, smooth line, step line, area, stacked area, bar, stacked bar, horizontal bar, scatter, histogram, box plot, dot plot, pie, donut; log axes, error bars, trend line, legend, a CSV decoder in the core, and Markdown-table binding in the editor |
| Ink | Pen, highlighter, line, arrow, rectangle, ellipse, diamond and eraser; ink is stored in the note and scales with page zoom |
| Notes | Readable `.inkdown` JSON, autosave, subfolders, favourites, pinning, tags, templates, images, five rotating backups, trash with recovery, unreferenced-image cleanup to `.images-trash` |
| History | Per-note timestamped snapshots, named milestones, a line diff against the current note, restore (capturing the pre-restore state), deletion and retention that keeps labelled versions |
| Find and link | Whole-vault search with snippets, global replace, wiki-link navigation and a force-laid note graph |
| Export | Markdown, a self-contained, CSP-protected HTML file with sanitised raw HTML, and a paginated PDF with vector charts, graphs and ink |
| Appearance | Light/dark paper, UI scale, page zoom, standard/Protanopia/Deuteranopia/Tritanopia/Monochrome palettes, system font discovery |

Keyboard: `Ctrl+N` new note, `Ctrl+S` save now, `Ctrl+F` search, `Ctrl+P`
export the note as PDF, `Ctrl+Z` / `Ctrl+Shift+Z` undo/redo, `Ctrl+=` /
`Ctrl+-` page zoom, `Escape` or `Ctrl+Enter` finish a block edit. The app menu
lists the same actions.

## Build

Requirements:

- Rust 1.80 or newer (`rustup` recommended)
- a C toolchain and `pkg-config`
- development headers for X11 and Wayland (`libx11-dev`, `libxkbcommon-dev`,
  `libwayland-dev` on Debian/Ubuntu; equivalent packages elsewhere)
- OpenGL drivers (Mesa or the vendor driver)

```bash
cargo build --release --locked
./target/release/inkdown
```

The binary supports both X11 and Wayland and chooses at runtime. It needs no
system web view and no Python/Node runtime. For the widest compatibility,
prefer the AppImage below: it carries the Rust binary and its non-system
libraries while still using the host GPU drivers.

### AppImage

```bash
./packaging/build-appimage.sh
# build/Inkdown-1.0.0-<arch>.AppImage
```

The script builds in release mode, stages the binary, desktop entry, icon and
AppStream metadata, and calls `linuxdeploy` (downloaded on first use) to produce
an AppImage. Set `LINUXDEPLOY=/path/to/linuxdeploy` to use an existing copy.

### System install

```bash
cargo build --release --locked
sudo ./packaging/install.sh
```

`PREFIX` (default `/usr/local`) and `DESTDIR` are honoured. The installer places
`inkdown`, `inkdown.desktop`, the scalable icon and the AppStream metadata in
the standard locations.

## Notes folder and formats

The default vault is `$INKDOWN_VAULT` if set, otherwise `~/Documents/Inkdown`.
Each note is a `.inkdown` JSON document with the same externally-tagged item
kinds and ISO-8601 dates as the macOS app, so notes can move between platforms.
The vault also holds:

```text
images/                 imported images
.trash/                 deleted notes, recoverable from the Trash window
.backups/               five rotating saves per note
.templates/             saved templates
.versions/<note-id>/    version snapshots
.inkdown-vault          vault marker
```

Application settings live in `~/.config/inkdown/settings.json` and
`~/.config/inkdown/app.json`; `INKDOWN_SETTINGS` overrides the former for
portable/test runs.

## Tests

```bash
cargo test -p inkdown-core   # 64 core tests
cargo build -p inkdown       # native UI crate
```

The core suite covers the document model and wire format, Markdown parsing,
expression evaluation, graph sampling and key points, chart/table binding,
repository operations, version retention and line diffs, search, note-graph
layout, HTML sanitisation and PDF structure, pagination, encoding and vector
drawing.

## Honest platform limits

This is a full native rewrite, not a byte-for-byte port of the Swift UI. The
following macOS features are not yet present, and are listed in `TODO.md`:

- **PDF text encoding and mathematics** — PDFs use the base-14 fonts, so text
  outside WinAnsi (for example CJK) appears as `?`; mathematics is written as
  readable linear text rather than typeset.
- **Mermaid diagrams** — the fenced source is shown with a clear notice; no
  JavaScript runtime is embedded, so diagrams are not drawn.
- **HTML previews and media embeds** — raw HTML is sanitised and shown as text;
  PDF/audio/video attachments are not embedded.
- **Ink lasso, grouping, snapping and eraser splitting** — individual strokes
  and shapes can be drawn and erased, but the selection/group toolset is absent.
- **Full TeX/SwiftMath coverage** — the native layout engine covers the common
  math constructs listed above, not the complete TeX math language.
- **macOS VoiceOver/AppKit accessibility and Reduce Transparency** — colour
  vision modes and interface scaling exist, but there is no screen-reader
  bridge in egui.
- **Search/outline scroll-to-match** — hits open the note and outline headings
  open the block editor; neither scrolls the page to the exact paragraph.
- **Properties and CSV import UI** — frontmatter is parsed and the CSV decoder is
  tested, but there is no dedicated properties inspector or CSV file picker.

The Linux binary, AppImage and installer were authored on a macOS host. The
native UI crate compiles there, the binary was smoke-started against a temporary
vault, and the core suite passes; PDF exports were rendered with the macOS
CoreGraphics viewer, not a Linux one. **The AppImage itself has not been built or
launched on Linux in this environment**. Run the packaging script on a Linux
machine (or in a Linux container with FUSE/extract support) before publishing a
release.

## Project layout

```text
crates/inkdown-core/     pure model, Markdown, math, graphs, charts, repository,
                         versions, search, note graph, export
crates/inkdown/          eframe application: theme, math layout, chart and graph
                         views, page renderer, editors, app shell, entry point
assets/                  desktop entry, AppStream metadata, scalable icon
packaging/               AppImage and system-install scripts
```

## License

Apache-2.0, as declared in `Cargo.toml`.

# Inkdown for Windows

A native Windows desktop workspace for Markdown, mathematics, charts, function
graphs, images, and ink. The app is written in **C# 12 / .NET 8** with
**Avalonia 11** (Win32 windowing and Skia rendering) and ships as a
self-contained `win-x64` application for Windows 10 and Windows 11.

The note format is the same readable `.inkdown` JSON used by the macOS app.
Vaults are interchangeable: open a macOS vault on Windows, or the reverse, and
notes keep their text, positions, floats, charts, graphs, ink, tags, and page
sizes.

## Requirements

- Windows 10 1809 or newer, or Windows 11, x64.
- For development: the .NET 8 SDK (Visual Studio 2022 or the SDK alone).
- The published application needs no installed runtime.

## Run a development build

```powershell
dotnet run --project src/Inkdown.Windows/Inkdown.Windows.csproj
```

## Build the portable app

```powershell
powershell -ExecutionPolicy Bypass -File scripts/package-windows.ps1
```

The script publishes a self-contained single-file executable and writes a zip:

```text
dist/Inkdown-win-x64/Inkdown.exe
dist/Inkdown-2.0.0-win-x64.zip
```

The executable can be copied anywhere; there is no installer and no registry
write. Note that Windows SmartScreen may warn about an unsigned executable. A
signed MSIX/installer and `.inkdown` shell association are tracked in
`TODO.md`.

From macOS or Linux the same portable build can be produced with:

```bash
bash scripts/package-windows.sh
```

## Tests

```powershell
dotnet test tests/Inkdown.Core.Tests/Inkdown.Core.Tests.csproj
```

The suite covers the Swift-compatible JSON contract, Markdown and inline
syntax, frontmatter import, tags and comments, math, all chart kinds, graph
sampling, note repository operations, trash, folders, backups, versions,
search and links, export sanitisation, version diffs, and HTML visual
embedding. The current suite has **54 passing tests**.

## Features

- **One continuous page.** Reflowing Markdown prose, headings, lists, task
  lists, tables, callouts, code, frontmatter, images, reference links, and
  footnotes share a paper surface. Paragraphs edit in place.
- **Mathematics.** Display `$$...$$` uses a native layout engine for stacked
  fractions, scripts, radicals, matrices, large operators, scalable
  delimiters, accents, text, and spacing; inline math uses readable Unicode.
  Unsupported commands fall back to Unicode instead of failing. A native
  expression evaluator powers graph functions and parameter sliders without a
  browser or network access.
- **Mermaid diagrams.** Flowcharts (`TD`, `TB`, `BT`, `LR`, `RL`) and sequence
  diagrams are laid out and painted natively, with labelled source blocks for
  unsupported diagram types. No browser or network dependency.
- **Fourteen chart kinds.** Line, smooth line, step line, area, stacked area,
  bar, stacked bar, horizontal bar, scatter, histogram, box plot, dot plot,
  pie, and donut, with CSV/Markdown-table binding, colours, ranges,
  logarithmic axes, annotations, error bars, secondary axes, per-series
  expressions, trend lines, and a live preview.
- **Live graphs.** Multiple functions with derivatives, named parameters,
  implicit relations, parametric and polar curves, annotations, named compass
  and straightedge constructions, grid and axis controls, roots,
  intersections, pan, and zoom.
- **Canvas objects.** Draggable and resizable charts, graphs, images, and text
  boxes, with locking, layering, anchors, nudging, and deletion.
- **Ink.** Pen, highlighter, line, arrow, rectangle, ellipse, diamond, and
  eraser tools, with colour and width. Lasso selection, group/ungroup, group
  transforms, 8-point snapping, eraser splitting, nudge, and group-aware
  delete use the same `.inkdown` drawing data as the Mac app.
- **Notes you own.** Autosave, folders, pinning, favourites, templates, daily
  notes, image import, image cleanup, trash with permanent deletion, and
  copy-on-save backups.
- **Version history.** Timestamped snapshots, named milestones, a line diff
  against the current note, and restore that first preserves the pre-restore
  state.
- **Find anything.** Sidebar filtering by title and body, favourites, pins,
  folder, and tag; whole-vault search with snippets and jump-to-match;
  replace across the vault; backlinks and unresolved-link reporting; a
  clickable note graph.
- **Files and vaults.** Open `.inkdown`, Markdown, or text files from the
  File menu, drag-and-drop, or a startup argument. Switch vaults in the same
  window; outside files imported into the vault keep working links.
- **Embedded media.** Images render inline. PDF, audio, video, file, and note
  embeds render as clickable cards and open in the OS default application.
- **Export.** Markdown, self-contained script-free HTML (with canvas visuals
  embedded), paginated PDF with selectable prose, and a PNG of the page.
- **Appearance.** Light, dark, and system theme, dyslexia reading aids,
  colour-vision palettes, page zoom, reading-width control, sidebar word counts,
  and an interface-size setting for chrome and dialogs.

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| `Ctrl+N` | New note |
| `Ctrl+O` | Open an `.inkdown`, Markdown, or text file |
| `Ctrl+S` | Save |
| `Ctrl+W` | Close tab |
| `Ctrl+Tab` / `Ctrl+Shift+Tab` | Next / previous tab |
| `Ctrl+Z` / `Ctrl+Y` | Undo / redo |
| `Ctrl+Enter` | Commit the paragraph and start a new one |
| `Ctrl+F` | Focus sidebar search |
| `Ctrl+Shift+F` | Search the whole vault |
| `Ctrl+G` / `Ctrl+Shift+G` | Group / ungroup selected ink |
| `Ctrl+A` | Select all ink in the current layer |
| `Ctrl+Shift+Arrow` | Resize the selected canvas object |
| `Ctrl++` / `Ctrl+−` / `Ctrl+0` | Zoom in / out / reset |
| `F2` | Rename the note |
| Arrow keys | Nudge the selected canvas object |
| `Shift+Arrow` | Nudge by a larger step |
| `Delete` | Delete the selected object |
| `Esc` | Leave the ink tool |

## Where data lives

- The default vault is `%USERPROFILE%\Documents\Inkdown`.
- `settings.json` and `session.json` are under
  `%APPDATA%\Inkdown`.
- Each note is one `.inkdown` file. Notes can be in subfolders.
- Images are in `images/`.
- Trash, templates, backups, and version history live in hidden `.trash`,
  `.templates`, `.backups`, and `.versions` folders inside the vault. Named
  versions are never pruned.

The vault can be changed in Settings and is reloaded in the current window.

## Project layout

```text
Inkdown.sln
src/Inkdown.Core/          Model, Swift-compatible JSON, Markdown, math, charts,
                           graphs, repository, versions, search, export, diff
src/Inkdown.Windows/       Avalonia shell and native renderers
  Controls/                Markdown, charts, graphs, ink
  Rendering/               Chart and graph painters
  Services/                Settings, PDF
  Styles/                  Shared light/dark theme
  Views/                   Main window, page, editors, dialogs
tests/Inkdown.Core.Tests/  54 xUnit tests
scripts/                   Windows and cross-platform packaging
```

## Known limits

These are real parity gaps with the macOS app, tracked in `TODO.md`:

- Native Mermaid coverage is limited to flowcharts/graphs and sequence
  diagrams. Class, state, ER, gantt, pie, journey, and Git diagrams use the
  labelled source-block fallback.
- Some advanced LaTeX commands still fall back to readable Unicode rather than
  native layout.
- Media cards open files in the OS default application; they do not embed a
  PDF reader or audio/video player inside the page.
- Accessibility names and keyboard traversal cover the main shell and canvas,
  but the full screen-reader, high-contrast, and per-region interface-scale
  review is still open. There are no Avalonia UI-level tests yet.
- The portable build is unsigned and not associated with `.inkdown` in
  Explorer.
- The UI compiles with zero errors on the development host, but it has not
  been executed on a real Windows 10/11 machine yet.

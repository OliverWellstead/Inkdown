# TODO — Inkdown for Windows

Status: the core model, parsers, repository, search, versions, and exports are
covered by **54 passing tests**. The Avalonia application builds with zero
errors on the development host. No Windows 10/11 machine has run it yet.

## Blocking before a public Windows release

- **W-009 — Run and validate on Windows 10 and Windows 11.** Launch the
  published `win-x64` build on clean x64 machines, check first-run vault
  creation, file dialogs, single-file extraction, DPI scaling, dark theme,
  PDF export, and shutdown. Capture any crash logs.
- **W-010 — Produce a signed installer.** Add an MSIX or WiX/Inno Setup
  installer, Authenticode signing, upgrade/uninstall behavior, and Explorer
  association for `.inkdown` files. The portable zip is not a substitute.
- **W-011 — Add a Windows UI automation test pass.** Verify keyboard focus,
  tab order, screen-reader names, high-contrast behavior, and text scaling at
  125%, 150%, and 200% DPI.

## Remaining feature parity

- **W-002 — Finish Mermaid diagram coverage.** Flowcharts/graphs (top-down,
  bottom-up, left-right, right-left) and sequence diagrams now use the native
  layout engine. Class, state, ER, gantt, pie, journey, and Git diagrams still
  fall back to a labelled source block.
- **W-006 — Complete the accessibility pass.** Automation names, a live status
  region, and canvas Tab/Shift+Tab traversal are present. Sidebar rows,
  swatches, chart/graph controls, and every dialog control still need a
  systematic screen-reader and high-contrast review.
- **W-007 — Verify exact interface scaling.** Chrome text and dialogs scale
  with the interface-size setting, independently of document prose. Exact
  per-region Standard/Large/Extra Large/Largest behavior still needs a Windows
  DPI validation pass.
- **W-015 — UI-level tests.** Add Avalonia headless tests for MainWindow
  construction, page editing, chart/graph dialogs, and export commands.

## Completed

- [x] Swift-compatible `.inkdown` model and JSON contract.
- [x] Markdown parser, inline parser, tags, comments, references, tables,
  callouts, footnotes, and sanitisation.
- [x] Charts, graphs, math evaluation, repository, trash, folders, backups,
  versions, search, backlinks, and export core.
- [x] Avalonia shell, page renderer, chart/graph/ink canvases, editors,
  dialogs, version diff, note graph, settings, templates, trash, search, and
  exports.
- [x] Self-contained `win-x64` packaging scripts and app icon.
- [x] **W-001:** Native display-math layout for fractions, superscripts and
  subscripts, radicals, matrices, big operators, scalable delimiters, accents,
  text, and spacing. Unsupported commands fall back to readable Unicode.
- [x] **W-003:** Ink lasso selection, group transforms, 8-point snapping,
  group/ungroup, eraser splitting, select-all, nudge, and group-aware delete.
- [x] **W-004:** Chart editor exposes per-series expressions, secondary-axis
  flags, error bars, annotations, and trend-series selection.
- [x] **W-005:** Graph editor exposes annotations and a named geometry
  construction editor, plus parametric/polar colour and visibility controls.
- [x] **W-008:** Paginated PDF export with an invisible text layer, so prose is
  selectable and searchable without embedding fonts.
- [x] **W-012:** Open `.inkdown`, Markdown, and text files from the menu,
  drag-and-drop, or a startup argument; outside files are copied into the
  vault and in-vault files open in place.
- [x] **W-013:** Switch vaults in the current window, preserving the shell and
  reloading the library instead of relaunching.
- [x] **W-016:** Sidebar rows honour the word-count preference.
- [x] **W-019:** PDF, audio, video, file, image, and note embeds render as
  clickable cards and open in the OS default application.
- [x] **W-020:** The Settings reading-width toggle controls the narrow measure.

# Features

Inkdown is one continuous, zoomable paper page rather than a stack of blocks. Headings, prose, tables, callouts, code, images, graphs and ink all sit on the same page and can be dragged, anchored and layered.

The macOS app is the reference implementation. Windows, Linux and the web edition implement subsets of these features; their gaps are tracked in [TODO.md](../TODO.md). Menu keys are on [Keyboard Shortcuts](Keyboard-Shortcuts.md).

## Writing

- **In-place Markdown.** Headings, emphasis, lists, task lists, tables, callouts, fenced code, block quotes and YAML frontmatter typeset while you edit.
- **One page.** Paragraphs, floating images, graphs, charts, text boxes and ink share a canvas with paragraph anchoring, grouping, locking and layers.
- **Notes you own.** Autosave, folders, tags, favourites, pins, templates, trash, backups and version history with named milestones.

## Mathematics

- Inline and display LaTeX, typeset natively (math-mode typesetting — not a full TeX engine).
- A native expression evaluator behind live graphs and parameter sliders.
- SwiftMath on macOS; KaTeX in the web edition; readable linear math in Linux PDFs.

## Graphs and charts

- **Function graphs:** explicit, implicit, parametric and polar plots; derivatives, roots and intersections; parameter sliders; sampled natively for smooth interaction.
- **Charts:** fourteen chart types fed by CSV or Markdown-table data.
- Charts, graphs and floating ink are rasterized as PNG figures in HTML and PDF exports.

## Images and ink

- **Image markup (macOS):** a layer-based editor with blend modes, non-destructive exposure/contrast/saturation/vibrance/warmth/tint/sepia/sharpness/blur/vignette adjustments, presets, brushes, shapes, movable and resizable text, transform handles, rotate, flip, aspect-ratio crops and zoom/pan. Results are saved into the vault and stay undoable.
- **Vector ink:** pen, highlighter, shapes and eraser, stored with the note and scaled with the page. The freeform canvas and full ink toolset are macOS-only; the ports document their gaps.

## Finding and linking

- Vault-wide search and replace.
- Wiki links, backlinks, outline and a note graph.
- Sidebar search is precomputed per note, so filtering stays fast on large vaults.

## Code workspace (macOS)

A built-in editor for project folders: file browser, tabs, syntax highlighting, line numbers, single-file runs, project build/test presets and a read-only source-control sheet. See [Code Workspace](Code-Workspace.md).

## Export

- Markdown.
- Self-contained, script-free HTML: raw HTML scripts are stripped, and the bundled Mermaid renderer is inlined rather than loaded from a CDN.
- PDF.

Exact export support varies by edition; the Linux port uses base-14 PDF fonts and shows Mermaid source with a notice.

## Appearance and accessibility

- Light and dark paper.
- Page zoom and interface scaling.
- Dyslexia reading aids.
- Colour-vision palettes.
- Keyboard navigation and accessibility names across the main shell and canvas; the full screen-reader and high-contrast review is tracked in [TODO.md](../TODO.md).

## Platform notes

- The freeform canvas (ink, charts, live graphs) is macOS-only.
- Windows Mermaid coverage is limited to flowcharts/graphs and sequence diagrams.
- The web edition turns the canvas into a responsive column; ink and text boxes are displayed, not authored.
- Linux lacks ink lasso, grouping, snapping and eraser splitting, and has no screen-reader bridge in egui.

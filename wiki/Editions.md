# Editions

Inkdown has four implementations of one document format. The macOS app is the reference; the other editions are native ports that document their parity gaps in [TODO.md](../TODO.md).

## Platform matrix

| Edition | Stack | Status | Where |
| --- | --- | --- | --- |
| macOS | Swift 6, SwiftUI, AppKit, Core Text, SwiftMath | Released, reference implementation | `inkdown-mac/` |
| Windows | C# 12, .NET 8, Avalonia 11, SkiaSharp | Released (x64, x86) | `inkdown-windows/` |
| Linux | Rust, egui/eframe, OpenGL | Under development | `inkdown-linux/` |
| Web | TypeScript, Vite, KaTeX, Mermaid | Under development | `inkdown-web/` |

Versions differ per edition; the current numbers are on [Home](Home.md).

## macOS

- macOS 14 Sonoma+, Apple silicon.
- Full feature set: continuous page, ink, charts, live graphs, image markup, code workspace, version history, export.
- Native PDF export through Core Text; HTML export inlines the Mermaid renderer and strips raw-HTML scripts.
- Known limits: the canvas is macOS-only, LaTeX is math-mode typesetting, and exports rasterize charts, graphs and floating ink.

## Windows

- Windows 10 1809+/11, x64 or x86; self-contained builds.
- Avalonia shell, SkiaSharp rendering, native PDF export.
- Known limits: Mermaid coverage is limited to flowcharts/graphs and sequence diagrams; media cards open files in the OS default app; full screen-reader/high-contrast review is open.
- Validated on Windows 11 x64, including the 32-bit build running as a 32-bit process. A physical 32-bit Windows install has not been tested.

## Linux

- Rust, egui and OpenGL; runs on X11 and Wayland, choosing at runtime.
- No web view, Python or Node runtime; the AppImage carries the binary and its non-system libraries.
- Known limits: PDFs use base-14 fonts (text outside WinAnsi becomes `?`) and write math as linear text; Mermaid source is shown as a notice; raw HTML is sanitised as text; lasso, grouping, snapping and eraser splitting are absent; no screen-reader bridge.
- The AppImage has not been built or launched on Linux in this workspace.

## Web

- TypeScript port of the macOS core model and rendering rules, not a screenshot.
- Notes and pasted images live in `localStorage`, with export/import.
- Deliberate differences: the canvas becomes a responsive column; ink and text boxes are displayed, not authored; there are no filesystem folders, PDF export or native LaTeX (KaTeX renders math, TeX source is preserved in HTML exports).

## Cross-edition compatibility

- All editions read and write the same `.inkdown` JSON shape.
- Vaults move between macOS, Windows and Linux without conversion.
- Behaviour changes must be described in [CHANGELOG.md](../CHANGELOG.md) clearly enough for another edition to implement them (see [Releases](Releases.md)).

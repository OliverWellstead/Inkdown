# Inkdown

**A local-first mathematical notebook.** Markdown, LaTeX math, live function graphs, 14 chart types, images, and vector ink share one continuous, zoomable page. Notes autosave as portable `.inkdown` JSON, with version history, vault-wide search, and export.

Inkdown is a native desktop app on macOS, Windows, and Linux, with a TypeScript browser edition as well. There is no account, cloud service, telemetry, or network requirement for writing.

## Editions

| Edition | Stack | Status | Guide |
| --- | --- | --- | --- |
| macOS | Swift 6, SwiftUI, AppKit, Core Text, SwiftMath | Reference app. Full canvas; 245 tests. | [inkdown-mac](inkdown-mac/README.md) |
| Windows | C# 12, .NET 8, Avalonia 11, SkiaSharp | Native port; 54 tests. Not yet executed on Windows 10/11 hardware. | [inkdown-windows](inkdown-windows/README.md) |
| Linux | Rust, egui/eframe, OpenGL | Native port; 64 core tests. AppImage not yet built or launched on Linux. | [inkdown-linux](inkdown-linux/README.md) |
| Web | TypeScript, Vite, KaTeX, Mermaid | Browser app. TypeScript check, production build, and 34 core/UI tests pass. | [inkdown-web](inkdown-web/README.md) |

Each edition uses the same `.inkdown` document shape. Vaults can move between the macOS, Windows, and Linux apps without conversion.

## What it does

- **One continuous page.** Headings, prose, tables, callouts, code, images, and frontmatter share an editable paper page; Markdown typesets in place.
- **Mathematics.** Inline and display LaTeX, with a native expression evaluator behind graphs and parameter sliders.
- **Graphs and charts.** Live function plots (implicit, parametric, polar, derivatives, roots, intersections) and fourteen chart types with CSV or Markdown-table data.
- **Vector ink.** Pen, highlighter, shapes, and eraser, stored with the note and scaled with the page. macOS has the complete toolset; the desktop ports document their gaps.
- **Notes you own.** Autosave, folders, tags, favourites, pins, templates, trash, backups, and version history with named milestones.
- **Find and link.** Vault-wide search and replace, wiki links, backlinks, outline, and a note graph.
- **Export.** Markdown, self-contained script-free HTML, and PDF. Exact export support varies by platform.
- **Accessibility and appearance.** Light/dark paper, page zoom, interface scaling, dyslexia reading aids, and colour-vision palettes.

## Repository layout

```text
inkdown-mac/                    Full Swift app and reference implementation
inkdown-windows/                Native .NET/Avalonia port
inkdown-linux/                  Native Rust/egui port
inkdown-web/                    TypeScript browser app and local-first store
other/Inkdown-file-converter/   Static document-to-.inkdown converter
other/inkdown-website/          Static product site and release browser
```

## Build and run

Each edition has its own toolchain and guide. The shortest path:

```bash
# macOS 14+, Swift 6
cd inkdown-mac && bash scripts/package.sh

# Windows 10/11, .NET 8
dotnet run --project inkdown-windows/src/Inkdown.Windows/Inkdown.Windows.csproj

# Linux, Rust 1.80+
cd inkdown-linux && cargo build --release --locked

# Web app, Node 18+
cd inkdown-web && npm install && npm run build
```

Packaging, installer, signing, and sandbox details are in each edition's README.

## Notes format

The default vault is `~/Documents/Inkdown` on macOS and Linux and `%USERPROFILE%\Documents\Inkdown` on Windows. Each note is a readable JSON `.inkdown` file; images, backups, templates, trash, and version history live in hidden folders alongside it. The web edition stores the same document shape in browser `localStorage`.

## Testing

| Edition | Command |
| --- | --- |
| macOS | `bash scripts/test.sh` from `inkdown-mac/` |
| Windows | `dotnet test inkdown-windows/tests/Inkdown.Core.Tests/Inkdown.Core.Tests.csproj` |
| Linux | `cargo test -p inkdown-core` from `inkdown-linux/` |
| Web | `npm test` from `inkdown-web/` (Vitest) |

## Status

The macOS app is the reference implementation. Windows and Linux are native ports with parity gaps tracked in their `TODO.md` files; neither has been validated on its target operating system in this workspace. The browser edition in `inkdown-web/` builds, typechecks, and passes its Vitest suite; its remaining parity gaps are tracked in `inkdown-web/TODO.md`. The document converter and product site are standalone static pages.

## License

Apache License 2.0. See [LICENSE](LICENSE).

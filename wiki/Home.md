# Inkdown wiki

Inkdown is a local-first mathematical notebook for macOS, Windows, Linux and the browser. Markdown, LaTeX math, live function graphs, charts, images and vector ink share one continuous, zoomable page. Notes autosave as portable `.inkdown` JSON in a vault you own — no account, cloud service, telemetry or network requirement for writing.

## Start here

| Page | What it covers |
| --- | --- |
| [Getting Started](Getting-Started.md) | Download, install, first note, vault locations |
| [Features](Features.md) | What the app does, in detail |
| [Keyboard Shortcuts](Keyboard-Shortcuts.md) | macOS menu keys for notes, math, objects and code |
| [Code Workspace](Code-Workspace.md) | The macOS editor, runner and source-control sheet |
| [Editions](Editions.md) | Stacks, requirements and known limits per platform |
| [Architecture](Architecture.md) | Repository layout, document model, storage |
| [Document Format](Document-Format.md) | The shared `.inkdown` JSON shape and compatibility rules |
| [Building and Testing](Building-and-Testing.md) | Build commands, test suites, CI |
| [Releases](Releases.md) | Versioning, packaging, signing, changelog rules |
| [Performance](Performance.md) | Measured macOS operations and how to re-check them |
| [Wiki Maintenance](Maintenance.md) | How this wiki stays current |

## Current versions

<!-- BEGIN GENERATED:status -->

_Generated from each edition’s manifest by `wiki/scripts/refresh-status.py`; do not edit by hand._

| Edition | Version | Manifest | Status |
| --- | --- | --- | --- |
| macOS | 0.1.3 | `inkdown-mac/Info.plist` | Released — reference implementation |
| Windows | 0.1.2 | `inkdown-windows/src/Inkdown.Windows/Inkdown.Windows.csproj` | Released (x64, x86) |
| Linux | 0.1.1 | `inkdown-linux/Cargo.toml` | Under development |
| Web | 0.1.1 | `inkdown-web/package.json` | Under development |

<!-- END GENERATED:status -->

## The project at a glance

- **Reference implementation:** `inkdown-mac/` — Swift 6, SwiftUI and AppKit, Core Text rendering, SwiftMath.
- **Ports:** `inkdown-windows/` (.NET 8, Avalonia, SkiaSharp), `inkdown-linux/` (Rust, egui, OpenGL), `inkdown-web/` (TypeScript, Vite, KaTeX, Mermaid).
- **Shared contract:** every edition reads and writes the same `.inkdown` JSON document shape, so a vault can move between the desktop apps without conversion.
- **Working demo:** `demo/` is a self-contained vault whose feature tour exercises every object type.

## Source of truth

The wiki explains and links; it does not replace the repository documents:

- [README.md](../README.md) — install, builds, per-edition details.
- [CONTRIBUTING.md](../CONTRIBUTING.md) — contribution, changelog, TODO and Git rules.
- [CHANGELOG.md](../CHANGELOG.md) — release history for every edition.
- [TODO.md](../TODO.md) — outstanding work, parity gaps and known limitations.
- [docs/](../docs/) — code-signing policy, SignPath checklist and Windows release notes.

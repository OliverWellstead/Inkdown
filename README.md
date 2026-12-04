# Inkdown

**A local-first mathematical notebook.** Markdown, LaTeX math, live function graphs, 14 chart types, images, and vector ink share one continuous, zoomable page. Notes autosave as portable `.inkdown` JSON, with version history, vault-wide search, and export.

Inkdown is a native desktop app on macOS, Windows, and Linux, with a TypeScript browser edition as well. There is no account, cloud service, telemetry, or network requirement for writing. An experimental Rust + Slint rewrite of the macOS app lives in `inkdown-mac-rs/`.

[![Download for macOS](https://img.shields.io/badge/Download%20for%20macOS-v0.1.0-000000?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/OliverWellstead/Inkdown/releases/download/v0.1.0/Inkdown-0.1.0-macOS.dmg)
[![Download for Windows](https://img.shields.io/badge/Download%20for%20Windows-v0.1.2-2F6B4F?style=for-the-badge&logo=windows&logoColor=white)](https://github.com/OliverWellstead/Inkdown/releases)

**macOS 14+, Apple silicon:** [download the disk image](https://github.com/OliverWellstead/Inkdown/releases/download/v0.1.0/Inkdown-0.1.0-macOS.dmg) · [release notes](https://github.com/OliverWellstead/Inkdown/releases/tag/v0.1.0)

**Windows 10/11, 64-bit or 32-bit:** [download the installer](https://github.com/OliverWellstead/Inkdown/releases) · [release notes](https://github.com/OliverWellstead/Inkdown/releases/tag/v0.1.2-windows) · [install guide](#windows-edition)

## Editions

| Edition | Stack | Status | Guide |
| --- | --- | --- | --- |
| macOS | Swift 6, SwiftUI, AppKit, Core Text, SwiftMath | Live Build, V0.1.0 | [macOS edition](#macos-edition) |
| macOS (Rust/Slint) | Rust, Slint, tiny-skia, shared Rust core | Experimental | [Rust/Slint edition](#macos-rustslint-edition-experimental) |
| Windows | C# 12, .NET 8, Avalonia 11, SkiaSharp | Released, V0.1.2 (x64, x86) | [Download](#windows-edition) |
| Linux | Rust, egui/eframe, OpenGL | under development | [Linux edition](#linux-edition) |
| Web | TypeScript, Vite, KaTeX, Mermaid | under development | [Web edition](#web-edition) |

Each edition uses the same `.inkdown` document shape. Vaults can move between the macOS, Windows, and Linux apps without conversion.

## What it does

- **One continuous page.** Headings, prose, tables, callouts, code, images, and frontmatter share an editable paper page; Markdown typesets in place.
- **Mathematics.** Inline and display LaTeX, with a native expression evaluator behind graphs and parameter sliders.
- **Graphs and charts.** Live function plots (implicit, parametric, polar, derivatives, roots, intersections) and fourteen chart types with CSV or Markdown-table data.
- **Vector ink.** Pen, highlighter, shapes, and eraser, stored with the note and scaled with the page. macOS has the complete toolset; the desktop ports document their gaps.
- **Image markup.** Right-click an image to open a layer-based editor with blend modes, non-destructive colour adjustments, brushes, shapes, movable and resizable text, transform handles, aspect-ratio crops, rotate, flip, and zoom and pan for detail work. The result is saved into the vault and stays undoable.
- **Notes you own.** Autosave, folders, tags, favourites, pins, templates, trash, backups, and version history with named milestones.
- **Find and link.** Vault-wide search and replace, wiki links, backlinks, outline, and a note graph.
- **Code workspace (macOS).** Open a project folder, browse and edit its files with syntax highlighting and line numbers, run single-file programs or a project's build and test commands, and review Git changes in a source-control sheet.
- **Export.** Markdown, self-contained script-free HTML, and PDF. Exact export support varies by platform.
- **Accessibility and appearance.** Light/dark paper, page zoom, interface scaling, dyslexia reading aids, and colour-vision palettes.

## Repository layout

```text
inkdown-mac/        Full Swift app and reference implementation
inkdown-mac-rs/     Experimental Rust/Slint rewrite of the macOS app
inkdown-windows/    Native .NET/Avalonia port
inkdown-linux/      Native Rust/egui port
inkdown-web/        TypeScript browser app and local-first store
demo/               Self-contained feature-tour vault for testing
build/              Build output, including the Windows installer payloads (generated)
release/            Zips, installer, and checksums ready to upload (generated)
archive/            Parked copies of old downloads
```

`build/`, `release/`, and `archive/` are ignored by git; delete them at any time and rerun a packaging script to regenerate the first two.

## macOS edition

Requirements: macOS 14 Sonoma or newer, a Swift 6 toolchain (Command Line Tools are enough; Xcode is not required), and network access on the first build so Swift Package Manager can fetch SwiftMath and swift-markdown-engine.

```bash
cd inkdown-mac
bash scripts/package.sh          # build build/Inkdown.app
open build/Inkdown.app

swift run Inkdown                # development build straight from SwiftPM
bash scripts/test.sh             # whole test suite, in bounded batches
bash scripts/package-dmg.sh      # build build/Inkdown.dmg
```

For a distributable build, set `DEVELOPER_ID_APPLICATION="Developer ID Application: …"` before packaging; `package.sh` then signs with the hardened runtime and seals the resource bundles. Set `NOTARY_PROFILE` to a `notarytool` keychain profile and `package-dmg.sh` notarizes and staples the DMG, then writes `build/Inkdown.dmg.sha256`. Without those variables the build is ad-hoc signed and intended for local use. To build a sandboxed app, run `ENABLE_APP_SANDBOX=1 bash scripts/package.sh release`.

Notes autosave to `~/Documents/Inkdown` by default. Settings can open another folder, copy the current library into an empty folder, and switch between recent vaults without relaunching. Pasted images are written to `images/`, deleted notes move to `.trash/`, saves keep up to five timestamped backups in `.backups/`, and version history lives under `.versions/`.

Known limits: the canvas (ink, charts, and live function graphs) is macOS-only. LaTeX support is math-mode typesetting, not a full TeX engine. HTML exports strip raw-HTML scripts and inline the bundled Mermaid renderer rather than loading a CDN. HTML and PDF exports rasterize charts, graphs, and floating ink as PNG figures.

### Code workspace

Open the code window from the Notes toolbar or **Code ▸ Open Code Workspace**
(⌥⌘C), then choose a project folder. The sidebar browses the folder, a click
opens a file in a tab, and the editor colours the language and shows line
numbers and the caret position. ⌘S saves, ⌘W closes the tab, ⌘N creates a file,
and ⌘R runs the active file. The project browser can also create, rename, and
trash files and folders, and the last project and open tabs reopen on launch.

The Project menu builds, tests, or runs a whole project. It detects a Swift
Package, Node, Rust, Make, or Python project from its root manifest, streams the
tool's output and exit status into the output panel, and can stop it; ⌘B, ⌘U, and
⇧⌘R are the shortcuts. Run executes one file at a time with the language's
interpreter: Swift, Python, JavaScript, shell, Ruby, Go, and Java. ⌘. stops the
process.

**Source Control** lists the Git changes in the working tree with staged and
untracked badges and shows the selected file's diff. It is read-only for now.
This is still a focused code workspace, not a full IDE: project commands are
fixed presets without custom run configurations, and there is no integrated
terminal, debugger, or language-server completion or diagnostics. Source
Control cannot stage, commit, or switch branches. The project tree stops after
20,000 files, files above 5 MB are not opened, at most 40 tabs stay open, and
Markdown files open as plain text in this editor (the note canvas remains the
Markdown editor for `.inkdown` notes).

## macOS Rust/Slint edition (experimental)

`inkdown-mac-rs/` is an experimental Rust rewrite of the macOS app built with [Slint](https://slint.dev). It reuses the shared `inkdown-linux/crates/inkdown-core` model and storage layer, so it reads and writes the same `.inkdown` vaults, but replaces the Swift interface with one Slint window and a custom `tiny-skia` page renderer.

Requirements: macOS 14 or newer and Rust 1.80 or newer. Slint uses the native window and AppKit text input; there is no web view or JavaScript runtime.

```bash
cd inkdown-mac-rs
cargo build --release
./target/release/inkdown-slint
```

The default vault is `~/Documents/Inkdown`; `INKDOWN_VAULT` and `INKDOWN_SETTINGS` override the vault and settings path for testing. Notes, folders, tags, favourites, search, outline, backlinks, trash, version history, charts, graphs, ink, text boxes, images, and Markdown/HTML/PDF export are wired. Page rendering is bitmap-based: Markdown, tables, callouts, code, charts, graphs, and ink are painted at 2× and scaled with page zoom.

This port is deliberately partial and does not replace the Swift app yet. Image Markup, the code workspace, templates, daily notes, the note graph, replace across notes, colour-vision palettes, and full reading-aid typography are not implemented. The chart and graph editors expose a core subset of their macOS counterparts, and there is no app bundle, code signing, or notarised release. The remaining gaps are tracked in [TODO.md](TODO.md).

## Windows edition

Requirements: Windows 10 1809 or newer, or Windows 11, on x64 or x86 (32-bit). For development, the .NET 8 SDK (Visual Studio 2022 or the SDK alone). Both published architectures are self-contained, so the application needs no installed runtime.

### One command

Double-click `inkdown-windows/scripts/verify-windows.cmd`, or run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File inkdown-windows/scripts/verify-windows.ps1
```

It runs without prompts: x64 Release build, x86 Release build, core tests, keyboard harness, x86 publish with a 32-bit PE check on `Inkdown.exe`, `libSkiaSharp.dll`, and `av_libglesv2.dll`, launches the x64 build and confirms the main window opens, builds the unsigned installer, installs it silently per user, launches the installed app, and prints the installer SHA-256.

`-NoInstall` stops after the installer build; `-Quick` stops after the launches. The silent install writes only `%LOCALAPPDATA%\Programs\Inkdown` and leaves notes and settings untouched. If Inkdown is already running, the command closes it first (it saves on exit), so repeat runs stay prompt-free.

### What only you can do

- If you launch the unsigned installer from Explorer, SmartScreen shows "Windows protected your PC"; choose **More info → Run anyway**.
- Free code signing: the release workflow is already wired for SignPath Foundation. The repository owner applies at [signpath.org/apply](https://signpath.org/apply) (identity + MFA), then adds the variables listed in [docs/code-signing.md](docs/code-signing.md); tagged builds sign automatically from then on. This account needs write access before it can push the workflow.
- Pushing or publishing needs GitHub write access for your account.

The default vault is `%USERPROFILE%\Documents\Inkdown`; `settings.json` and `session.json` live under `%APPDATA%\Inkdown`. Images are in `images/`, and trash, templates, backups, and version history live in hidden `.trash`, `.templates`, `.backups`, and `.versions` folders inside the vault.

Known limits: native Mermaid coverage is limited to flowcharts/graphs and sequence diagrams. Media cards open files in the OS default application rather than embedding a reader. Accessibility names and keyboard traversal cover the main shell and canvas, but the full screen-reader and high-contrast review is still open. It has been run on Windows 11 x64: the window shell, every dialog, page rendering, note saving, vault switching, image storage, and Markdown/HTML/PDF export were exercised, and the 32-bit build runs as a 32-bit process on the same host. A physical 32-bit Windows installation has not been tested, and a 32-bit process has less address space for very large pages.

## Linux edition

Requirements: Rust 1.80 or newer (`rustup` recommended), a C toolchain and `pkg-config`, development headers for X11 and Wayland (`libx11-dev`, `libxkbcommon-dev`, `libwayland-dev` on Debian/Ubuntu), and OpenGL drivers (Mesa or the vendor driver).

```bash
cd inkdown-linux
cargo build --release --locked
./target/release/inkdown

./packaging/build-appimage.sh    # build/Inkdown-1.0.0-<arch>.AppImage
sudo ./packaging/install.sh      # PREFIX and DESTDIR are honoured

# Slint front end (parallel port, same core)
cargo build --release --locked -p inkdown-slint
INKDOWN_PACKAGE=inkdown-slint ./packaging/build-appimage.sh

cargo test -p inkdown-core       # 64 core tests
cargo build -p inkdown           # native UI crate
```

The binary supports both X11 and Wayland and chooses at runtime. It needs no system web view and no Python/Node runtime. The AppImage carries the Rust binary and its non-system libraries while still using the host GPU drivers. `LINKDEPLOY` is not required; `LINUXDEPLOY=/path/to/linuxdeploy` reuses an existing copy.

`crates/inkdown-slint` is a parallel Slint front end over the same core. It has a tabbed library, read preview, search and replace, trash, version history, outline, backlinks, note graph, canvas editing, image markup, math tools, templates and an in-app file browser. `INKDOWN_PACKAGE=inkdown-slint ./packaging/build-appimage.sh` packages it; the egui build remains the default until the remaining parity items in `TODO.md` are closed.

The default vault is `$INKDOWN_VAULT` if set, otherwise `~/Documents/Inkdown`. Application settings live in `~/.config/inkdown/settings.json` and `~/.config/inkdown/app.json`; `INKDOWN_SETTINGS` overrides the former for portable/test runs.

Known limits: PDFs use the base-14 fonts, so text outside WinAnsi appears as `?`, and mathematics is written as readable linear text. Mermaid source is shown with a clear notice. Raw HTML is sanitised and shown as text, and PDF/audio/video attachments are not embedded. Ink lasso, grouping, snapping, and eraser splitting are absent. There is no screen-reader bridge in egui. The AppImage has not been built or launched on Linux.

## Web edition

```bash
cd inkdown-web
npm install
npm run dev       # development server
npm run build     # typecheck and build dist/
npm run preview   # serve the production build
npm test          # vitest: core parser/renderer/math/library and UI smoke tests
```

The web edition ports the macOS core model and rendering rules, not a screenshot of the app. It reads and writes the same `.inkdown` JSON document shape used by `inkdown-mac`. Notes and pasted images live in browser `localStorage`, with export/import for files.

Deliberate differences from the macOS app: the freeform canvas becomes a responsive column. Ink drawings and text boxes are displayed, not authored; the pen/highlighter/lasso tools remain macOS-only. Filesystem folders, PDF export, and native LaTeX typesetting are not reproduced. Math is rendered with KaTeX in the app and preserved as TeX source in exported HTML.

## Notes format

The default vault is `~/Documents/Inkdown` on macOS and Linux and `%USERPROFILE%\Documents\Inkdown` on Windows. Each note is a readable JSON `.inkdown` file; images, backups, templates, trash, and version history live in hidden folders alongside it. The web edition stores the same document shape in browser `localStorage`.

## Testing

| Edition | Command |
| --- | --- |
| macOS | `bash scripts/test.sh` from `inkdown-mac/` |
| macOS (Rust/Slint) | `cargo build` from `inkdown-mac-rs/` (no automated tests yet) |
| Windows | `dotnet test tests/Inkdown.Core.Tests/Inkdown.Core.Tests.csproj` from `inkdown-windows/` |
| Linux | `cargo test -p inkdown-core` from `inkdown-linux/` |
| Web | `npm test` from `inkdown-web/` (Vitest) |

## Status

The macOS app is the reference implementation. Windows and Linux are native ports with parity gaps tracked in [TODO.md](TODO.md); neither has been validated on its target operating system in this workspace. The browser edition in `inkdown-web/` builds, typechecks, and passes its Vitest suite; its remaining parity gaps are tracked in [TODO.md](TODO.md). The experimental Rust/Slint macOS rewrite in `inkdown-mac-rs/` builds and launches, but remains feature-incomplete and has no automated tests yet.

## Code signing policy

Free code signing provided by [SignPath.io](https://about.signpath.io/), certificate by [SignPath Foundation](https://signpath.org/).

Windows builds are produced by this repository's CI and signed there, never by hand from an unverified build. The roles (author, reviewer, approver), the build process, and the privacy statement are in [docs/code-signing-policy.md](docs/code-signing-policy.md); [docs/code-signing.md](docs/code-signing.md) explains how a certificate is obtained and how the build applies it, and [docs/signpath-checklist.md](docs/signpath-checklist.md) is the ordered checklist for activating the free SignPath Foundation signing that is already wired into the release workflow.

## Documentation

- [demo/](demo/) — a self-contained vault whose feature tour exercises every object type.
- [wiki/](wiki/) — a guided wiki covering setup, features, architecture, builds, releases and measured performance.
- [docs/code-signing.md](docs/code-signing.md) — how to get a code-signing certificate and sign a release.
- [docs/code-signing-policy.md](docs/code-signing-policy.md) — signing roles, build process, and privacy statement.
- [docs/signpath-checklist.md](docs/signpath-checklist.md) — owner steps to apply, configure, release and verify free SignPath signing.
- [CHANGELOG.md](CHANGELOG.md) — release history for every edition.
- [TODO.md](TODO.md) — outstanding work and known gaps, grouped by edition.
- [CONTRIBUTING.md](CONTRIBUTING.md) — contributor and agent guidelines.
- [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) — bundled third-party licences.

## License

Inkdown is released under the MIT License. See [LICENSE](LICENSE) for the full terms.

# Inkdown

**A local-first mathematical notebook.** Markdown, LaTeX math, live function graphs, 14 chart types, images, and vector ink share one continuous, zoomable page. Notes autosave as portable `.inkdown` JSON, with version history, vault-wide search, and export.

Inkdown is a native desktop app on macOS, Windows, and Linux, with a TypeScript browser edition as well. There is no account, cloud service, telemetry, or network requirement for writing.

switch at any time using built-in file converters

## Editions

| Edition | Stack | Status | Guide |
| --- | --- | --- | --- |
| macOS | Swift 6, SwiftUI, AppKit, Core Text, SwiftMath | Live Build, V0.1.2 | [macOS edition](#macos-edition) |
| Windows | C# 12, .NET 8, Avalonia 11, SkiaSharp | under development | [Windows edition](#windows-edition) |
| Linux | Rust, egui/eframe, OpenGL | under development | [Linux edition](#linux-edition) |
| Web | TypeScript, Vite, KaTeX, Mermaid | under development | [Web edition](#web-edition) |

Each edition uses the same `.inkdown` document shape. Vaults can move between the macOS, Windows, and Linux apps without conversion.

## What it does

- **One continuous page.** Headings, prose, tables, callouts, code, images, and frontmatter share an editable paper page; Markdown typesets in place.
- **Mathematics.** Inline and display LaTeX, with a native expression evaluator behind graphs and parameter sliders.
- **Graphs and charts.** Live function plots (implicit, parametric, polar, derivatives, roots, intersections) and fourteen chart types with CSV or Markdown-table data.
- **Vector ink.** Pen, highlighter, shapes, and eraser, stored with the note and scaled with the page. macOS has the complete toolset; the desktop ports document their gaps.
- **Image markup.** Right-click an image to draw on it, highlight, add shapes, arrows, and text, crop, or rotate it in a Markup-style sheet. The result is saved into the vault and stays undoable.
- **Notes you own.** Autosave, folders, tags, favourites, pins, templates, trash, backups, and version history with named milestones.
- **Find and link.** Vault-wide search and replace, wiki links, backlinks, outline, and a note graph.
- **Code workspace (macOS).** Open a project folder, browse and edit its files with syntax highlighting and line numbers, run single-file programs or a project's build and test commands, and review Git changes in a source-control sheet.
- **Export.** Markdown, self-contained script-free HTML, and PDF. Exact export support varies by platform.
- **Accessibility and appearance.** Light/dark paper, page zoom, interface scaling, dyslexia reading aids, and colour-vision palettes.

## Repository layout

```text
inkdown-mac/        Full Swift app and reference implementation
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

## Windows edition

Requirements: Windows 10 1809 or newer, or Windows 11, on x64 or x86 (32-bit). For development, the .NET 8 SDK (Visual Studio 2022 or the SDK alone). Both published architectures are self-contained, so the application needs no installed runtime.

### Install on Windows

Download `Inkdown-0.1.1-Setup.exe` from [Releases](https://github.com/OliverWellstead/Inkdown/releases). One setup serves both architectures: it installs the 64-bit or 32-bit build that matches the machine, per user, with no administrator prompt. Running it takes three clicks — Welcome, Install, Finish — and adds Start-menu and uninstall entries.

Windows SmartScreen may say "Windows protected your PC" because the build is not code-signed; choose **More info → Run anyway**, then compare the download with the published `SHA256SUMS.txt` if you want to be sure.

To skip the installer, download `Inkdown-0.1.1-win-x64.zip` (64-bit) or `Inkdown-0.1.1-win-x86.zip` (32-bit), extract it anywhere, and run `Inkdown.exe`. Nothing is written outside that folder except your vault and settings.

Uninstall from Settings → Apps → Installed apps → Inkdown; your notes are kept. Notes live in `%USERPROFILE%\Documents\Inkdown`, and settings and session data in `%APPDATA%\Inkdown`.

```powershell
dotnet run --project src/Inkdown.Windows/Inkdown.Windows.csproj

powershell -ExecutionPolicy Bypass -File scripts/package-windows.ps1
dotnet test tests/Inkdown.Core.Tests/Inkdown.Core.Tests.csproj

# From macOS or Linux:
bash scripts/package-windows.sh
```

Packaging publishes each architecture into `build/windows/` and writes the release zips to `release/`. Both folders sit at the repository root, beside the edition folders, and neither is committed:

```text
build/windows/Inkdown-win-x64/Inkdown.exe
release/Inkdown-0.1.1-win-x64.zip
build/windows/Inkdown-win-x86/Inkdown.exe
release/Inkdown-0.1.1-win-x86.zip
```

Both architectures are published by default; pass `-Runtime win-x64` to `package-windows.ps1`, or set `RIDS=win-x64` for `package-windows.sh`, to build only one. The executable can be copied anywhere and needs no installer.

To build the installer, which needs [Inno Setup 6](https://jrsoftware.org/isinfo.php) (`winget install JRSoftware.InnoSetup`):

```powershell
powershell -ExecutionPolicy Bypass -File scripts/build-installer.ps1
# writes release/Inkdown-0.1.1-Setup.exe and release/Inkdown-0.1.1-Setup.exe.sha256
```

One `Inkdown-0.1.1-Setup.exe` installs the 64-bit or 32-bit build that matches the machine. It installs per user into `%LOCALAPPDATA%\Programs\Inkdown`, so it never asks for administrator rights, and it adds Start-menu and uninstall entries that the uninstaller removes again. The install, launch, close, and silent uninstall cycle was exercised on Windows 11 x64; the Windows 10 checks in [TODO.md](TODO.md) are still open.

`scripts/build-icons.ps1` redraws the app icon and the installer's wizard artwork from the macOS icon geometry; rerun it only when the icon design changes.

The installer and executables are not code-signed, so Windows SmartScreen ("Windows protected your PC") and some antivirus products may warn about them; choose **More info → Run anyway**, or check the download against the published `.sha256` file. Only an Authenticode certificate removes that warning: pass `-SignTool <path to signtool.exe> -Certificate <thumbprint>` to `build-installer.ps1` to sign the setup and the installed executables during a build. A `.inkdown` shell association is tracked in [TODO.md](TODO.md).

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

cargo test -p inkdown-core       # 64 core tests
cargo build -p inkdown           # native UI crate
```

The binary supports both X11 and Wayland and chooses at runtime. It needs no system web view and no Python/Node runtime. The AppImage carries the Rust binary and its non-system libraries while still using the host GPU drivers. `LINUXDEPLOY=/path/to/linuxdeploy` reuses an existing copy.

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
| Windows | `dotnet test tests/Inkdown.Core.Tests/Inkdown.Core.Tests.csproj` from `inkdown-windows/` |
| Linux | `cargo test -p inkdown-core` from `inkdown-linux/` |
| Web | `npm test` from `inkdown-web/` (Vitest) |

## Status

The macOS app is the reference implementation. Windows and Linux are native ports with parity gaps tracked in [TODO.md](TODO.md); neither has been validated on its target operating system in this workspace. The browser edition in `inkdown-web/` builds, typechecks, and passes its Vitest suite; its remaining parity gaps are tracked in [TODO.md](TODO.md).

## Documentation

- [demo/](demo/) — a self-contained vault whose feature tour exercises every object type.
- [CHANGELOG.md](CHANGELOG.md) — release history for every edition.
- [TODO.md](TODO.md) — outstanding work and known gaps, grouped by edition.
- [CONTRIBUTING.md](CONTRIBUTING.md) — contributor and agent guidelines.
- [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) — bundled third-party licences.

## License

Inkdown is released under the MIT License. See [LICENSE](LICENSE) for the full terms.

# Inkdown for macOS — Full App

A standalone, GitHub-ready copy of the **full Inkdown macOS app**: a native mathematical workspace built with Swift, SwiftUI, AppKit, and Core Text. Markdown, LaTeX, live function graphs, ink, tables, charts, and images share one continuous page.

This tree contains everything needed to build and release the full canvas app. The native Windows and Linux editions are in sibling directories; they are separate ports, not part of this Swift package.

## Highlights

- **One continuous text flow.** A single WYSIWYG page with in-place Markdown, native LaTeX (SwiftMath), aligned tables, callouts, highlighted code, images, PDF/audio/video embeds, and YAML properties.
- **Native mathematics.** Inline `$...$` and display `$$...$$` formulas are typeset with SwiftMath — no web view, JavaScript, or network round-trip.
- **Live function graphs.** Multiple functions, implicit/parametric/polar curves, named parameters as sliders, pan and zoom, and numerically found roots and intersections.
- **Fourteen chart types.** Line, smooth and step line, area, stacked area, bar, stacked bar, horizontal bar, scatter, histogram, box plot, dot plot, pie, and donut, with CSV and Markdown-table binding.
- **Vector ink above the page.** Pen, highlighter, shapes, lasso, grouping, snapping, and eraser splitting, saved with the note.
- **Notes you own.** Documents autosave as readable `.inkdown` JSON in `~/Documents/Inkdown`, with Markdown, HTML, and PDF export.
- **Version history.** Timestamped snapshots are kept per note, with a line diff against the current text, named milestones, retention that never prunes named versions, and one-click restore that preserves the pre-restore state.
- **Find it anywhere.** Global search scans every loaded note and text box, shows snippets, jumps to a match, and can replace across the whole library.

## Accessibility

- **Interface text size.** Settings ▸ Accessibility (also in the Accessibility menu) offers Standard, Large, Extra Large, and Largest for the sidebar, tabs, toolbars, and sheets. Document prose keeps its own View ▸ Zoom Page In/Out controls, so the reading surface can be enlarged independently. The page zoom scales the whole page — text, ink, charts, and floats — without re-wrapping the prose; resizing the window re-fits the measure.
- **Dyslexia reading aids.** Settings ▸ Accessibility and the Accessibility menu offer Standard, **Dyslexia comfort**, and **Dyslexia spacious**. Both aids switch note prose to SF Pro Rounded, scale it up, widen letter and line spacing, shorten the measure by centring a narrower column, and warm the paper to reduce glare. They are display-only: the note's Markdown, per-paragraph sizes, and files are never edited, and turning an aid off restores the original page exactly.
- **Colour-vision modes.** The same menu offers Protanopia, Deuteranopia, Tritanopia, and Monochrome alongside Standard. Each mode replaces the UI accent, page links, chart and graph series, note-graph groups, text-box accent, and pen swatches with a tested palette (Okabe–Ito for the three deficiencies and a lightness-ordered grey ramp for monochrome), choosing the light or dark variant to match the paper. Known palette colours keep their series position so a default chart never collapses two series onto one colour; other colours are matched by perceptual distance. Authored ink strokes, images, and the colours saved in a note are left untouched, so switching back restores the original appearance.
- **VoiceOver.** Custom canvas objects expose labels, editable-object actions, and move/resize commands; sidebar rows announce word counts and selected state and offer favorite, pin, rename, and reveal actions; the tool dock names every tool and ink swatch. Save failures are announced instead of only shown in the sidebar.
- **System settings.** The custom sidebar, tabs, and tool dock respond to Increase Contrast and Reduce Transparency. Settings ▸ Accessibility links straight to the macOS Accessibility pane.
- **Keyboard.** Canvas objects can be traversed with Tab/Shift-Tab, moved with arrow keys, resized with Option-arrow, and locked from the Object menu.

## Requirements

- macOS 14 Sonoma or newer
- Swift 6 toolchain (Command Line Tools are enough; Xcode is not required)
- Network access on the first build so Swift Package Manager can fetch SwiftMath and swift-markdown-engine

## Build and run

```bash
bash scripts/package.sh          # build build/Inkdown.app
open build/Inkdown.app
```

For a development build straight from SwiftPM:

```bash
swift run Inkdown
```

## Tests

```bash
bash scripts/test.sh        # the whole suite, in bounded batches
swift test                  # a single batch, or one suite with --filter
```

The tests use Swift Testing and exercise the core model, Markdown parser, workspace commands, canvas zoom and ink rendering, session persistence, layout, and math rendering headlessly; no UI window is launched. They run with the Command Line Tools alone.

On a Command Line Tools–only Mac, SwiftPM's `swift test` runner can exit before a large parallel batch finishes: it prints no summary and returns 0 while tests are still starting. `scripts/test.sh` runs the same suite twenty tests at a time and fails if any batch fails, so it is the reliable full-suite command there. With Xcode installed, plain `swift test` is enough.

## Build the DMG

```bash
bash scripts/package-dmg.sh
```

This builds the app and produces `build/Inkdown.dmg`: a styled installer window with the app on the left and an **Applications** shortcut on the right. The image uses HFS+.

For a distributable build, set `DEVELOPER_ID_APPLICATION="Developer ID Application: …"` before packaging; `package.sh` then signs with the hardened runtime and seals the resource bundles. Set `NOTARY_PROFILE` to a `notarytool` keychain profile and `package-dmg.sh` notarizes and staples the DMG, then writes `build/Inkdown.dmg.sha256`. Without those variables the build is ad-hoc signed and intended for local use.

## Install from a release

1. Download `Inkdown-1.1.0-macOS-arm64.dmg` (or the `.zip` bundle) and its `.sha256` checksum.
2. Verify the checksum with `shasum -a 256 -c Inkdown-1.1.0-macOS-arm64.dmg.sha256`.
3. Open the DMG and drag **Inkdown** into **Applications**.

Signed releases are notarized and pass Gatekeeper without a bypass. Ad-hoc builds are local-development artifacts; if Gatekeeper rejects one, do not disable Gatekeeper — rebuild it locally or ask the distributor for a signed release. The build is arm64 (Apple silicon) and requires macOS 14 or newer.

## Release assets

Release assets are collected from the packaging output:

| Asset | Purpose |
| --- | --- |
| `Inkdown-1.1.0-macOS-arm64.dmg` | Styled drag-to-Applications installer |
| `Inkdown-1.1.0-macOS-arm64.zip` | App bundle for direct unzipping |
| `Inkdown-1.1.0-source.zip` | Complete source tree |
| `Inkdown-1.1.0-source.tar.gz` | Complete source tree (tarball) |
| `SHA256SUMS.sha256` | Checksums for every asset |
| `RELEASE_NOTES.md` | Release description |

To publish: create tag `v1.1.0`, draft a GitHub release titled **Inkdown 1.1.0**, paste `RELEASE_NOTES.md`, and attach the assets above.

## Project layout

```text
Package.swift              Swift package for the full app
Package.resolved           Pinned SwiftPM dependency versions
Info.plist                 App bundle metadata and .inkdown association
Sources/
  InkdownCore/             Pure model, Markdown parser, storage, welcome note
  Inkdown/                 Native app layer
    InkdownApp.swift       App scene, menus, settings
    Workspace.swift        Loaded notes, autosave, undo, mutations
    Rendering/             Math, Markdown, charts, graph, ink, code highlighting
    UI/                    Content, canvas, editors, sidebar, components
    Support/               WYSIWYG editor, math typing, document actions
    Resources/             Bundled mermaid.min.js
Tests/InkdownCoreTests/    Core, Markdown, workspace, and rendering tests
scripts/package.sh         Build build/Inkdown.app
scripts/package-dmg.sh     Build build/Inkdown.dmg
scripts/test.sh            Run the whole test suite in bounded batches
scripts/make-icon.swift    Render the green app icon
scripts/make-dmg-background.swift  Render the installer artwork
```

## Notes folder

Notes autosave to `~/Documents/Inkdown` by default. Settings can open another folder, copy the current library into an empty folder, and switch between recent vaults without relaunching. The chosen folder is remembered with a security-scoped bookmark for sandboxed builds. Each note is a `.inkdown` document (readable JSON with Markdown source, positions, chart data, and vector ink). Pasted images are written to the notes folder's `images/` directory. Notes can live in subfolders, deleted notes move to a hidden `.trash/`, saves keep up to five timestamped backups, and version history lives under `.versions/` (labelled versions are kept indefinitely).

To build a sandboxed app, run `ENABLE_APP_SANDBOX=1 bash scripts/package.sh release`. The first sandboxed launch asks for a notes folder through an open panel; later launches reopen it through the bookmark. Unsandboxed local builds remain the default for development.

## Known limits

- The app is single-window oriented; notes are navigated in the sidebar.
- LaTeX support is math-mode typesetting, not a full TeX engine.
- Raw HTML previews render with scripts disabled, and Mermaid uses strict security mode. HTML exports strip raw-HTML scripts/handlers and inline the bundled Mermaid renderer; they do not load a CDN.
- HTML and PDF exports rasterize charts, function graphs, and floating ink as PNG figures; Markdown export stays text-only. Canvas float positions are not preserved in the reflowed export.
- Ad-hoc builds are not notarized and are intended for local use. A signed, notarized build is produced when `DEVELOPER_ID_APPLICATION` and `NOTARY_PROFILE` are configured. App Sandbox is available as the opt-in packaging mode described above; without it the app needs normal user access to its notes folder.
- The canvas — ink, charts, and live function graphs — is macOS-only.

## Third-party

- [SwiftMath](https://github.com/mgriebling/SwiftMath) — MIT licensed native LaTeX typesetting and math fonts.
- [swift-markdown-engine](https://github.com/nodes-app/swift-markdown-engine) — Apache 2.0 licensed TextKit 2 Markdown editor used for WYSIWYG text editing.
- [Mermaid](https://github.com/mermaid-js/mermaid) — MIT licensed diagram renderer, bundled locally as `mermaid.min.js`.

See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for the bundled licences.

## License

Inkdown is released under the Apache License 2.0. See [LICENSE](../LICENSE).

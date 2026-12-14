# Changelog

All notable changes to every Inkdown edition. Each edition keeps its own release
history because version numbers differ. Entries follow
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and
[Semantic Versioning](https://semver.org/); platform tags (`[All]`, `[macOS]`,
`[Windows]`, `[Linux]`, `[Web]`) mark where a change applies.

## Repository

### [0.1.1] — 2026-12-02

#### Added

- [All] Added `demo/`, a self-contained vault with a feature-tour note, a companion
  note for backlinks, and seven illustrations at different aspect ratios for testing
  wrapping, scaling, charts, graphs, and ink.
- [All] Linked the demo vault from the repository README.

#### Changed

- [All] Aligned the macOS, Windows, Linux, and Web editions at version 0.1.1.

### [Unreleased]

#### Changed

- [Linux] The app icon now matches the macOS and Windows artwork: a pale paper
  tile with a faint ink-dot grid, a highlighter swipe, a hand-drawn underline,
  and a green hash mark, replacing the unrelated flat page tile. The scalable
  SVG and the window icon drawn at startup share one geometry.
- [Windows] Large notes stay responsive while editing: page rebuilds keep the
  existing controls, reposition them in place, and re-measure only paragraphs
  whose text changed; shaped words are shared and the whole document is no
  longer serialized on every rebuild. In the headless harness a one-paragraph
  edit went from ~207 ms to ~1.2 ms at 400 paragraphs, ~5 ms at 1,000, ~12 ms at
  2,000 and ~15 ms at 5,000. Cold opening 5,000 paragraphs takes ~385 ms and
  ~462 MB of managed memory, so very large notes still have a one-time load
  cost.
- [All] Inkdown is now released under the MIT License. The licence file, README,
  package metadata, Linux AppStream metadata, and contributor guidelines all reflect
  the new terms.
- [All] Removed the duplicate `CONTRIBUTORS.md`; `CONTRIBUTING.md` is the single
  contributor guide.
- [All] Agent and contributor documentation now requires regular fetching and
  rebasing from `origin/main`, since multiple contributors and agents may work
  simultaneously.
- [macOS] Removed the dated `inkdown-mac/AGENTS.md`; the syncing guidance now
  lives in `CONTRIBUTING.md` and the Windows agent guide.
- [All] Windows build output moved out of `inkdown-windows/dist/`. Portable
  publishes and installer payloads now go to the repository's `build/` folder,
  and the zips, setup executable, and `.sha256` files go to `release/`. Both
  are ignored by git.
- [All] The README now opens with a Windows download button that points straight
  at `Inkdown-0.1.2-Setup.exe`, and the editions table reports Windows as
  released for x64 and x86 instead of "under development".

#### Removed

- [All] Removed the browser edition (`inkdown-web/`) together with its local-first
  store, Vitest suite, and web documentation. Inkdown now ships the macOS,
  Windows, and Linux native apps only.
- [All] Removed the experimental Rust/Slint macOS rewrite (`inkdown-mac-rs/`),
  including its Slint shell and bitmap page renderer.
- [All] Removed the `demo/` feature-tour vault, the in-repo `wiki/`, and the
  `docs/` release and code-signing notes. Setup, contribution, and release
  documentation now lives in `README.md`, `CONTRIBUTING.md`, `CHANGELOG.md`, and
  `TODO.md`.

## macOS edition

Platform tags mark where a change applies: `[All]` means the behaviour should be
matched on every platform (macOS, Windows, Linux); a native tag marks an
implementation detail that only exists there. Entries describe user-visible
behaviour so the Windows and Linux ports can implement the same feature.

### [Unreleased]

#### Changed

- [macOS] Typing in a long note is quick again. The paragraph layout cache was
  smaller than the page, so a 300-paragraph note evicted the paragraphs it had
  just measured, and every keystroke re-laid out the whole document. The cache
  now holds a whole long note, looks layouts up by a markdown hash instead of
  comparing every cached paragraph, and remembers the standardized note folder.
  A reflow pass also collects float frames once instead of scanning every item
  for every paragraph, table-bound charts parse only the paragraphs they read,
  and a preview text view skips paragraphs whose attributed text, exclusion
  paths, and width are already applied. In the headless timing test 40
  keystrokes in a 300-paragraph note went from ~8.4 s (~209 ms each) to
  ~0.12 s (~3 ms each), a full page layout pass from ~163 ms to ~2.5 ms, and a
  wrap-obstacle pass from ~42 ms to ~0.5 ms.
- [macOS] The canvas builds views only for the paragraphs and objects in and
  around the viewport, plus one screen of overscan, instead of for the whole
  note. A 300-paragraph note went from 600 text views and ~2.0 s of first
  layout to 26 text views and ~0.35 s, and the view pass on a keystroke fell
  from ~221 ms to ~24 ms. Item positions and the page size still come from the
  document, so nothing moves on the page, and the ink layer is unchanged. The
  live editor, the selection, and a pending edit are always kept, VoiceOver
  still gets the whole page, and every item keeps its one-point scroll marker
  so jumping to any paragraph still works.

#### Fixed

- [macOS] Folder creation, moves, renames, and nested folders work again after the
  Rust backend migration; the backend was reporting the parent of a new folder as
  its path, which collapsed nested folders into the vault root.
- [macOS] Restoring a note from the Trash returns it to its original folder and
  shows that destination in the Trash window; nested folders are restored too.
- [macOS] CSV import replaces a chart's labels and values without resetting its
  type, colours, axes, legend, or other settings, and reattaches expressions only
  when the row labels still match.
- [macOS] Deleting a chart row or series keeps expressions, error bars, annotations,
  and trend lines aligned with the remaining data.
- [macOS] Clicking a wrapped table cell opens the correct row and cell.
- [macOS] A manual save now writes dirty background notes whose first create-save
  never produced a file URL, and a cancelled autosave can no longer overwrite a
  newer manual save.
- [macOS] Changing the reading aid or colour-vision palette no longer rebuilds the
  window content, so open sheets and other transient UI state survive.
- [macOS] VoiceOver move, resize, and lock actions now act on the focused canvas
  object instead of the previous selection.
- [macOS] Image cleanup no longer blocks the app while it reads every note,
  template, trashed note, backup, and version snapshot. The scan and the
  deletion run in the background behind the save pipeline, the image-reference
  grammar is now a tested part of the core library, and only the result is
  applied to the window. A newer cleanup pass cancels the scan already in
  flight (`P-17`).
- [macOS] The initial note selection after duplicate-ID repair opens the newest
  prepared document rather than its re-identified twin.

### [0.1.0] — 2026-12-04

This build restarts macOS versioning at 0.1.0; the earlier macOS 0.1.x releases
were withdrawn.

#### Fixed

- [macOS] The disk image no longer crashes at launch when a note renders a maths
  formula, Mermaid diagram, or highlighted code. The packaged app now looks for
  SwiftPM's resource bundles in `Contents/Resources`, where the installer keeps
  them, instead of in the app root.

#### Added

- [macOS] Added a built-in code workspace. Open it from the Notes toolbar or
  Code ▸ Open Code Workspace, choose a project folder, and browse its files in a
  sidebar; files open in tabs with a language-aware syntax-coloured editor,
  line numbers, code indentation, the platform find bar, and an unsaved marker.
  ⌘S, ⌘W, ⌘N, and ⌘R save, close, create, and run inside the code window, and
  the last project and open tabs reopen on launch through a security-scoped
  bookmark. The project browser can create, rename, and trash files and
  folders, and the run panel streams the output and exit status of single-file
  Swift, Python, JavaScript, shell, Ruby, Go, and Java programs.
- [macOS] The code workspace can build, test, and run whole projects. It
  detects Swift Package, Node, Rust, Make, and Python projects from their root
  manifests, streams the tool's output and exit status into the same panel, and
  stops the tool from the panel. ⌘B, ⌘U, and ⇧⌘R run Build, Test, and Run
  Project; the active file still runs with ⌘R.
- [macOS] The code workspace gained a Source Control sheet. It lists the Git
  changes in the working tree with staged and untracked badges, refreshes
  without blocking the editor, and shows the selected file's diff. A folder that
  is not inside a Git repository reports that instead of an empty list.

### [0.1.3] — 2026-12-03

#### Added

- [macOS] Image Markup is now a layer-based editor. Layers can be added,
  duplicated, deleted, renamed, reordered, hidden, locked, and given their own
  opacity and one of eight blend modes (Normal, Multiply, Screen, Overlay, Soft
  Light, Hard Light, Difference, Luminosity). Drawing and erasing affect only
  the selected layer.
- [macOS] Markup gained non-destructive exposure, contrast, saturation,
  vibrance, warmth, tint, sepia, sharpness, blur, and vignette adjustments,
  with Original/Vivid/Mono/Sepia/Dramatic/Cool presets, Reset, Apply to Image,
  and full undo. Horizontal and vertical flips, 1–40 px brush sizes, brush
  opacity, custom colours, and filled rectangles and ellipses were added too.
- [macOS] The Markup canvas can zoom from Fit up to 40× its fitted size with
  pinch, ⌘-scroll, the toolbar controls, or ⌘+/⌘−, and pan with two-finger
  scrolling, Space-drag, or a middle-button drag. A percentage badge shows the
  scale while zoomed, and single keys switch tools (V, P, H, E, L, A, R, O, T, C).
- [macOS] Markup gained a Select tool. Click an object to select it, drag to
  move it, use the arrow keys to nudge (Shift for larger steps), Delete to
  remove it, and ⌘D to duplicate it. Double-clicking text reopens it for in-place
  editing. Crop now offers Free, Original, 1:1, 4:3, and 16:9 ratios from the
  contextual tool bar.
- [macOS] Selected objects can be resized with eight transform handles (four on
  text, which always keeps its proportions); hold Shift to keep the original
  proportions on any object. Choosing a palette or custom colour while an
  object is selected now recolours that object as well as setting the brush
  colour.

#### Changed

- [macOS] Pen and highlighter strokes are drawn as smoothed curves instead of
  straight segments. Brush, shape, and eraser sizes now track the zoom level,
  so editing feels the same at every magnification.

#### Fixed

- [macOS] Flattening Markup no longer relies on `NSImage.lockFocus`, whose
  Retina-scaled backing representation could leave the returned bitmap blank.
  Saved PNGs are now drawn into a pixel-sized `CGContext`, so the exported file
  contains the image and markup.

### [0.1.1] — 2026-12-02

#### Fixed

- [macOS] The About and Settings version label now reads
  `CFBundleShortVersionString` from the app bundle, so a packaged build reports its
  real version instead of a hardcoded number.

### [0.1.2] — 2026-12-03

#### Added

- [macOS] Image Markup: right-click an image and choose Markup… to open a
  Markup-style sheet with pen, translucent highlighter, eraser, line, arrow,
  rectangle, ellipse, and text tools, the macOS ink palette and stroke width,
  undo/redo, quarter-turn rotation, and drag-to-crop. Saving writes a new PNG
  into the note's `images/` folder and points the floating image object at it
  without losing its alt text; the previous file remains until Clean Up Images,
  and the replacement itself is undoable.
- [macOS] The packaged app now includes the MIT `LICENSE` in
  `Contents/Resources/LICENSE.txt`.
- [macOS] `SessionStore` now owns versioned, per-vault tab persistence, legacy path-key
  migration, and 90-day pruning, with direct round-trip, migration, and pruning tests.
- [All] Performance guards for function-graph key points, note-summary building, and a full
  ink redraw, plus tighter time budgets for the existing graph, search, and parse benchmarks.
- [macOS] `scripts/test.sh` runs the whole suite in bounded batches. It is the reliable
  full-suite command on a Command Line Tools–only Mac, where SwiftPM's `swift test` can exit
  before a large Swift Testing batch finishes.

#### Changed

- [All] Autosave writes notes, backups, and version snapshots on a serialised background task
  instead of blocking the main actor; manual saves and termination flush through the same lock,
  and an edit made during a write stays queued for the next autosave.
- [All] The sidebar shows a progress spinner while a save is in flight, and PDF export shows the
  system progress panel while a long note paginates.
- [All] The test suite uses Swift Testing throughout instead of mixing XCTest and Swift Testing.
  The tests build and run without Xcode; on a Command Line Tools–only machine use
  `scripts/test.sh` for the complete run.
- [macOS] Development policy: `AGENTS.md` now requires a changelog entry and a
  platform tag for every behaviour-changing edit, and keeps `TODO.md` and this
  file in step.

#### Fixed

- [macOS] Image cleanup now follows reference-style images, unquoted `<img src=…>`
  attributes, and HTML entities before deciding that an image is unused (`B-37`).
- [macOS] Replace All checkpoints the active note before rewriting, reflows changed
  paragraphs, and skips locked objects (`B-39`).
- [macOS] A vault switch that fails now restarts the folder watcher and keeps the
  previous vault as the launch default (`B-40`).
- [macOS] Restoring a backup or version while the prose editor is open now commits
  the edit first, so the restore is undoable and cannot be overwritten by the old
  editor snapshot (`B-41`).
- [macOS] Group is ⇧⌥⌘G instead of sharing ⌥⌘G with Insert Graph (`B-45`), and the
  sidebar delete dialog points to File ▸ Show Trash… (`U-17`).
- [All] Page zoom is now a true scale of the whole page. Previously it also re-fitted the prose
  column, so zooming re-wrapped the text while stored ink kept its old coordinates and appeared
  not to scale with the words. The measure now stays fixed in page points; only a window resize
  re-fits it, and text, ink, charts, and floats zoom together (`B-019`).

### [1.1.0] — 2026-12-01

#### Added

- [All] Dyslexia reading aids (Standard, Dyslexia comfort, Dyslexia spacious) in
  Settings ▸ Accessibility and the Accessibility menu. They switch prose to a
  rounded face, enlarge it, widen tracking and line spacing, narrow and centre
  the measure, and warm the paper. The aids are display-only: notes, per-note
  files, and authored text sizes are never rewritten, and turning an aid off
  restores the original page.
- [All] Colour-vision modes (Standard, Protanopia, Deuteranopia, Tritanopia,
  Monochrome) for the interface accent, links, chart and graph series,
  note-graph groups, text-box accent, and pen swatches. Palettes use Okabe–Ito
  for the three deficiencies and a lightness-ordered grey ramp for monochrome,
  with light and dark variants. Authored ink, images, and colours stored in a
  note are left untouched.
- [macOS] A standalone display-mode model in `InkdownCore` so the palettes and
  reading metrics can be reused by the other platform ports.
- [macOS] A reproducible release build for projects stored in iCloud
  Desktop/Documents folders: packaging now retries signing from an unmanaged
  scratch directory and fails the build if the signature does not verify.

#### Changed

- [All] Changing a reading aid or colour-vision mode repaints and reflows the
  whole library immediately, including cached note layouts, without reopening
  the note.

#### Fixed

- [macOS] `scripts/package.sh` no longer leaves an unsigned app when the project
  folder is managed by a File Provider; a failed seal now stops the build
  instead of reporting success.

### [1.0.0] — 2026-11-30

#### Added

- [All] One continuous page for Markdown, LaTeX, tables, callouts, highlighted
  code, images, and PDF/audio/video embeds, with a single WYSIWYG flow.
- [All] Native inline and display mathematics typeset with SwiftMath, with no
  web view, JavaScript, or network round trip.
- [All] Live function graphs with multiple functions, implicit, parametric, and
  polar curves, named parameter sliders, pan and zoom, and numerically found
  roots and intersections.
- [All] Fourteen chart types (line, smooth line, step line, area, stacked area,
  bar, stacked bar, horizontal bar, scatter, histogram, box plot, dot plot,
  pie, and donut) with CSV and Markdown-table binding.
- [All] Vector ink above the page: pen, highlighter, shapes, lasso, grouping,
  snapping, and eraser splitting, stored with the note.
- [All] Notes stored as readable `.inkdown` JSON in a user-chosen folder, with
  subfolders, favourites, pins, templates, daily notes, trash, and
  five-backup retention.
- [All] Version history with timestamped snapshots, named milestones that
  retention never prunes, a line diff against the current text, and safe
  one-click restore that keeps the pre-restore state.
- [All] Vault-wide search and replace with snippets, match navigation, and
  backlinks, unlinked mentions, unresolved links, and an outline.
- [All] Markdown, HTML, and PDF export. HTML is offline and script-free, embeds
  Mermaid, rasterises charts, graphs, and ink, and copies referenced images;
  PDF paginates and honours the document page size.
- [All] Page sizes (A4, Letter, A3, Infinite), page zoom, and per-note readable
  page geometry.
- [All] Accessibility: VoiceOver labels and actions for canvas objects, sidebar
  rows, the tool dock, and save failures; keyboard traversal and nudging for
  canvas objects; interface text sizes; and support for Increase Contrast and
  Reduce Transparency.
- [macOS] A styled DMG installer, an app-bundle ZIP, and SHA-256 checksums for
  release builds, with optional Developer ID signing and notarisation.

## macOS Rust/Slint edition (experimental)

This edition was removed from the repository on 4 December 2026. The entries
below record what it shipped while it was in development.

### [Unreleased]

#### Added

- [macOS] Added `inkdown-mac-rs`, a Rust and Slint rewrite of the macOS
  application. It reuses `inkdown-core` for `.inkdown` storage and adds a Slint
  shell with a bitmap page renderer for Markdown, tables, callouts, code,
  charts, function graphs, images, text boxes, and vector ink. The sidebar,
  vault picker, search, outline, backlinks, trash, version history, image
  import, page zoom, light/dark paper, and Markdown/HTML/PDF export are wired.
- [macOS] The Slint edition includes chart and graph editors for kind, labels,
  series, functions, parameters, and viewport, plus pen, highlighter, line,
  arrow, rectangle, ellipse, diamond, eraser, and lasso tools.

#### Known limits

- [macOS] This is a development build, not a replacement for the Swift app.
  Image Markup, the code workspace, templates, daily notes, the note graph,
  replace-all, colour-vision palettes, and full reading-aid typography are not
  implemented; chart and graph editing covers a subset of macOS; there is no
  app bundle, signing, or notarisation. See `TODO.md` (`RS-01`–`RS-06`).

## Windows edition

### [0.1.2] — 2026-12-03

#### Added

- [Windows] Added an owner checklist for activating the free SignPath
  Foundation signing that is already wired into the release workflow, including
  application answers, project/variable names, release approval, and signature
  verification.
- [Windows] The release workflow can submit the built installer to SignPath
  Foundation for free code signing and republish the signed bytes with a fresh
  SHA-256. It is inactive until the repository owner's SignPath application is
  approved and the repository variables are set; tagged builds stay unsigned and
  otherwise unchanged.

#### Fixed

- [Windows] Keyboard shortcuts now follow the macOS edition where Windows has
  the same command: Ctrl+G opens the note graph, Ctrl+Alt+G / Ctrl+Alt+Shift+G
  group and ungroup ink (previously Ctrl+G grouped ink and there was no graph
  shortcut), Ctrl+Alt+T opens trash, Ctrl+Shift+E exports Markdown, Alt+Arrow
  nudges a selected object and Alt+Shift+Arrow resizes it alongside the existing
  plain-arrow and Ctrl+Shift+Arrow bindings, and Ctrl+Delete deletes the
  selection. The note menu lists the new gestures.
- [Windows] Shortcuts are routed ahead of the focused control, so a chord
  reaches its command while a note is being typed in, while a sidebar row has
  keyboard focus, on the canvas, and in a dialog. Editing chords (undo/redo,
  select all, caret arrows, delete) are left to the text editor, and arrow keys
  still navigate a focused sidebar row instead of nudging the canvas.
- [Windows] Added the remaining gestures for commands that already existed:
  Ctrl+Shift+D duplicates the active note, Ctrl+Shift+G inserts a graph,
  Ctrl+Shift+O imports several notes, and Ctrl+W closes a dialog or the
  Settings window while it is the key window (matching macOS `⌘W`).
- [Windows] Arrow-key navigation in the notes sidebar no longer throws when it
  changes the active tab, and the row keeps focus so the next arrow continues
  moving the selection.

#### Changed

- [Windows] The Windows edition is now 0.1.2, aligning its version with the
  macOS 0.1.2 release. The installer is `Inkdown-0.1.2-Setup.exe`; see
  `docs/windows-0.1.2-release.md` for its hash and release notes.
- [Windows] The 32-bit build now begins tiering JIT compilation immediately
  (`System.Runtime.TieredCompilation.CallCountingDelayMs=0` in its
  runtimeconfig; x64 keeps the default policy). Measured with one fixture, the
  first vault-wide search on x86 fell from ~85 ms to ~12 ms, first page layout
  from ~38 ms to ~18 ms, and a viewport repaint from ~77 ms to ~63 ms, at the
  cost of ~0.18 s of startup (1.40 s to 1.58 s).

#### Added

- [Windows] The installer build can Authenticode-sign every shipped binary.
  `scripts/build-installer.ps1` signs `Inkdown.exe` and every `Inkdown*.dll` in
  each payload before Inno Setup packs them, signs the setup, and verifies each
  signature with `signtool verify /pa /v` so a bad signature fails the build.
  Signing stays opt-in: a certificate thumbprint or an external cloud-signer
  command can be supplied through parameters or `INKDOWN_SIGN_*` environment
  variables, and with neither set the build produces the same unsigned output
  as before.
- [Windows] `.github/workflows/release-windows.yml` builds and tests the Windows
  edition on tags and manual runs and uploads the installer. It signs whenever
  the signing secrets exist and still produces an unsigned artifact when they
  do not, so forks keep working.
- [All] `docs/code-signing.md` documents how to obtain a certificate (SignPath
  Foundation, Azure Artifact Signing, or a token-bound OV/EV certificate) and
  how the build applies it; `docs/code-signing-policy.md` records the signing
  roles, build process, and privacy statement required by SignPath.
- [Windows] Native display-math layout for fractions, scripts, radicals,
  matrices, big operators, delimiters, accents, text, and display spacing,
  with a readable-Unicode fallback for unsupported commands.
- [Windows] Native Mermaid layout for flowcharts/graphs and sequence diagrams,
  with source-block fallback for other diagram types.
- [Windows] Open `.inkdown`, Markdown, and text files from the File menu,
  drag-and-drop, or a startup argument; import outside files into the vault.
- [Windows] Switch vaults in the current window and reload the library without
  relaunching.
- [Windows] Sidebar word-count preference and the Settings reading-width
  toggle.
- [Windows] PDF export text layer: prose is selectable and searchable while
  chart, graph, text-box, and ink visuals remain on the page image.
- [Windows] Chart editor per-series expressions, secondary-axis flags, error
  bars, annotations, and trend-series selection.
- [Windows] Graph annotations, a named geometry construction editor, and
  parametric/polar colour and visibility controls.
- [Windows] Ink lasso selection, group/ungroup transforms, 8-point snapping,
  eraser splitting, select-all, nudge, and group-aware delete.
- [Windows] Clickable PDF, audio, video, file, image, and note embed cards that
  open in the OS default application.
- [Windows] Automation names, a live status region, interface-text scaling,
  and Tab/Shift+Tab plus Enter/resize traversal for canvas objects.
- [Windows] A 32-bit `win-x86` build alongside `win-x64`. The project declares
  both runtime identifiers and the packaging scripts publish both
  self-contained single-file executables and zips by default; pass
  `-Runtime win-x64` (PowerShell) or `RIDS=win-x64` (bash) to build one.
- [Windows] `scripts/build-installer.ps1` and `installer/Inkdown.iss` build
  `release/Inkdown-0.1.2-Setup.exe` with Inno Setup 6. One setup installs the
  64-bit or 32-bit build for the machine, per user under
  `%LOCALAPPDATA%\Programs\Inkdown` without an administrator prompt, and adds
  Start-menu and uninstall entries that come back out on uninstall. The script
  can Authenticode-sign the setup when given `-SignTool` and `-Certificate`.

#### Changed

- [Windows] The app icon now matches the macOS artwork: a pale paper tile with
  a faint ink-dot grid, a highlighter swipe, a hand-drawn underline, and a green
  hash mark, instead of the unrelated flat "I" tile. The multi-size `.ico`
  covers 16–256 px, and `scripts/build-icons.ps1` redraws it and the installer
  artwork from the same geometry as `inkdown-mac/scripts/make-icon.swift`.
- [Windows] The installer uses that artwork for the setup icon and the wizard,
  and drops the directory, program-group, and ready pages, leaving welcome,
  install, and finish.

#### Fixed

- [Windows] Function-graph axis labels and key-point labels are kept inside the
  plot area, so the first and last tick no longer lose their outer digits to the
  clipped edge of the graph view.
- [Windows] Creating, renaming, or moving a folder no longer re-imports the
  vault's history as notes. The library loader skipped hidden directories, but
  Windows does not mark `.trash`, `.backups`, `.templates`, or `.versions`
  hidden, so version snapshots, backups, templates, and trashed notes came back
  as live notes (and the state folders appeared in the sidebar) after any
  reload. Those folders are now skipped by name on every platform.
- [Windows] Page layout no longer reshapes every word from scratch. Shaped
  `FormattedText` words are cached across layouts, which is the work a keystroke
  in a long note repeats; a full layout of an 80 KB, 13,361-token note fell from
  110 ms to 46 ms on x64 and from 124 ms to 26 ms on x86 (median of 15 layouts,
  single-file builds, Windows 11 x64). Tracked in issue #3.
- [Windows] PDF export no longer produces a purely raster page.
- [Windows] Switching vaults preserves the active window and session shell.
- [Windows] The main window no longer fails to open with "Inkdown could not
  open its vault". The hand-written `InitializeComponent` replaced the XAML
  compiler's generated routine, so the named controls stayed null and the
  window threw a `NullReferenceException` in its constructor. Removing it lets
  the compiled populate routine run.
- [Windows] Page prose no longer runs words together. Inline layout advanced
  by `FormattedText.Width`, which excludes trailing whitespace, so every word
  gap measured zero; it now advances by
  `WidthIncludingTrailingWhitespace`.
- [Windows] Bulleted, ordered, and task list items no longer draw on top of
  each other. Each item now advances the page layout by its wrapped height.
- [Windows] The main window is kept inside the monitor's working area. A
  session saved at a size taller than the screen used to open with its title
  bar above the top edge, which hid the minimize, maximize, and close buttons;
  the restored size and position are now clamped to the usable screen area.
- [Windows] The 32-bit build is published alongside x64 and verified to run as
  a 32-bit process.

#### Known limits

- Mermaid support covers flowcharts/graphs and sequence diagrams; class,
  state, ER, gantt, pie, journey, and Git diagrams fall back to source.
- The installer has no tested upgrade-in-place path yet.
- Some advanced LaTeX commands fall back to readable Unicode instead of
  native layout.
- The accessibility and exact interface-scaling passes are not complete, and
  there are no Avalonia UI-level tests yet.
- Signed MSIX packaging and Explorer file association remain open. The app
  runs on Windows 11 x64, and the 32-bit build runs as a 32-bit process under
  WOW64; a physical 32-bit Windows installation has not been tested, and a
  32-bit process has less address space for very large rasterised pages. See
  `TODO.md`.

### [2.0.0] - 2026-12-01

#### Added

- [Windows] Native C# 12 / .NET 8 / Avalonia 11 desktop application for
  Windows 10 and 11, packaged as a self-contained `win-x64` executable.
- [All] Read/write compatibility with macOS `.inkdown` vaults, including the
  Swift Codable item-payload envelope, uppercase UUIDs, ISO-8601 timestamps,
  omitted optional properties, anchors, layers, and page sizes.
- [Windows] Continuous paper page with in-place paragraph editing, title
  editing, reflowing prose, image floats, text boxes, drag, resize, locking,
  nudging, deletion, and page zoom.
- [Windows] Native Markdown layout: headings, lists, task lists, tables,
  callouts, fenced code, frontmatter, quotes, rules, images, reference links,
  comments, wiki links, footnotes, and inline styles.
- [All] Native math conversion for inline and display LaTeX, plus an
  expression evaluator used by graphs and parameters.
- [Windows] Chart editor with CSV import, fourteen chart kinds, series colours,
  axis ranges and labels, logarithmic axes, trend lines, live preview, and
  save/cancel.
- [Windows] Graph editor for functions, derivatives, parameters, implicit
  relations, parametric and polar curves, viewport presets, grid/axes/key-point
  toggles, and live preview.
- [Windows] Fourteen chart painters and a native graph painter with roots,
  intersections, pan, and zoom.
- [Windows] Ink layer with pen, highlighter, line, arrow, rectangle, ellipse,
  diamond, eraser, colour and width controls, persisted in the note.
- [Windows] Sidebar with title/body search, favourites, pins, folder and tag
  filters, note context menus, rename, duplicate, move, template saving, and
  trash.
- [Windows] Tabbed editing with autosave, undo/redo, session restore, and
  workspace state.
- [Windows] Whole-vault search with snippets, jump-to-match, and replace across
  every note.
- [Windows] Outline, linked mentions, unlinked mentions, unresolved links, and
  object/document information panels.
- [Windows] Version history with named milestones, line diff, retention, and
  restore with a pre-restore snapshot.
- [Windows] Templates and trash windows, daily notes, folder management, image
  import, image cleanup, and backup retention.
- [Windows] Markdown, self-contained script-free HTML, paginated PDF, and page
  PNG export. HTML embeds chart, graph, text-box, and ink visuals; canvas
  images are inlined.
- [Windows] Light, dark, and system themes, dyslexia reading aids, colour-vision
  palettes, page sizes, autosave delay, and delete confirmation settings.
- [Windows] Note graph window with clickable notes and wiki-link edges.
- [Windows] Cross-platform packaging scripts for `win-x64`, plus README, agent
  guidelines, changelog, and TODO.

#### Fixed

- [All] Tags ignore wiki links, URL fragments, and hex colours.
- [All] Closing hashes in ATX headings are preserved.
- [All] Unclosed HTML comments remain literal text.
- [All] Reference links are expanded without touching fenced or inline code.
- [All] HTML export strips scripts, event handlers, and unsafe URL schemes and
  emits a restrictive CSP.
- [All] Graph roots and intersections are included when they land exactly on a
  sample point.
- [All] Backup timestamps retain the full 19-character Swift-compatible stamp.

#### Known limits

- Full LaTeX typesetting, Mermaid layout, lasso/group/eraser splitting,
  annotation and error-bar editors, UI Automation, signed MSIX packaging,
  Explorer file association, and real Windows 10/11 execution remained open
  in this release. These are tracked in `TODO.md`.

## Linux edition

### 0.1.1 — 2 December 2026

#### Fixed

- `.inkdown` files now use the shared camelCase field names and Swift's `_0`
  item payload, so notes written on Linux open in the macOS and Windows apps.
  Existing snake_case Linux vaults still load through Serde aliases.

### Unreleased

#### Added

- Slint edition: a new `inkdown-slint` binary built on Slint 1.18 with the
  software renderer, reusing `inkdown-core` unchanged. It has the library
  sidebar with folder and tag filters, a searchable note list, per-paragraph
  editing with debounced autosave, note create/duplicate/trash, favourite and
  pin toggles, Markdown import, vault switching, Markdown/HTML/PDF export,
  and persisted theme and sidebar preferences.
- Slint edition: tab bar with per-vault session restore in the same `app.json`
  shape as the egui edition, a Markdown read preview built from the core
  parser, a trash browser with restore, permanent delete and empty actions,
  and version history with labelled snapshots and restore.
- Slint edition: vault-wide search and replace, outline and backlinks
  panels, and a polling folder watcher that reloads external changes only
  when there are no unsaved edits.
- Slint edition: the accessibility bridge is enabled, so the Slint window,
  standard widgets and text expose AccessKit roles over AT-SPI. Unit tests
  cover the Markdown preview mapping, outline levels, session JSON shape,
  vault fingerprinting and folder labels.
- Slint edition: settings for autosave delay, reading aid, high contrast and
  reduced transparency; a note properties inspector for frontmatter and page
  size; a clickable note graph drawn from the core layout; and image blocks
  and image cards rendered from the vault.
- Slint edition: a small software rasteriser draws function graphs (grid,
  axes, parameters, derivatives), all fourteen chart kinds and ink shapes into
  the canvas cards, so mathematical objects show as drawings instead of only
  labels.
- Slint edition: inline and display mathematics typeset through the core
  TeX-to-Unicode conversion, templates with save/open/delete, daily notes,
  page zoom, and command-line opening of a note or vault. Markdown tables
  are aligned into readable columns in the read view. The egui edition
  remains the packaged build while the Slint port reaches parity.
- Slint edition: inline block editing from the read preview, task checkbox
  toggling, and a canvas editor with selection, 8-point snapping, drag,
  resize, lock, layer order, duplicate, delete, undo/redo, and image
  add/replace for floating objects.
- Slint edition: image markup for canvas and inline images with rotate,
  flip, brightness, contrast, numeric crop, reset and save back into the
  vault.
- Slint edition: math tools for numeric evaluation, derivatives, definite
  integrals and root finding over an interval.
- Slint edition: an in-app file browser replaces typed paths for Markdown
  import, vault switching and image selection, with a typed-path fallback.
- Slint edition: a structured table editor for headers and rows, with
  add/remove row and column actions that write the rebuilt Markdown table
  back to the note.
- Slint edition: selected canvas objects expose an editable property field
  for chart and graph titles, text-box text, ink colour and image alt text.
- Slint edition: accessible roles, labels and default actions on the custom
  navigation, note, tab, canvas, graph, search, backlink and browser rows.
- Slint edition: the interface now follows Inkdown's design language: a
  chrome toolbar and sidebar, a note list, a centred paper page on a grey
  canvas, serif prose, green accents, compact text tools, matching light and
  dark palettes, and Inkdown-styled task checkboxes.
- Slint edition: a development-only headless screenshot mode
  (`INKDOWN_HEADLESS`, `INKDOWN_SCREENSHOT_VIEW`, `INKDOWN_SCREENSHOT_OUT`)
  renders any view with the software renderer and writes a PNG without a
  display.
- Slint edition: a design-review pass over the interface. Read prose is
  serif, tables render as header-and-cell grids, maths converts nested
  fractions, subscripts and superscripts, modals are centred with shadows and
  tighter heights, selected states and danger actions are explicit, the note
  toolbar is grouped, the canvas has a grid and captions, the file browser has
  selection and a primary Open action, and the table editor edits individual
  cells. A second pass resolved the serif font by family name, removed the
  duplicate read title, widened the page gutter, made the sidebar footer fit
  two rows, and darkened the modal scrim.
- Slint edition: chart and graph editors. Charts expose title, type, labels,
  axis labels, legend and log-axis toggles, and per-series name, values and
  colour. Graphs expose title, viewport, function expressions with colour,
  derivative and visibility flags, and parameters.
- Slint edition: version history now shows a line diff with added and
  removed counts before restoring a snapshot.
- Canvas selection: click or Shift-click images, charts, graphs and text
  boxes; drag with 8-point snapping, resize from the corner handle, lasso,
  group/ungroup, lock/unlock, align, distribute, delete and keyboard
  nudge/resize. Direct transforms are undoable.
- The ink eraser now splits freehand strokes at the crossing instead of
  deleting the whole stroke; shapes are still removed whole.
- Mermaid `graph`/`flowchart` blocks are parsed and laid out natively on the
  page, as inline SVG in HTML export, and as vector boxes/arrows in PDF export.
  Other Mermaid diagram kinds still show their source.
- Note properties inspector for frontmatter and per-note page size (A4, Letter,
  A3, Infinite), plus a CSV picker in the chart editor.
- Backlinks and unlinked mentions panel, scroll-to-match from search hits and
  outline headings, a recent-vault switcher, copy-library-into-empty-folder,
  command-line `.inkdown`/vault opening, daily notes and per-vault tab sessions.
- Reading aids (Dyslexia comfort/spacious), increased contrast, reduced
  transparency, and CJK system-font fallback. Reading aids only change typeset
  output, never the stored note.
- Markdown footnotes: `[^1]: definition` blocks and `[^1]` references are
  parsed, shown in the page, linked in HTML and written as superscript markers
  in PDF.
- HTML export now has a linked table of contents.
- Version history shows a line diff between a snapshot and the current note,
  with added and removed line counts.
- PDF export, from File ▸ Export ▸ PDF… or `Ctrl+P`. Pages use the macOS print
  geometry for A4, Letter and A3; prose, headings, lists, tables, callouts,
  highlighted code, frontmatter properties and page numbers are laid out in a
  paginated column.
- Charts of all fourteen types, function graphs, text boxes and ink are drawn
  into the PDF as vector graphics, and referenced images are embedded, so an
  export stays sharp and self-contained.
- Mathematics is written as readable linear text (`\frac{a}{b}` becomes
  `(a)/(b)`, `\int` becomes `integral`) because base-14 PDF fonts cannot
  typeset the app's native math layout. Characters outside WinAnsi fall back
  to ASCII names or `?`.

#### Fixed

- A blank line between different list kinds no longer merges the first ordered
  item into a preceding bulleted list, so the exported numbering matches the
  page.

#### Tests

- 36 new core tests over 1.0.0’s 44: PDF document structure and xref offsets,
  pagination, page sizes, escaping and WinAnsi fallbacks, math linearisation,
  vector chart/ink/Mermaid drawing, image XObjects and wiki embeds,
  placeholders, tables, the list fix, version line diffs, stroke splitting,
  footnote parsing, Mermaid parsing/layout, backlinks, HTML table of contents
  and inline SVG.

### 1.0.0 — 1 December 2026

First native Linux edition of Inkdown.

- Rust + egui application with X11 and Wayland support and no web runtime.
- Continuous page with editable title, in-place Markdown editing and native
  display/inline mathematics.
- Live function graphs: derivatives, parameters, implicit, parametric and polar
  curves, key points, pan and zoom.
- All fourteen chart types with log axes, error bars, trend lines, annotations
  and Markdown-table binding.
- Pen, highlighter, shape and eraser ink stored with the note.
- `.inkdown` vault format compatible with the macOS model: autosave, folders,
  favourites, pinning, tags, templates, images, backups and trash recovery.
- Version history with named snapshots and restore, global search/replace,
  outline, note graph, Markdown and sanitised HTML export.
- Light/dark paper, page zoom, interface scaling and colour-vision palettes.
- Desktop entry, scalable icon, AppStream metadata, AppImage build script and
  system installer.
- 44 core tests covering models, parsing, mathematics, graphs, charts, storage,
  versions, search, note graph and export security.

## Web edition

This edition was removed from the repository on 4 December 2026. The entries
below record what it shipped while it was in development.

### [Unreleased]

#### Added

- [Web] Local-first browser library with notes, folders, tags, favourites, pins,
  trash, session tabs, and `localStorage` persistence under one versioned key.
- [Web] Markdown block and inline rendering ported from `MarkdownParser.swift`
  and `MarkdownCompatibility.swift`: headings with closing sequences, GFM
  tables, nested lists, tasks, callouts, comments, footnotes, reference links,
  wiki links/embeds, frontmatter, raw HTML sanitisation, math, code, and Mermaid.
- [Web] KaTeX and Mermaid hydration for the preview, with safe failure states
  and no remote assets.
- [Web] Expression engine ported from `MathExpression.swift`, including implicit
  multiplication, functions, constants, ternaries, conditionals, factorials, and
  the expression cache.
- [Web] All fourteen chart kinds with CSV import, labels, stacked variants,
  legend, trend lines, error bars, annotations, secondary axes, log scales, and
  a live editor preview.
- [Web] Function graphs with sampling, discontinuity handling, derivatives,
  parameter sliders, implicit equations via marching squares, parametric and
  polar curves, roots/intersections/intercepts, and pan/zoom.
- [Web] Note graph with force layout, wiki-link navigation, backlinks, outline,
  command palette, find and replace, image paste, and keyboard shortcuts.
- [Web] Version history with named snapshots, a line diff, and restore that keeps
  the current text as a new version.
- [Web] Markdown, script-free standalone HTML with inline SVG figures, `.inkdown`
  JSON with assets, and plain-text export.
- [Web] Vitest coverage for the parser, sanitiser, math, charts, graphs, export,
  library, and a jsdom UI smoke test for booting, editing, editors, and dialogs.

#### Fixed

- [Web] Function roots are detected when a sample lands exactly on zero, and
  intersection labels use the correct bisected value.
- [Web] Inline links parse correctly after image-specific bracket handling was
  separated from ordinary links.

#### Security

- [Web] Raw HTML is rebuilt from an allowlist; scripts, event handlers, frames,
  and unsafe URL schemes are removed. Exported HTML carries a restrictive CSP.


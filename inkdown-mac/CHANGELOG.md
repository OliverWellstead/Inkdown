# Changelog

All notable changes to Inkdown are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and releases use
[Semantic Versioning](https://semver.org/).

Platform tags mark where a change applies: `[All]` means the behaviour should be
matched on every platform (macOS, Windows, Linux); a native tag marks an
implementation detail that only exists there. Entries describe user-visible
behaviour so the Windows and Linux ports can implement the same feature.

## [Unreleased]

### Added

- [macOS] `SessionStore` now owns versioned, per-vault tab persistence, legacy path-key
  migration, and 90-day pruning, with direct round-trip, migration, and pruning tests.
- [All] Performance guards for function-graph key points, note-summary building, and a full
  ink redraw, plus tighter time budgets for the existing graph, search, and parse benchmarks.
- [macOS] `scripts/test.sh` runs the whole suite in bounded batches. It is the reliable
  full-suite command on a Command Line Tools–only Mac, where SwiftPM's `swift test` can exit
  before a large Swift Testing batch finishes.

### Changed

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

### Fixed

- [All] Page zoom is now a true scale of the whole page. Previously it also re-fitted the prose
  column, so zooming re-wrapped the text while stored ink kept its old coordinates and appeared
  not to scale with the words. The measure now stays fixed in page points; only a window resize
  re-fits it, and text, ink, charts, and floats zoom together (`B-019`).

## [1.1.0] — 2026-12-01

### Added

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

### Changed

- [All] Changing a reading aid or colour-vision mode repaints and reflows the
  whole library immediately, including cached note layouts, without reopening
  the note.

### Fixed

- [macOS] `scripts/package.sh` no longer leaves an unsigned app when the project
  folder is managed by a File Provider; a failed seal now stops the build
  instead of reporting success.

## [1.0.0] — 2026-11-30

### Added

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

# Inkdown — TODO

Central record of outstanding work for every edition. Each edition keeps its own
identifier scheme, so identifiers are unique within a section but can repeat
across sections. The macOS app remains the reference implementation; the ports
track their parity gaps below.

## All editions

add built in file converters to as many document types as possible, with the ability to convert to and from .inkdown files

add a pull request and issue template, and a code of conduct to github repository

## Removed editions

The browser edition (`inkdown-web/`) and the experimental Rust/Slint macOS
rewrite (`inkdown-mac-rs/`) were removed from the repository on 4 December 2026.
Their open items are closed with the removal: **RS-01–RS-06** (Rust/Slint) and
**W-001–W-012** (browser). `CHANGELOG.md` records what each edition shipped
before removal; their sources remain in Git history. The Linux edition's Slint
front end (`inkdown-linux/crates/inkdown-slint`) is a separate, active port and
is tracked under *Slint port* below.

## macOS edition

Independent audit of the full macOS app (Swift package, ~40k lines). Every item below was
derived by reading the implementation and following the relevant call paths. Subsequent repair
and feature passes modified source, tests, packaging, and this ledger.

**Baseline:** `swift build` succeeds and all **245 tests** pass (verified 1 Dec 2026 with
`bash scripts/test.sh`, `EXIT:0`, 13/13 batches), including version history, search, vault,
canvas-zoom, session, accessibility, and performance coverage. The two remaining XCTest files
were ported to Swift Testing on 1 Dec. The suite builds and runs without Xcode, but plain
`swift test` can exit before a large Swift Testing batch finishes on a Command Line Tools–only
machine, so use `scripts/test.sh` for a complete run. Earlier 175/182/187/197/215/232-test
figures predate later repair and verification passes.

No UI session was launched, so interaction findings were established from code, not by clicking
the app. Performance entries are code-path findings, not Instruments measurements (see *Audit
limitations*).

A second pass added **B-19–B-32**, **P-12–P-14**, **A-08–A-09**, **U-12–U-14**, **F-07**, and
**T-04**; a further pass added **B-33**, **P-15**, and **S-04**. A security and optimisation pass
on 30 Nov added **S-05–S-09** and **P-16**; each was re-verified against the current tree. The
summary counts only open items; the detailed entries for closed items remain below for
traceability.

**Final repair status (1 Dec, verification pass):** all previously recorded bugs B-01–B-36 and
B-019 were fixed as of the 21:48 ledger update. A third independent pass at 21:50 re-opened the
ledger with **B-37–B-48** (12 bugs), **U-15–U-17** (3 UX), **P-17** (performance), and **T-05**
(testing); see *Third-pass audit* at the end. A 2 Dec pass fixed **B-37**, **B-39**, **B-40**,
**B-41**, **B-45**, and **U-17**.

**Fourth repair pass (4 Dec 2026):** fixed **B-38**, **B-42**, **B-43**, **B-44**, **B-46–B-48**,
**U-15**, and **U-16**. `AuditRegressionTests` covers wrapped-table hit testing, chart row and
series deletion, CSV configuration preservation, nested-folder trash restore, and focused-item
accessibility actions. The Swift app builds and the focused regression tests pass. The pass also
fixed **B-49**, a Rust-backend folder-path regression caught by the existing folder tests.
Verification: `swift build` succeeds; `AuditRegressionTests` (6 tests), the 59-test Workspace
interaction suite, and all 16 full-suite batches pass; `cargo test` passes its 2 backend tests.

**Fifth pass (4 Dec 2026):** fixed **P-17**. The image-reference grammar moved to the tested,
pure `InkdownCore.ImageReferences` scanner, and `cleanupUnreferencedImages` now runs the whole
scan (live notes, templates, trash, backups, and version snapshots) and the deletion on a
background task gated against the save pipeline, applying only the result on the main actor.
`waitForPendingImageCleanup()` gives tests a known disk state. `ImageReferencesTests` covers
the Markdown, HTML, and item spellings, and the five workspace cleanup tests now await the
background pass. Verification: `swift build` succeeds and the focused run
(`ImageReferencesTests` plus the five cleanup tests, 9 tests) passes. The full suite was not
re-run in this pass because concurrent package builds on this host repeatedly invalidated the
shared SwiftPM scratch directory; run `scripts/test.sh` on an idle host to confirm it.

**Sixth pass (5 Dec 2026):** fixed **P-18**. The layout cache was smaller than a long page,
so typing re-laid out the whole note on every keystroke. The cache now holds a whole long
note, looks layouts up by hash, and reflow collects floats and anchored objects once per pass
instead of once per paragraph. `PerformanceTests.typingInALongNoteStaysFast` now times the
typing, page-layout, and wrap-obstacle paths; measured headless in a 300-paragraph note,
40 keystrokes went from ~8.4 s to ~0.12 s, a page layout pass from ~163 ms to ~2.5 ms, and a
wrap-obstacle pass from ~42 ms to ~0.5 ms. Verification: the full suite passes (310 tests,
16 batches) when run with `swift test --scratch-path /tmp/inkdown-scratch`; `scripts/test.sh`
stalled in the File Provider `.build` directory on this host, so the same batches were run
against the scratch path. No UI session was launched; the timings are headless.

**Seventh pass (6 Dec 2026):** fixed **P-19**. The canvas built a view for every paragraph
and object on the page, so a long note created hundreds of text views before anything was on
screen and re-diffed all of them on every publish. `CanvasView` now windows item views to the
visible page area plus one screen of overscan and follows the page's scroll view through its
clip-view bounds notification; the live editor, the selection, and a pending edit stay in the
tree, and VoiceOver still receives the whole page. Measured headless in a 300-paragraph note,
600 text views and ~2.0 s of first layout fell to 26 text views and ~0.35 s, and a keystroke's
view pass from ~221 ms to ~24 ms. Covered by
`PerformanceTests.longNoteOnlyBuildsVisibleParagraphs` and `CanvasRenderWindowTests`.
Verification: the full suite passes with `swift test --scratch-path /tmp/inkdown-scratch`; no
UI session was launched, so scrolling inside the running app was not watched.
Closed performance items are P-01/P-02/P-04–P-19, and P-03's hot autosave path now writes off
the main actor. Closed security items are S-01–S-06/S-08/S-09. Closed architecture items are
A-02–A-07/A-09; A-01 now has the session store extracted. Closed UX items are U-01–U-14. Closed
features are F-01–F-11, F-14, and F-15; **F-12** applied to the removed browser edition. Closed
testing items are T-01–T-04.
Remaining open or partial from earlier passes: **P-03** (startup load, reconcile, imports, and
PDF layout are still synchronous), **S-07** (Developer ID/notary credentials are not available
on this host), and **A-01/A-08** (the remaining `Workspace` extraction and per-property
observation). The summary table counts that set of four plus the remaining third-pass item
(**T-05**, now partially covered).

**Snapshot warning (30 Nov audit):** the files changed repeatedly between 21:57 and 15:10
(Workspace, repository, parser, watcher, renderers, canvas/sidebar/settings views, export, and
the new Backlinks/Outline/Trash views), and repair/test processes were still active during the
last build attempt of that pass. The closed list above reflects the source read at ~15:05;
re-check the cited function before acting on any entry. **B-34/B-35** were verified against the
Backlinks/Outline code added at ~13:25–13:29, and **S-09** against the link sanitiser added at
14:45.

**Legend:** **Category** is one of Bug, Security, Performance, Architecture, UX, Feature, Testing.
Priority reflects user impact × likelihood: Critical (data loss / blocks use), High (wrong
behaviour or severe slowdown in common use), Medium (noticeable defect or important gap),
Low (polish / edge case).

---

### Summary

| Category     | Critical | High | Medium | Low | Total |
| ------------ | -------: | ---: | -----: | --: | ----: |
| Bug          |        0 |    0 |      0 |   0 |     0 |
| Performance  |        0 |    1 |      0 |   0 |     1 |
| Security     |        0 |    0 |      1 |   0 |     1 |
| Architecture |        0 |    0 |      2 |   0 |     2 |
| UX           |        0 |    0 |      0 |   0 |     0 |
| Feature      |        0 |    0 |      0 |   0 |     0 |
| Testing      |        0 |    0 |      0 |   1 |     1 |
| **Total**    |    **0** | **1** |       **3** | **1** | **5** |

Recommended next pass: **P-03** (startup `loadAll`, disk reconcile, import reads, and PDF
layout), then the remaining `Workspace` decomposition in **A-01/A-08**, **S-07** when Developer
ID/notary credentials are available, and **T-05**'s remaining coverage.
Version history (F-08–F-11) is implemented and covered by `VersionHistoryTests`; **F-12** was
closed with the removal of the browser edition.

---

### Bugs & correctness

#### B-01 — Image cleanup permanently deletes images that are still referenced
- **Category:** Bug
- **Priority:** High
- **Location:** `Sources/Inkdown/Workspace.swift` → `cleanupUnreferencedImages()`; `Sources/InkdownCore/NotesRepository.swift` → `removeUnreferencedImages(referenced:)`
- **Description:** The confirmation dialog promises to delete only images "that no note
  references", but the reference scanner only walks `cache`. Notes in `.trash` and saved
  templates in `.templates` are never loaded into `cache`, so an image used *only* by a
  deleted note or a template is treated as unreferenced and permanently removed. Restoring
  that note afterwards leaves broken image references with no recovery path. Raw HTML
  `<img src="…">` in a note is not scanned either (HTML blocks are rendered and exported), so
  a visibly embedded image can be deleted. The dialog is the only guard, deletion is
  permanent, and there is no image trash. Sized embeds (`![[photo.png|300]]`) and
  `![alt](images/photo.png)` links *are* handled by the current scanner and are not part of
  this finding.
- **Suggested solution:** Extend `cleanupUnreferencedImages` to also decode
  `repository.trashedDocuments()` and `repository.templates()`, and to scan `<img>` sources in
  `.html` blocks (parse with `MarkdownParser`). Move candidates to a timestamped
  `.images-trash` folder instead of deleting, list the exact file names in the confirmation,
  and add the tests in **T-01**.

#### B-02 — "Restore Latest Backup" can restore (and then overwrite) a different note
- **Category:** Bug
- **Priority:** High
- **Location:** `Sources/Inkdown/Workspace.swift` → `restoreLatestBackup()`; `Sources/InkdownCore/NotesRepository.swift` → `backupFile(at:)`, `backupFiles(for:)`
- **Description:** Backups live in one flat `.backups/` directory and are named from the
  note's *file name* (`Article-20260101-120000-000.inkdown`). A timestamp-suffix check now
  prevents `Note` from claiming `Note-2` backups, but it does not help when two notes share a
  title across folders — a common case ("Untitled", "Notes", "Daily"). They produce the same
  backup base and share one history. `restoreLatestBackup()` takes the newest match for the
  *title* and never checks `restored.id == document.id`; it then replaces `activeDocument` and
  calls `saveNow()`, which resolves `urls[restored.id]` and writes the restored content over
  the other note's file. The user can silently receive (and persist) another note's text.
- **Suggested solution:** Include the document UUID (or the relative folder path) in backup
  names, and verify `restored.id == document.id` in `restoreLatestBackup()` (fall back to a
  recovery-by-content path with explicit confirmation if IDs differ). Before replacing
  `activeDocument`, keep the current document in the undo stack and restore it on failure.
  Consider a per-note `backupFiles(forID:)` API.

#### B-03 — Case-only folder rename produces "Name 2"
- **Category:** Bug
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/NotesRepository.swift` → `renameFolder(_:to:)`
- **Description:** On the default case-insensitive APFS volume, renaming `Archive` to
  `archive` computes `destination = …/archive`, `FileManager.fileExists` returns true because
  it is the *same* directory, and the collision loop renames it to `archive 2` and moves it.
  The user cannot change the case of a folder name.
- **Suggested solution:** Before the collision loop, detect that the only difference is case
  (`sourceURL.path.compare(destination.path, options: [.caseInsensitive]) == .orderedSame`)
  and use a two-step rename (to a temporary unique name, then to the requested name) so the
  case change is applied on case-insensitive file systems.

#### B-04 — Trailing `#` characters are stripped from heading text
- **Category:** Bug
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/MarkdownParser.swift` → `parseHeading(_:)`; `Sources/InkdownCore/MarkdownCompatibility.swift` → `headings(in:)`
- **Description:** Both heading parsers do `while text.hasSuffix("#") { text.removeLast() }`
  and then trim, which is meant to remove an optional closing ATX sequence but also removes
  meaningful trailing hashes. `### C#` renders as `C`, `## F# basics` keeps the interior hash
  but `## Use F#` becomes `Use F`. The same loss occurs in exported HTML, the TOC, sidebar
  titles, and `focusFragment` lookups.
- **Suggested solution:** Follow CommonMark: strip a closing sequence only when it is preceded
  by whitespace (`\s+#+\s*$`). Apply the same regex/helper in both parsers (and reuse one
  implementation to avoid the drift described in **A-02**).

#### B-05 — Wiki-link heading anchors are counted as note tags
- **Category:** Bug
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/MarkdownParser.swift` → `extractTags(from:)`
- **Description:** The tag regex `(?<![\w#!/#])#([A-Za-z][A-Za-z0-9_/-]*)` excludes `#`
  preceded by word characters, `!`, `/`, or another `#`, but not by `[`. Consequently
  `[[#Introduction]]`, `[[Note#Details]]`, and `[text](#anchor)` all add bogus tags such as
  `introduction`, `details`, and `anchor`. Those tags appear in the sidebar filter, `#tag`
  chips, the note-graph colouring, and tag search results.
- **Suggested solution:** Strip wiki links and Markdown link destinations before applying the
  tag regex, or extend the lookbehind to exclude `[`, `(`, and `]`. Add a unit test covering
  `[[#Heading]]`, `[[Note#Heading|alias]]`, `[x](#anchor)`, `#real-tag`, `C#`, and `#fff`.

#### B-06 — The "Log X" chart option is ignored for most chart types
- **Category:** Bug
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Rendering/ChartRenderer.swift` → `scaledX(_:)`; `Sources/Inkdown/UI/ChartEditorView.swift` (Log X toggle)
- **Description:** The editor shows Log X for every chart kind, but `scaledX` applies
  `.chartXScale(type: .log)` only when the kind is `.scatter`, `.dotPlot`, or `.histogram`.
  For line, area, bar, stacked variants, and pie/donut the toggle saves a value that has no
  effect, with no feedback. Users reasonably conclude the feature is broken.
- **Suggested solution:** Either apply a log x-scale to all category-based kinds where it is
  meaningful (line/area/scatter/dot; categorical bar charts need a numeric axis and probably
  should not offer it) or hide/disable the Log X toggle for unsupported kinds and explain why.
  Also hide Log X/Y for pie and donut, where axes are not drawn.

#### B-07 — A logarithmic Y axis with a non-positive range produces a degenerate domain
- **Category:** Bug
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Rendering/ChartRenderer.swift` → `chartView`
- **Description:** For log Y the code builds
  `max(1e-9, range.min) ... max(1e-8, range.max)`. A user range of `0…100` becomes
  `1e-9…100` (eleven orders of magnitude, data squeezed into the last pixels); a range like
  `-5…5` becomes `1e-9…5`. The intent (avoid a non-positive bound) is right but the fallback
  is too small to be usable.
- **Suggested solution:** Normalise log ranges explicitly: when `min <= 0`, substitute a
  positive value derived from the data or from `max / 1000`; when `max <= 0`, hide/disable the
  log scale and show a message. Validate in `ChartData.normalize()` so every renderer agrees.

#### B-08 — Merging prose runs silently discards per-paragraph font sizes
- **Category:** Bug
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Workspace.swift` → `mergeProseRuns(in:)` (also reached from `prepareLoadedDocument`, `finishTextEditing`, `deleteItem`, `duplicateItem`)
- **Description:** `setParagraphFontSize` stores a size per paragraph, but `mergeProseRuns`
  folds adjacent paragraphs into the first one and keeps only
  `document.items[anchorIndex].paragraph`'s `fontSize`. Any paragraph that had been resized
  loses its size on the next load, on finishing an edit session, or after a neighbouring
  paragraph is deleted. The text then reflows at a different size.
- **Suggested solution:** Decide that prose runs share one size and enforce it when the size is
  set (apply to the whole run), or preserve sizes by splitting the merged paragraph at size
  boundaries instead of merging across them. Document the chosen behaviour in `ParagraphData`.

#### B-09 — Reference-link expansion rewrites text inside inline code spans

- **Status (30 Nov, repair pass):** Fixed: reference expansion now protects code spans, fenced blocks, and backslash-escaped labels.
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/InkdownCore/MarkdownCompatibility.swift` → `expandingReferenceLinks(in:definitions:)`
- **Description:** `MarkdownParser.parse` applies reference expansion to whole block strings.
  A paragraph such as ``Use `[label]` literally`` is rewritten to a link when a `[label]: url`
  definition exists anywhere in the note, because shortcut references are matched by regex
  without regard to backticks or escapes. The rendered/exported text no longer matches the
  source, and caret mapping via `MarkdownInlineMap` diverges.
- **Suggested solution:** Apply reference expansion only outside code spans and code fences
  (split the string on backtick runs, or reuse the inline tokenizer). Add tests for escaped
  `\[label]`, backticked references, and image references.

#### B-10 — An unclosed `%%` comment hides the remainder of the note

- **Status (30 Nov, repair pass):** Fixed: only paired `%%` markers are treated as comments; an unclosed opener stays literal.
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/InkdownCore/MarkdownCompatibility.swift` → `removingComments(from:)`
- **Description:** The comment state is carried across lines and only toggled by the next
  `%%`. If the user types a single `%%` (or deletes the closing marker while editing), every
  following line is discarded from the preview/export until another `%%` appears. The source
  is untouched, but the rendered note silently loses content.
- **Suggested solution:** Require a closing `%%` within the same block/paragraph before
  treating the opener as a comment; otherwise leave the marker literal. This matches
  Obsidian's per-paragraph comment behaviour and fails safe.

#### B-11 — Clicking the note title without changing it disables automatic titling
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/Inkdown/UI/CanvasView.swift` → `PageTitleView.commit()`; `Sources/Inkdown/Workspace.swift` → `renameActiveNote(_:)`
- **Description:** `commit()` always calls `renameActiveNote`, which unconditionally removes
  the document from `autoTitleDocumentIDs` before checking whether the title changed. Simply
  clicking into the page title and clicking away therefore pins the current title, and the note
  stops following its first line. The same applies to an empty commit that resolves to
  "Untitled".
- **Suggested solution:** Only remove the ID from `autoTitleDocumentIDs` when the normalised
  title actually differs from the current title, or track whether the user edited the field.

#### B-12 — Task checkbox hit-testing mis-maps wrapped list items (and ordered tasks are unsupported)
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/Inkdown/Workspace.swift` → `handlePreviewInteraction(for:at:)`; `Sources/InkdownCore/MarkdownParser.swift` → `togglingTask(in:taskIndex:)`
- **Description:** The preview maps a click's display line to `items[line]`, assuming each list
  item occupies exactly one rendered line. A list item that wraps onto a second line shifts
  the index, so clicking a later checkbox toggles the wrong task. Separately, `togglingTask`
  recognises only `- [ ]` / `- [x]` and requires a trailing space after the checkbox, so
  numbered tasks (`1. [ ]`) and an empty `- [ ]` line are not toggled.
- **Suggested solution:** Store the source task index in the laid-out attributed string (or
  derive the item from the attributed range rather than the display line). Extend
  `togglingTask` to ordered markers and to a checkbox at end-of-line; add tests for wrapped
  items and mixed list types.

#### B-13 — Frontmatter parsing lowercases keys and can attach stray list items to the next key
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/InkdownCore/MarkdownParser.swift` (YAML frontmatter loop)
- **Description:** Keys are forced to lowercase, so `Title:` and `title:` collapse and a
  display of the note's properties can show different keys than the file. The list-item branch
  appends to `pendingValues` even when `pendingKey` is `nil`, so a stray `- item` before the
  first key (or after a key that already had an inline value) is later emitted as part of the
  next key's value. Nested maps are flattened to comma-separated text, which is lossy but
  documented.
- **Suggested solution:** Preserve key case for display (normalise only for lookups such as
  `tags`/`aliases`), ignore list items when no key is pending, and clear `pendingValues` when a
  key receives an inline value.

#### B-14 — `GraphData.normalize()`'s implicit-relation loop is a no-op / misapplied
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/InkdownCore/GraphModels.swift` → `GraphData.normalize()`
- **Description:** The loop reads
  `if !implicitRelations![index].hasValidEquation { implicitRelations![index].colorHex = … }`,
  i.e. it assigns a palette colour only when the equation is *invalid*. That neither validates
  nor repairs anything, and it overwrites a user's colour on an equation that is temporarily
  incomplete. It looks like a leftover from intended fallback logic.
- **Suggested solution:** Validate/normalise equations (trim, ensure one `=`, non-empty sides)
  and repair *invalid* colour values, not invalid equations. Remove the force-unwrapped
  mutation in favour of a local `var relations = implicitRelations ?? []` pass.

#### B-15 — Note-graph grouping uses the alphabetically first tag, not the first tag written

- **Status (30 Nov, repair pass):** Fixed by documenting the deterministic rule: the alphabetically first tag is the group.
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/InkdownCore/NoteGraph.swift` → `NoteGraphNode.group`; `Sources/InkdownCore/CanvasModels.swift` → `CanvasDocument.tags`
- **Description:** `CanvasDocument.tags` returns a sorted `Set`, so `tags.first` is the
  alphabetically smallest tag. The code comment promises "the first inline tag groups and
  colours the node". A note with `#zeta #alpha` is therefore grouped under `#alpha` even though
  `#zeta` was written first, and adding a new tag can silently change the note's group.
  Note-group colours also change when a tag is renamed, which is expected, but the selection
  rule should be explicit.
- **Suggested solution:** Either document that the alphabetically first tag wins (and remove
  the "first inline tag" claim), or preserve source order in a separate `orderedTags`
  property and use its first element. Prefer an explicit `group:` frontmatter key for
  deterministic grouping.

#### B-16 — Template names that sanitise to the same file overwrite each other silently
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/InkdownCore/NotesRepository.swift` → `saveTemplate(_:name:)`
- **Description:** `saveTemplate` writes to `sanitizedFilename(name).inkdown` with `.atomic`
  and no existence check, so "Weekly / Review" and "Weekly - Review" (or any two names that
  sanitise identically, including names differing only beyond 64 characters) replace one
  another without warning. The template list then shows only the last one.
- **Suggested solution:** If the target exists and belongs to a different template name,
  either prompt for confirmation or give the new template a unique file name (as
  `uniqueURL` does for notes) while keeping the display name in `templateName`.

#### B-17 — Chart options that do not apply to the selected kind are still rendered
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/Inkdown/Rendering/ChartRenderer.swift` (`marks`, `errorBarMarks`, `secondaryChart`); `Sources/Inkdown/UI/ChartEditorView.swift`
- **Description:** All chart kinds share one view, so incompatible options are applied
  silently: error bars are emitted as `RuleMark`s on pie/donut charts; secondary series are
  always drawn as lines with points even when the primary kind is bars or area; the trend line
  is drawn for pie/donut; histogram ignores secondary series and x-axis categories. Switching
  kind preserves these settings and produces confusing or blank marks rather than a warning.
- **Suggested solution:** Gate each overlay by kind (`errorBars` only for line/bar/scatter;
  `trendLine` only for Cartesian series charts; secondary axis only for line/area/scatter),
  hide unrelated controls in the editor when a kind is selected, and normalise away
  incompatible fields when the kind changes.

#### B-18 — Automatic titling renames the note file on nearly every autosave while typing
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/Inkdown/Workspace.swift` → `updateParagraphMarkdown`, `documentChanged`, `saveNow`; `Sources/InkdownCore/NotesRepository.swift` → `save(_:at:folder:)`
- **Description:** With `autoTitleDocumentIDs` active, the title is recomputed from the first
  line on each keystroke. The next autosave finds `existingBase != desiredBase`, picks a
  unique URL that includes the document-ID suffix, writes it, and deletes the old file. Typing
  a first line therefore produces a series of file renames (and URL changes) at roughly
  550 ms intervals. If the process is interrupted between the write and the `try?` removal,
  both files remain and the duplicate-ID handling only partially recovers.
- **Suggested solution:** Debounce/title-throttle file renames (e.g. rename at finish-editing
  or after a longer idle period) while still updating the in-memory title, and make the
  rename a single transactional operation that reports failure. Keep the ID suffix stable for
  the lifetime of the note so save attempts target the same path.

#### B-019 — Drawings did not scale with the text
- **Status (1 Dec, repair pass):** Fixed. Page zoom used to re-fit the prose measure to the
  window, so zooming re-wrapped the text while stored ink stayed at its old coordinates; the
  ink looked like it had not scaled with the words. Zoom is now a true page scale: the measure
  is fixed in page points, text, ink, charts, and floats scale as one page, and only a window
  resize re-fits the column. `CanvasPageGeometry` holds the shared maths and `CanvasZoomTests`
  renders the real `CanvasView` at 2× to assert the stroke lands at the scaled page point.
- **Category:** Bug
- **Priority:** High
- **Location:** `Sources/Inkdown/Support/CanvasPageGeometry.swift`,
  `Sources/Inkdown/UI/CanvasView.swift`
- **Description:** The drawings did not scale with the text.

---

### Performance

#### P-01 — Hovering a function graph re-samples every curve and recomputes all key points

- **Status (30 Nov, repair pass):** Fixed: graph sampling/key-point caches reuse per graph, size, and sample count.
- **Category:** Performance
- **Priority:** High
- **Location:** `Sources/Inkdown/Rendering/GraphRenderer.swift` → `body`, `draw`, `drawKeyPoints`; `Sources/InkdownCore/GraphModels.swift` → `GraphPlotter.curves`, `keyPoints`
- **Description:** `hoverPoint` is `@State`, so every mouse move over the plot invalidates
  `body` and re-executes the `Canvas` draw closure. That closure calls
  `GraphPlotter.curves(for:sampleCount:)` (up to 2,400 samples per visible function, plus
  derivative runs, parametric/polar curves, and 64×64 marching squares per implicit
  relation) and `drawKeyPoints`, which calls `GraphPlotter.keyPoints` (520 samples, bisection
  for every sign change, all function pairs). None of this is cached, so a graph with a few
  functions does tens of thousands of evaluations and thousands of allocations per mouse
  move. It also runs inside `GraphEditorView`'s live preview.
- **Suggested solution:** Cache `curves` and `keyPoints` keyed by
  `(functions, parameters, viewport, size, visibility flags)` and only recompute when that key
  changes, not on hover. Keep hover/trace drawing separate from curve sampling. If a cache is
  too invasive, sample only when the viewport/expressions change and redraw the cached list.

#### P-02 — Note Graph View runs a 40-iteration force layout inside `body`

- **Status (30 Nov, repair pass):** Fixed: the force layout is cached by nodes/edges/size, so hover no longer recomputes it.
- **Category:** Performance
- **Priority:** High
- **Location:** `Sources/Inkdown/UI/NoteGraphView.swift` → `body`, `layout(nodes:edges:in:)`
- **Description:** `GeometryReader` computes `layout(...)` during view evaluation. The layout
  performs 40 iterations of all-pairs repulsion (O(n²)) plus O(E) attraction on every
  `body` evaluation. Hovering a node sets `selectedID`, changing a filter, or resizing the
  sheet all trigger a full re-layout. With 300 notes that is ~1.8 million pair computations
  per mouse hover, on the main actor.
- **Suggested solution:** Compute the layout once per `(nodes, edges, size)` in a
  `@StateObject`/task (or a `Canvas` cached layer) and animate positions; use a grid/quadtree
  approximation or cap iterations by node count. Hover should only change stroke styling, not
  node positions.

#### P-03 — Disk I/O and PDF rendering run synchronously on the main actor
- **Status (1 Dec, repair pass):** Partially fixed. The debounced autosave snapshots the dirty
  notes on the main actor and then writes the files, backups, and version snapshots on a
  serialised background task; a manual save or termination flush waits on the same lock so an
  older snapshot can never overwrite a newer one. The sidebar shows a spinner while saving and
  the PDF print operation now shows AppKit's progress panel. Still synchronous: the startup
  `repository.loadAll()` in `init`, `reconcileWithDisk`, import/file reads, image decoding, and
  the HTML/PDF layout itself (AppKit requires the main thread).
- **Category:** Performance
- **Priority:** High
- **Location:** `Sources/Inkdown/Workspace.swift` (`init`, `saveNow`, `reconcileWithDisk`, `refreshFolders`, `refreshTemplates`, `importFile`, image paste), `Sources/Inkdown/Support/DocumentActions.swift` (`PDFExport.data`)
- **Description:** `Workspace` is `@MainActor` and performs blocking work there:
  `repository.loadAll()` in `init` and in `reconcileWithDisk()` (directory enumeration plus
  JSON decoding of every note), `repository.save(...)` on each debounced save (pretty-printed,
  sorted-keys JSON write), `listFolders()`/`templates()`/`trashedDocuments()` directory scans,
  whole-file reads in `importFile`, `NSImage` decoding for pasted/loaded images, and
  `PDFExport.data` (HTML import via `NSAttributedString` plus full layout). A large vault,
  a slow network/external volume, or a long note will block the UI and can make autosave
  appears to hang.
- **Suggested solution:** Move repository reads/writes to a background actor or `Task.detached`
  with results returned to the main actor, convert `saveNow` to an async flush with a
  generation counter, debounce/coalesce `loadAll` during reconciliation, and build PDFs off the
  main actor (or at least show progress). Until then, add a busy indicator while `saveState ==
  .saving`.

#### P-04 — Every library refresh re-parses every note two or three times

- **Status (30 Nov, verification pass):** Fixed: summaries parse each paragraph once and build
  a search corpus; tag extraction remains a separate cheap pass. Full-library refreshes still
  read every note, which is the P-03 concern rather than duplicate parsing.
- **Category:** Performance
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Workspace.swift` → `rebuildNotes`, `refreshNotesPreservingOrder`, `updateSummary`, `makeSummary`; `Sources/InkdownCore/CanvasModels.swift` → `wordCount`, `tags`
- **Description:** `makeSummary` calls `MarkdownParser.plainText` (a full parse), then
  `document.tags` (which calls `extractTags` over every paragraph and text box), then
  `document.wordCount` (another `plainText` parse per paragraph). `rebuildNotes()` runs on every
  reconcile, note creation, import, deletion, favourite/pin change, and folder operation;
  `updateSummary` runs on every save of the active note. A 500-note vault therefore performs
  ~1,500 markdown parses per library refresh, on the main thread.
- **Suggested solution:** Compute preview, tags, and word count in one parse pass and cache
  per-note summary data, invalidating only when the note's content hash changes. Replace
  `wordCount`'s parse with a single count over the same parsed blocks. Move summary building
  off the main actor for non-active notes.

#### P-05 — The ink layer redraws every stroke on any workspace change

- **Status (30 Nov, repair pass):** Fixed: the ink layer only invalidates when drawing content/geometry changes.
- **Category:** Performance
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Rendering/DrawingLayer.swift` → `DrawingLayer.updateNSView`, `configure`, `DrawingCanvasView.draw`
- **Description:** `DrawingLayer` observes the whole `Workspace`. `updateNSView` calls
  `configure`, which calls `refresh()` → `needsDisplay = true` on every SwiftUI update, and
  `draw` iterates every item and redraws every drawing. While typing (each keystroke publishes
  `activeDocument`), the full-page ink layer is invalidated and every stroke is re-stroked,
  even though ink did not change. This scales with the number of ink objects.
- **Suggested solution:** Give the layer a lightweight signature (drawing IDs + geometry
  version) and skip `needsDisplay` when it has not changed; invalidate only the dirty rect
  during a stroke; consider a dedicated `CALayer` per drawing or a cached bitmap for committed
  ink.

#### P-06 — Sidebar search scans every paragraph on every keystroke and redraw

- **Status (30 Nov, verification pass):** Fixed: searches are debounced and filter a
  precomputed per-note corpus, falling back to a live scan only while a summary is stale.
- **Category:** Performance
- **Priority:** Medium
- **Location:** `Sources/Inkdown/UI/SidebarView.swift` → `filteredNotes`, `folderTree`, `body`; `Sources/Inkdown/Workspace.swift` → `notes(matching:)`
- **Description:** `filteredNotes` is a computed property evaluated in `body`; it filters all
  notes and, for each non-matching note, calls `localizedCaseInsensitiveContains` over every
  paragraph, text box, frontmatter entry, chart title, and graph title. There is no debounce
  or precomputed index, so typing in the search field re-scans the whole vault on each
  keystroke and on every unrelated redraw.
- **Suggested solution:** Debounce the query (~150 ms), precompute a lowercased search corpus
  per note when summaries are built (in memory or in a small index), and search that corpus.
  Keep the filter cached between redraws via `@State`/`@Published` results.

#### P-07 — One full-page invisible view per canvas item

- **Status (30 Nov, verification pass):** Fixed: every item uses a one-point scroll marker
  instead of a page-sized invisible view; the item content view itself still exists once.
- **Category:** Performance
- **Priority:** Medium
- **Location:** `Sources/Inkdown/UI/CanvasView.swift` → `page`, `scrollAnchorView(_:pageSize:)`
- **Description:** For every paragraph/chart/graph/image/text box, `page` inserts a
  `scrollAnchorView` that is a `VStack`/`HStack` with `Color.clear` frames sized to the full
  page height/width plus spacers. A note with hundreds of items creates hundreds of
  page-sized layout participants inside the same `ZStack`, in addition to the actual item
  views. This inflates layout and render cost and memory for long notes.
- **Suggested solution:** Use a single `ScrollViewReader` anchor per visible item only (lazy
  `ForEach`/`LazyVStack`), or compute the scroll offset arithmetically from `item.y` instead
  of materialising full-page spacer views. A `ScrollViewProxy.scrollTo` with one tiny anchor
  marker per item (not full-page frames) is enough.

#### P-08 — Undo memory estimation ignores drawing points, defeating the 24 MB cap

- **Status (30 Nov, repair pass):** Fixed: undo estimates now include drawing points, chart series/labels/error bars, graph expressions, and text boxes.
- **Category:** Performance
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Workspace.swift` → `estimatedBytes(_:)`, `pushUndo`, `pushRedo`
- **Description:** `estimatedBytes` counts paragraph/chart/graph/image text and a flat 240
  bytes per item. A freehand `DrawingData` stores every sampled point (two `Double`s each),
  so a single stroke with 20k points can be hundreds of kB while being counted as 240 bytes.
  A long ink session can therefore hold hundreds of MB in `undoStack` while the code believes
  it is under 24 MB, risking memory pressure and long snapshots.
- **Suggested solution:** Include `drawing.points.count * MemoryLayout<Vec2>.stride`,
  chart values/expressions, graph function strings, and text-box text in the estimate (or
  measure encoded size). Consider sharing immutable drawing arrays between snapshots
  (copy-on-write already helps for unchanged items, so the estimate should reflect it).

#### P-09 — Blank-line compaction rescans and restyles the whole document per keystroke

- **Status (30 Nov, repair pass):** Fixed: ordinary typing inside a non-blank line skips the whole-document compaction scan.
- **Category:** Performance
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Support/BlankLineCompactor.swift` → `textStorage(_:didProcessEditing:range:changeInLength:)`, `compact(_:)`
- **Description:** Every text-storage edit synchronously walks every line of the document,
  collects blank ranges, reads attributes for each, mutates attributes for those not already
  compacted, and then invalidates the entire layout and resizes the text view. It is O(document
  length) on each keystroke, plus a full layout invalidation. For a long note this is a
  noticeable typing cost and causes extra full-document layout passes.
- **Suggested solution:** Use `editedRange`/`delta` to inspect only the affected lines (and
  the lines whose blank status could change), and skip the full layout invalidation when no
  attributes changed. Cache the set of compacted ranges. Consider doing compaction in
  `textStorage(_:willProcessEditing:…)` only for inserted line breaks.

#### P-10 — The editor layout helper walks the entire window view tree on every layout

- **Status (30 Nov, repair pass):** Fixed: the editor caches its resolved text view and only walks the window tree when it is gone.
- **Category:** Performance
- **Priority:** Low
- **Location:** `Sources/Inkdown/Support/WYSIWYGEditor.swift` → `EditorLayoutView.layout`, `scheduleApply`, `apply`, `editorTextView(in:)`
- **Description:** `layout()` schedules `apply()`, which recursively visits every subview of
  the window content view looking for the editable `NSTextView` with the largest overlap.
  This runs on every layout pass (resize, typing-induced height changes, scroll) even when the
  text view has already been found.
- **Suggested solution:** Cache `appliedTextView` and only re-discover it when it loses its
  window/superview or when the view hierarchy changes; otherwise apply obstacles/caret to the
  cached reference. Prefer a direct reference passed from the wrapper.

#### P-11 — Chart data is copied, expression-evaluated, and normalised many times per render

- **Status (30 Nov, repair pass):** Fixed: prepared chart data is cached in view state and recomputed only when the chart changes.
- **Category:** Performance
- **Priority:** Low
- **Location:** `Sources/Inkdown/Rendering/ChartRenderer.swift` → `ChartPlotView.data`, `hasContent`, `primarySeries`, `secondarySeries`, `chartView`, `marks`
- **Description:** `data` is a computed property that copies `chart`, evaluates every series
  expression, and calls `normalize()`. It is read by several computed properties and again
  inside `marks`, so a single render can evaluate/normalise the chart several times. Expression
  parsing is cached, but evaluation and array copies are not.
- **Suggested solution:** Store the prepared `ChartData` once per `chart` change (a small
  `@State`/memoized helper or a `let` computed once at the top of `body` and passed down), and
  derive primary/secondary series from that single value.

---

### Security

#### S-01 — The HTML preview sheet runs scripts without a CSP on snippet documents

- **Status (30 Nov, repair pass):** Fixed: snippet previews now have a restrictive CSP, and web-view navigation is cancelled except for explicit external http/https/mailto links.
- **Category:** Security
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Rendering/MarkdownRichBlocks.swift` → `MarkdownWebView.makeNSView`, `previewDocument(source:dark:)`, `blockingScripts(in:)`, `Coordinator`
- **Description:** `allowsContentJavaScript = true` for all web content. Raw Markdown HTML
  blocks (`.html`) are wrapped by `htmlDocument`, which injects
  `script-src 'none'` — good. The optional "Preview" sheet for fenced HTML uses
  `.htmlPreview`: full documents go through `blockingScripts`, but a *snippet* is inserted raw
  into `previewDocument`'s body with no CSP meta at all. Any `<script>`/inline handler in that
  code block executes in the app's WebKit surface with `baseURL` set to the note folder. The
  navigation delegate implements no policy, so links and redirects can also navigate the
  embedded view to remote pages. A note imported from elsewhere can therefore run code after a
  user clicks Preview (the README's "scripts stay inert" claim only holds for inline HTML
  blocks).
- **Suggested solution:** Add the same CSP meta to the snippet wrapper, use a
  `WKContentWorld`/`WKUserScript`-free configuration for previews (`allowsContentJavaScript =
  false` unless Mermaid is needed), and implement `decidePolicyFor` to cancel top-level
  navigation and open external URLs in the system browser. Keep Mermaid in its isolated
  document with its CSP/security level.

#### S-02 — Private KVC is used to make the web view transparent

- **Status (30 Nov, verification pass):** Fixed: the private `drawsBackground` KVC was removed;
  transparency uses the public `underPageBackgroundColor`, a clear layer, and a transparent page
  background.
- **Category:** Security
- **Priority:** Low
- **Location:** `Sources/Inkdown/Rendering/MarkdownRichBlocks.swift` → `MarkdownWebView.makeNSView`
- **Description:** `view.setValue(false, forKey: "drawsBackground")` relies on an
  undocumented WKWebView property. It can break (or throw an Objective-C exception) on a future
  macOS release, and it is an App Store review risk.
- **Suggested solution:** Use the public `underPageBackgroundColor` (already set) and an
  opaque page background, or a small `NSViewRepresentable` container with a transparent
  `WKWebView` via `setValue` guarded by `responds(to:)` with a fallback. Document the
  compatibility intent.

#### S-03 — Exported HTML depends on CDN-hosted scripts and preserves raw note HTML

- **Status (30 Nov, verification pass):** Fixed: exports are offline and script-free by default;
  the bundled Mermaid source is inlined with a nonce (and `</script>` is escaped), MathJax/CDN use
  is removed, and raw HTML blocks pass through an allowlist sanitiser. `SecurityPolicyTests`
  covers scripts, frames, event handlers, and obfuscated links.
- **Category:** Security
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/DocumentExport.swift` → `html(_:pageSize:)` (`mermaidScript`, `mathScript`), `.html` rendering
- **Description:** Two issues in the export path: (1) MathJax and Mermaid are loaded from
  `cdn.jsdelivr.net` when the note contains math or a Mermaid block, so exported notes do not
  render offline and open a network connection when viewed; this also leaks that the note is
  being read. (2) Raw HTML blocks are passed through unchanged, including `<script>` tags, so
  sharing an exported note with someone can execute content in their browser. The README
  describes exports as portable/readable, but does not warn about either behaviour.
- **Suggested solution:** Offer an offline export option that embeds local MathJax/Mermaid
  assets (or a note that they are required); for sharing, offer a sanitised export that strips
  scripts and event handlers, and document the choice in the export UI. Add an explicit
  warning when the note contains raw HTML/scripts.

#### S-04 — Exported HTML preserves `javascript:` links and inline event-handler attributes

- **Status (30 Nov, verified):** Fixed for the Markdown renderer: `safeLinkDestination` drops
  non-web/mail schemes (including `javascript:`, `data:`, and `file:`) and allowlisted inline
  tags are rebuilt without attributes. `SecurityPolicyTests` covers dangerous links, `onclick`,
  and a safe https link. Raw HTML blocks were fixed by **S-03**, and the residual entity/control-
  character bypass by **S-09**.
- **Category:** Security
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/MarkdownInlineHTML.swift` → `appendLink(_:)`,
  `appendHTMLOrAutolink()`; `Sources/InkdownCore/DocumentExport.swift` → `inline(_:)`
- **Description:** `appendLink` writes `escapeAttribute(link.destination)` without checking the
  scheme, so `[click](javascript:alert(document.cookie))` becomes a live script URL in the
  exported file. `appendHTMLOrAutolink` allowlists only the tag name and then emits the raw tag
  text, so `<span onmouseover="…">` (or `onclick`, etc.) survives because the name `span` is
  allowed. Both paths feed `DocumentExport.inline`, so a note received from elsewhere can
  execute script in the recipient's browser when the exported HTML is opened. This is distinct
  from **S-03**, which covers raw HTML *blocks* and CDN dependencies.
- **Suggested solution:** Reject or strip `javascript:`, `vbscript:`, and `data:` destinations
  (allow http/https/mailto/file and relative paths), and rebuild allowlisted inline tags from a
  parsed tag name plus a safe attribute allowlist instead of echoing the raw tag. Add export
  tests for a `javascript:` link, an `onclick` attribute on an allowed tag, and a normal
  https/relative link.

---

### Architecture & code quality

#### A-01 — `Workspace` is a 5,300-line god object
- **Status (1 Dec, architecture pass):** Partially fixed. `UndoHistory` is extracted, the
  Markdown renderer/layout were split, and session persistence now lives in the tested
  `SessionStore`; `Workspace` remains a large facade for the note library, prose layout,
  clipboard, templates, versions, and commands. The next safe seams are the note-summary
  builder and the clipboard item service, each of which can move without changing the public
  Workspace API.
- **Category:** Architecture
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Workspace.swift`
- **Description:** One `@MainActor` class owns library loading, session persistence, folder
  reconciliation, note metadata, tabs, undo/redo, prose layout and reflow, float anchoring,
  chart/graph mutations, ink operations, clipboard, search, image cleanup, templates, daily
  notes, and text-hit-testing/caret mapping. It is ~5.3k lines with 30+ published properties,
  which makes the class hard to test in isolation, easy to regress, and a bottleneck for the
  main-thread concerns in **P-03/P-04**.
- **Suggested solution:** Extract focused types: `NoteLibrary` (cache/urls/summaries/disk
  reconciliation), `ProseLayoutEngine` (reflow, anchors, wrapping, caret mapping),
  `UndoHistory` (done), `SessionStore` (done), `ClipboardService`, and
  `DocumentCommandService`. Keep `Workspace` as an observable façade so SwiftUI call sites
  stay stable.

#### A-02 — Two `plainInline` implementations already behave differently
- **Status (30 Nov, repair pass):** Fixed: `MarkdownParser.plainInline` now delegates to `MarkdownSyntax.plainInline`; a table-driven test pins the shared grammar.
- **Category:** Architecture
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/MarkdownParser.swift` → `plainInline(_:)`; `Sources/InkdownCore/MarkdownCompatibility.swift` → `MarkdownSyntax.plainInline(_:)`; callers in `Workspace`, `DocumentExport`, `CanvasModels`, `MarkdownRenderer`
- **Description:** There are two separate inline-stripping routines with the same name and
  different semantics. `MarkdownSyntax.plainInline` removes Obsidian comments, wiki links,
  images/links, HTML tags, inline markers, and decodes entities; `MarkdownParser.plainInline`
  keeps HTML/entities, does not handle wiki links specially, and handles escapes/math
  differently. Titles, search previews, heading anchors, and HTML export pick different ones,
  so the same heading can produce two different display strings. Any fix to one (e.g. **B-04**)
  must be duplicated.
- **Suggested solution:** Keep one implementation (the `MarkdownSyntax` one, which matches the
  renderer's grammar) and have `MarkdownParser.plainInline` delegate to it, or move both into a
  shared `MarkdownInline` utility. Add a table-driven test with headings, links, wiki links,
  code spans, math, HTML, and entities.

#### A-03 — Duplicated extension lists and palettes
- **Status (30 Nov, verification pass):** Fixed: `GraphData.palette` derives from
  `ChartData.palette`, and the Workspace attachment check reuses its static extension set.
  `Theme.chartPalette` remains a deliberately different UI accent palette.
- **Category:** Architecture
- **Priority:** Low
- **Location:** `Sources/InkdownCore/NotesRepository.swift` (`imageExtensions`),
  `Sources/Inkdown/Workspace.swift` → `isImageAttachment(named:)` (hard-coded list),
  `Sources/Inkdown/Support/WYSIWYGEditor.swift` (`WorkspaceImageProvider` uses the repository
  list), `Sources/InkdownCore/CanvasModels.swift` (`ChartData.palette`),
  `Sources/InkdownCore/GraphModels.swift` (`GraphData.palette`), `Sources/Inkdown/Theme.swift`
  (`chartPalette`)
- **Description:** The supported image-extension set is declared at least twice (one copy in
  `Workspace`), and the same eight-colour palette is declared three times. Adding a format
  (e.g. `jfif`, `ico`) or changing the palette requires edits in several places and the copies
  can drift (the `Workspace` copy already omits `webp` handling differences).
- **Suggested solution:** Expose `NotesRepository.imageExtensions` (and a
  `isImageFileExtension(_:)` helper) everywhere; define one palette in `InkdownCore` (or
  `Theme`) and derive chart/graph ink from it.

#### A-04 — Two independent "find the prose text view" implementations
- **Status (30 Nov, verification pass):** Fixed: both the caret-restoration layout
  view and math insertion now use `ProseEditorLocator` for focus, tree search, and
  overlap-based discovery.
- **Category:** Architecture
- **Priority:** Low
- **Location:** `Sources/Inkdown/Support/WYSIWYGEditor.swift` → `EditorLayoutView.editorTextView(in:)`; `Sources/Inkdown/Support/MathTyping.swift` → `activeEditor(requiringFocus:)`, `findEditor(in:)`
- **Description:** Both search the window's view tree for an editable `NSTextView` inside a
  scroll view, with slightly different predicates (one requires the largest overlap, the other
  returns the first match). Any change to the editor wrapper or to sheets can silently break
  one of them (caret placement vs. math insertion), and the duplication makes that hard to
  reason about.
- **Suggested solution:** Put editor discovery in one small helper (e.g.
  `ProseEditorLocator`) with a shared predicate and tests for field editors, sheets, and the
  preview text views.

#### A-05 — `try?` swallows failures in backup, cleanup, and save side effects
- **Status (30 Nov, repair pass):** Fixed: throwing repository APIs surface listing failures, image cleanup aborts when references are unknown, and backup errors reach the UI.
- **Category:** Architecture
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/NotesRepository.swift` → `backupFile(at:)`, `restoreTrash()`, `templates()`, `trashedDocuments()`; `Sources/Inkdown/Workspace.swift` → `restoreLatestBackup`, `cleanupUnreferencedImages`, `importFile`
- **Description:** The backup copy uses `try? fileManager.copyItem`, so a failed backup is
  invisible while `saveState` reports success; `try? removeItem(existingURL)` after a save can
  leave a duplicate file with no warning; template/trash listing silently returns an empty
  list on directory errors. These are exactly the paths where silent failure means data loss
  or a false sense of safety.
- **Suggested solution:** Record backup/list failures as warnings surfaced in `saveState` or a
  new `backupWarning`, and retry or report the post-save cleanup failure. Add a small
  `RepositoryError` type and avoid `try?` for operations whose failure changes user-visible
  state. Keep `try?` only for best-effort cleanup that is genuinely safe.

#### A-06 — Session storage is keyed by absolute path with no versioning or cleanup
- **Status (30 Nov, verification pass):** Fixed: each vault carries a `.inkdown-vault` identity,
  sessions are keyed by that identity (so moves keep their tabs), legacy path keys migrate, and
  stale entries older than 90 days are pruned.
- **Category:** Architecture
- **Priority:** Low
- **Location:** `Sources/Inkdown/Workspace.swift` → `sessionKey(for:)`, `persistSession`, `loadSession`
- **Description:** `inkdown.session.<absolute-path>` lives in `UserDefaults` forever, is not
  migrated if the folder moves, and has no schema version. Moving the notes folder silently
  loses open tabs; old keys accumulate. The stored `tabs`/`active` values are also not pruned
  when notes are deleted (only filtered at read time).
- **Suggested solution:** Use a stable vault identifier (e.g. a UUID marker file) plus a small
  version field, migrate old keys, and prune stale entries when the app closes. Consider a
  JSON session file next to the vault so it moves with the notes.

#### A-07 — `MarkdownRenderer` mixes measurement, rendering, and preview UI
- **Status (30 Nov, repair pass):** Fixed: measurement/cache moved to `MarkdownLayout.swift` and preview/table rendering to `MarkdownViews.swift`.
- **Category:** Architecture
- **Priority:** Low
- **Location:** `Sources/Inkdown/Rendering/MarkdownRenderer.swift` (~2k lines)
- **Description:** The file contains block measurement, attributed-string construction,
  table rendering, image/embed resolution, math attachment handling, and the
  `HTMLCodePreviewButton`/sheet UI. Measurement and rendering must stay in sync (block heights
  are computed separately from the views that draw them), but they are interleaved in one file
  with UI state, making changes risky.
- **Suggested solution:** Split into `MarkdownLayout` (measurement), `MarkdownViews` (block
  rendering), and `MarkdownMedia` (image/embed resolution), and expose one shared
  `MarkdownBlockMetrics` type used by both layout and views.

---

### User experience

#### U-01 — Zoom resets whenever the note changes

- **Status (30 Nov, repair pass):** Fixed earlier: page zoom is persisted with `@AppStorage` across notes and launches.
- **Category:** UX
- **Priority:** Medium
- **Location:** `Sources/Inkdown/UI/CanvasView.swift` (`@State pageZoom`, `.id(document.id)` in `ContentView.detailView`), `Sources/Inkdown/UI/ContentView.swift`
- **Description:** `pageZoom` is view-local state, and `ContentView` gives `CanvasView` a new
  identity per document. Switching notes/tabs while zoomed in (e.g. 2×) silently returns to
  100%, so a user reading several notes at high zoom must re-zoom each time. The zoom level is
  also not persisted across launches.
- **Suggested solution:** Lift `pageZoom` into `Workspace` or `@SceneStorage`, and persist per
  note or globally (UserDefaults) with a reasonable clamp. Keep the zoom control visible so
  the current level is obvious.

#### U-02 — Undo history is discarded on note/tab switches and imports

- **Status (30 Nov, repair pass):** Fixed: undo/redo stacks are archived per note and restored when switching tabs.
- **Category:** UX
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Workspace.swift` → `selectNote`, `createNote`, `duplicateNote`, `importFile`, `closeActiveTab`, `deleteNote`, `resetHistory`
- **Description:** Every switch to another note clears `undoStack`/`redoStack`. A user who
  accidentally edits a note, switches tabs to check something, and comes back cannot undo the
  edit. Closing a tab and reopening it also loses history. This is a common expectation gap for
  document apps.
- **Suggested solution:** Keep undo/redo stacks per document ID (LRU-capped by the same byte
  budget), clear only the edited document's redo branch on checkpoint, and expose
  `canUndo/canRedo` for the active document. At minimum, preserve the stack when switching away
  and back.

#### U-03 — Floating canvas objects are mouse-only and lack accessibility labels
- **Status (30 Nov, repair pass):** Fixed: Tab traversal, Option-arrow resize, accessibility resize/next/lock actions, and an Object command menu.
- **Category:** UX
- **Priority:** Medium
- **Location:** `Sources/Inkdown/UI/CanvasView.swift` (`itemView`, `installKeyboardMonitor`), `Sources/Inkdown/Rendering/DrawingLayer.swift` (`keyDown`), chart/graph/image/text-box boxes
- **Description:** Keyboard selection and nudging exist only for ink (`DrawingLayer.keyDown`)
  and for delete via the canvas monitor. Charts, graphs, images, and text boxes can only be
  selected, moved, resized, or locked with a mouse. None of the canvas object views expose
  meaningful accessibility labels/roles/actions (unlike the sidebar rows and tab buttons), so
  VoiceOver users cannot discover or manipulate them.
- **Suggested solution:** Add tab/focus traversal for canvas objects, arrow-key move/resize for
  the current selection, and `.accessibilityElement`/`.accessibilityLabel`/`.accessibilityAction`
  for each object type (including chart title, graph title, image alt, and text-box excerpt).
  Make the context menu reachable from the keyboard.

#### U-04 — Trash is all-or-nothing and invisible

- **Status (30 Nov, repair pass):** Fixed: a Trash window supports per-note restore, permanent deletion, restore all, and empty trash with confirmations.
- **Status:** Closed — `TrashView` now provides per-note Restore/Delete Permanently, Empty Trash,
  and confirmations; the old blind “Restore All” menu item is replaced by “Show Trash…”.
- **Category:** UX
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Workspace.swift` → `restoreDeletedNotes()`, `trashedDocuments()`; `Sources/Inkdown/InkdownApp.swift` → "Restore All Deleted Notes…"
- **Description:** Deleted notes go to a hidden `.trash/` folder, but the app offers only
  "Restore All Deleted Notes…" — no list, no count, no per-note restore, no permanent delete,
  and no "Empty Trash". The menu item has an ellipsis but restores immediately with no
  confirmation. Users cannot see what is recoverable or free disk space, and pressing the
  item by mistake restores every deleted note at once.
- **Suggested solution:** Add a Trash view (sidebar section or sheet) listing
  `trashedDocuments()` with title/date, per-note Restore, Delete Permanently, and Empty Trash,
  plus a confirmation for bulk actions. Show a count in the File menu / sidebar footer.

#### U-05 — Save failures are easy to miss and have no recovery affordance

- **Status (30 Nov, repair pass):** Fixed: failed saves show a Retry action in the sidebar footer.
- **Category:** UX
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Workspace.swift` → `saveState`, `saveNow`, `scheduleSave`; `Sources/Inkdown/UI/SidebarView.swift` → `footer`
- **Description:** A failed write sets `saveState = .failed(message)`, which is rendered only
  as small footer text (and the navigation subtitle "Save failed"). There is no alert, no
  retry button, and typing continues while subsequent autosaves may also fail. A user can work
  for a long time without noticing that nothing reaches disk.
- **Suggested solution:** Surface the first failure as a non-modal banner or alert with
  "Retry"/"Reveal Folder"/"Copy Error", keep the status visible, and retry on the next edit or
  on a timer. Distinguish transient errors (file busy) from permanent ones (permissions/disk
  full) and avoid clearing the warning until a save genuinely succeeds.

#### U-06 — PDF export produces one enormous page

- **Status (30 Nov, repair pass):** Fixed: PDF export uses the paginating print engine and respects the document page size; a regression test checks multiple pages and A4 width.
- **Category:** UX
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Support/DocumentActions.swift` → `PDFExport.data(for:)`
- **Description:** The exporter lays the HTML into an `NSTextView`, calls `sizeToFit()`, and
  then `dataWithPDF(inside: textView.bounds)`. The PDF therefore has a single page whose height
  equals the entire note; long notes are effectively unprintable/unpaginated. The page width is
  hard-coded to 612 pt, ignoring the document's `pageSize` and orientation.
- **Suggested solution:** Print/paginate with `NSPrintOperation` or `PDFKit` page-by-page,
  respecting `document.pageSize`, margins, and page breaks. Offer A4/Letter/A3 and a "fit to
  width" option in the export panel. Add a regression test that a long document produces
  multiple pages.

#### U-07 — Spell checking and smart quotes are hard-disabled with no setting

- **Status (30 Nov, repair pass):** Fixed earlier: spell/grammar/autocorrection/smart-quote preferences are persisted and fed to the editor.
- **Category:** UX
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Support/WYSIWYGEditor.swift` → `configuration`
- **Description:** The editor sets `continuousSpellChecking = false`,
  `grammarChecking = false`, `automaticSpellingCorrection = false`, and
  `automaticQuoteSubstitution = false` with no user preference. On macOS, writers expect spell
  checking and smart quotes in a note app; the current behaviour silently drops red squiggles
  and substitutes nothing. There is also no way to turn any of these on for users who want
  them.
- **Suggested solution:** Add a Writing section in Settings with toggles for spell checking,
  grammar, smart quotes/dashes, and automatic correction, persist them with `@AppStorage`, and
  feed them into `MarkdownEditorConfiguration`. Default to spell checking on, smart quotes off
  (Markdown-safe).

#### U-08 — Settings shows a static "Autosave on" label

- **Status (30 Nov, repair pass):** Fixed earlier: Settings no longer presents autosave as a dead checkbox-style control.
- **Category:** UX
- **Priority:** Low
- **Location:** `Sources/Inkdown/UI/SettingsView.swift` → Notes section
- **Description:** The Notes section renders `Label("Autosave on", systemImage: "checkmark")`
  as if it were a setting, but it is text; there is no autosave control, and the accompanying
  description ("autosaves after every edit") overstates the 550 ms debounce and 5-second
  maximum latency. Users looking for autosave controls find a dead label.
- **Suggested solution:** Either provide real autosave options (off/delay/keep backups) or
  present this as plain explanatory text ("Notes save automatically") without a checkbox-style
  icon. Describe the actual debounce behaviour accurately.

#### U-09 — Sidebar reveal is a no-op when the active note's folder is already selected but collapsed

- **Status (30 Nov, repair pass):** Fixed: selecting a note expands its folder and scrolls the sidebar to the active row.
- **Category:** UX
- **Priority:** Low
- **Location:** `Sources/Inkdown/UI/SidebarView.swift` → `reveal(_:with:)`, folder tree; `Sources/Inkdown/Workspace.swift` → `selectNote(_:)`
- **Description:** Selecting a note now sets `selectedFolder`, and the sidebar expands that path
  and scrolls to the active row when it exists. The reveal helper explicitly treats a missing
  row as a no-op, so opening a note from Graph View, a wiki link, a template, or a daily note in
  a folder that is already selected but collapsed leaves the active row hidden. The user sees no
  selection in the sidebar until the folder is expanded manually.
- **Suggested solution:** Expand every collapsed ancestor of the active note before scrolling
  (not only when `selectedFolder` changes), or call `reveal` after the expansion has been
  applied. Add a test that opens a note in a collapsed folder and asserts the row is visible.

#### U-10 — Long table cells are truncated to a single line in the preview

- **Status (30 Nov, repair pass):** Fixed: table rows wrap and their heights are measured from the same attributed text.
- **Category:** UX
- **Priority:** Low
- **Location:** `Sources/Inkdown/Rendering/MarkdownRenderer.swift` → `MarkdownTableView.header`, `rowView`
- **Description:** Cells use `.lineLimit(1)` because row height is fixed at 30 pt. Long cell
  content is clipped with no ellipsis context, tooltip, or expansion, so content that exists in
  the source is invisible in the reading view and HTML/PDF export (which does wrap) shows more
  than the app does.
- **Suggested solution:** Allow wrapping with a measured row height (and adjust
  `Workspace.tableEditTarget` row maths accordingly), or add a hover tooltip/popover showing the
  full cell and a "wrap cells" reading option.

#### U-11 — "Today's Daily Note" can open an unrelated note with the same title
- **Category:** UX
- **Priority:** Low
- **Location:** `Sources/Inkdown/Workspace.swift` → `openDailyNote(for:)`
- **Description:** The search is `notes.first(where: { $0.title == title })` across all
  folders. A note elsewhere named `2026-11-29` (e.g. an imported journal) is opened instead of
  creating a daily note in the selected folder, and the active note is left unchanged. There is
  no indication which folder was matched.
- **Suggested solution:** Prefer a note in the selected folder, or store daily notes in a
  dedicated folder and match on `id` metadata. If a match is outside the selected folder,
  confirm before switching.

---

### Missing functionality

#### F-01 — No unlinked-mentions or unresolved-link panel

- **Status (30 Nov, repair pass):** Fixed: the Links popover shows backlinks, unlinked title mentions, and unresolved wiki targets.
- **Category:** Feature
- **Priority:** Low
- **Location:** `Sources/Inkdown/UI/BacklinksView.swift`, `Sources/Inkdown/Workspace.swift` → `backlinks(for:)`, `Sources/InkdownCore/NoteGraph.swift`
- **Description:** A Backlinks popover now lists notes whose prose wiki-links to the active note,
  with click-to-open. It still does not show unlinked mentions (notes that name this note
  without linking), unresolved targets, or an orphan list, and there is no backlink count in the
  note body. The missing text-box/duplicate-title cases are filed as **B-34**; duplicate
  heading jumps in the new outline are **B-35**.
- **Suggested solution:** Add an “Unlinked mentions” toggle beside the backlink list, built from
  a title search over other notes’ prose, plus an unresolved/orphan section. Reuse the same
  target-resolution helper as `NoteGraph` so all three views agree.

#### F-02 — The notes folder is fixed and silently falls back
- **Status (30 Nov, repair pass):** Fixed: bookmark-backed preferred vault, live switching, copy-into-empty-folder migration, recent folders, and a startup fallback warning.
- **Category:** Feature
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/NotesRepository.swift` → `makeDefault()`; `Sources/Inkdown/InkdownApp.swift`; `Sources/Inkdown/UI/SettingsView.swift`
- **Description:** Notes always live in `~/Documents/Inkdown`, falling back to Application
  Support when `Documents` is unavailable, and Settings only displays the resulting path.
  There is no vault picker, no way to move the library, and no multiple-vault support. Users
  cannot put notes in iCloud Drive, a synced folder, or an existing Obsidian vault.
- **Suggested solution:** Add a vault setting (bookmark-backed URL picker), a migration action
  that moves/copies the library with backups, and a recent-vaults menu. Surface the fallback
  case explicitly instead of silently choosing Application Support.

#### F-03 — Document page size cannot be chosen anywhere

- **Status (30 Nov, repair pass):** Fixed: File ▸ Page Size chooses A4/Letter/A3/Infinite, and HTML/PDF exports respect it.
- **Category:** Feature
- **Priority:** Low
- **Location:** `Sources/InkdownCore/CanvasModels.swift` (`CanvasPageSize`, `pageSize`),
  `Sources/InkdownCore/DocumentExport.swift`, `Sources/Inkdown/Support/DocumentActions.swift`
- **Description:** The model supports A4, Letter, A3, and Infinite, and HTML export uses the
  value, but nothing in the UI ever sets `document.pageSize`; it is only written by older
  files/recovery. Every export therefore uses the A4 default, and PDF ignores it entirely
  (**U-06**). This is dead state that suggests a capability the app does not expose.
- **Suggested solution:** Add a page-size picker to the note inspector/export dialog
  (`Workspace.setPageSize`), mark the document dirty, and use it in both HTML and PDF export.
  If the intent is to drop the concept, remove it from the model and export signatures.

#### F-04 — No global find & replace or result navigation
- **Status (30 Nov, repair pass):** Fixed: global search sheet with snippets, reveal, and replace-all across loaded notes.
- **Category:** Feature
- **Priority:** Low
- **Location:** `Sources/Inkdown/InkdownApp.swift` → Find menu; `Sources/Inkdown/Support/WYSIWYGEditor.swift`
- **Description:** Find/Find and Replace are enabled only while editing prose and delegate to
  the focused `NSTextView`; there is no vault-wide search with result counts, no way to jump to
  a match in another note, and no replace across notes. The sidebar query filters the list but
  does not show where the match occurs.
- **Suggested solution:** Add a command palette/global search sheet listing notes with matched
  snippets and navigation, and optionally replace-in-vault with review. Reuse the existing
  `notes(matching:)` data but include match ranges and contexts.

#### F-05 — Exported files do not include rendered ink or charts
- **Status (30 Nov, repair pass):** Fixed: HTML/PDF exports embed rasterised charts, graphs, and ink; the MathJax CDN is gone.
- **Category:** Feature
- **Priority:** Low
- **Location:** `Sources/InkdownCore/DocumentExport.swift`, `Sources/Inkdown/Support/DocumentActions.swift`, README "Known limits"
- **Description:** Markdown and HTML/PDF export include chart data as tables and graph
  expressions as text, but floating ink, rendered charts/graphs, images referenced by canvas
  items, and text-box positioning are not represented visually. Shared or printed notes
  therefore look very different from the app, and ink annotations (a headline feature) vanish.
- **Suggested solution:** Add an option to rasterise the page (or each float) into the exported
  HTML/PDF, draw ink as an SVG overlay, and include image items with their frames. Keep the
  current text-only export as the lightweight default.

#### F-06 — Headings are parsed for anchors but no in-app outline exists

- **Status (30 Nov, repair pass):** Fixed: an Outline popover lists headings and jumps the editor to them.
- **Status:** Closed — a toolbar Outline popover (`OutlineView`) was added at ~13:29; the
  duplicate-heading jump defect is **B-35**.
- **Category:** Feature
- **Priority:** Low
- **Location:** `Sources/InkdownCore/MarkdownCompatibility.swift` → `headings(in:)`, `GitHub`-style TOC in `DocumentExport`, `Workspace.focusFragment`
- **Description:** The code computes heading lists with stable slugs for export TOC and
  cross-note links, but the note window has no outline/table-of-contents panel and no
  scroll-to-heading navigation. Long notes rely on the scroll bar or search.
- **Suggested solution:** Add an outline inspector (toggle in the toolbar) listing headings
  from all prose items, with click-to-scroll and drag-to-reorder support later. Reuse
  `headings(in:)` and `sourceOffset` for navigation.

#### F-08 — No version history, so earlier states of a note cannot be recovered
- **Status (30 Nov, repair pass):** Fixed: `VersionStore` keeps timestamped snapshots per document UUID with interval/dedup/retention and labelled versions.
- **Category:** Feature
- **Priority:** High
- **Location:** `Sources/InkdownCore/NotesRepository.swift` → `save(_:at:folder:)`,
  `backupFile(at:)`, `backupFiles(for:)`; `Sources/Inkdown/Workspace.swift` → `saveNow`,
  `restoreLatestBackup`, `settings`; UI to add in `Sources/Inkdown/UI/`
- **Description:** The only recovery mechanism is a single rolling backup per note title
  (`.backups/`, see **B-02**), overwritten on each save and restorable only as “latest”.
  There is no way to see the history of a note, when each state was captured, or to open
  an older state. Autosave runs on a ~550 ms debounce, so a bad edit, an accidental
  replace, or a note that is emptied and then autosaved quickly becomes unrecoverable once
  the next backup is written.
- **Suggested solution:** Add a `VersionStore` in `InkdownCore` that keeps timestamped
  snapshots per document UUID (not per title) under a vault-level `.versions/<document-id>/`
  directory, each a normal `.inkdown` payload plus a small JSON manifest (timestamp, size,
  optional label, content hash). Hook it into the debounced save: snapshot only when the
  serialized content hash differs from the last snapshot, and apply a minimum interval
  (e.g. one snapshot per 5 minutes of active editing, plus one on first open/close).
  Add a retention policy (e.g. keep all versions from 24 h, then hourly for a week, then
  daily) that never prunes named versions (**F-11**). List versions in a Version History
  sheet with date/time and size, newest first. Reuse the same storage for **F-09/F-10**.

#### F-09 — No document comparison view
- **Status (30 Nov, repair pass):** Fixed: `TextDiff` and the Version History sheet show a coloured line diff and change counts.
- **Category:** Feature
- **Priority:** Medium
- **Location:** New diff helper in `Sources/InkdownCore/`; UI in `Sources/Inkdown/UI/`
  (Version History sheet from **F-08**)
- **Description:** Even with snapshots, the user has no way to see what changed between the
  current note and an older version. Comparing by eye across two JSON-backed notes is not
  practical, and there is no visual indication of added, removed, or modified sections.
- **Suggested solution:** Add a diff engine over the extracted plain text of each version
  (paragraph and line granularity, using an LCS/Myers diff after normalising line endings),
  and map changed ranges back to block items so charts, graphs, drawings, and images can be
  reported as added/removed/modified as whole blocks. Present a read-only comparison sheet:
  added text green, removed text red (strikethrough in the unified view or a side-by-side
  view), modified blocks shown as a red/green pair, plus a summary count per block. Include
  previous/next change navigation and ignore frontmatter `id`/`updated` fields so they do
  not show up as noise. Support any two versions, with the current note as the default
  right-hand side.

#### F-10 — No safe restore of an earlier version
- **Status (30 Nov, repair pass):** Fixed: restore snapshots the current state, pushes undo, verifies the document ID, and snapshots the restored state.
- **Category:** Feature
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Workspace.swift` → `restoreLatestBackup`, `saveNow`,
  `pushUndo`; new restore path using the **F-08** version store
- **Description:** The only restore action, “Restore Latest Backup”, replaces the active
  document in place and, per **B-02**, can even target the wrong note when titles collide.
  There is no way to pick an older version, preview it, or undo the restore itself: after a
  restore the previous current state exists only if it happened to be backed up.
- **Suggested solution:** Add “Restore this version” to the Version History sheet. Before
  applying it, snapshot the current content as a new version (labelled automatically, e.g.
  “Before restore of …”), verify the version’s document ID matches the open note, push the
  current document onto the undo stack, then replace `activeDocument`, mark it dirty, and
  save. Restoring must never delete history, and the restore itself should leave a new
  entry at the top of the version list so it can be reverted by restoring again. Show a
  confirmation naming the version date and what will be replaced.

#### F-11 — Versions cannot be named or pinned
- **Status (30 Nov, repair pass):** Fixed: labels persist in sidecars, survive retention, and can be renamed or removed from the sheet.
- **Category:** Feature
- **Priority:** Low
- **Location:** Version History sheet and `VersionStore` manifest (**F-08**)
- **Description:** Important milestones (“Initial draft”, “Final assignment”, “Before
  restructuring”, “Semester 2 notes”) are indistinguishable from routine autosaves once
  retention starts pruning, so the states a user most wants to keep are the easiest to lose.
- **Suggested solution:** Allow naming a version from the history sheet (and optionally a
  toolbar command “Save Version As…” that snapshots immediately). Store the label in the
  manifest, show it in place of the timestamp, allow renaming and removing the label, and
  exclude labelled versions from retention pruning. Show a distinct badge/icon for named
  versions and sort them together with the rest by date.

#### F-12 — The web converter omits embedded media and cannot read .doc/.pages

- **Status (4 Dec 2026):** Closed. The browser edition and its converter were removed from the
  repository; see *Removed editions*.
- **Category:** Feature
- **Priority:** Low
- **Location:** `web/converters.js`, `web/app.js`, `web/index.html`
- **Description:** The static converter page now turns Markdown, text, HTML,
  CSV/TSV, JSON, YAML, XML, Org, reStructuredText, LaTeX, RTF, DOCX, ODT, EPUB,
  Jupyter notebooks, and existing `.inkdown` files into `.inkdown` documents in
  the browser. Images and embedded media are not extracted: HTML/document images
  stay as links or are warned about, DOCX/ODT/EPUB images are counted and
  dropped, and there is no way to write them into the vault’s `images/` folder.
  RTF and ODT character formatting is flattened, DOCX hyperlink targets and
  notebook outputs are dropped, and legacy `.doc`/`.pages` files cannot be read
  client-side. ZIP-based formats need a browser with `DecompressionStream`
  (`deflate-raw`), and ZIP64/encrypted archives are rejected. The page has no
  automated browser test because Chrome is unavailable on this host; converter
  logic is covered by the Node suite.
- **Suggested solution:** Add an option to collect referenced or embedded images
  into a downloadable `images/` bundle alongside the `.inkdown` file, emitting
  matching `![[name]]` references. Preserve DOCX hyperlink targets by reading
  `word/_rels/document.xml.rels`, and add notebook output cells as fenced text.
  Add a browser smoke test (Playwright or Safari/WebKit) once a browser is
  available, and consider a WebAssembly fallback for `DecompressionStream` on
  older browsers. Direct `.doc`/`.pages` support should remain out of scope;
  surface the existing export-to-DOCX guidance instead.

---

### Testing

#### T-01 — The remaining destructive gaps (trash/template images, same-title backup restore) are untested

- **Status (30 Nov, verification pass):** Fixed: existing cleanup tests cover trash, templates,
  and backups, and a new same-title test asserts each note restores only its own backup.
- **Category:** Testing
- **Priority:** Medium
- **Location:** `Tests/InkdownCoreTests/InkdownCoreTests.swift`, `Tests/InkdownCoreTests/WorkspaceInteractionTests.swift`
- **Description:** Coverage is better than a first glance suggests: folder move/rename including
  cycle rejection, backup throttling and title-prefix lookup, duplicate file handling, basic
  image cleanup, and sized + Markdown image references are all tested. The two remaining
  data-safety findings are exactly the uncovered cases: cleanup never tests images referenced
  only by trashed or template notes (or by `<img>`), and backup lookup never tests two notes
  with the same title in different folders followed by `restoreLatestBackup()`.
- **Suggested solution:** Add temporary-directory tests for those cases: delete a note whose
  paragraph references an image, run cleanup, assert the image survives; save a template using
  an image and assert it survives; create same-titled notes in two folders with different
  backups, call restore, and assert the active document and the other note's file are intact.
  See **B-01**/**B-02**.
- **Status (30 Nov, verification pass):** Fixed: B-01/B-02 regression coverage is present,
  including `imageCleanupProtectsTrashTemplatesAndBackups` and
  `sameTitleNotesRestoreOnlyTheirOwnBackup`. The suite grew to 245 tests by 1 Dec.

#### T-02 — Export escaping, trash restore, session restore, and undo caps are untested

- **Status (30 Nov, verification pass):** Fixed: tests now cover export escaping/sanitising,
  session restore, trash recovery, paginated PDFs, per-note undo, and the 200-entry undo cap.
- **Category:** Testing
- **Priority:** Medium
- **Location:** `Tests/InkdownCoreTests/`
- **Description:** `DocumentExport`, `ChartCSV`, `notes(matching:)`, and parser behavior do have
  coverage, but the tests never assert HTML escaping of hostile input (`<script>`, quotes,
  ampersands in titles/cells/URLs), raw-HTML container expansion, `restoreDeletedNotes()`
  end-to-end, session encode/decode, or the undo byte/count caps. These are security- and
  data-recovery-relevant paths where a regression is invisible until a user hits it.
- **Suggested solution:** Add focused tests for export escaping and raw HTML, a trash round-trip
  (delete → restore → load), session round-trip, and undo caps using a document with many/large
  drawings. Keep them headless so they run in `swift test`.

#### T-03 — Performance tests use loose budgets and miss the UI hot paths
- **Status (1 Dec, repair pass):** Fixed. Budgets are now 600 ms–1.5 s instead of a flat 3 s,
  the suite is serialised so budgets are not measured against parallel suites, and new guards
  cover `GraphPlotter.keyPoints`, `Workspace.makeSummary` over 320 notes, and a full ink redraw
  of 80 × 160-point strokes through `DrawingCanvasView.cacheDisplay`.
- **Category:** Testing
- **Priority:** Low
- **Location:** `Tests/InkdownCoreTests/PerformanceTests.swift`
- **Description:** All three tests allow up to 3 seconds, which will not catch a 5–10×
  regression, and they cover only JSON round-trip, word count/export, and parsing. The
  identified hot paths — graph sampling/key points, note-graph layout, sidebar search, summary
  rebuilding, ink redraw — have no regression guard.
- **Suggested solution:** Tighten budgets to a small multiple of a measured baseline and add
  micro-benchmarks for `GraphPlotter.curves/keyPoints`, `NoteGraph` layout, and
  `Workspace.makeSummary` over a synthetic vault. Keep them deterministic and fast enough for
  CI.

---

### Verified non-issues (investigated, deliberately not filed)

These were checked and are correctly handled; recording them prevents another agent from
re-investigating:

- Folder moves/renames reject moving a folder into itself, and the root cannot be moved or
  removed; empty-folder deletion is guarded (`NotesRepository.moveFolder/removeEmptyFolder`).
- Path handling uses `lastPathComponent` for image names and filters `.`/`..` from folder
  paths, so naive traversal through `imageURL(named:)`/`folderURL(for:)` is blocked.
- Duplicate embedded document IDs found on load are reassigned (init and reconcile), and
  `uniqueURL` probes for a genuinely free file name instead of overwriting.
- `MarkdownParser.togglingTask` and `MarkdownInlineMap` handle uppercase `[X]`, CRLF, and
  escaped markers; the preview task-toggle detection (`WYSIWYGEditor.taskToggleOffset`) is
  guarded by an equal-length diff.
- `MathExpressionCache` is lock-protected and bounded; `GraphViewport.normalized()` prevents
  zero/NaN spans from reaching sampling loops; `niceStep` guards non-finite input.
- `BlankLineCompactor` assigning itself as the text-storage delegate does not clobber a
  MarkdownEngine delegate (the pinned engine checkout sets none). Its caret-line handling was
  re-checked in the second pass: the line is skipped but its 1 pt metrics are never restored, so
  the issue is filed as **B-30** rather than listed as a non-issue.
- The `.build/`, `build/`, and `.DS_Store` artifacts are covered by `.gitignore`.

---

### Audit limitations

- On a Command Line Tools–only Mac, plain `swift test` can exit before a large Swift Testing
  batch finishes (no summary, exit 0). The suite was therefore verified with
  `bash scripts/test.sh`, which runs it in batches and checks every batch's summary and exit
  status; use that command for full-suite verification on such a machine.

- The latest full-suite verification (1 Dec) ran **245 tests** through `bash scripts/test.sh`.
  Treat the count as a point-in-time baseline, not a guarantee for a later checkout.
- No UI/screenshot session was run; interaction and appearance findings come from reading the
  SwiftUI/AppKit code, not from exercising the app. Visual regressions and drag/drop feel are
  therefore unverified.
- Performance findings are code-path analyses, not measurements; no Instruments profile was
  taken. Treat them as hypotheses to confirm with a profiler before/after optimising.
- Third-party package internals (SwiftMath, swift-markdown-engine) and the bundled
  `mermaid.min.js` were not audited beyond checking the delegate/KVC interactions noted above.
- Git metadata was unavailable to this host, so history-based questions (when a defect was
  introduced, whether an item is already in flight) could not be answered.

---

### Second-pass findings

The entries below were added after re-reading the math, unit, chart, graph, backup, editor, and
export paths. They use new identifiers so the first-pass entries and their cross-references stay
stable. **Status (30 Nov):** the repair pass reports B-19–B-32 as fixed; their entries remain for
traceability, and B-33–B-35 carry individual status lines below. Where an entry touches the same subsystem as an earlier one, the relationship is stated
explicitly instead of restating the earlier finding.

#### B-19 — Symbolic integration treats every function argument as linear
- **Category:** Bug
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/SymbolicMath.swift` → `integrate(_:variable:)` (the `.call` branch), `linearParts(_:variable:)`
- **Description:** For `sin`, `cos`, `exp`, `sec`, `sinh`, and `cosh`, the integrator accepts any
  argument that can be evaluated at `x = 0` and `x = 1`. `linearParts` returns
  `(f(1) - f(0), f(0))` and the code uses the first value as the argument's slope. This only
  samples two points and performs no linearity or dependency check. Integrating `sin(x^2)` uses
  `sin(1) - sin(0) ≈ 0.8415` as the coefficient and returns `-cos(x^2)/0.8415`; differentiating
  that gives `2x·sin(x^2)/0.8415`, not `sin(x^2)`. `exp(x^2)` and `cos(x^2)` fail the same way.
  The API is currently exercised only by tests (see **A-09**), but it is public `InkdownCore`
  API and any future math panel would present wrong antiderivatives as correct.
- **Suggested solution:** Replace the two-point probe with a structural linearity check: after
  simplification, accept only `constant`, `a * x`, `x + b`, or `a * x + b` where `a` and `b` do
  not contain the integration variable; otherwise return `nil` and throw
  `SymbolicMathError.unsupported`. Add tests for `sin(2x + 1)` (correct), `sin(x^2)`,
  `exp(x^2)`, and `cos(x^2 + 1)` (all rejected).

#### B-20 — Symbolic differentiation silently returns zero for unsupported functions
- **Category:** Bug
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/SymbolicMath.swift` → `differentiate(_:variable:)` (the `.call`, `.ternary`, and `default` branches)
- **Description:** The derivative switch covers `sin`, `cos`, `tan`, `ln`, `exp`, `sqrt`, `abs`,
  `asin`, `acos`, `atan`, `sinh`, and `cosh`. Every other function — including `tanh`, `log`,
  `log10`, `cot`, `csc`, `sec`, `cbrt`, `pow`, `floor`, `ceil`, `sign`, and the piecewise `if` —
  falls into `default: return .number(0)`. A ternary also returns zero unconditionally. The
  result is a confident, wrong answer: `differentiate("tanh(x)")` returns `0`, and
  `differentiate("x > 0 ? x : -x")` returns `0`. This is more dangerous than a refusal because
  the UI would show a valid-looking result.
- **Suggested solution:** Distinguish "derivative is zero" from "not implemented": throw
  `SymbolicMathError.unsupported("No derivative is available for …")` for unhandled calls and
  ternaries, or implement the missing rules (at minimum `tanh`, `log`, `sec`, `csc`, `cot`,
  `cbrt`, `pow`). If piecewise derivatives are supported later, differentiate both branches and
  document the discontinuity behaviour. Add negative tests asserting a thrown error rather than
  `0`.

#### B-21 — Symbolic formatting drops required parentheses on right-hand operands
- **Category:** Bug
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/SymbolicMath.swift` → `format(_:parentPrecedence:)`
- **Description:** Both operands of a binary operator are formatted with the operator's own
  precedence, and parentheses are emitted only when `precedence < parentPrecedence`. For `-` and
  `/` the right operand needs to be parenthesised when it has equal precedence, because those
  operators are left-associative. For example `differentiate("x - (x^2 - x)")` simplifies to
  `1 - (2x - 1)` but formats as `1 - 2 * x - 1`, which evaluates to `-2x` instead of `2 - 2x`.
  Likewise an AST for `a / (b * c)` would format as `a / b * c`. The current tests only check
  simple results, so this is latent.
- **Suggested solution:** Pass an `isRightOperand`/minimum-precedence flag and parenthesise the
  right child of `-`, `/`, and `%` when its precedence is less than or equal to the parent's;
  keep the existing right-associative rule for `^`. Add a round-trip test that evaluates the
  formatted result against the AST at several sample points for expressions with differences
  and quotients on the right.

#### B-22 — Unit conversion multiplies by the target factor and mislabels parsed values
- **Category:** Bug
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/SymbolicMath.swift` → `UnitValue.converted(to:)`,
  `UnitCatalog.parse(_:)`, `UnitValue.+`
- **Description:** `parse` converts the input into the unit's base factor
  (`value * factor`) but stores the original unit string. For `5 km` the result is
  `UnitValue(value: 5000, unit: "km")`. `converted(to:)` then multiplies again by the target
  definition's factor: `converted(to: "km")` returns `5,000,000 km`, and
  `converted(to: "mi")` multiplies 5000 by 1609.344. The repository test only converts `5 km` to
  `m` (factor 1), which accidentally passes. `+` adds the stored values without normalising the
  unit, so values constructed manually (rather than through `parse`) silently mix units. The API
  has no production call sites today (see **A-09**), but it is public and tested.
- **Suggested solution:** Pick one invariant and enforce it. Either store the value in the
  original unit and convert with `value * source.factor / target.factor`, or store base units and
  make `parse` return `unit` as the base unit (or add a separate `displayUnit`). Fix `+`, `*`,
  and `/` to convert to a common base first. Add tests for `km → m`, `m → km`, `km/h → m/s`, and
  adding values created by `parse` and by the initializer.

#### B-23 — Graph expressions like `ax^2` are parsed as one unknown variable and draw nothing
- **Category:** Bug
- **Priority:** High
- **Location:** `Sources/InkdownCore/MathExpression.swift` → `MathLexer.lexName()`,
  `MathParser.parsePrimary()`; `Sources/Inkdown/UI/GraphEditorView.swift` (parameter help text)
- **Description:** The lexer consumes every consecutive letter into one name
  (`ax`, `sinx`, `ab`). With the default parameter `a`, typing the natural `ax^2` therefore
  compiles as the single variable `ax`. Evaluation looks up `ax` in the parameter dictionary,
  gets NaN, and `GraphPlotter` skips the non-finite samples, so the graph is empty. The editor's
  invalid-expression warning does not fire because compilation succeeded, and the only message
  is "Add a function" / "Show a function". The Parameters section literally suggests
  "for example a in ax² + bx + c", which is exactly the input that fails; the welcome note works
  only because it happens to use `a x^2` with a space.
- **Suggested solution:** Validate free variables after compiling a graph function: any free
  variable other than `x` that is not a declared parameter (and is not a constant) should raise
  an inline "unknown variable `ax`" error suggesting `a * x^2`. Alternatively, when graphing,
  split multi-letter identifiers into single-letter variables, reserving known function names.
  Update the help text to use explicit multiplication and add tests for `ax^2` with parameter
  `a`, `a x^2`, and `sinx` (which should be rejected rather than silently blank).

#### B-24 — Wiki links to note titles containing a period cannot be opened
- **Category:** Bug
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Workspace.swift` → `openLink(in:at:)` (the wiki-link branch)
- **Description:** The condition is
  `if !media.contains(ext), !target.contains(".") || ext == "note"`. Because `,` means `&&` and
  `||` binds around the last two terms, a target is treated as a note only when it has no media
  extension AND (it contains no period OR its extension is `note`). Note titles commonly contain
  periods ("Release 1.2", "Meeting 10.30", "Q3.2026"). For `[[Release 1.2]]`, `pathExtension`
  is `2`, so `ext == "note"` is false and `target.contains(".")` is true; the branch falls
  through, the link is ignored, and the click does nothing. The link works from search/graph but
  not from the page.
- **Suggested solution:** Resolve the target against `notes`/`noteID(matching:)` first, using the
  exact title (and folder-qualified title if needed), before applying any extension heuristic.
  Then use parentheses for the media test: `!media.contains(ext) && (ext == "note" || !target.contains("."))`.
  Strip `#fragment` before matching. Add tests for `[[Release 1.2]]`, `[[Note v1.2#Part]]`, and
  a real `[[photo.jpeg]]` embed.

#### B-25 — Backups for disambiguated filenames are invisible to "Restore Latest Backup"
- **Category:** Bug
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/NotesRepository.swift` → `backupFile(at:)`, `backupFiles(for:)`;
  `Sources/Inkdown/Workspace.swift` → `requestLatestBackupRestore()`, `restoreLatestBackup()`
- **Description:** `backupFile(at:)` names each backup from the file's base name
  (`url.deletingPathExtension().lastPathComponent`). When two notes share a title, `save` writes
  a collision-suffixed filename, so backups are named after that suffix. The restore path
  instead calls `backupFiles(for: document.title)`, and `backupFiles(for:)` builds a prefix of
  `sanitized(title) + "-"`. A backup named after a suffixed file therefore does not match the
  unsuffixed title, and the UI reports "No backup is available for this note" even though a
  usable history exists. Rotation and throttling still work because they look up the on-disk
  base name. This is distinct from **B-02**: B-02 is two notes sharing one backup namespace;
  this is one note whose backups exist but are unreachable.
- **Suggested solution:** Key backups by document UUID (recommended) or add an API that accepts
  the current file URL/base name and use it from both restore entry points. If filenames must
  stay title-based, include the disambiguating suffix in `document.title` metadata or search
  both the title prefix and the current URL base. Add a test that saves two same-title notes,
  forces one to a suffixed file, creates a backup, and restores it.

#### B-26 — Choosing a source table replaces the whole chart configuration
- **Category:** Bug
- **Priority:** Medium
- **Location:** `Sources/Inkdown/UI/ChartEditorView.swift` (Source table `Picker` setter),
  `Sources/InkdownCore/ChartDataTools.swift` → `ChartTableBinding.chart(from:title:sourceTableID:)`
- **Description:** The picker's setter does `draft = ChartTableBinding.chart(...)`, replacing the
  whole draft. `ChartTableBinding.chart` creates a fresh `ChartData`, so the selected chart kind,
  trend line, error bars, annotations, secondary-series IDs, axis labels/ranges, logarithmic
  flags, and series colours are all discarded. Only the custom title is preserved. A user who
  configured a bar chart with error bars and then attaches a source table silently loses that
  configuration; pressing Apply commits the loss. This is separate from **B-17**, which is about
  options that remain in the model but do not apply to the current kind.
- **Suggested solution:** Copy only the data fields from the bound chart (`labels`, `series`
  values/expressions, `sourceTableID`, `liveSource`) into the existing draft, leaving style and
  overlays untouched, or prompt before replacing a non-empty draft. Normalise the merged draft
  afterwards so stale overlays are pruned predictably. Add a test for preserving `kind`,
  `trendLine`, and `errorBars` across a source-table change.

#### B-27 — Error-bar normalisation clamps negative bounds to zero
- **Status (30 Nov, verification pass):** Fixed: `normalize()` keeps finite negative bounds and
  orders each pair, and `lowerValue`/`upperValue` no longer clamp negatives to zero.
- **Category:** Bug
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/CanvasModels.swift` → `ChartData.normalize()` (error-bar
  block); `Sources/Inkdown/Rendering/ChartRenderer.swift` → `errorBarMarks`
- **Description:** `lower` and `upper` are the start/end coordinates of error bars (used as
  `yStart`/`yEnd` and `xStart`/`xEnd`), not magnitudes. `normalize()` maps both arrays with
  `max(0, $0)`, so any error bar spanning negative values is silently clipped to zero. A
  line/scatter chart of negative data (temperatures, log returns, elevations) loses the lower
  half of every bar, and horizontal bars crossing zero are distorted. Non-finite values still
  need sanitising; negative finite values do not.
- **Suggested solution:** Replace `max(0, $0)` with a finite check, then enforce
  `lower <= upper` by swapping or sorting the pair. Keep negative bounds. If an error bar is
  meant to be a magnitude, change the model to document that and derive bounds in the renderer.
  Add a test with values `-5...-1` and bars spanning `-3...3`.

#### B-28 — Tangent (even-multiplicity) roots are not found
- **Category:** Bug
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/GraphModels.swift` → `GraphPlotter.keyPoints(for:sampleCount:)`
  (roots loop), `bisect(_:from:to:iterations:)`
- **Description:** A root is recorded only when a sampled `y` is within `ySpan * 1e-9` of zero or
  when the sampled sign changes and bisection finds a crossing. An even-multiplicity root such
  as `(x - 0.37)^2` touches zero without changing sign; unless the sample grid happens to land
  exactly on 0.37 (unlikely for arbitrary constants and viewports), it is never recorded. The
  Graph Editor's "Roots & intersections" list therefore claims there are no roots for a
  parabola that touches the axis. The exact-hit tolerance is far too tight to compensate.
- **Suggested solution:** Also detect local minima of `|f(x)|` between samples when the value is
  below a visible tolerance (for example `ySpan * 1e-3`), optionally refine by minimising
  `f(x)^2`, and dedupe against sign-change roots. Do not mark inflection crossings as roots.
  Add tests for `x^2`, `(x - 0.37)^2`, and `(x - 1)^4` with a non-aligned viewport.

#### B-29 — Duplicate note titles collapse to one target in the note graph
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/InkdownCore/NoteGraph.swift` → `NoteGraph.build(from:folderFor:)`
- **Description:** `byTitle` is a `[String: UUID]` populated in document order, so the last note
  with a given normalised title wins. Notes with the same title in different folders (a normal
  case, since folders are the only disambiguator) both produce edges to that one ID; links that
  should point to the other duplicate are wrong or missing. The graph also silently ignores the
  ambiguity, so users cannot tell why a link resolved the way it did.
- **Suggested solution:** Resolve wiki targets by folder-qualified path first, then by a unique
  title; if a title is ambiguous, either draw an unresolved/ambiguous edge or link to all
  candidates with a distinct style. Keep a `[String: [UUID]]` index during the build. Add a test
  with `A/Notes` and `B/Notes` linking to `[[Notes]]`.

#### B-30 — The caret's blank line stays compacted to a 1 pt line
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/Inkdown/Support/BlankLineCompactor.swift` → `compact(_:)`
- **Description:** Blank separator lines are restyled to a 1 pt font and 1 pt line height. The
  loop skips the range containing the current selection but never restores attributes on that
  range. If the caret later moves onto a line that was compacted earlier (arrow keys, select-all,
  or a click near the hairline), that line remains 1 pt tall and retains the 1 pt font. The
  comment says it "becomes a normal paragraph as soon as the reader types on it", but no code
  resets the attributes, and the project never sets `typingAttributes`; newly typed text can
  therefore inherit the 1 pt style. The first pass listed this path as verified; that check
  confirmed the line is skipped, not that its metrics are restored.
- **Suggested solution:** Expand the selected blank line back to the body font and normal
  paragraph metrics when it becomes the caret line, and restore compaction when the caret leaves.
  Also set the text view's typing attributes to the body style when placing the caret on a
  separator. Track compacted ranges rather than relying on the current attributes. Add a test
  that compacts a document, moves the selection to a separator, and asserts the line height.

#### B-31 — The chart editor claims "Autosaved" but Cancel discards every change
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/Inkdown/UI/ChartEditorView.swift` → `footer`; `Sources/Inkdown/UI/GraphEditorView.swift` → `footer`
- **Description:** The chart sheet shows `Label("Autosaved with the note", …)` while all edits go
  into a `@State` draft that is committed only by Apply; Cancel dismisses without saving. The
  graph editor says "Stored with the note as functions, parameters, and a view window", and it
  too discards the draft on Cancel. There is no dirty indicator and no confirmation when closing
  a modified sheet, so the label actively misleads users into believing edits are safe.
- **Suggested solution:** Either autosave the draft (with an undo checkpoint) or relabel both
  footers to explain that changes apply on Apply, and prompt/confirm when closing a dirty draft.
  Track a baseline copy to compute dirty state. Add a UI test for closing after editing.

#### B-32 — Markdown import flattens nested frontmatter and drops block scalars
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/InkdownCore/MarkdownImport.swift` → `CanvasDocument.importedMarkdown(_:)`
  (the YAML loop); called from `Sources/Inkdown/Workspace.swift` → `importFile(at:)` for
  `.md`/`.markdown`/`.txt`
- **Description:** The importer used by File ▸ Import has a hand-written YAML reader that ignores
  indentation. A nested mapping such as `author:` followed by indented `name:` and `url:` lines
  is not kept under `author`; the nested keys are committed as top-level properties and the
  parent key is discarded. A block scalar (`description: >` or `|` followed by indented lines)
  stores the literal `>`/`|` as the value and drops the lines, so imported properties contain a
  placeholder instead of the text. Empty scalar values are also dropped entirely. Obsidian notes
  commonly use nested `cover`/`author` metadata and folded descriptions, so importing one
  produces misleading properties even though the body imports correctly. This is distinct from
  **B-13**, which covers the parser used for in-app frontmatter; both readers have separate YAML
  implementations.
- **Suggested solution:** Use a real YAML parser (for example Yams) or make the reader
  indentation-aware and support `|`/`>` block scalars, nested maps, and explicit empty values.
  Preserve unknown keys as strings rather than dropping them. Add import tests with an Obsidian
  note containing nested frontmatter, a folded description, and an inline tag list, and assert
  the resulting document properties and body.

#### B-33 — Locked charts and graphs can still be edited

- **Status (30 Nov, repair pass):** Fixed: locked charts and graphs reject edits, viewport changes, parameter moves, and grid/key-point toggles in both the UI and Workspace.
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/Inkdown/UI/ChartBox.swift` → `body`, `contextMenu`;
  `Sources/Inkdown/UI/GraphBox.swift` → `body`, `contextMenu`;
  `Sources/Inkdown/Workspace.swift` → `updateChart(id:chart:)`, `updateGraph(id:graph:)`,
  `setGraphViewport`, `setGraphParameter`, `moveGraphConstructionPoint`, `setGraphGrid`,
  `setGraphKeyPoints`; `Sources/Inkdown/UI/ContentView.swift` → `openChartEditor`,
  `openGraphEditor`
- **Description:** Every other item type honours `item.isLocked` when moving, resizing, deleting,
  or editing text, and `resizeChart`/`resizeGraph` check it too. Charts and graphs bypass it:
  their double-click and “Edit Chart…”/“Edit Graph…” actions open the editors without a lock
  check, `updateChart`/`updateGraph` apply the result without checking `isLocked`, and the graph
  card is created with `interactive: tool != .eraser` even when locked. A locked graph therefore
  still pans and zooms (persisting `viewport`), shows active parameter sliders, and accepts
  construction-point drags; the grid/key-point toggles are also enabled. The lock shown in the
  UI is not enforced for two of the six canvas object types.
- **Suggested solution:** Guard both editor entry points and the six graph mutators with
  `!document.items[index].isLocked`; pass `interactive: tool != .eraser && !item.isLocked` to
  `GraphPreviewCard`; disable the edit/toggle/reset menu items for locked items. If lock is
  meant to allow viewing, keep pan/zoom but do not persist viewport changes. Extend
  `lockedObjectsIgnoreResizeAndDrawingEdits` to cover chart/graph editors and graph parameters.

#### B-34 — Backlinks miss text-box links and collapse same-title notes

- **Status (30 Nov, repair pass):** Fixed: backlinks scan paragraphs and floating text boxes, and plain-title links resolve to every same-title candidate.
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/Inkdown/Workspace.swift` → `backlinks(for:)`;
  `Sources/Inkdown/UI/BacklinksView.swift`
- **Description:** The new backlinks list iterates `document.paragraphs` only. Wiki links written
  in floating text boxes are valid links and are included by the note graph
  (`NoteGraph.build` scans `textBoxItems`), but they never produce a backlink or a count. The
  target is then resolved with `noteID(matching:)`, which returns the first note whose title
  matches, so when two folders contain the same title only one of them receives the backlink;
  the other's panel stays empty. An alias can also resolve to a different duplicate than the
  author meant.
- **Suggested solution:** Scan `document.textBoxItems` as well as paragraphs, and resolve
  targets against all candidates (the folder-qualified index used by `NoteGraph`) instead of
  `notes.first(where:)`. If a target is ambiguous, list the link under each candidate or mark it
  unresolved. Add a test with a text-box wiki link and two same-title notes.

#### B-35 — Outline entries with duplicate heading text all jump to the first heading

- **Status (30 Nov, repair pass):** Fixed: outline entries carry paragraph ID plus source offset, so duplicate heading titles jump independently.
- **Category:** Bug
- **Priority:** Low
- **Location:** `Sources/Inkdown/UI/OutlineView.swift`; `Sources/Inkdown/Workspace.swift` →
  `focusHeading(_:)`, `focusFragment(_:in:)`
- **Description:** `OutlineView` stores only the heading title and calls
  `workspace.focusHeading(title)`. `focusFragment` scans paragraphs and selects the first
  `MarkdownSyntax.headings(in:)` entry whose title matches, so two headings called “Summary”
  (or “Notes”) both scroll to the first one; the outline cannot address the later occurrence.
  Headings are also only collected from prose paragraphs, so a heading in a text box is absent.
- **Suggested solution:** Carry a stable source location (`item.id` plus `sourceOffset`, or a
  heading index) from the outline into the focus method and use that instead of title matching.
  If text-box headings are supported elsewhere, include them; otherwise document the prose-only
  scope.

#### P-12 — The layout cache uses obstacle rectangles in its key and flushes wholesale

- **Status (30 Nov, repair pass):** Fixed: the layout cache is LRU, quantises obstacles to a 4 pt grid, and evicts only the oldest entry.
- **Category:** Performance
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Rendering/MarkdownRenderer.swift` → `MarkdownLayoutCache.Key`,
  `layout(markdown:width:fontSize:noteFolder:obstacles:)`; `Sources/Inkdown/Workspace.swift` →
  `wrapObstacles(for:in:)`
- **Description:** The cache key includes the full `[CGRect]` obstacle list, compared with exact
  floating-point equality. Dragging or resizing a floating object changes those rectangles every
  frame, so each frame produces a new key and a full paragraph re-layout; typing near a float can
  do the same as text reflows. When the cache exceeds 240 entries, `cache.removeAll(keepingCapacity:)`
  discards every note and every block, not just the oldest. The result is repeated full-document
  layout during gestures, the opposite of the cache's purpose.
- **Suggested solution:** Use an LRU bounded by memory or a generation counter, quantise obstacle
  rectangles to whole points and include an obstacle identity/version instead of raw arrays, and
  keep separate cache namespaces per document. Invalidate only the paragraphs whose obstacles
  changed. Add a performance test that simulates a drag and asserts the number of cache misses
  stays bounded.

#### P-13 — The folder watcher reloads the entire library for Inkdown's own autosaves
- **Status (30 Nov, verification pass):** Fixed: the stream uses `kFSEventStreamCreateFlagIgnoreSelf`
  and coalesces events behind a 0.65 s debounce, so autosaves and backup copies no longer trigger
  a full-library reload.
- **Category:** Performance
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/NotesFolderWatcher.swift` → `start()` (flags and callback);
  `Sources/Inkdown/Workspace.swift` → `startWatchingFolder()`, `reconcileWithDisk()`
- **Description:** The stream is created with `UseCFTypes | FileEvents | NoDefer`; it does not
  pass `kFSEventStreamCreateFlagIgnoreSelf`, and the callback discards the changed paths and
  schedules one debounced `reconcileWithDisk()`. FSEvents delivers same-process events by
  default (IgnoreSelf is opt-in), so each autosave (and each backup copy) triggers a full
  `repository.loadAll()` of every note, followed by document equality checks and `rebuildNotes()`
  on the main actor. The watcher test's comment that the watcher "deliberately ignores events
  caused by Inkdown's own saves" is not implemented; the test only writes from another process.
  APFS latency coalesces some events, but a large vault or a frequent-save session still
  repeatedly reloads the library. This is the trigger for the cost described in **P-03/P-04**.
- **Suggested solution:** Add `kFSEventStreamCreateFlagIgnoreSelf` (or filter own event paths) and
  ignore `.backups`, `.trash`, `.templates`, and temporary files. Reconcile only when the
  changed path's modification date/size differs from the cached note, or coalesce events into a
  single background scan with a longer debounce. Extend the watcher test to prove an in-process
  write does not fire the callback.

#### P-14 — Typeset math caches are discarded wholesale at the limit

- **Status (30 Nov, repair pass):** Fixed: both math caches use LRU eviction instead of flushing every entry.
- **Category:** Performance
- **Priority:** Low
- **Location:** `Sources/Inkdown/Rendering/MathRenderer.swift` → `render(latex:fontSize:display:)`
- **Description:** `MathRenderer` keeps at most 320 rendered equations, and when one more is added
  it calls `cache.removeAll(keepingCapacity: true)`. A long note with many distinct equations, or
  a user changing font size/zoom, crosses the limit and forces every visible equation to be
  re-typeset by SwiftMath on the next layout. The same eviction pattern exists in
  `MathExpressionCache` (512 entries), so a large document can repeatedly flush both.
- **Suggested solution:** Replace the full flush with an LRU (or `NSCache` with cost) and evict
  only the oldest entries. Keep the size/display/appearance key stable across scrolls, and
  consider a two-generation cache so a flush does not drop the current viewport's equations.
  Add a test that inserts `limit + 1` distinct equations and asserts the first entry remains.

#### P-15 — Images are stored and decoded at full resolution with no downsampling or cache

- **Status (30 Nov, repair pass):** Fixed: pasted images are downsampled to 2560 px, and decoded images go through a shared ImageIO cache.
- **Status:** Closed — pasted images are downsampled to 2560 px and `ImageCache` uses
  `CGImageSource` thumbnails; the paste/import paths now share it.
- **Category:** Performance
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/NotesRepository.swift` → `storeImage(_:fileExtension:date:)`;
  `Sources/Inkdown/Workspace.swift` → `importPastedImage(from:)`, `pngData(from:)`;
  `Sources/Inkdown/UI/ImageBox.swift` → `loadImage()`;
  `Sources/Inkdown/Rendering/MarkdownRenderer.swift` → the image-loading sites
- **Description:** Pasted images are re-encoded to PNG at their original pixel size, and
  `storeImage` writes whatever bytes it receives with no dimension limit. Both `ImageBox` and
  the preview/editor paths call `NSImage(contentsOf:)`; `ImageBox` does it on the main thread in
  `onAppear`/`onChange`, keeps a private `NSImage` per card, and draws it scaled down. A 12 MP
  screenshot is roughly 48 MB once decoded, so a page with several large images (or the same
  image referenced twice) pays that cost repeatedly and the notes folder grows quickly. There
  is no `CGImageSource` thumbnail path or shared decoded-image cache. This is separate from
  **P-07** (per-item invisible views) and **P-12** (layout cache): the cost is image storage and
  decoding, not SwiftUI view count or text layout.
- **Suggested solution:** Downsample on import with ImageIO
  (`CGImageSourceCreateThumbnailAtIndex`, ~2560 px long edge) and keep originals only behind an
  explicit option. Cache decoded images by file name + target size in one shared `NSCache`,
  decode off the main thread, and reuse the thumbnail in previews and the editor. Add a test
  that imports a large image and asserts the stored pixel dimensions, plus a cache-reuse check.

#### A-08 — `Workspace` publishes the whole document on every keystroke
- **Status (1 Dec, repair pass):** Still open. A bounded `UndoHistory` and the new background
  save pipeline reduce some of the cost, but `activeDocument` and ~30 other properties remain
  on one `ObservableObject`, so every observer is still invalidated per keystroke. Closing this
  needs either the Observation framework or separate library/editor/canvas stores, and cannot
  be verified without a UI session (`A-01` is the prerequisite).
- **Category:** Architecture
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Workspace.swift` → `@Published var activeDocument` and the other
  ~30 published properties; `Sources/Inkdown/UI/SidebarView.swift`, `CanvasView.swift`,
  `Rendering/DrawingLayer.swift`, `NoteGraphView.swift`
- **Description:** `Workspace` is a single `ObservableObject`; `activeDocument` is replaced (not
  mutated in place) by most edit commands and its `didSet` runs `documentChanged()`. Every view
  that observes `Workspace` is invalidated whenever any published property changes, so typing one
  character re-evaluates the sidebar (including its filtered list), the canvas, the ink layer,
  and any open graph view, even when their inputs did not change. **A-01** covers the class size;
  this entry covers the observation granularity, which is why the god object also has a broad
  invalidation cost.
- **Suggested solution:** Split observation into focused stores: a note-library store
  (cache/urls/summaries/tabs), an editor store (active document and selection), and a canvas/ink
  store. Publish summaries separately from the active document, or adopt the Observation
  framework and let each view track only the properties it reads. Avoid assigning a fresh
  `CanvasDocument` for pure UI state (tool, scroll, zoom, filters). Profile with the SwiftUI
  instrument to confirm which bodies re-run per keystroke before restructuring.

#### A-09 — Several core math features have no production call sites
- **Status (30 Nov, repair pass):** Fixed: Math Tools exposes symbolic calculus, linear systems, numerical roots, units, and equation references.
- **Category:** Architecture
- **Priority:** Low
- **Location:** `Sources/InkdownCore/SymbolicMath.swift` (`SymbolicMath`,
  `LinearSystemSolver`, `NumericalSolver`, `UnitValue`, `UnitCatalog`),
  `Sources/InkdownCore/MathReferences.swift` (`MathReferenceIndex`)
- **Description:** Searching the executable target finds no references to the symbolic
  differentiator/integrator/rearranger, the linear/numerical solvers, unit conversion, or the
  equation-reference index; they are exercised only by the test target. This makes correctness
  bugs such as **B-19–B-22** invisible to users today, but it also means dead public API must be
  maintained and can drift from the UI's actual behavior. It also hides the fact that equation
  references are collected but never rendered (the math renderer only receives raw LaTeX), so
  the feature advertised by `MathReferenceIndex` does not exist in the app. The Markdown
  importer is **not** part of this group: `Workspace.importFile` calls
  `CanvasDocument.importedMarkdown` for `.md`/`.markdown`/`.txt`, and its behavior is filed as
  **B-32**.
- **Suggested solution:** Decide for each subsystem whether to wire it into the UI/export (for
  example a math tools panel for symbolic calculus, solvers, and units, and `\ref` resolution
  before typesetting) or remove it and its tests. If it stays, add at least one integration test
  that drives it through the same path the UI would use. Document the intended surface in the
  README so future work does not assume it is live.

#### U-12 — Tool shortcut customization accepts duplicate and reserved keys

- **Status (30 Nov, verification pass):** Fixed: duplicate assignments swap, cleared keys stay
  disabled, and reserved control keys are rejected with an inline message.
- **Category:** UX
- **Priority:** Low
- **Location:** `Sources/Inkdown/UI/SettingsView.swift` → "Tool shortcut keys";
  `Sources/Inkdown/CanvasTool.swift` → `setShortcutKey(_:)`, `shortcutKey`;
  `Sources/Inkdown/UI/CanvasView.swift` → keyboard monitor
- **Description:** Each tool's shortcut is a single character stored in UserDefaults. The field
  accepts any character and never checks for duplicates, so assigning `p` to both Pen and
  Highlighter makes only the first case reachable (`allCases.first(where:)` wins). There is no
  warning for keys already used by menus or for keys that cannot be typed in the current layout,
  and clearing a key silently falls back to the default on next read. Users can therefore break
  their own shortcuts with no feedback.
- **Suggested solution:** Validate on commit against the other tools and reserved menu/editor
  shortcuts; show an inline conflict message and refuse the assignment (or swap the two tools).
  Treat an explicitly cleared key as "disabled" rather than falling back to the default, and add
  a "Restore defaults" action separate from "Reset shortcuts". Test duplicate detection without
  mounting the app.

#### U-13 — Chart CSV import fails silently and replaces data without confirmation

- **Status (30 Nov, verification pass):** Fixed: decoding tries UTF-8 (BOM-stripped), UTF-16,
  then Latin-1; failures name the expected shape and replacement still asks for confirmation.
- **Category:** UX
- **Priority:** Low
- **Location:** `Sources/Inkdown/UI/ChartEditorView.swift` → `.fileImporter` handler
- **Description:** The import path is `guard case .success(let url) = result,
  let text = try? String(contentsOf: url, encoding: .utf8),
  let imported = ChartCSV.parseChart(text, title: draft.title) else { return }`. A UTF-16/Latin-1
  file, a byte-order mark, a file with only one column, or any parse failure does nothing at all —
  no alert, no progress, no hint. A successful import also overwrites the current labels/series
  immediately, so the user must remember to press Cancel to keep the old data; Apply commits the
  replacement. This is a common path for the advertised CSV support.
- **Suggested solution:** Surface a specific error alert for unreadable/unsupported files and
  report the expected shape (header row plus at least one data column). Try UTF-8 with BOM
  stripping, then UTF-16/ISO Latin-1 as fallbacks. If the current draft has labels/series, ask
  for confirmation before replacing them, and show the imported row/column count. Add parser
  tests for BOM and CRLF CSV.

#### U-14 — Chart and graph placement can overflow the page's right edge

- **Status (30 Nov, repair pass):** Fixed earlier: chart/graph insertion clamps to the page's right edge.
- **Category:** UX
- **Priority:** Low
- **Location:** `Sources/Inkdown/Workspace.swift` → `addChart(at:data:size:)`,
  `addGraph(at:data:size:)`
- **Description:** Both methods clamp only the lower bounds: `x = max(16, point.x)`,
  `y = max(PageMetrics.contentTop, point.y)`, with a default width of 540/330. A click near the
  right edge of the 794 pt page can therefore place a 540 pt chart at x = 700, extending well
  past the page and becoming hard to select or drag back. Image insertion already clamps with
  `min(point.x, layoutWidth - width - 16)`, but charts and graphs do not. The result is a
  partially off-canvas object with no snap-back affordance.
- **Suggested solution:** Apply the same right-edge clamp used by image insertion
  (`x = max(16, min(point.x, layoutWidth - itemWidth - 16))`) for charts and graphs, and clamp
  the height/position when the canvas is narrower than the requested size. Consider a
  "bring into view" action on the selection overlay. Add a workspace test that inserts at the
  right edge and asserts `maxX <= layoutWidth - 16`.

#### F-07 — HTML export references images but never copies or embeds them

- **Status (30 Nov, repair pass):** Fixed: HTML export copies referenced images into `<name>_files/images` and rewrites their sources.
- **Category:** Feature
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Support/DocumentActions.swift` → `exportHTML(_:notesFolder:)`;
  `Sources/InkdownCore/DocumentExport.swift` → `figuresHTML(_:)`, `embedHTML(_:)`
- **Description:** The exported HTML contains `<img src="images/…">` for image items and
  `![[…]]` embeds, but `exportHTML` writes only the single `.html` file. Moving or sharing that
  file leaves every image broken; opening it from another directory resolves `images/` relative
  to the HTML, not the notes folder. PDF export has the additional problem described in
  **U-06**. This makes the advertised HTML export unusable as a portable artifact for any note
  with images.
- **Suggested solution:** Offer a self-contained export: copy referenced files into a
  `<document-name>_files/` directory next to the HTML (or embed them as data URLs for small
  images) and rewrite `src` accordingly; include canvas image items and wiki embeds. Alternatively
  warn that the HTML must stay next to the notes folder. Add a round-trip test that exports a
  note with an image and verifies the referenced file exists in the output bundle.

#### T-04 — The newly found math, backup, chart, and graph edge cases have no tests
- **Status (30 Nov, repair pass):** Fixed: `CoverageEdgeCaseTests` covers formatter associativity, duplicate wiki titles, blank-line carets, and nested frontmatter; earlier tests cover comments, PDF pagination, trash retention, locked graphs, restores, the export sanitiser, nonlinear integration, derivatives, error bars, roots, units, and CSV encodings.
- **Category:** Testing
- **Priority:** Medium
- **Location:** `Tests/InkdownCoreTests/`
- **Description:** The suite has 197 passing tests. Recent tests cover nonlinear integration
  rejection, unsupported derivatives/ternaries, unit conversion in both directions, negative
  error bars, tangent roots, same-title backup restore, the export sanitiser, and CSV encodings.
  The remaining uncovered edge cases include formatter parenthesisation, note titles with periods
  in wiki links, duplicate note titles in `NoteGraph`, caret-line metrics in `BlankLineCompactor`,
  and nested/block-scalar Markdown import frontmatter.
- **Suggested solution:** Add focused tests alongside the existing suites: assert throws for
  unsupported integration/derivative inputs, evaluate formatted results against the AST at sample
  points, cover `converted(to:)` in both directions, create two same-title notes with a forced
  suffix and assert restore finds the right backup, render error bars with negative bounds, scan
  `(x - 0.37)^2` for a root, build a graph with duplicate titles, and exercise chart rebinding.
  Keep them headless and fast; they do not need a window.
- **Status:** fixes for B-19–B-28 and B-32 landed during the audit. The suite now passes 197
  tests; the uncovered cases above remain the follow-up list.

---

### Security & optimisation pass (30 November 2026)

These entries were added after the repair pass and verified against the source at 13:20 on
30 Nov 2026. None of them is covered by S-01–S-04 or P-01–P-15.

#### S-05 — Markdown links can launch local applications and arbitrary URL handlers

- **Status (30 Nov, repair pass):** Fixed: a shared URLPolicy gates every link path; only web/mail links and non-executable assets inside the notes folder can open.
- **Category:** Security
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Workspace.swift` → `openLink(in:at:)`;
  `Sources/Inkdown/Rendering/MarkdownRenderer.swift` → `parseLinkOrImage(_:from:image:)` and the
  `.link` attribute assignments; `Sources/Inkdown/Rendering/MarkdownRichBlocks.swift` →
  `MarkdownEmbedView.fileCard`
- **Description:** `openLink` accepts `file` as a destination scheme and calls
  `NSWorkspace.shared.open(url)` without checking that the path is inside the notes folder or
  that the target is a document rather than an executable. A note can therefore contain
  `[Open](file:///Applications/Calculator.app)` or a `file:///…/payload.command` link, and one
  click launches it with the user's privileges. The attributed renderer also assigns
  `URL(string: destination)` for every Markdown link, so SwiftUI's default `openURL` can hand
  `file:` and any custom scheme (`ssh:`, `smb:`, `x-apple.systempreferences:`) to
  LaunchServices; embed cards likewise offer an "Open" button for any resolved asset,
  including scripts. Imported or shared notes turn this into a social-engineering path to
  local code execution, not just navigation.
- **Suggested solution:** Use one `URLPolicy` for every click path. Allow `http`/`https`/
  `mailto` and the app's own `inkdown-note`/footnote schemes; for `file:` accept only regular
  files inside the notes folder, reveal them in Finder or open non-executable PDF/media through
  Quick Look, and require confirmation before launching an application or script. Reject
  unknown schemes with a notice. Install `.environment(\.openURL, OpenURLAction { … })` at the
  root so attributed `Text` links follow the same policy, and gate the embed "Open" button on
  `UTType` conformance instead of any asset URL.

#### S-06 — Raw HTML and remote images can load framed or remote content without consent

- **Status (30 Nov, repair pass):** Fixed: HTML/preview documents default to `script-src none` with no frames/connections, Mermaid has its own policy, and remote Markdown images are opt-in.
- **Category:** Security
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Rendering/MarkdownRichBlocks.swift` →
  `htmlDocument(body:dark:baseURL:)`, `previewDocument(source:dark:)`,
  `mermaidDocument(source:dark:)`, `Coordinator`; `Sources/Inkdown/Rendering/MarkdownRenderer.swift`
  → `resolveImage`, the `AsyncImage` sites in `imageContent`
- **Description:** The HTML block and preview documents use `script-src 'none'; object-src
  'none'; base-uri 'none'; form-action 'none'` (the snippet path from S-01 still has no CSP at
  all). No `default-src`, `frame-src`, `img-src`, `media-src`, or `connect-src` is set, so a raw
  HTML block can embed a remote `<iframe>` whose own JavaScript runs inside the WebKit view,
  load remote images/media (revealing the user's IP and confirming that the note was opened),
  or probe localhost services through frame and image URLs. S-01 covers script execution in the
  preview snippet and top-level navigation; this entry covers framed and subresource loading in
  the `.html` block path, which is not inert even though its own scripts are blocked. Separately,
  Markdown `![](https://…)` images are fetched automatically by `AsyncImage` whenever a note is
  displayed, with no opt-in.
- **Suggested solution:** Start from `default-src 'none'`, then allow only what rendering needs
  (`img-src file: data:`, `media-src file:`, `style-src 'unsafe-inline'`, `font-src data:`,
  `frame-src 'none'`, `connect-src 'none'`), and keep Mermaid's isolated document on its own
  explicit policy. Cancel non-local navigation in the delegate. Add a "Load remote images"
  preference (default off) with a per-image placeholder, and apply it to raw HTML frames and
  embeds so opening a shared note cannot beacon silently.

#### S-07 — Release builds are ad-hoc signed, unnotarized, and unsandboxed

- **Status (1 Dec, verification pass):** Blocked on credentials. The packaging path is complete:
  `DEVELOPER_ID_APPLICATION` enables hardened-runtime signing, `NOTARY_PROFILE` enables
  notarisation and stapling in `package-dmg.sh`, and `ENABLE_APP_SANDBOX=1` produces a sandboxed
  bundle. No Developer ID certificate or notary profile exists on this host, so a signed release
  cannot be produced or verified here; local builds remain ad-hoc signed.
- **Status (30 Nov, architecture/feature pass):** Partially fixed: `scripts/package.sh` now
  relocates SwiftPM resource bundles into `Contents/Resources` (patching the generated
  accessors), so codesign can seal the app; `ENABLE_APP_SANDBOX=1` produces an ad-hoc signed
  sandboxed bundle whose signature verifies off the file-provider-managed build path. The
  preferred notes folder is remembered with a security-scoped bookmark, the first sandboxed
  launch shows an open panel, and existing libraries can be copied into an empty folder. A
  Developer ID/notarized release still requires credentials, so ad-hoc builds remain unnotarized.
- **Category:** Security
- **Priority:** Medium
- **Location:** `scripts/package.sh` (assembly and signing), `scripts/package-dmg.sh`,
  `Inkdown.entitlements`, `Inkdown-Sandbox.entitlements`, `README.md` ("Build the DMG",
  "Install from a release")
- **Description (at the time of the finding):** `codesign -dv build/Inkdown.app` reports `adhoc, linker-signed`,
  `TeamIdentifier=not set`, and no sealed resources; the packaging script applies neither a
  Developer ID signature nor the hardened runtime, and does not notarize or staple. There is
  also no App Sandbox entitlement, so the app had the user's full Documents/home access. The
  README used to tell users to right-click → Open when Gatekeeper warned, which trained them to
  bypass the only integrity check. The README calls this a known limit, but the repository also ships
  DMG and GitHub-release instructions, so a tampered download is indistinguishable from a
  genuine one and any content-execution bug (S-01, S-04, S-06) has a much larger blast radius.
- **Suggested solution:** Sign with a Developer ID Application identity and `--options
  runtime`, add the hardened-runtime entitlements, submit with `notarytool`, then `stapler
  staple` the app and DMG; publish SHA-256 checksums and verify them in CI. For containment,
  adopt App Sandbox with a user-selected read/write folder and a security-scoped bookmark
  (with a one-time migration for the default `~/Documents/Inkdown`). If distribution remains
  unsigned, state that as an explicit trust decision instead of recommending a Gatekeeper
  bypass.

#### S-08 — Permanent deletion leaves backup copies (and their images) on disk

- **Status (30 Nov, repair pass):** Fixed: permanent deletion and Empty Trash remove that note's recovery copies and rerun image cleanup.
- **Category:** Security
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/NotesRepository.swift` → `deletePermanently(at:)`,
  `emptyTrash()`, `backupFile(at:)`, `backupsURL`; `Sources/Inkdown/Workspace.swift` →
  `permanentlyDeleteTrashedNote(id:)`, `emptyTrash()`, `cleanupUnreferencedImages()`
- **Description:** The Trash sheet can restore, permanently delete individual notes, and empty
  the trash, but both permanent paths remove only files in `.trash/`. Up to five
  `.backups/<base>-<timestamp>.inkdown` copies remain indefinitely, and
  `cleanupUnreferencedImages` deliberately counts backups as durable image references, so a
  deleted note's images are retained too. Unless the same base name is later saved five more
  times, a sensitive note that the user deleted and emptied from the trash still exists on disk
  with no UI to purge it. This is a retention/privacy gap, distinct from B-02/A-05 (wrong backup
  selected; backup failures swallowed).
- **Suggested solution:** Store the document UUID in backup names (as B-02 recommends) and,
  when a note is permanently deleted or the trash is emptied, delete backups carrying that UUID
  and rerun image cleanup. Add a "Delete backups for this note" action and a retention setting
  (for example 7/30 days/forever) in Settings, and disclose that backups survive deletion until
  they age out.

#### S-09 — Export link sanitiser is bypassable with HTML-entity or control-character obfuscation
- **Status (30 Nov, verification pass):** Fixed: the shared `MarkdownHTMLSanitizer.safeURL`
  decodes numeric and named entities, rejects controls, normalises whitespace before the scheme
  check, and attribute escaping now escapes `&` unconditionally. The four bypass payloads are
  covered by `SecurityPolicyTests`.
- **Category:** Security
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/MarkdownInlineHTML.swift` → `safeLinkDestination(_:)`,
  `escape(_:)`, `escapeAttribute(_:)`; reached from `appendLink(_:)` and
  `DocumentExport.inline(_:)`
- **Description:** `safeLinkDestination` returns `trimmed` unchanged when
  `URL(string:)?.scheme` is nil, which is the normal result for a destination that hides its
  colon behind an HTML entity or an embedded control character. `escape` deliberately preserves
  entity-like sequences, so `[x](javascript&#58;alert(1))`,
  `[x](javascript&colon;alert(1))`, `[x](&#x6a;avascript:alert(1))`, and
  `[x](java\tscript:alert(1))` all produce an `href` that a browser decodes or normalises to
  `javascript:`. Verified with Foundation: all four strings return a nil scheme, while a literal
  `javascript:` returns `"javascript"`. The new `SecurityPolicyTests` cover only the literal
  scheme and `onclick`, so the control looks fixed while the bypass remains.
- **Suggested solution:** Normalise before deciding: strip ASCII controls and whitespace,
  HTML-entity-decode (or reject any `&…;` sequence in a destination), then reject any colon that
  appears before the first `/`, `?`, or `#` unless the scheme is exactly `http`, `https`, or
  `mailto`. In attributes, escape `&` unconditionally instead of preserving entities. Add the
  four payloads above to `SecurityPolicyTests`.

#### P-16 — Every autosave scans, stats, regex-filters, and sorts the whole backups folder

- **Status (30 Nov, repair pass):** Fixed: backup cadence is kept in memory, seeded from disk once per base name, so ordinary autosaves no longer scan `.backups/`.
- **Category:** Performance
- **Priority:** Low
- **Location:** `Sources/InkdownCore/NotesRepository.swift` → `backupFile(at:)`,
  `backupFiles(for:currentURL:)`; called from `save(_:at:folder:renameFile:)`;
  `Sources/Inkdown/Workspace.swift` → `scheduleSave()`, `saveNow()`
- **Description:** `save` calls `backupFile` whenever the target file already exists, and
  `backupFile` first calls `backupFiles(for:)`. That helper enumerates the flat `.backups/`
  directory, reads a modification date for every file, regex-checks every candidate name, and
  sorts all matches, just to decide whether the newest backup is younger than five minutes —
  the usual case, where it returns without writing. With five backups per note and a few
  hundred notes, each 550 ms autosave performs a full directory scan plus stat and sort on the
  main actor; when a backup is due, `backupFiles` runs again to prune. The cost grows with
  notes × 5 and competes with typing even though nothing is backed up most of the time.
- **Suggested solution:** Keep an in-memory last-backup timestamp keyed by document UUID
  (seeded from the repository on load) and only touch the directory when a backup is due. Prune
  by deleting the oldest matching filenames without re-listing and sorting, and move the copy
  and prune work to a background actor (P-03). A per-note backup subdirectory would also bound
  each scan to five files.

---

### Build & packaging

#### B-36 — `scripts/package.sh` cannot sign the bundle in File Provider–managed folders
- **Status (1 Dec, build pass):** Fixed: signing now retries on a copy in an unmanaged scratch
  directory, moves the sealed bundle back, and fails the build if
  `codesign --verify --deep --strict` rejects the result. Verified by a full
  `bash scripts/package.sh` run producing `build/Inkdown.app` (ad-hoc signed, sealed resources).
- **Category:** Bug
- **Priority:** Medium
- **Location:** `scripts/package.sh` (signing step)
- **Description:** When the project lives in a folder managed by a File Provider (Desktop or
  Documents with iCloud Drive's "Desktop & Documents Folders" enabled), the provider re-attaches
  `com.apple.FinderInfo` to bundle directories immediately after `xattr -cr`, so `codesign`
  always exits with "resource fork, Finder information, or similar detritus not allowed". The
  script suppressed that output and reported only "Ad-hoc signing failed", leaving a compiled
  but unsigned `build/Inkdown.app`. A stale `.build` copied from another checkout also fails
  with "PCH was compiled with module cache path …", which `rm -rf .build` clears.
- **Suggested solution:** (implemented) Keep the in-place attempt, then stage, strip attributes,
  and sign outside the provider domain before moving the app back.

---

### Display accessibility pass (1 December 2026)

#### F-13 — No dyslexia or colour-vision display modes
- **Status (1 Dec):** Implemented. Settings ▸ Accessibility and the Accessibility menu expose
  `ReadingAid` (Standard, Dyslexia comfort, Dyslexia spacious) and `ColorVisionMode` (Standard,
  Protanopia, Deuteranopia, Tritanopia, Monochrome). Reading aids rescale prose inside
  `MarkdownLayoutCache` (the cache key includes the aid), widen tracking and line spacing in
  `MarkdownRenderer`, use SF Pro Rounded, narrow and centre the canvas column, and tint the page;
  changing the aid reflows every cached note. Colour modes map the accent, page links, chart and
  graph series, note-graph groups, text-box accent, and pen swatches through CIE-Lab palette
  mapping (`ColorVisionMode.mapped`), with authored palettes mapped by series position and other
  colours by perceptual distance. Authored ink strokes, images, and saved note colours are never
  rewritten. `DisplayModesTests` covers the metrics, palettes, neutral pass-through, and mapping;
  `AccessibilitySupportTests` now names the new swatches for VoiceOver. This machine has only
  Command Line Tools, which do not ship XCTest; the two old XCTest files were ported to Swift
  Testing, and the whole 245-test suite now passes through `bash scripts/test.sh`.
- **Category:** Feature
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/DisplayModes.swift`,
  `Sources/Inkdown/Support/ReadingTypography.swift`, `Theme.swift`, `Workspace.swift`
  (`setReadingAid`/`setColorVision`), `MarkdownRenderer.swift`, `MarkdownLayout.swift`,
  `CanvasView.swift`, `SettingsView.swift`, `InkdownApp.swift`
- **Known limit:** reading aids apply to note prose (headings, lists, quotes, tables, callouts)
  and floating text boxes; exported HTML/PDF keep their authored typography.

---

### Image markup pass (3 December 2026)

#### F-14 — Images could be moved and resized but not annotated
- **Status (3 Dec 2026):** Implemented. Right-click a floating image and choose
  Markup… (the VoiceOver Edit action does the same) to open a Markup-style sheet.
  It offers pen, translucent highlighter, eraser, line, arrow, rectangle,
  ellipse, and text tools; the macOS ink palette; a 1–14 pt stroke slider;
  undo/redo; quarter-turn rotation; and drag-to-crop. The sheet and the saved
  PNG share `ImageMarkupRenderer`, so the file matches what the reader sees.
  Saving stores a new PNG in `images/`, points the image object at it while
  keeping its alt text and width, and checkpoints the note so the replacement is
  undoable. Crop and rotation flatten existing markup first, which is why the
  sheet keeps its own snapshot stack.
- **Category:** Feature
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Support/ImageMarkup.swift`,
  `Sources/Inkdown/UI/ImageMarkupView.swift`, `ImageBox.swift`, `CanvasView.swift`,
  `ContentView.swift`, `Workspace.swift` (`updateImage(id:fileName:)`)
- **Known limit:** Markup works on floating image objects in a note, not on images
  embedded in imported Markdown prose or on remote images. The saved file is
  always a PNG; the original file stays in `images/` until Clean Up Images.
- **Tests:** `ImageMarkupTests` covers PNG export dimensions, rotation and crop
  undo, eraser hit testing, and replacing an image without losing alt text.

#### F-15 — Image Markup stopped at a single annotation layer
- **Status (3 Dec 2026):** Implemented. Markup now has a layer stack with
  add/duplicate/delete/reorder, rename, visibility, locking, opacity, and eight
  blend modes. Drawing, erasing, text, and shapes apply only to the selected
  layer. A separate inspector adds non-destructive exposure, contrast,
  saturation, vibrance, warmth, tint, sepia, sharpness, blur, and vignette
  adjustments with six presets, Reset, Apply to Image, and undo. The tool bar
  also gained horizontal and vertical flips, and the brush panel gained 1–40 px
  sizes, opacity, custom colours, and a filled-shape toggle. The canvas now
  zooms from Fit to 40× with pinch, ⌘-scroll, toolbar controls, and ⌘+/⌘−, pans
  with two-finger scrolling or Space-drag, smooths freehand strokes, and shows
  a live scale badge while zoomed. A Select tool moves, nudges, duplicates, and
  deletes objects; eight transform handles (four on text) resize them with Shift
  for proportional scaling; palette colours recolour the selected object;
  double-click re-edits text in place; and crop offers Free, Original, 1:1, 4:3,
  and 16:9 ratios.
- **Category:** Feature
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Support/ImageMarkup.swift`,
  `Sources/Inkdown/UI/ImageMarkupView.swift`,
  `Sources/Inkdown/UI/ImageMarkupInspector.swift`,
  `Tests/InkdownCoreTests/ImageMarkupTests.swift`
- **Known limit:** Layers and adjustment settings live for the editing session;
  Done flattens them into the same portable PNG contract as F-14, so reopening
  the saved image starts with one layer. There is object selection but no
  marquee/region selection, rotation handles, layer masks, clone/healing
  brushes, or per-layer raster pixels yet.
- **Tests:** `ImageMarkupTests` now also covers layer add/duplicate/reorder/
  delete, blend and opacity compositing, locked-layer rejection, per-layer
  erasing, adjustment apply/undo, horizontal flipping, zoom clamping, object
  selection/move/delete/duplicate, handle resizing with ratio locking, selected
  text scaling and recolouring, locked-layer rejection, in-place text
  replacement, crop-ratio geometry, smoothed multi-point strokes, and a
  non-blank flattened PNG.

---

### Third-pass audit (1 December 2026, 21:50 AWST)

Independent pass over the macOS tree after the 21:27–21:48 edits (canvas zoom geometry,
`SessionStore` extraction, sidebar/document actions, and the test reshuffle). The tree is still
being edited concurrently; every entry below was re-read against the current tree
(`Workspace.swift` was 5,315 lines at 21:45 and 5,319 lines after the 21:48 edit) plus the chart,
app, canvas, sidebar, and repository files. No UI session was launched, so interaction findings
come from code paths rather than clicking the app.

**Verification for this pass:** `swift build` exited 0 at 21:49. Plain `swift test` also exits 0
but its log stops mid-suite on this Command Line Tools–only host (the known Swift Testing runner
truncation documented under *Audit limitations*), so this pass makes no full-suite claim.
`swift test list` also reports **245** test names, matching the header baseline. Line numbers will
drift; the cited functions are the stable references.

| Category    | Critical | High | Medium | Low | Total |
| ----------- | -------: | ---: | -----: | --: | ----: |
| Bug         |        0 |    0 |      0 |   0 |     0 |
| UX          |        0 |    0 |      0 |   0 |     0 |
| Performance |        0 |    0 |      0 |   0 |     0 |
| Testing     |        0 |    0 |      0 |   1 |     1 |
| **Total**   |    **0** | **0** |  **0** | **1** | **1** |

The fourth repair pass closed the nine bug/UX items above; this table now counts only **T-05**,
the remaining third-pass item that the top-level summary also includes.

#### B-37 — Image cleanup still deletes visible images referenced through definitions or unquoted HTML
- **Category:** Bug
- **Priority:** High
- **Status (2 Dec 2026):** Fixed. Cleanup expands reference definitions, accepts quoted and
  unquoted `src` values, and decodes HTML entities before matching image files; covered by
  `imageCleanupKeepsReferenceStyleUnquotedAndEntityImages`.
- **Location:** `Sources/Inkdown/Workspace.swift` → `cleanupUnreferencedImages()` (`htmlRegex`,
  inline-image `linkRegex`); `Sources/InkdownCore/MarkdownCompatibility.swift` →
  `expandingReferenceLinks(in:definitions:)`; `Sources/InkdownCore/NotesRepository.swift` →
  `removeUnreferencedImages(referenced:)`
- **Description:** The cleanup scanner now covers wiki embeds, inline `![alt](images/photo.png)`,
  and quoted `<img src="…">` across notes, templates, trash, backups, and versions. Two rendering
  paths are still missed. First, a reference-style image renders because
  `expandingReferenceLinks` expands `![alt][id]` into an inline image, but cleanup scans the raw
  paragraph and only looks for `![…](…)`; the destination on the `[id]: images/photo.png`
  definition line is never recorded. Second, the HTML regex requires quotes around `src`, while
  `<img src=images/photo.png>` is valid HTML and is rendered by the preview/export sanitizer. An
  entity-encoded source (`src="images/photo&amp;.png"`) is recorded undecoded and also fails to
  match the file name. In each case the confirmation dialog says only unreferenced images are
  removed, but the image is permanently deleted with no image trash.
- **Suggested solution:** Expand reference definitions (or run the Markdown parser and walk image
  blocks) before collecting references, and parse raw HTML with an attribute parser that accepts
  unquoted values and decodes entities. Add cleanup tests for `![alt][id]` plus its definition,
  `<img src=images/photo.png>`, and `src="images/photo&amp;.png"`; keep the existing abort-on-scan-
  error behaviour.

#### B-38 — Table click mapping still assumes 30 pt rows after cells were allowed to wrap
- **Category:** Bug
- **Priority:** Medium
- **Status (4 Dec 2026):** Fixed. `tableEditTarget` now walks the same measured header and
data-row heights as `MarkdownTableMetrics`; `mapsClicksOnWrappedTableRows` covers a wrapped
first row.
- **Location:** `Sources/Inkdown/Workspace.swift` → `tableEditTarget(for:at:)`;
  `Sources/Inkdown/Rendering/MarkdownViews.swift` → `MarkdownTableMetrics.rowHeight`,
  `MarkdownTableView`
- **Description:** U-10 changed the table view to wrap cells and measure each header/data row from
  the same attributed text (`MarkdownTableMetrics.rowHeight`, normally taller than 30 pt for a
  wrapped cell). `tableEditTarget` was not updated: it still uses a fixed `let rowHeight: CGFloat =
  30` for both the header and every data row, and computes the relative row as
  `(relativeY - 30) / 30`. Any table with a wrapped cell therefore maps clicks below that row to
  the wrong data row, and the error accumulates down the table; clicking a visibly different cell
  can open the editor on another cell and commit edits there. U-10's suggested solution explicitly
  called for adjusting this maths, so this is a regression left by that repair.
- **Suggested solution:** Publish the measured header/row heights from the layout pass (or
  recompute them in `tableEditTarget` with `MarkdownTableMetrics.rowHeight` and the same column
  width/font sizes), then walk the cumulative heights to find the row. Test a table with one
  multi-line cell and clicks on the header and last row.

#### B-39 — Replace All has no undo checkpoint, leaves stale paragraph heights, and edits locked objects
- **Category:** Bug
- **Priority:** High
- **Status (2 Dec 2026):** Fixed for the active note. The operation checkpoints first,
  reflows each changed paragraph, and skips locked objects; covered by
  `replaceAllCheckpointsReflowsAndSkipsLockedObjects`. A combined cross-note undo entry
  remains future work.
- **Location:** `Sources/Inkdown/Workspace.swift` → `replaceAllNotes(query:with:)`,
  `GlobalSearchView` confirmation
- **Description:** `replaceAllNotes` finishes text editing, rewrites matching paragraph Markdown
  and text-box text, marks the notes dirty, and calls `saveNow()` immediately. It never calls
  `checkpoint()`, so the replacement is not a discrete undo step; depending on the last
  checkpoint, Undo can be unavailable or can roll back unrelated earlier typing instead of just
  the replacement. It also never calls `reflowParagraphs` after changing paragraph Markdown, so
  stored paragraph heights still describe the old text and can clip or overlap the replacement
  until the note is edited or reopened. Locked paragraphs and text boxes are rewritten too, even
  though every other editing path respects `isLocked`. The confirmation explains backups but not
  that there is no Undo for the whole-vault operation.
- **Suggested solution:** Call `checkpoint()` before the first mutation (and skip or explicitly
  unlock locked items), then reflow each changed document after replacing. Keep the operation as
  one history entry so a single Undo restores all notes, and add a confirmation note that locked
  objects were skipped. Test undo after a replace that changes paragraph heights.

#### B-40 — A failed vault switch leaves the bad folder preferred and the watcher stopped
- **Category:** Bug
- **Priority:** High
- **Status (2 Dec 2026):** Fixed. The preferred folder is persisted only after the switch
  succeeds, and a failed switch restarts the watcher for the previous vault; covered by
  `failedVaultSwitchRestoresWatcherAndPreference`.
- **Location:** `Sources/Inkdown/Workspace.swift` → `switchVault(to:)`;
  `Sources/InkdownCore/NotesRepository.swift` → `rememberPreferredFolder(_:)`, `prepare()`
- **Description:** `switchVault` calls `NotesRepository.rememberPreferredFolder(target)` before
  constructing the new repository and calling `prepare()`. If `prepare()` fails (read-only volume,
  permission change, missing mount), the code restores `repository`, `versionStore`, and
  `sessionStore` to the previous folder—but does not restore the preferred-folder default or
  remove the failed target from the recent-folder list. It also cancelled the folder watcher
  before the attempt and never restarts it, so the old vault stops noticing external edits for
  the rest of the session. On the next launch `NotesRepository.makeDefault()` can follow the bad
  preference and fall back to the private Application Support container, making the user's real
  notes appear to have vanished. The concurrent SessionStore extraction fixed the version/session
  stores in this catch path; the preference and watcher are still wrong.
- **Suggested solution:** Validate the target in a temporary `NotesRepository` before persisting
  the preference, or capture and restore the previous preferred folder/recent list in the catch
  path. Restart the watcher on failure. Persist the new preference only after `prepare()` and the
  initial load succeed. Test with an unwritable target folder.

#### B-41 — Restoring a backup or version while text editing bypasses checkpoint and can be overwritten
- **Category:** Bug
- **Priority:** High
- **Status (2 Dec 2026):** Fixed. Both restore paths commit the live edit before taking a
  checkpoint; covered by `restoringAVersionWhileEditingKeepsRestoredTextAndUndo`.
- **Location:** `Sources/Inkdown/Workspace.swift` → `restoreLatestBackup()`, `restoreVersion(_:)`,
  `checkpoint()`; `Sources/Inkdown/UI/VersionHistoryView.swift` → restore confirmation
- **Description:** Both restore paths replace `activeDocument` and call `saveNow()`, but neither
  calls `finishTextEditing()` first. `checkpoint()` returns immediately while
  `textEditingSnapshot != nil`, so the restore never enters Undo history. The live prose editor
  still holds the pre-restore snapshot and `editingParagraphID`; its next commit compares that
  old snapshot with the restored document, can push a misleading undo entry, and can write the
  old editor text back over the restored content. The version history alert explicitly tells the
  user the restore can be undone, which is false while editing.
- **Suggested solution:** Call `finishTextEditing()` (or an explicit “discard/cancel editing”
  path) before `checkpoint()` in both restores, then snapshot and replace. Add a test that begins
  editing, restores a version, and verifies both the restored content and a working Undo entry.

#### B-42 — Deleting chart rows or series leaves expressions, error bars, and annotations misaligned
- **Category:** Bug
- **Priority:** Medium
- **Status (4 Dec 2026):** Fixed. Model-level `ChartData.removeRow(at:)` and
`removeSeries(at:)` remove the matching expression, error-bar, annotation, and trend-line
entries; `AuditRegressionTests` covers both deletions.
- **Location:** `Sources/Inkdown/UI/ChartEditorView.swift` → `removeRow(_:)`,
  `removeSeries(_:)`; `Sources/InkdownCore/CanvasModels.swift` → `ChartData.normalize()`
- **Description:** `removeRow` removes only the label and each series' numeric value. The
  optional per-row `expressions`, the lower/upper arrays in every `errorBars` entry, and every
  annotation's `pointIndex` keep their old positions. `normalize()` only pads or truncates arrays
  at the end, so after deleting a middle row an expression and error bar stay indexed to the old
  row and an annotation points at the following category. `removeSeries` removes only the series
  object: annotations and `trendLine.seriesIndex` for later series shift onto their neighbour,
  and `errorBars` keeps entries for the deleted series ID; only `secondarySeriesIDs` is filtered.
  The chart then draws data, expressions, error bounds, and annotations from different rows.
- **Suggested solution:** Add a model-level `removeRow`/`removeSeries` that removes the same index
  from expressions and error-bar arrays, decrements or drops annotation/trend indices, and drops
  error bars for a removed series ID; have `normalize()` reject dangling series IDs. Cover
  deletion in the middle of a series and of the first series with annotations.

#### B-43 — CSV import replaces the whole chart configuration and reattaches stale expressions
- **Category:** Bug
- **Priority:** Medium
- **Status (4 Dec 2026):** Fixed. `ChartData.replaceData(with:)` swaps labels and values while
keeping the title, kind, colours, axes, legend, and other options; expressions survive only
when the row labels match. `csvReplacementKeepsChartStylingAndOnlyMatchingExpressions` covers
both matching and reshaped imports.
- **Location:** `Sources/Inkdown/UI/ChartEditorView.swift` → pending-CSV alert handler
- **Description:** The Replace action does `let expressions = draft.series.compactMap(\.expressions);
  draft = imported`, then copies the old expressions back by series index. `imported` is a fresh
  `ChartData` from `ChartCSV.parseChart`, so title, chart kind, colours, legend, axis labels and
  ranges, trend line, error bars, annotations, and secondary-axis assignments are all reset to CSV
  defaults. If the imported sheet has a different row count, old expressions (written for the old
  rows) override imported numeric values at those indices after `normalize()` pads them. The
  confirmation only mentions replacing data, not losing chart settings. This is distinct from
  U-13, which fixed decoding failures and added the replacement prompt.
- **Suggested solution:** Build the replacement in place: keep the existing `ChartData`, replace
  only `labels` and each matched series' `values`, and preserve styling. Reattach expressions only
  when the series identity, row count, and labels still align; otherwise ask or clear them. Offer
  Undo and mention configuration preservation in the confirmation. Add a test importing fewer and
  more rows into a styled chart.

#### B-44 — Changing reading aid or colour vision recreates the window content and discards open UI state
- **Category:** Bug
- **Priority:** Medium
- **Status (4 Dec 2026):** Fixed. Removed the `.id(displayRevision)` identity from
`ContentView`; display changes republish the workspace and repaint observing views in place
without tearing down sheets, search, or tab state.
- **Location:** `Sources/Inkdown/InkdownApp.swift` → `ContentView(...).id(workspace.displayRevision)`;
  `Sources/Inkdown/Workspace.swift` → `setReadingAid(_:)`, `setColorVision(_:)`
- **Description:** Both setters increment `displayRevision`, and `.id` gives `ContentView` a new
  identity. SwiftUI therefore tears down and rebuilds the entire main window content whenever an
  accessibility display mode changes: open chart/graph editor sheets and their drafts, sidebar
  search and scroll position, tab scroll state, and other transient view state are lost. The
  change can be triggered from Settings while a chart sheet is open behind it, so applying a
  reading aid can silently discard unapplied chart edits. A palette/typography change should
  repaint existing views, not reset the workspace UI.
- **Suggested solution:** Publish the palette/typography through the environment or observable
  values that views read directly, and invalidate only the canvas/layout that needs remeasuring.
  If an identity change is unavoidable, scope it to the canvas subtree rather than `ContentView`
  and preserve sheet state. Add a UI test that changes the aid with a chart sheet open.

#### B-45 — Insert Graph and Group share the same ⌥⌘G shortcut
- **Category:** Bug
- **Priority:** Low
- **Status (2 Dec 2026):** Fixed. Group is now ⇧⌥⌘G; Insert Graph keeps ⌥⌘G.
- **Location:** `Sources/Inkdown/InkdownApp.swift` → `CommandGroup(after: .newItem)` “Insert
  Graph”; Object menu “Group”
- **Description:** Both commands declare `.keyboardShortcut("g", modifiers: [.command, .option])`.
  Menu shortcut resolution can only invoke one of them; with two or more objects selected, the
  Insert Graph command may win and add a graph instead of grouping the selection, or Group may be
  unreachable from the keyboard depending on menu order. The duplicate is invisible in the menus
  because each shows the same glyph.
- **Suggested solution:** Give Group its own shortcut (for example ⌘G, or ⇧⌥⌘G if ⌘G is reserved)
  and keep ⌥⌘G for Insert Graph. Add a menu-construction test that asserts shortcuts are unique.

#### B-46 — Manual save skips dirty background notes that have no file URL yet
- **Category:** Bug
- **Priority:** Low
- **Status (4 Dec 2026):** Fixed. `saveNow` now builds requests for every dirty note, including
notes whose first create-save left no URL, and lets the repository choose the destination.
- **Location:** `Sources/Inkdown/Workspace.swift` → `saveNow()` background loop;
  compare `saveInBackground()` / `SaveRequest`
- **Description:** `saveNow` iterates dirty non-active notes with
  `guard let document = cache[id], let url = urls[id] else { continue }`. A note has no URL when
  its first create-save failed (for example a transient permission or disk error) and it is no
  longer the active tab. `saveInBackground` deliberately passes `url: nil` to
  `repository.save`, which creates the file, so autosave can recover this note, but an explicit
  Save (and any quit path that calls `saveNow`) silently leaves it dirty and unsaved. The active
  note is unaffected because its nil URL is passed through.
- **Suggested solution:** Build `SaveRequest` values for all dirty notes, including those with a
  nil URL, exactly as `saveInBackground` does, and let the repository choose the destination.
  Test a failed initial create followed by a tab switch and a manual save.

#### B-47 — Initial note selection can open the wrong document after duplicate-ID repair
- **Category:** Bug
- **Priority:** Low
- **Status (4 Dec 2026):** Fixed. The loader captures the prepared document for the first
(newest) report entry before duplicate-ID repair, so the fallback selection cannot resolve to
its twin.
- **Location:** `Sources/Inkdown/Workspace.swift` → `init(repository:)`, `switchVault(to:)`
- **Description:** When two files carry the same embedded document ID, the loader gives the
  duplicate a fresh UUID. The fallback selection then uses the stored report entry:
  `else if let newest = report.documents.first, let saved = loaded[newest.document.id]`. If the
  first stored document was the one reidentified, `loaded[newest.document.id]` resolves to its
  twin, not the prepared document, so a fresh vault (or a switch with no valid saved session)
  opens a different note than the newest one it intended. The duplicate is still present and
  editable; only the initial selection is wrong.
- **Suggested solution:** Select from the prepared `loaded` values (for example by
  `lastOpenedAt`/`updatedAt`) or carry the prepared document alongside each report entry instead
  of looking its ID up again after repair. Test two files with the same embedded ID.

#### B-48 — Cancelled autosave can still write an older snapshot after a manual save
- **Category:** Bug
- **Priority:** Low
- **Status (4 Dec 2026):** Fixed. The background writer re-checks `Task.isCancelled` inside
`SaveGate` and exits without reporting a failure, closing the window before the write.
- **Location:** `Sources/Inkdown/Workspace.swift` → `saveInBackground()`, `saveNow()`,
  `SaveGate.withLock`
- **Description:** The background write checks `Task.isCancelled` only before calling
  `gate.withLock`, while the code comment says it is checked “again once the gate is free.” A
  background task that has already passed the check and is waiting on the gate when `saveNow`
  cancels it can acquire the gate after the synchronous manual save has written the newer
  document, and then write its older snapshot. Whether this happens depends on lock acquisition
  order, so it is rare, but the on-disk note can regress until the next autosave. The same window
  exists for a cancelled retry task.
- **Suggested solution:** Re-check `Task.isCancelled` inside the gate immediately before
  `repository.save`, or attach a monotonically increasing revision to each request and skip a
  write older than the last applied revision. Add a test with a gate that blocks the background
  task while a manual save runs.

#### B-49 — The Rust backend reports new or moved folders as the vault root
- **Category:** Bug
- **Priority:** High
- **Status (4 Dec 2026):** Fixed. `folder_path` treats its argument as a note file and looks at
  the parent directory, but `create_folder`, `move_folder`, and `rename_folder` passed the folder
  itself, so every new path decoded as `""`. A directory-specific helper now reports the folder
  itself; `creates_a_folder_and_reports_its_relative_path` and the folder interaction tests cover
  the round trip.
- **Location:** `Backend/src/vault.rs` → `folder_path`, `folder_path_for_directory`,
  `create_folder`, `move_folder`, `rename_folder`
- **Description:** After the vault backend moved into Rust, creating, moving, or renaming a
  folder returned an empty path. Nested folders were therefore created at the vault root, moves
  and renames targeted the root, and the sidebar lost the selected folder. The backend reported
  the parent of the directory it was asked about, so the relative path was always empty.
- **Suggested solution:** Use a helper that strips the vault root from the directory URL itself
  for folder operations, and keep the parent-based helper for note files. Test create, move,
  rename, and nested creation through the repository API.

#### U-15 — Restoring from Trash loses the note's original folder and can rename it
- **Category:** UX
- **Priority:** Medium
- **Status (4 Dec 2026):** Fixed. Trash now mirrors each note's relative folder, the Rust backend
restores into it and reads nested trash recursively, and the Trash window shows the destination.
`trashRestorePreservesTheNestedFolder` covers the round trip.
- **Location:** `Sources/InkdownCore/NotesRepository.swift` → `restoreTrash(at:)`,
  `trashedDocumentsThrowing()`; `Sources/Inkdown/UI/TrashView.swift`
- **Description:** Deletion moves the note into a flat `.trash` directory and the stored document's
  folder is reported as `""`. `restoreTrash` always creates the destination in the vault root and
  appends `-2`, `-3`, … when a same-named file exists. A note deleted from `Projects/Client X`
  therefore returns to the root, possibly under a new name, with no warning in the Trash window
  and no way to choose the destination. Folder structure is user-visible organization, so the
  restore silently changes where the note lives.
- **Suggested solution:** Record the source folder (relative path) in a trash manifest or preserve
  the directory tree under `.trash`, then restore to that folder and only disambiguate on a real
  collision. Show the destination path in the Trash row and confirmation. Test nested folders and
  a name collision in the original folder.

#### U-16 — VoiceOver object actions operate on the selection, not the focused object
- **Category:** UX
- **Priority:** Medium
- **Status (4 Dec 2026):** Fixed. Accessibility actions pass the focused item's ID to
item-keyed workspace methods, which select and then act on that object.
`accessibilityActionsMoveAndLockTheFocusedItem` covers move and lock.
- **Location:** `Sources/Inkdown/UI/CanvasView.swift` → `CanvasItemAccessibility` modifier;
  `Workspace.nudgeSelection`, `resizeSelection`, `toggleLockSelection`
- **Description:** Every canvas item gets accessibility actions named “Move left/right/up/down”,
  “Make wider/narrower/taller/shorter”, and “Lock or unlock”, but all of them call workspace
  methods that act on `selectedItemID` (or the selection set). VoiceOver focus does not necessarily
  change the canvas selection, and the modifier is attached to every item, so invoking “Move left”
  on a focused but unselected object moves the previously selected object instead, or does nothing
  if the selection is empty. The action labels imply the focused object will move, which is
  especially misleading for blind users.
- **Suggested solution:** Pass the item ID into the actions and have each action select and then
  operate on that ID (or add workspace methods keyed by item ID). Keep the existing selection-
  based commands for the Object menu. Add an accessibility test that focuses one item while
  another is selected and verifies the focused item moves.

#### U-17 — Sidebar delete dialog points to a File command that no longer exists
- **Category:** UX
- **Priority:** Low
- **Status (2 Dec 2026):** Fixed. The dialog now points to File ▸ Show Trash… and Restore.
- **Location:** `Sources/Inkdown/UI/SidebarView.swift` → delete confirmation message;
  `Sources/Inkdown/InkdownApp.swift` → File menu “Show Trash…”
- **Description:** The delete confirmation says “Use File ▸ Restore All Deleted Notes to bring it
  back.” That File command was replaced by “Show Trash…”, and Restore All now lives inside the
  Trash window. A user following the instruction cannot find the named command, and may not
  discover the Trash window. U-04 fixed the underlying all-or-nothing behaviour but left this
  text behind.
- **Suggested solution:** Change the message to “Use File ▸ Show Trash… and choose Restore” (or
  add a direct “Show Trash” button in the dialog). Add a UI string check so menu renames update
  the confirmation.

#### P-17 — Image cleanup decodes the entire recovery store on the main actor after every permanent delete
- **Status (4 Dec 2026):** Fixed. The reference scanner is the pure
  `InkdownCore.ImageReferences` type, and `cleanupUnreferencedImages` runs the recovery-store
  scan and the deletion on a detached utility task that holds the save gate for the whole
  operation. Only the notice and save state are applied on the main actor. Starting another
  cleanup cancels both the previous scan and its presentation task. Covered by
  `ImageReferencesTests` and the five await-based workspace cleanup tests.
- **Category:** Performance
- **Priority:** Medium
- **Location:** `Sources/Inkdown/Workspace.swift` → `cleanupUnreferencedImages(announce:)`,
  `permanentlyDeleteTrashedNote(id:)`, `emptyTrash()`;
  `Sources/InkdownCore/NotesRepository.swift` → `deleteBackups(for:)`, `documentsThrowing(in:)`
- **Description:** `cleanupUnreferencedImages` calls `repository.loadAll()`, lists and decodes all
  templates, trashed notes, and backups, and then loads **every version snapshot for every
  document** before scanning their Markdown. It runs synchronously in the main-actor workspace,
  and `permanentlyDeleteTrashedNote`/`emptyTrash` invoke it (with `announce: false`) after each
  permanent delete (once at the end for Empty Trash). `deleteBackups` separately enumerates and
  decodes every backup file to match a UUID.
  With a few hundred notes, five backups each, and version history, deleting one trashed note can
  block the UI for a noticeable period, and the cost scales with the whole recovery store rather
  than the deleted note. This is a code-path finding, not an Instruments measurement.
- **Suggested solution:** Move the scan and decode to a background task and apply the resulting
  reference set back on the main actor. Cache per-document references and version references, or
  scope cleanup to the deleted note's images; batch permanent deletion so cleanup runs once after
  the batch. Store the document UUID in backup names (as B-02 recommends) so `deleteBackups` can
  delete by filename without decoding every file.

#### P-18 — Typing in a long note re-laid out the whole page on every keystroke
- **Status (5 Dec 2026):** Fixed. The paragraph layout cache was bounded at 240 entries,
  so a 300-paragraph note evicted the paragraphs it had just measured, and every keystroke
  rebuilt the whole page. The cache now holds a whole long note (3,000 entries), keys a
  lookup by markdown hash with the text kept in the entry, keeps a true least-recently-used
  order without rescanning, and remembers standardized note-folder paths. `reflowParagraphs`
  collects float frames once per pass instead of scanning every item per paragraph, groups
  anchored objects by paragraph once per pass, and writes only item geometry that moved.
  `synchronizeTableCharts` parses only the paragraphs a live chart reads instead of every
  paragraph on each keystroke, and `RichTextView` skips paragraphs whose attributed text,
  exclusion paths, and container width are already applied. Covered by
  `PerformanceTests.typingInALongNoteStaysFast`.
- **Category:** Performance
- **Priority:** High
- **Location:** `Sources/Inkdown/Rendering/MarkdownLayout.swift` → `MarkdownLayoutCache`;
  `Sources/Inkdown/Workspace.swift` → `updateParagraphMarkdown`, `reflowParagraphs`,
  `wrapObstacles(for:)`, `synchronizeTableCharts`; `Sources/Inkdown/Rendering/MarkdownViews.swift`
  → `RichTextView`
- **Description:** A keystroke re-measured every paragraph, and the cache was smaller than a
  long page, so it evicted each paragraph it had just built. Every layout lookup also hashed
  the paragraph text, compared up to 240 cached paragraphs, and standardized the note folder.
  `wrapObstacles` scanned every item per paragraph, which is quadratic in a reflow pass and in
  the paragraph views of a publish, and `synchronizeTableCharts` parsed every paragraph as a
  table. In a 300-paragraph note that made one keystroke take ~209 ms. Measured headless
  after the repair: ~3 ms per keystroke, ~2.5 ms per full page layout pass, and ~0.5 ms per
  wrap-obstacle pass.
- **Suggested solution:** Bound the cache by a whole long note and key entries cheaply, share
  the float frame list across a pass, and skip table parsing and preview updates when nothing
  the view reads has changed. Keep the timing in `PerformanceTests` so a regression fails the
  suite.

#### P-19 — A long note built every paragraph's text views before anything was on screen
- **Status (6 Dec 2026):** Fixed. `CanvasView.page` now renders item views only for the page
  area inside the scroll view's visible rectangle plus one screen of overscan, converted from
  display points by the page zoom. The window follows the clip view's bounds notification
  rather than polling, and is quantised to 16 points because the overscan covers the lag.
  `ParagraphBox` stores no layout state in `onAppear`, and item positions and the page size
  come from the document, so leaving a view out changes nothing on the page. The live editor,
  the current selection, and a pending edit are pinned into the window; a paragraph with no
  measured height is kept because it cannot be tested for visibility; VoiceOver disables the
  window entirely, since the note is read through per-item accessibility elements. Each item
  keeps its one-point scroll marker at all times so a jump can still reach any paragraph.
  Measured headless with a 900×700 viewport: 600 text views and ~2.0 s of first layout became
  26 text views and ~0.35 s, and a keystroke's view pass in a 300-paragraph note fell from
  ~221 ms to ~24 ms. Covered by `PerformanceTests.longNoteOnlyBuildsVisibleParagraphs` and
  `CanvasRenderWindowTests`.
- **Category:** Performance
- **Priority:** High
- **Location:** `Sources/Inkdown/UI/CanvasView.swift` → `renderRect(viewport:scale:)`,
  `renderedItems(in:)`, `CanvasRenderWindow`, `PageScrollKeeper`
- **Description:** `page` inserted an `itemView` for every item in the document. Each
  paragraph preview creates one `NSTextView` per Markdown block, so a 300-paragraph note built
  600 text views before its first frame, taking ~2 s, and every workspace publish re-evaluated
  all of them (~221 ms per keystroke including the view pass). Only a screenful can be seen at
  once.
- **Suggested solution:** Keep the document-driven absolute layout and leave out the item
  views outside the visible window, with overscan, pinned editing/selection targets, and an
  accessibility fallback. Keep `scrollTo` anchors available for every item so programmatic
  jumps do not depend on the window.

#### T-05 — No coverage for the third-pass defects
- **Category:** Testing
- **Priority:** Low
- **Status (4 Dec 2026):** Partially fixed. `AuditRegressionTests` covers B-38, B-42, B-43,
U-15, and U-16; B-44 and B-46–B-48 still need UI or concurrency-specific coverage.
- **Location:** `Tests/InkdownCoreTests/` (all suites)
- **Description:** None of the defects above is exercised. The suite has tests for wrapped table
  rendering (U-10) but not for `tableEditTarget` on a wrapped table; version restore is covered
  but not restore while prose editing is active; chart CSV decoding is covered but not
  configuration preservation; and vault switching tests do not cover a `prepare()` failure. The
  accessibility suite names swatches but does not exercise per-item actions, so U-16 would pass
  today.
- **Suggested solution:** Add focused tests for reference-style/unquoted-image cleanup (B-37),
  wrapped-table hit testing (B-38), Replace All undo and reflow (B-39), failed vault switch
  preference/watcher restoration (B-40), restore during editing (B-41), chart row/series deletion
  (B-42), CSV configuration preservation (B-43), duplicate-ID initial selection (B-47), and
  focused-item VoiceOver actions (U-16). These are unit/model-level tests; no UI session is needed
  for most of them.

### Code workspace pass (3 December 2026)

#### F-16 — No built-in code editor
- **Status (3 Dec 2026):** Implemented. The macOS app now opens a Code window
  with a project browser, file tabs, a syntax-coloured editor, and a run panel.
  The project folder is reopened through a security-scoped bookmark, as are the
  open tabs. The editor colours keywords, types, strings, numbers, comments,
  function calls, properties, attributes, preprocessor lines, and constants for
  Swift, Python, JavaScript, TypeScript, JSON, HTML, CSS, shell, Ruby, C, C++,
  Go, Rust, Java, Kotlin, YAML, TOML, SQL, and XML; Markdown and plain text
  open without colour. It shows line numbers, a current-line band, the platform
  find bar, four-space Tab and Shift-Tab, auto-indent after `{`, `[`, `(`, and
  `:`, and the caret's line and column. The browser creates, renames, and trashes
  files and folders, and refreshes the tree. Run executes a single file with the
  matching interpreter for Swift, Python, JavaScript, shell, Ruby, Go, and Java,
  streams standard output and error into the output panel, reports the exit
  status, and can stop the process. The Project menu builds, tests, or runs a
  detected Swift Package, Node, Rust, Make, or Python project, and the Source
  Control sheet lists working-tree Git changes and shows their diffs.
- **Category:** Feature
- **Priority:** Medium
- **Location:** `Sources/InkdownCore/CodeLanguage.swift`, `CodeLineIndex.swift`,
  `CodeSyntaxHighlighter.swift`, `CodeProject.swift`, `CodeGitStatus.swift`;
  `Sources/Inkdown/Support/CodeWorkspace.swift`, `CodeRunner.swift`,
  `CodeGitService.swift`; `Sources/Inkdown/UI/CodeWorkspaceView.swift`,
  `CodeEditorView.swift`; `InkdownApp.swift`, `ContentView.swift`
- **Known limits:** This is a code workspace, not a full IDE. Project commands
  are fixed presets chosen from the root manifest, so there are no custom run
  configurations, arguments, or environments. Source Control is read-only: it
  lists changes and diffs but cannot stage, commit, or switch branches. There is
  still no integrated terminal, debugger, or language-server completion or
  diagnostics. Run only executes one file at a time, and compiled languages
  (C, C++, Rust, Kotlin, TypeScript) need their own build command. The tree
  stops after 20,000 entries and skips build and dependency folders; files above
  5 MB are not opened; at most 40 tabs stay open; edits save only when Save is
  chosen, and a file changed by another program is not reloaded automatically.
  Markdown files open as plain text in this editor; `.inkdown` notes keep using
  the note canvas.
- **Suggested next work:** Add custom run configurations and build arguments,
  then an integrated terminal, a debugger, and language-server completion and
  diagnostics. Add stage, commit, and branch actions to Source Control, and watch
  open files for external changes with a reload action.
- **Tests:** `CodeLanguageTests`, `CodeLineIndexTests`,
  `CodeSyntaxHighlighterTests`, `CodeProjectTests`, and `CodeGitStatusTests`
  cover extension detection and run specs, line and column mapping (including
  trailing newlines, surrogate pairs, and clamping), token classification and
  UTF-16 ranges, project detection and command presets, and Git porcelain status
  parsing including renames and copies.

---

## Windows edition


Status: the core model, parsers, repository, search, versions, and exports are
covered by **54 passing tests**, which now run on Windows. The Avalonia
application builds and runs on Windows 11 x64, and the same project publishes a
32-bit `win-x86` executable that runs as a 32-bit process. It has not been run
on a physical 32-bit Windows installation.

### Blocking before a public Windows release

- **W-021 — Build the app and capture screenshots for the owner (priority one).**
  Build the current Windows application, launch it on Windows 10/11, and
  capture screenshots of the main window, editing, charts/graphs, settings,
  and export flows. Send the screenshot set to the project owner. This is the
  highest priority for the Windows port.
- **W-009 — Run and validate on Windows 10 and Windows 11.** Partly done: the
  `win-x64` and `win-x86` single-file builds were launched on Windows 11 x64
  (x86 under WOW64), and first-run vault creation, page rendering, note saving,
  vault switching, image storage, Markdown/HTML/PDF export, and shutdown were
  exercised. Still open: clean Windows 10 machines, native file dialogs, and
  DPI scaling on real hardware.
- **W-022 — Validate on a physical 32-bit Windows installation.** The
  `win-x86` build runs as a 32-bit process under WOW64 on x64 Windows. Confirm
  it on a real 32-bit Windows 10 install, and check the smaller address space
  with very large pages, many rasterised charts, and PDF export.
- **W-010 — Produce a signed installer.** Partly done:
  `scripts/build-installer.ps1` compiles `installer/Inkdown.iss` with Inno Setup
  6 into `release/Inkdown-0.1.1-Setup.exe`. One setup installs the x64 or x86 build
  that matches the machine, per user under `%LOCALAPPDATA%\Programs\Inkdown`
  without an administrator prompt, with Start-menu and uninstall entries that
  the uninstaller removes again; install, launch, close, and silent uninstall
  passed on Windows 11 x64. The build now signs and verifies every shipped
  binary when a certificate or cloud signer is configured. Still
  open: obtaining the certificate itself (SignPath Foundation application or
  Azure identity validation), an upgrade-in-place check, the `.inkdown`
  Explorer association, and a run on Windows 10.
- **W-011 — Add a Windows UI automation test pass.** Verify keyboard focus,
  tab order, screen-reader names, high-contrast behavior, and text scaling at
  125%, 150%, and 200% DPI.

### Performance

- **W-023 — 32-bit layout cost (issue #3).** Measured on Windows 11 x64 on
  3 Dec 2026 with a benchmark that drives the real `MarkdownPresenter` over an
  80 KB, 13,361-token note and forces a full relayout, as a keystroke does
  (median of 15). Before: 110 ms on x64 and 124 ms on x86. Shaped words are now
  reused across layouts, giving 44 ms on x64 and 29 ms on x86. Cold start to the
  first window, folder build as the installer ships it: 1.03 s x64, 1.35 s x86
  (single-file builds: 1.03 s and 1.53 s). Still open: scroll frame time and
  software versus ANGLE rendering have not been measured, and the 32-bit build
  still starts about a third of a second slower than 64-bit.

### Remaining feature parity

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

### Completed

- [x] Swift-compatible `.inkdown` model and JSON contract.
- [x] Markdown parser, inline parser, tags, comments, references, tables,
  callouts, footnotes, and sanitisation.
- [x] Charts, graphs, math evaluation, repository, trash, folders, backups,
  versions, search, backlinks, and export core.
- [x] Avalonia shell, page renderer, chart/graph/ink canvases, editors,
  dialogs, version diff, note graph, settings, templates, trash, search, and
  exports.
- [x] Self-contained `win-x64` and `win-x86` packaging scripts and app icon;
  both architectures publish by default.
- [x] Main window opens on Windows: the hand-written `InitializeComponent`
  that shadowed the compiled XAML population routine was removed.
- [x] Page prose keeps its word spacing, and list items advance the layout
  instead of stacking on one line.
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

## Linux edition


The macOS app in `inkdown-mac/` remains the reference. Items are ordered by
user impact; none of them blocks the current native build.

### Export and rich content

- [x] PDF export with charts, graphs, ink and Mermaid flowcharts drawn as
      vectors, matching the macOS print page sizes and margins.
- [x] Native layout for Mermaid `graph`/`flowchart` blocks on the page, in HTML
      (inline SVG, no script) and in PDF. Other Mermaid diagram kinds still show
      their source.
- [ ] Render sanitised raw HTML in an isolated preview surface.
- [ ] Embed PDF, audio and video attachments with native controls.
- [x] Add a properties inspector for YAML frontmatter and per-note page size.
- [x] Parse `[^1]` footnotes and render them in the page, HTML and PDF.
- [ ] Draw charts, graphs and ink into HTML export rather than data tables and
      captions.

### Canvas

- [x] Lasso selection, grouping/ungrouping, snapping and moving/resizing canvas
      objects with keyboard modifiers.
- [x] Eraser splitting rather than whole-stroke deletion.
- [x] CSV file picker feeding the existing chart CSV decoder.
- [x] Resize handles for images, charts, graphs and text boxes.
- [x] Align/distribute and lock/unlock a multi-selection.
- [ ] Rotation and layer ordering controls.

### History and navigation

- [x] Scroll-to-paragraph for search hits and outline headings.
- [x] Recent-vault switcher and copy-library-into-empty-folder flow.
- [x] Command-line file association: open a `.inkdown` path from the desktop.
- [x] Per-vault tab and active-note session restoration.
- [x] Backlinks and unlinked-mention panel.

### Platform polish

- [ ] Screen-reader/AT-SPI bridge. The `accesskit` dependency is not available
      to the offline build; high-contrast and reduced-transparency preferences
      are implemented, as are colour-vision palettes and reading aids.
- [x] Optional CJK/complex-script fallback fonts on distros with minimal font
      sets.
- [ ] Background saves so a slow or network-mounted vault never stutters the UI.
- [ ] Full TeX/SwiftMath coverage.

### Slint port

The new `inkdown-slint` crate reuses `inkdown-core` and is being brought up
alongside the egui edition. The egui app stays the packaged build until the
Slint app covers the list below.

- [x] Slint shell: library sidebar, folder/tag filters, searchable note list,
      status bar and delete confirmation.
- [x] Per-paragraph editing with debounced autosave, note create, duplicate,
      trash, favourite and pin.
- [x] Markdown import, vault switching, Markdown/HTML/PDF export, and
      persisted theme and sidebar preferences.
- [ ] Rendered page view: headings, lists, callouts, code, images, maths and
      floating canvas objects render; tables still show their Markdown source
      and complex TeX falls back to Unicode approximations.
- [x] Inline block editing from the read preview.
- [x] Task checkbox toggling from the read preview.
- [x] Table editor for headers, rows and columns.
- [x] Inline image replacement through the image markup editor.
- [x] Tabs and per-vault session restoration, sharing the egui session shape.
- [x] Trash browser with restore, permanent delete and empty.
- [x] Version history with labelled snapshots, line diff and restore.
- [x] Search and replace, outline and backlinks panels.
- [x] Note graph with wiki-link edges and clickable nodes.
- [x] Settings for autosave, reading aid, high contrast and reduced
      transparency, plus a frontmatter and page-size properties inspector.
- [x] Image blocks and image cards rendered from the vault.
- [x] Graph, chart and ink previews drawn by a software rasteriser into the
      canvas cards.
- [x] Inline and display mathematics typeset through the core TeX-to-Unicode
      conversion.
- [x] Templates (save, open, delete), daily notes, page zoom and
      command-line opening of a note or vault.
- [x] Canvas editor: selection, drag with 8-point snapping, resize, lock,
      layer order, duplicate, delete, undo/redo, and image add/replace.
- [x] Selected-object property field in the canvas for chart and graph
      titles, text-box text, ink colour and image alt text.
- [x] Chart editor: title, type, labels, axis labels, legend and log axes,
      series name/values/colour, add and remove series.
- [x] Graph editor: title, viewport, functions (expression, colour,
      derivative, visibility), parameters, add and remove entries.
- [ ] Ink tool editor.
- [ ] Colour-vision palettes and interface scaling. The Slint UI colours are
      not yet palette-driven, and Slint's scale factor is not settable at
      runtime.
- [ ] Rich inline styling in the editor. Slint's `TextEdit` is plain text, so
      bold, italic and inline code cannot be styled while editing.
- [x] Image markup: rotate, flip, brightness, contrast, numeric crop, reset
      and save for canvas and inline images.
- [ ] Image markup: layers, blend modes, brushes, text and transform handles.
- [x] Math tools: numeric evaluation, derivative, definite integral and root
      finding.
- [ ] Math tools: symbolic calculus, equation references, snippets and units.
- [x] Folder watcher for external changes (polling, paused while edits are
      unsaved).
- [x] Screen-reader/AT-SPI bridge: Slint's `accessibility` feature builds
      offline with `accesskit` and `atspi`.
- [x] Accessible roles, labels and default actions for the custom
      navigation, note, tab, canvas, graph, search, backlink and browser rows.
- [ ] Manual screen-reader and keyboard-traversal review.
- [x] In-app file browser for Markdown import, vault switching and image
      selection.
- [ ] Native XDG portal file dialogs. `rfd`'s portal dependency is
      unavailable in the offline build.
- [x] AppImage and install scripts accept `INKDOWN_PACKAGE=inkdown-slint`.
- [ ] Replace the egui crate, rename the Slint binary to `inkdown`, and make
      it the default package.

### Verification still required on Linux

- [ ] Build and launch the release binary on X11 and Wayland.
- [ ] Exercise canvas selection, dragging, resizing and lasso input by hand.
- [ ] Build the AppImage with `packaging/build-appimage.sh` and launch it inside
      a clean container with FUSE (`APPIMAGE_EXTRACT_AND_RUN=1` works without
      FUSE).
- [ ] Exercise file dialogs through the XDG desktop portal on GNOME and KDE.
- [ ] Open an exported PDF in a Linux viewer (Evince, Okular, Firefox) and check
      pagination, embedded images, vector charts and Mermaid flowcharts.
- [ ] Verify font discovery on Fedora, Debian/Ubuntu and Arch.


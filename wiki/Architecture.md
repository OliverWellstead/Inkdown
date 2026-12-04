# Architecture

## Repository layout

```text
inkdown-mac/        Swift package + app bundle scripts (reference implementation)
  Sources/InkdownCore/   model, Markdown parser, repository, graphs, export
  Sources/Inkdown/       SwiftUI/AppKit UI, Workspace, renderers, code workspace
  Sources/CInkdownBackend/ C shim (module map + header)
  Tests/InkdownCoreTests/ model, rendering and performance tests
inkdown-windows/    .NET/Avalonia port (Inkdown.Core + Inkdown.Windows)
inkdown-linux/      Rust workspace (crates/inkdown-core + crates/inkdown)
inkdown-web/        TypeScript app (src/core, src/ui, store.ts)
demo/               self-contained demo vault
docs/               signing policy, SignPath checklist, release notes
```

`build/`, `release/` and `archive/` are generated and git-ignored.

## The document model

Every edition stores the same JSON shape; [Document Format](Document-Format.md) specifies the on-disk fields, item payloads and compatibility rules. A note is a `CanvasDocument`:

| Field | Meaning |
| --- | --- |
| `id` | Stable UUID identity |
| `title`, `createdAt`, `updatedAt` | Metadata |
| `items` | Positioned objects on the page |
| `frontmatter` | Parsed YAML frontmatter |
| `isFavorite`, `isPinned`, `lastOpenedAt` | Library state |
| `pageSize`, `templateName` | Page setup / template origin |

`tags` are derived from the note body/frontmatter rather than stored separately.

Each `CanvasItem` has a frame (`x`, `y`, `width`, `height`), a `kind`, and optional `anchor` (paragraph ID + vertical offset), `groupID`, `locked` and `layer`. The kinds are:

- `paragraph` — the Markdown body unit
- `drawing` — vector ink strokes
- `chart` — data-backed chart
- `graph` — function plot
- `image` — vault image, optionally marked up
- `textBox` — floating text

Images, charts and graphs can anchor to a paragraph so they move with the text; ink and text boxes float above the page.

## Vault storage

Notes are readable `<title>.inkdown` JSON files, optionally inside folders. Alongside them:

```text
images/       pasted and imported images
.trash/       deleted notes
.backups/     up to five timestamped save backups
.versions/    version history / named milestones
.templates/   note templates
```

The macOS `NotesRepository` owns scanning, saving, folder and trash handling, backups and version storage; the Windows and Linux ports mirror that layout.

## Per-edition internals

### macOS (reference)

- **InkdownCore** — `CanvasModels`, `MarkdownParser`, `NotesRepository`, `GraphPlotter`, `NoteGraphLayout`, chart/export helpers, version and session stores. No UI dependencies, so the model can be tested headlessly.
- **Inkdown** — `Workspace` (a `@MainActor` observable app model), SwiftUI views, AppKit/Core Text renderers and the code workspace. `Workspace` loads the vault synchronously at startup, builds note summaries and restores the previous session.
- **CInkdownBackend** — small C shim exposed through a module map.

### Windows

`Inkdown.Core` holds the document model and persistence; `Inkdown.Windows` holds the Avalonia shell, views, controls and SkiaSharp rendering. Core tests live in `tests/Inkdown.Core.Tests`.

### Linux

`crates/inkdown-core` mirrors the model and services: `models`, `repository`, `markdown`, `graph`, `chart`, `search`, `diff`, `versions`, `math`, `mermaid`, `note_graph`, `pdf`, `export`. `crates/inkdown` is the egui UI: `app`, `document_view`, `graph_view`, `chart_view`, `panels`, `theme`, `math_layout`.

### Web

`src/core` ports the model and rendering rules (`types`, `markdown`, `math`, `chart`, `graph`, `render`, `export`, `inline`, `sanitize`, `navigation`, `textdiff`); `src/ui` holds the interface; `src/store.ts` persists notes to `localStorage`.

## Rendering approach

| Edition | Page rendering |
| --- | --- |
| macOS | Native AppKit/Core Text views and layers; ink, charts and graphs painted natively |
| Windows | Avalonia controls with SkiaSharp drawing |
| Linux | egui immediate-mode UI with OpenGL |
| Web | DOM renderer with KaTeX and a bundled Mermaid |

## Shared contracts to preserve

1. The `.inkdown` JSON shape and vault folder layout.
2. Platform tags in `CHANGELOG.md` (`[All]`, `[macOS]`, `[Windows]`, `[Linux]`) and port-ready descriptions.
3. Cross-edition behaviour parity: the macOS implementation is the reference for feature semantics.
4. `TODO.md` identifiers when closing tracked work.

When changing any of these, update the relevant pages here as described in [Wiki Maintenance](Maintenance.md).

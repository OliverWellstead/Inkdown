# Document Format

Every edition reads and writes the same `.inkdown` file: one UTF-8 JSON document per note, stored in a vault folder. The Swift model in `inkdown-mac/Sources/InkdownCore/CanvasModels.swift` is the reference; `inkdown-web/src/core/types.ts` mirrors it, and the Windows and Linux ports implement the same shape.

There is no separate format version field. Compatibility relies on additive, optional changes; see [Compatibility](#compatibility).

## Top-level document

| Key | Type | Notes |
| --- | --- | --- |
| `id` | UUID string | Stable identity; survives renames and moves. |
| `title` | string | Display title; the file name normally matches it. |
| `createdAt`, `updatedAt` | ISO 8601 string | UTC, for example `2026-12-02T09:00:00Z`. |
| `items` | array of items | Positioned objects on the page. |
| `frontmatter` | object of strings, optional | Flat YAML frontmatter. |
| `isFavorite`, `isPinned` | bool, optional | Library state. |
| `pageSize` | string, optional | `a4`, `letter`, `a3` or `infinite`; defaults to `a4`. |
| `templateName` | string, optional | Template the note was created from. |
| `lastOpenedAt` | ISO 8601 string, optional | Used to restore the previous session. |

Optional keys are omitted when nil, so a reader must treat a missing key as the default. The Swift decoder ignores unknown keys.

`frontmatter` is a flat `String` to `String` map. Nested YAML sequences and mappings are not represented; list-like values such as tags are written as a single comma- or space-separated string.

### How files are written

- `JSONEncoder` with `.prettyPrinted`, `.sortedKeys` and `.iso8601`; files are written atomically, so keys and dates keep a stable order in diffs.
- UUIDs use the canonical uppercase form.
- One file per note, named `<title>.inkdown`; vault folders become folders on disk.
- Images are not embedded: an image item stores a file name resolved inside the vault's `images/` folder. [Architecture](Architecture.md#vault-storage) describes the other folders in a vault.

## A minimal note

A trimmed copy of `demo/Demo Companion.inkdown`, keeping the metadata and first paragraph:

```json
{
  "id": "7428A7F0-31F5-51AA-8226-9D496FD7A4EE",
  "title": "Demo Companion",
  "createdAt": "2026-12-02T09:00:00Z",
  "updatedAt": "2026-12-02T09:00:00Z",
  "items": [
    {
      "id": "61663E39-1A54-5521-90A2-DD09E8FCA765",
      "x": 96,
      "y": 74,
      "width": 602,
      "height": 220,
      "kind": {
        "paragraph": {
          "_0": {
            "markdown": "# Demo Companion\n\nSearch for #demo to find this note.",
            "fontSize": 16
          }
        }
      }
    }
  ],
  "frontmatter": { "tags": "demo, companion" },
  "pageSize": "a4"
}
```

The `_0` key is Swift's synthesized encoding for a `Codable` enum with an associated value. The object under `kind` always has exactly one key — the item type — and its payload sits under `_0`. Other editions must read and write this wrapper exactly.

## Items

| Key | Type | Notes |
| --- | --- | --- |
| `id` | UUID string | Referenced by anchors and groups. |
| `x`, `y` | number | Top-left corner, in page units. |
| `width`, `height` | number | Frame size, in page units. |
| `kind` | object | Exactly one item type, wrapped as shown above. |
| `anchor` | object, optional | `{ "paragraphID": UUID, "offsetY": number }`. |
| `groupID` | UUID string, optional | Members share selection and movement. |
| `locked` | bool, optional | Prevents accidental move, resize or delete. |
| `layer` | integer, optional | Higher layers draw in front; missing means `0`. |

Coordinates are page points with the origin at the top-left and y growing downward. The canvas is continuous and fills the window, so `pageSize` does not constrain writing; it records the preset for export and for older files. The preset dimensions are A4 794 × 1123, US Letter 816 × 1056, A3 1123 × 1587 and a 1600 × 2400 `infinite` area.

Only images, charts and graphs may carry an anchor. `paragraphID` refers to a paragraph item's `id`, and `offsetY` is the vertical distance from the top of that paragraph; `x` stays an absolute page column. Without an anchor, the item keeps the legacy absolute placement.

## Item payloads

| `kind` key | Payload |
| --- | --- |
| `paragraph` | `markdown` (the prose source), `fontSize` |
| `image` | `fileName`, `altText` |
| `textBox` | `text`, `fontSize` |
| `drawing` | `tool`, `points`, `start`, `end`, `colorHex`, `lineWidth`, `filled` |
| `chart` | `title`, `kind`, `labels`, `series`, `showLegend`, plus optional axis, range, error-bar, annotation, trend-line, live-source and label fields |
| `graph` | `title`, `functions`, `parameters`, `viewport`, `homeViewport`, `showsGrid`, `showsAxes`, `showsKeyPoints`, plus optional relation, curve and construction fields |

- A drawing `tool` is one of `pen`, `highlighter`, `line`, `arrow`, `rectangle`, `ellipse` or `diamond`. Freehand tools use `points`; the others use `start` and `end`.
- A function is `{ id, label, expression, colorHex, isVisible, showsDerivative }`.
- A chart series is `{ id, name, values, colorHex, expressions? }`. The fourteen chart kinds are `line`, `smoothLine`, `stepLine`, `area`, `stackedArea`, `bar`, `stackedBar`, `horizontalBar`, `scatter`, `pie`, `donut`, `histogram`, `boxPlot` and `dotPlot`.

## Derived data

These are computed rather than stored, and must not be written as fields:

- **Tags** come from `tags` or `tag` in frontmatter and from inline `#tag` text in paragraphs and text boxes. They are de-duplicated, lowercased and sorted.
- **Wiki links, backlinks and the note graph** come from `[[Note]]` syntax in paragraph Markdown.
- **Outline, word count and search summaries** are rebuilt from the items when a note loads.

## Compatibility

1. **Adding an optional field is safe.** Older readers ignore it and fall back to a default.
2. **Adding an item kind is a breaking change.** A decoder that does not know the `kind` key cannot open the note, so a new object type must land in every edition together and be described in `CHANGELOG.md`.
3. **Do not repurpose or retype an existing key.** There is no migration mechanism, so a semantic change needs a new optional key and a compatibility path.
4. **Keep dates as ISO 8601 strings and frontmatter values as strings.**

`demo/*.inkdown` are real files that exercise every item type, so opening `demo/` as a vault is the quickest round-trip check. The macOS model tests also decode and re-encode complete documents.

# Performance

## Measured macOS operations

Measured on 4 December 2026 against the `main` merge of the code workspace, release configuration (`swift test -c release`), Apple M1 (8 cores, 8 GB), macOS 26.6.1, Swift 6.1.2.

Method: one warm-up run, then medians of 3–5 runs on synthetic data with warm OS caches, headless (no window is opened).

| Operation | Median | Range |
| --- | --- | --- |
| Vault load — scan + decode 500 notes (`loadAll`) | 78 ms | 78–82 ms |
| Vault open — `Workspace` init, 500 notes | 1,256 ms | 1,245–1,260 ms |
| Summary building — 320 notes | 481 ms | 480–482 ms |
| Sidebar search — 500 notes | 3.1 ms | 3.10–3.13 ms |
| Large note open — JSON decode, 600 paragraphs (189 KB) | 6.6 ms | 6.61–6.66 ms |
| Large note save — 600 paragraphs | 7.5 ms | 7.42–7.78 ms |
| Word count + Markdown export — 600 paragraphs | 116 ms | 115–117 ms |
| Markdown parse — 1,500 list blocks | 8.5 ms | 8.42–8.58 ms |
| Ink redraw — 80 strokes × 160 points, 900×1200 | 15.9 ms | 15.7–16.0 ms |
| Note-graph layout — 260 nodes | 5.7 ms | 5.66 ms (all runs) |
| Graph sampling — 12 plots × 900 points | 0.74 ms | 0.73–0.88 ms |
| Graph key points — 12 graphs | 0.61 ms | 0.61–0.62 ms |

## What the numbers mean

- **Startup is summary-bound.** Opening a 500-note vault costs about 1.26 s, and roughly 1.1 s of that is building per-note summaries — not disk or JSON (`loadAll` alone is 78 ms). `Workspace` builds summaries synchronously during launch, which matches the open P-03 item in `TODO.md`.
- **Search is effectively instant.** Sidebar filtering over 500 notes takes ~3 ms because summaries precompute searchable text.
- **Large notes are cheap per operation.** A 600-paragraph note opens in ~7 ms and saves in ~7.5 ms; word count + Markdown export is the outlier at ~116 ms.
- **The canvas holds a frame.** A heavy page with 80 strokes and 160 points per stroke redraws in ~16 ms, about one 60 fps frame. Charts and graph plots are sub-millisecond.

## Caveats

- These are headless model/view measurements, not time-to-first-window. A real first launch adds bundle loading, framework initialization and SwiftUI setup.
- The vault is synthetic (short notes); real notes with large images, charts and ink will differ.
- The machine had background load and iCloud file-provider activity during the runs; medians are stable within a few percent but not lab-grade.
- Debug builds are noticeably slower than these release figures.

## Re-running

The package ships a serialized `Performance` suite in `inkdown-mac/Tests/InkdownCoreTests/PerformanceTests.swift`. It asserts ceilings for the same operations (document round-trip, graph sampling/key points, note-graph layout, summary building, ink redraw, sidebar search, Markdown parsing):

```bash
cd inkdown-mac
swift test --filter Performance
# or the full, batched suite:
bash scripts/test.sh
```

The table above was produced with a temporary release-mode harness that printed medians; the committed suite checks thresholds rather than printing numbers. When you change a hot path, re-measure with a release build and update this page.

# Inkdown demo vault

A self-contained vault for exercising the app. `Inkdown Feature Tour.inkdown` is
one long, deliberately dense note: prose, every Markdown block Inkdown supports,
seventeen charts covering all fourteen chart kinds, three live graphs, seven
illustrations, seven ink strokes, and a floating text box. `Demo Companion.inkdown`
exists so backlinks and the note graph have an edge to draw.

The seven JPEGs in `images/` are AI-generated placeholder illustrations, sized and
cropped to test scaling: 16:9, 21:9, 4:3, 3:4, 9:21, 1:1, and a 92-point thumbnail.

## Open it

The folder is the vault. The note and its `images/` folder must stay together.

- **macOS:** choose **Settings ▸ Library** (or the folder button in the sidebar) and
  select this `demo` folder as the notes folder, then open **Inkdown Feature Tour**.
  Quit or switch the library back afterward if you keep your real notes elsewhere.
- **Linux:** run with `INKDOWN_VAULT=/path/to/demo ./target/release/inkdown`, or copy
  both `.inkdown` files and `images/` into `~/Documents/Inkdown`.
- **Windows:** point the vault at this folder, or copy the same files into
  `%USERPROFILE%\Documents\Inkdown`.
- **Web:** use **Import** and choose `Inkdown Feature Tour.inkdown`. The browser
  edition has no filesystem vault, so the seven canvas images and the two inline
  image references will not resolve there; the prose, tables, charts, and graphs
  still exercise its renderer.

## What to try

1. **Wrapping and scale.** Resize the window, then zoom the page. Drag an
   illustration into the text and watch the lines reflow. Images range from a
   full-column hero to a 92-point compass.
2. **Charts.** Double-click any chart. The first line chart carries a trend line,
   error bars, a secondary axis, and an annotation. The gallery covers line,
   smooth line, step line, area, stacked area, bar, stacked bar, horizontal bar,
   scatter, pie, donut, histogram, box plot, and dot plot. One donut is a single
   100% slice, which must draw a full ring.
3. **Live table data.** At the end of the prose, the `Month / Focus / Admin` table
   is a standalone Markdown block. The first chart of the gallery is bound to it:
   edit a number in the table and the chart should follow.
4. **Graphs.** Drag the `a` and `b` sliders on the family of curves. Pan and zoom
   the implicit/parametric/polar view. Drag a vertex in the compass construction.
5. **Ink.** Select the highlighter, arrow, ellipse, rectangle, or diamond; move it,
   erase part of it, or delete it. The diamond and margin line share a group.
6. **Text.** Edit any paragraph, add a task, change a callout kind, or insert a new
   heading. Export to Markdown, HTML, and PDF and check that the table, math,
   Mermaid diagrams, footnotes, and images survive.
7. **Notes.** Search for `#demo`, open the backlinks panel on either note, and look
   at the note graph. Both notes are tagged `demo`.

## Regenerate

`generate_demo.py` is the source of truth for the two documents. It writes the
canonical camelCase `.inkdown` shape used by the macOS app, Windows app, and web
edition. Run it after changing the content or metadata:

```bash
python3 demo/generate_demo.py
```

The generator only writes the two `.inkdown` files; the JPEGs are checked in.

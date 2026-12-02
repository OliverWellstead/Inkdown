# Web Edition TODO

Parity gaps and follow-up work for `inkdown-web`. The browser edition renders
the same document model but does not reproduce native filesystem and canvas
interactions.

## Ink and freeform canvas

- [ ] W-001 Add pen, highlighter, eraser, shape, lasso, and text-box authoring.
      Existing drawings and text boxes render as SVG cards, but cannot be edited
      in the browser.
- [ ] W-002 Lay figures out at their stored page coordinates instead of flowing
      them after the prose. This keeps reading order but changes the Mac page
      composition.
- [ ] W-003 Add page zoom and the Mac's page-size/preview modes to the web
      workspace.

## Files and export

- [ ] W-004 Add PDF export (the Mac app uses native typesetting; the web app
      currently exports Markdown, HTML, `.inkdown`, and text).
- [ ] W-005 Add a directory-backed vault using the File System Access API where
      available, keeping `localStorage` as the fallback.
- [ ] W-006 Import and export companion folders (backups, templates, version
      history) rather than a single `.inkdown` file with embedded assets.

## Editing

- [ ] W-007 Add the Mac's native LaTeX typesetting preview; KaTeX currently
      approximates it and exports preserve TeX source.
- [ ] W-008 Add drag handles for figure cards (move, resize, reorder) instead of
      insertion order only.
- [ ] W-009 Add table cell editing and image replacement from the preview.

## Platform polish

- [ ] W-010 Add a service worker/offline install path and verify the exported
      HTML in Safari and Firefox.
- [ ] W-011 Add automated browser tests (Playwright) for paste, file download,
      drag interaction, and responsive layouts; jsdom currently covers startup
      and dialog wiring only.
- [ ] W-012 Add a storage-usage warning and guided migration when `localStorage`
      approaches its quota.

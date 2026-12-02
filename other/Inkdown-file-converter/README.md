# Inkdown web converter

A dependency-free static page that converts common document types into
`.inkdown` files. Everything runs in the browser; files are never uploaded.

## Use

- Double-click `index.html`, or
- Serve the folder (recommended for consistent browser behaviour):

  ```sh
  python3 -m http.server 8000
  ```

  Then open <http://localhost:8000>.

Drag files onto the page or use **Choose files**. Each completed file can be
downloaded on its own, or use **Download all**.

## Test

```sh
node --test tests/converters.test.mjs
```

The tests cover the converters directly, including in-memory DOCX, ODT, and
EPUB archives. `converters.mjs` is an ES-module shim over the classic
`converters.js` script; the browser loads `converters.js` directly so the page
also works from `file://`.

## Notes

- Images and embedded media are not extracted. HTML image links are kept;
  DOCX/ODT/EPUB images are reported and dropped.
- Legacy `.doc` and Apple `.pages` files need to be exported as DOCX first.
- ZIP-based formats (`.docx`, `.odt`, `.epub`) use the browser's
  `DecompressionStream` with `deflate-raw`.

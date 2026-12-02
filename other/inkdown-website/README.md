# Inkdown product site

Static site for the Inkdown project: an overview of the editions, downloads fetched from GitHub Releases, and a local file converter. There is no build step and no server-side code.

## Run

```bash
python3 -m http.server 8000
```

Then open <http://localhost:8000>.

The release browser reads `https://api.github.com/repos/OliverWellstead/Inkdown/releases`; it needs no token, but GitHub rate limits apply.

## Test

```bash
node --test tests/
```

## Files

```text
index.html      Product page and release browser
converter.html  Local document-to-.inkdown converter
app.js          Release fetching, grouping, and download selection
styles.css      Site styles
tests/          Release grouping and converter tests
```

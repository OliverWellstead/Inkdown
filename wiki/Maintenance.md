# Wiki Maintenance

This wiki lives in the repository (`wiki/`) so it is reviewed and versioned with the code. It can be published to the GitHub wiki later by pushing these files to the repository’s `.wiki.git`.

## Keeping it current

### 1. Versions are generated

The table on [Home](Home.md) is generated from each edition’s manifest:

```bash
python3 wiki/scripts/refresh-status.py          # rewrite the block
python3 wiki/scripts/refresh-status.py --check  # exit 1 if it is stale
```

Run it after any version bump and before committing a release. Do not edit the block by hand.

### 2. Page → source map

| Page | Update it when | Read from |
| --- | --- | --- |
| [Home](Home.md) | navigation or edition status changes | version block (generated), README |
| [Getting Started](Getting-Started.md) | download links, requirements, vault paths change | README, edition sources |
| [Features](Features.md) | a user-visible feature or limit changes | README, CHANGELOG, TODO |
| [Keyboard Shortcuts](Keyboard-Shortcuts.md) | a menu command, key equivalent or code-window command changes | `InkdownApp.swift`, `CodeWorkspaceView.swift` |
| [Code Workspace](Code-Workspace.md) | shortcuts, languages, presets or limits change | `inkdown-mac/Sources/Inkdown` code workspace, README |
| [Editions](Editions.md) | a stack, status or platform limit changes | README, TODO, manifests |
| [Architecture](Architecture.md) | modules, storage layout or the document model change | source trees, `CanvasModels.swift`, repositories |
| [Document Format](Document-Format.md) | the JSON shape, item kinds or compatibility rules change | `CanvasModels.swift`, `GraphModels.swift`, web `types.ts` |
| [Building and Testing](Building-and-Testing.md) | scripts, commands or CI workflows change | `scripts/`, `.github/workflows/` |
| [Releases](Releases.md) | versioning, packaging, signing or changelog rules change | `docs/`, workflows, CONTRIBUTING |
| [Performance](Performance.md) | a hot path changes or new measurements land | `PerformanceTests.swift`, benchmark results |

### 3. Same-pass rule

Treat wiki edits like changelog edits: when a change alters user-visible behaviour, a command, a limit or a version, update the matching page in the same commit or pull request. If a page would become wrong and you cannot update it, note the gap in `TODO.md` instead of leaving a stale claim.

### 4. Pre-push check

```bash
bash wiki/scripts/check.sh          # version table, links, anchors, Home navigation
grep -RIn "TBD\|FIXME" wiki/        # no leftover placeholders
```

`check.sh` fails if the generated version block is stale, a relative link or heading anchor does not resolve, or a page is not reachable from Home. Also check that no page duplicates policy that belongs in `CONTRIBUTING.md` — link to it instead.

## Adding a page

1. Create `wiki/Page-Name.md` with a single `#` title.
2. Add it to the table on [Home](Home.md).
3. Add a row to the page → source map above.
4. Use relative links ending in `.md` so the same files work on GitHub and in the repository.
5. Run `bash wiki/scripts/check.sh` and commit the page with the change it documents.

## Style

- Plain Markdown, one `#` heading per page.
- Prefer concrete commands and paths over prose.
- State platform limits explicitly and link to `TODO.md` for the authoritative list.
- Keep measurements dated and include the machine and build configuration.

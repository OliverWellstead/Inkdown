# Agent Guidelines — Inkdown for Windows

These rules apply to all AI agents working in `inkdown-windows/`.

## 1. TODO.md and CHANGELOG.md are mandatory

- Record every known bug, incomplete feature, investigation, and refactor in
  `TODO.md` before or while working on it.
- Add a user-visible or behaviour-changing entry to `CHANGELOG.md` in the same
  change. Follow Keep a Changelog (`Added`, `Changed`, `Fixed`, `Security`,
  `Removed`) and prefix bullets with `[Windows]` or `[All]`.
- When a task is completed, remove or mark it in `TODO.md` and add the matching
  changelog entry. Do not claim work in the changelog that is still open.
- Use the identifiers already in `TODO.md` (for example `W-003`) in changelog
  entries that close them.

## 2. Compatibility is a contract

- `.inkdown` files must remain byte-compatible with the Swift app's Codable
  model: `ItemKind` payloads use `{ "paragraph": { "_0": … } }`, dates are
  ISO-8601 UTC without fractional seconds, UUIDs are uppercase, nil properties
  are omitted, and JSON keys are camelCase.
- Never change the wire format without a migration and a round-trip test
  against an actual macOS-produced fixture.
- Run the core suite after every model, parser, repository, or export change:

  ```powershell
  dotnet test tests/Inkdown.Core.Tests/Inkdown.Core.Tests.csproj
  ```

## 3. Engineering standards

- Prefer complete implementations over shortcuts. Do not remove a Mac feature
  from the plan merely to finish sooner; record a gap instead.
- Fix causes, not symptoms. Do not swallow exceptions that affect user data.
- Keep notes readable on disk. Do not add opaque databases or network
  dependencies for local editing.
- Keep the app offline. No analytics, telemetry, or remote fonts.
- Match the existing native Avalonia style; do not introduce a web view.
- Build the whole app before finishing:

  ```powershell
  dotnet build src/Inkdown.Windows/Inkdown.Windows.csproj
  ```

## 4. Verification

- Core tests are required for logic changes. UI changes require at least a
  build and, where possible, a smoke launch.
- State clearly what was and was not executed. Do not report a Windows runtime
  test unless it ran on Windows.
- Verify the published `win-x64` artifact after packaging changes.

## 5. Stay in sync and publish after every change

Multiple contributors and agents may be working on this repository at the
same time. Fetch and rebase before starting work, and again before every
commit and push:

```bash
git fetch origin
git pull --rebase origin main
```

- Never force-push or rewrite shared history.
- Re-read any file immediately before editing it, and re-run your checks after
  a rebase; another agent may have changed the same code in the meantime.
- Do not overwrite or discard another contributor's work. If a conflict is not
  clearly yours to resolve, stop and record it in `TODO.md`.

After every change, once its checks pass, commit and push the workspace to
GitHub:

```bash
git add -A
git commit -m "<concise description of the change>"
git push origin main
```

The remote is `https://github.com/OliverWellstead/Inkdown.git` (`origin`,
branch `main`). Do not leave the working tree dirty. If a push is rejected,
rebase onto `origin/main` and retry.

`AGENTS.md` is local-only and ignored by Git. Never force-add it, and never
commit build output, `node_modules/`, `.tools/`, OS metadata, runtime files, or
credentials.

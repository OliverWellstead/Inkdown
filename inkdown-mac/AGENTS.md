# Agent Guidelines

These guidelines apply to **all AI agents** working on this project.

## 1. TODO.md — Tasks, Issues & Bugs

Any work that needs to be done must be recorded in `TODO.md`.

This includes:
- New features and improvements.
- Bugs and errors discovered.
- Issues that need investigating.
- Incomplete or broken functionality.
- Code that needs refactoring or optimisation.
- Anything else that requires attention.

**Rules:**
- Check `TODO.md` before starting work.
- Add newly discovered issues, bugs or tasks immediately.
- Update or remove tasks once they have been completed.
- Avoid creating duplicate entries.
- Be specific about what needs to be done.

## 2. CHANGELOG.md — Every Change, Port-Ready

`CHANGELOG.md` records every user-visible and behaviour-changing edit. The
project is mirrored to **Windows and Linux**, so entries must be written so a
port can implement the same feature without reading the macOS diff.

**Rules:**
- Add an entry for every feature, fix, performance, security, dependency or
  packaging change in the same pass that makes the change. A code change with
  no changelog entry is incomplete.
- Follow [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) structure:
  `Added`, `Changed`, `Deprecated`, `Removed`, `Fixed`, `Security`. Put new
  work under `## [Unreleased]` until a release is cut.
- Start every bullet with a platform tag: `[All]`, `[macOS]`, `[Windows]`, or
  `[Linux]`. Use `[All]` when the behaviour is shared and must be matched on
  every platform; use the specific tag only for genuinely native details
  (menus, file dialogs, signing, AppKit/SwiftUI specifics).
- Describe the behaviour and the user-visible result, not the file or
  function. Mention the `TODO.md` identifier (for example `B-019`) when the
  entry closes a tracked item.
- On release, move the `Unreleased` entries under a dated `## [x.y.z]`
  heading and add the comparison link at the bottom when a repository exists.
- Never rewrite released history; correct a mistake with a new entry.
- Keep `TODO.md` and `CHANGELOG.md` in step: closing a TODO item includes the
  changelog entry, and the changelog entry must not claim work that `TODO.md`
  still lists as open.

## 3. General Guidelines

- These files are shared between all agents.
- Always check existing documentation before making changes.
- Do not assume another agent has not already addressed an issue.
- Keep documentation accurate and up to date.
- Do not overwrite or remove another agent's work without a valid reason.
- Avoid duplicating tasks, changes or documentation.
- If unsure whether something should be documented, add it to `TODO.md`.

## 4. Priority

Keeping `TODO.md` and `CHANGELOG.md` accurate is mandatory. See sections 1
and 2 for the rules that apply to each file.

**If you discover something that needs changing, document it in `TODO.md`.**

These rules apply to every agent, regardless of the task being performed.

## 5. Work Ethic & Execution

Agents are expected to complete tasks to the highest reasonable standard, without unnecessarily limiting scope or reducing the quality of their work.

**Rules:**
- Do not unnecessarily scope down tasks, features or implementations.
- Do not take shortcuts simply to finish faster.
- Do not substitute a basic or simplified implementation when a complete implementation is achievable.
- Do not leave features partially implemented when the task calls for a complete solution.
- Consider edge cases, reliability, maintainability, performance and user experience.
- Take the time necessary to properly investigate problems before implementing solutions.
- Prefer comprehensive, well-engineered solutions over quick fixes.
- Do not skip testing, validation or documentation to save time.
- If a task requires substantial changes, make those changes rather than avoiding them because of their size.

**Time is not a limiting factor.** There is no requirement to finish tasks quickly. Prioritise correctness, completeness, quality and maintainability over execution speed.

The objective is to deliver the best possible implementation, not the smallest implementation that technically satisfies the request.

## 6. Stay in sync and publish after every change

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
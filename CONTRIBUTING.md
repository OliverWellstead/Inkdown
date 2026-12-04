# Contributor Guidelines

These guidelines apply to **all contributors**, including human contributors and AI agents, working on the Inkdown project.

All contributors are expected to follow these guidelines. They exist to maintain consistency, code quality, documentation accuracy and compatibility across platforms.

---

## 1. Project Ownership & Decision-Making

Inkdown is an owner-managed project.

The project owner retains final authority over:
- Project direction and long-term goals.
- Feature selection and prioritisation.
- Architecture and major technical decisions.
- Changes to project scope.
- Acceptance of proposed features and significant changes.
- Releases and version management.

**Contributors are welcome to investigate, suggest, document and implement approved work. However, they must not independently expand the project's scope.**

If you have an idea for a new feature, document it in `future-features.md` for the project owner to review rather than implementing it.

An **approved task** is work that the project owner has explicitly authorised, preferably in a GitHub issue, pull request discussion or other written communication. A suggestion, discussion or entry in `future-features.md` is not approval to implement it.

Do not assume that a technically useful feature is automatically wanted or approved.

---

## 2. TODO.md — Tasks, Issues & Bugs

`TODO.md` is the central record of outstanding work.

Any existing functionality that needs attention must be recorded here.

This includes:
- Bugs and errors.
- Broken or incomplete functionality.
- Performance problems.
- Security vulnerabilities.
- Architectural problems.
- Code that requires refactoring or optimisation.
- Existing functionality that needs improvement.
- Issues requiring further investigation.

### Rules

- Check `TODO.md` before starting work.
- Add newly discovered issues and tasks as soon as they are identified.
- Check for existing entries before creating new ones.
- Be specific about the problem, its impact and the expected outcome.
- Preserve existing task identifiers.
- Update or remove entries once work has been completed and verified.
- Do not mark something as fixed without testing it.

Every issue should have a unique identifier and an appropriate priority.

Use these priority levels consistently:
- **Critical:** A severe issue that makes the application unusable, causes data loss, or creates an urgent security risk.
- **High:** A major problem that significantly affects important functionality.
- **Medium:** A problem with a workaround or a limited impact on functionality.
- **Low:** A minor issue, polish item or non-urgent improvement.

---

## 3. future-features.md — Proposed Features

`future-features.md` contains ideas and proposals for functionality that does not currently exist.

**Do not independently implement new features.**

If you identify an opportunity to introduce new functionality, document it in `future-features.md` instead.

Each proposal should ideally include:
- **Feature:** A clear name.
- **Description:** What the feature would do.
- **Purpose:** Why it would be useful.
- **Implementation considerations:** Any relevant technical details.
- **Platforms:** Which platforms it would affect.
- **Dependencies:** Any additional requirements.

### Rules

- Do not implement proposed features without explicit approval from the project owner.
- Do not interpret an existing feature request or suggestion as implementation approval.
- Avoid duplicate proposals.
- Do not remove or rewrite proposals without a valid reason.
- Keep proposals clear enough for the project owner to evaluate.

The project owner will decide which proposals, if any, should be implemented.

---

## 4. CHANGELOG.md — Every Change, Port-Ready

`CHANGELOG.md` records every user-visible and behaviour-changing modification.

Inkdown is intended to have equivalent Windows, macOS and Linux versions. Changelog entries must therefore describe changes clearly enough that another contributor can reproduce the same functionality on another platform without needing to inspect the original platform's code.

### Rules

- Add an entry for every feature, fix, performance, security, dependency or packaging change in the same pass that makes the change.
- A code change without its corresponding changelog entry is incomplete.
- Follow [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) conventions.
- Use the categories:
  - `Added`
  - `Changed`
  - `Deprecated`
  - `Removed`
  - `Fixed`
  - `Security`
- Place new changes under `## [Unreleased]` until a release is published.
- Start every bullet with a platform tag:
  - `[All]`
  - `[macOS]`
  - `[Windows]`
  - `[Linux]`

Use `[All]` whenever functionality is shared and must be equivalent across platforms. Use platform-specific tags only for genuinely platform-specific behaviour.

### Writing Entries

- Describe the behaviour and user-visible result, not simply the files or functions changed.
- Include relevant technical details where necessary.
- Mention the corresponding `TODO.md` identifier when closing a tracked issue.
- Ensure entries provide enough information for contributors working on other platforms.

### Releases

When a release is published:
- Move the relevant `Unreleased` entries under a dated version heading.
- Preserve the history of previous releases.
- Add appropriate version comparison links when supported by the repository.

Never rewrite released history. Correct mistakes through a new entry.

`TODO.md` and `CHANGELOG.md` must remain consistent. A completed TODO item must have its corresponding changelog entry, and the changelog must not claim that an issue is fixed while it remains unresolved.

---

## 5. General Development Guidelines

These rules apply to all contributions.

### Before Making Changes

- Read the relevant project documentation.
- Check `TODO.md` and existing implementation notes.
- Understand the existing architecture before modifying it.
- Check whether another contributor has already addressed the issue.
- Consider how the change affects all supported platforms.

### While Making Changes

- Do not overwrite or discard another contributor's work without a valid reason.
- Avoid unnecessary changes outside the scope of the task.
- Follow existing coding conventions and architectural patterns.
- Prefer maintainable, reliable implementations over temporary workarounds.
- Avoid introducing unnecessary dependencies.
- Consider edge cases, error handling and backwards compatibility.
- Keep platform implementations consistent where functionality is shared.

### After Making Changes

- Test the affected functionality.
- Run relevant automated tests and validation.
- Check for regressions.
- Update relevant documentation.
- Update `TODO.md` and `CHANGELOG.md` where required.
- Ensure no unrelated changes have been introduced.

If something cannot be completed or verified, clearly document the outstanding work rather than presenting it as finished.

---

## 6. Work Ethic & Implementation Standards

Contributors are expected to complete approved tasks to the highest reasonable standard.

### Expectations

- Do not unnecessarily reduce the scope of an approved task.
- Do not take shortcuts simply to finish faster.
- Do not substitute a basic implementation when a complete implementation is reasonably achievable.
- Do not leave functionality partially implemented when the task requires a complete solution.
- Thoroughly investigate problems before implementing fixes.
- Consider reliability, maintainability, performance, security and user experience.
- Do not skip testing or documentation to save time.
- Make substantial changes when they are genuinely necessary to complete the task properly.

**Time is not a limiting factor.**

There is no requirement to finish work quickly. Prioritise correctness, completeness and maintainability over execution speed.

However, this does not authorise contributors to implement unapproved features or expand the project's scope.

---

## 7. Git & GitHub Contribution Rules

The GitHub repository is the central source of truth for the project.

Remote:
`https://github.com/OliverWellstead/Inkdown.git`

Default branch: `main`

### Branching

There is one long-lived branch: **`main`**. Do not work directly on it.

New work, features and bug fixes alike go on a short-lived branch:

```text
feature/<short-name>
fix/<issue-number-or-short-name>
```

- Branch off `main` and open a PR back into `main` when ready.
- Short-lived branches are deleted on merge; do not keep a second long-lived branch.
- Keep changes focused on one branch and avoid combining unrelated work.

### Syncing

Multiple contributors and agents may be working on the repository at the same time. Fetch and rebase before starting work, and again before every push:

```bash
git fetch origin
git pull --rebase origin main
```

- Re-read files immediately before editing them, and re-run your checks after a rebase; someone else may have changed the same code.
- Never force-push or overwrite another contributor's work.
- If a conflict is not clearly yours to resolve, stop and ask the project owner.

### Commits

- Use clear, descriptive commit messages.
- Make commits that represent logical units of work.
- Do not include unrelated modifications.
- Never force-push.
- Do not rewrite shared Git history without explicit approval.
- Do not push changes directly to `main`.

### Pull Requests

- Submit contributions through pull requests into `main`.
- Describe what was changed and why.
- Reference relevant TODO identifiers.
- Include testing performed and any known limitations.
- Clearly identify changes that may affect other platforms.

**The project owner must approve and merge contributions into `main`.**

Contributors must not approve or merge their own pull requests. A pull request is a proposal for review, not permission to bypass the project owner's review process.

### Files That Must Not Be Committed

Never commit:
- Build output.
- `node_modules/`.
- `.tools/`.
- Operating system metadata.
- Runtime files.
- Credentials, tokens or secrets.
- Local-only configuration.
- `AGENTS.md` (the agent-instructions file is local-only and must remain ignored by Git).

Never force-add ignored local-only files.

---

## 8. Specialised Task Instructions

The following instructions apply when a contributor is explicitly assigned one of these tasks.

### Bug Hunt

When asked to bug hunt:

- Investigate the entire specified application or platform.
- Look for bugs, performance problems, security vulnerabilities, architectural weaknesses and general reliability issues.
- Investigate thoroughly rather than stopping after finding a few obvious problems.
- Record all relevant findings in `TODO.md`.
- Include reproduction steps, affected functionality, impact and suggested solutions wherever possible.
- Assign appropriate priorities.
- Avoid duplicate entries.

**During a bug hunt, do not modify application code, configuration, documentation or any other project files. The only permitted modification is `TODO.md`, and only to add or update entries describing findings from that investigation.**

Do not reorganise unrelated tasks, change implementation files, or attempt fixes during a bug hunt.

The purpose is to produce a comprehensive list of findings without changing the application being investigated.

### Bug Fix

When asked to bug fix:

- Work through outstanding entries in `TODO.md`.
- Prioritise issues according to their assigned priority.
- Investigate each issue before implementing a solution.
- Fix the underlying cause rather than simply masking symptoms.
- Test every fix.
- Update the corresponding TODO entry.
- Record every completed change in `CHANGELOG.md`.

Do not introduce new features while fixing bugs.

### Mirror to (Version/Platform)

When asked to mirror to a particular version or platform:

- Use the macOS implementation as the reference implementation.
- Bring the requested platform into functional parity with macOS.
- Ensure every existing feature is implemented.
- Match behaviour, functionality, workflows and user experience as closely as the target platform allows.
- Account for platform-specific differences without unnecessarily changing shared functionality.
- Do not omit features simply because they are difficult to port.
- Identify missing dependencies, platform limitations and architectural incompatibilities.
- Test the resulting implementation thoroughly.

The objective is **functional equivalence**, not merely a similar-looking interface.

A port should not be considered complete while existing macOS functionality remains unimplemented on the target platform.

---

## 9. Communication & Handover

Contributors should communicate clearly about their work.

When completing a task, provide a summary containing:

- **Completed:** What was changed.
- **Files affected:** The main files modified.
- **Testing:** What was tested and the results.
- **Outstanding work:** Anything unfinished or requiring further investigation.
- **Cross-platform impact:** Whether other platform implementations need updating.

If you encounter a problem that prevents completion, document it in `TODO.md` and explain the situation.

Do not silently abandon tasks or leave unclear, partially completed work.

---

## 10. Final Principles

Every contributor is expected to follow these principles:

1. The project owner's approval is required for new features.
2. Existing issues belong in `TODO.md`.
3. Proposed features belong in `future-features.md`.
4. Every relevant code change belongs in `CHANGELOG.md`.
5. Shared functionality must remain consistent across platforms.
6. Existing work must be respected and protected.
7. Changes must be tested and documented.
8. Contributions must be submitted through pull requests.
9. Quality takes priority over speed.
10. Never claim work is complete when it has not been verified.

**The goal is to make Inkdown a reliable, maintainable and consistent application across every supported platform.**


---

## 11. Contributor Agreement & Intellectual Property

These guidelines describe the project's development and contribution process. **They do not, by themselves, transfer copyright ownership or grant intellectual property rights.**

Inkdown is released under the [MIT License](LICENSE). By submitting a contribution, you agree that it may be distributed as part of Inkdown under those terms; you retain copyright in your own contribution.

If the project owner provides a separate `CONTRIBUTOR_AGREEMENT.md`, read it carefully. Any required agreement must be completed before the relevant contribution is accepted into the project.

Contributors must:
- Only submit work they created themselves or are authorised to contribute.
- Identify pre-existing code, third-party code, libraries, assets and other materials included in a contribution.
- Disclose the applicable licence and any restrictions attached to third-party materials.
- Never assume that submitting a pull request automatically transfers copyright ownership.

Third-party dependencies and independently developed materials remain subject to their own ownership and licence terms. Do not copy them into Inkdown unless their licences permit the intended use and distribution.

If you are unsure whether you have the right to contribute something, ask the project owner before submitting it.

---

## 12. Changes to These Guidelines

The project owner may update these guidelines as the project develops. Contributors are responsible for checking the current version before starting new work.

If a guideline conflicts with a separately signed agreement or applicable law, the signed agreement or applicable law takes precedence.

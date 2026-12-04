# Code Workspace (macOS)

The macOS app includes a focused code workspace alongside the note editor. It is a project browser and runner, not a full IDE. The full macOS key list is on [Keyboard Shortcuts](Keyboard-Shortcuts.md).

## Opening it

- From the Notes toolbar, or **Code ▸ Open Code Workspace** (⌥⌘C).
- Choose a project folder once (**Code ▸ Open Project Folder…**, ⌥⌘O). The folder is remembered through a security-scoped bookmark, and open tabs reopen on the next launch.

## Editing

| Action | Shortcut |
| --- | --- |
| Save | ⌘S |
| Close tab | ⌘W |
| New file / new file tab | ⌘N, ⌘T |
| Run active file | ⌘R |
| Build project | ⌘B |
| Test project | ⌘U |
| Run project | ⇧⌘R |
| Stop the running tool | ⌘. |
| Source Control sheet | ⌃⌘G |

- The sidebar browses the project tree; files open in tabs.
- The editor highlights 20+ languages (Swift, Python, JavaScript, TypeScript, JSON, HTML, CSS, shell, Ruby, C, C++, Go, Rust, Java, Kotlin, YAML, TOML, SQL, XML, and more), shows line numbers, the current-line band and the caret position.
- Indentation: four-space Tab and Shift-Tab, auto-indent after `{`, `[`, `(`, and `:`.
- The platform find bar works inside the editor.
- The browser can create, rename and trash files and folders, and refresh the tree.

## Running

- **Single file:** ⌘R runs the active file with the matching interpreter for Swift, Python, JavaScript, shell, Ruby, Go or Java. Output streams into the panel with the exit status, and the process can be stopped.
- **Whole project:** the app detects Swift Package, Node, Rust, Make or Python projects from their root manifests and runs fixed Build / Test / Run presets, streaming output into the same panel.
- Compiled languages such as C, C++, Rust, Kotlin and TypeScript need their project build command; single-file Run only covers interpreted languages.

## Source Control

The **Source Control** sheet lists working-tree Git changes with staged and untracked badges, refreshes without blocking the editor, and shows the selected file’s diff. A folder outside a Git repository reports that instead of an empty list.

It is read-only: it cannot stage, commit or switch branches.

## Limits

- Fixed project presets — no custom run configurations, arguments or environments.
- No integrated terminal, debugger or language-server completion/diagnostics.
- The project tree stops after 20,000 files and skips build and dependency folders.
- Files above 5 MB are not opened.
- At most 40 tabs stay open.
- Markdown files open as plain text here; `.inkdown` notes keep using the note canvas.
- Edits save only when Save is chosen, and a file changed by another program is not reloaded automatically.

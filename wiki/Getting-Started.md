# Getting Started

## Requirements

| Edition | Requirements |
| --- | --- |
| macOS | macOS 14 Sonoma or newer, Apple silicon. A Swift 6 toolchain is needed only to build from source. |
| Windows | Windows 10 1809+ or Windows 11, x64 or x86. Published builds are self-contained — no .NET runtime needed. |
| Linux | Rust 1.80+, a C toolchain, `pkg-config`, X11/Wayland development headers and OpenGL drivers. |
| Web | Node.js and npm (development only); the built app runs in a modern browser. |

## Install

### macOS

Download the disk image from [Releases](https://github.com/OliverWellstead/Inkdown/releases/download/v0.1.3/Inkdown-0.1.3-macOS.dmg), open it and drag **Inkdown** into Applications.

To build it yourself, see [Building and Testing](Building-and-Testing.md).

### Windows

Download `Inkdown-0.1.2-Setup.exe` from [Releases](https://github.com/OliverWellstead/Inkdown/releases). One setup serves x64 and x86: it installs the build that matches the machine, per user, with no administrator prompt.

SmartScreen may say “Windows protected your PC” because local builds are unsigned; choose **More info → Run anyway**. Release builds can be signed through the repository’s SignPath wiring (see [Releases](Releases.md)).

Portable zips (x64 and x86) need no installer: extract and run `Inkdown.exe`. Nothing is written outside that folder except the vault and settings.

### Linux

The Linux port is under development. Build from source:

```bash
cd inkdown-linux
cargo build --release --locked
./target/release/inkdown
```

An AppImage build script and an install script live in `inkdown-linux/packaging/`; see [Building and Testing](Building-and-Testing.md).

### Web

The browser edition is under development:

```bash
cd inkdown-web
npm install
npm run dev
```

## Your first note

Inkdown opens a vault (a folder of `.inkdown` files). The default vault is:

| Platform | Vault | Settings |
| --- | --- | --- |
| macOS | `~/Documents/Inkdown` | app preferences |
| Windows | `%USERPROFILE%\Documents\Inkdown` | `%APPDATA%\Inkdown` |
| Linux | `$INKDOWN_VAULT`, else `~/Documents/Inkdown` | `~/.config/inkdown/` |
| Web | browser `localStorage` | browser profile |

On macOS, **Settings** can open another folder, copy the current library into an empty folder, and switch between recent vaults without relaunching.

Type on the page: Markdown typesets in place as you write. Use the toolbar or menus to add graphs, charts, images, ink and text boxes. Notes autosave.

## What lives in a vault

```text
Vault/
  Note.inkdown              one readable JSON document per note
  Folder/Another.inkdown    folders map to vault subfolders
  images/                   pasted and imported images
  .trash/                   deleted notes
  .backups/                 timestamped save backups (up to five)
  .versions/                version history and named milestones
  .templates/               note templates
```

The web edition stores the same document shape in `localStorage`, with file export/import for moving notes. The JSON fields inside each note are specified in [Document Format](Document-Format.md).

## Moving between editions

macOS, Windows and Linux share the `.inkdown` document shape, so a vault copied between them opens without conversion. The browser edition can export and import the same files.

## Try the demo

`demo/` in the repository is a self-contained vault that exercises every object type: open it in the app to explore features without touching your own notes.

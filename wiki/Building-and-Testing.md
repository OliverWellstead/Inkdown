# Building and Testing

Commands assume you are in the repository root.

## macOS

Requirements: macOS 14+, a Swift 6 toolchain (Command Line Tools are enough; Xcode is not required), network access on the first build for SwiftPM dependencies (SwiftMath, swift-markdown-engine).

```bash
cd inkdown-mac
swift run Inkdown                # development build from SwiftPM
bash scripts/package.sh          # build build/Inkdown.app
open build/Inkdown.app
bash scripts/package-dmg.sh      # build build/Inkdown.dmg
bash scripts/test.sh             # whole test suite
```

- `scripts/test.sh` runs the suite in batches of 20 tests. On a Mac with only the Command Line Tools, swift-testing’s runner can exit before a large parallel batch finishes: `swift test` prints no summary and returns 0 while tests are still starting. Batches always complete and report a real exit status.
- To run a single suite directly, use `swift test --filter <name>`; check that the output ends with `Test run with … passed`, not just exit code 0.
- Packaging signs ad-hoc by default. For distribution set `DEVELOPER_ID_APPLICATION="Developer ID Application: …"`; `package.sh` then signs with the hardened runtime and seals resource bundles. `NOTARY_PROFILE` makes `package-dmg.sh` notarize and staple the DMG and write its SHA-256.
- `ENABLE_APP_SANDBOX=1 bash scripts/package.sh release` builds a sandboxed app.

Tests live in `inkdown-mac/Tests/InkdownCoreTests` and cover the model, Markdown, graphs, charts, export, versions, image markup, the code workspace and a serialized `Performance` suite.

## Windows

Requirements: Windows 10 1809+/11 and the .NET 8 SDK.

```powershell
cd inkdown-windows
dotnet test tests/Inkdown.Core.Tests/Inkdown.Core.Tests.csproj

# One-command verification: x64 + x86 builds, tests, keyboard harness,
# 32-bit PE checks, launches, unsigned installer, silent install, SHA-256.
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/verify-windows.ps1
```

- `-NoInstall` stops after the installer build; `-Quick` stops after the launches.
- `scripts/build-installer.ps1` builds the Inno Setup installer; signing is driven by environment variables (`INKDOWN_SIGN_COMMAND`, `INKDOWN_SIGNTOOL`, `INKDOWN_SIGN_CERTIFICATE`, …) described in [docs/code-signing.md](../docs/code-signing.md).
- The silent install writes only `%LOCALAPPDATA%\Programs\Inkdown` and leaves notes and settings untouched.

## Linux

Requirements: Rust 1.80+, C toolchain, `pkg-config`, X11 and Wayland development headers, OpenGL drivers.

```bash
cd inkdown-linux
cargo build --release --locked
cargo test -p inkdown-core
cargo build -p inkdown           # native UI crate
./packaging/build-appimage.sh    # AppImage under build/
./packaging/install.sh           # honours PREFIX and DESTDIR
```

## Web

```bash
cd inkdown-web
npm install
npm run dev       # development server
npm run build     # typecheck + build dist/
npm run preview   # serve the production build
npm test          # Vitest: parser, renderer, math, library, UI smoke tests
```

## Continuous integration

| Workflow | Trigger | What it does |
| --- | --- | --- |
| `.github/workflows/rust.yml` | push / PR to `main` | Builds `inkdown-linux` and runs `cargo test` |
| `.github/workflows/release-windows.yml` | tags `v*`, manual dispatch | Builds and tests the Windows app, builds the installer, supports SignPath signing, uploads artifacts |

macOS and web builds are not currently automated in CI; their checks run from the scripts above.

## Before you push

1. Run the checks for the edition you changed (see above).
2. Run `bash wiki/scripts/check.sh` so the wiki version table is current and its links, anchors and Home navigation validate.
3. Update `CHANGELOG.md`, `TODO.md` and any affected wiki page (see [Wiki Maintenance](Maintenance.md)).

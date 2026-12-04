# Releases

Each edition is versioned independently: macOS 0.1.0, Windows 0.1.2, Linux 0.1.1 and Web 0.1.1 at the time of writing. [Home](Home.md) shows the current numbers, generated from each edition’s manifest.

## Version locations

| Edition | Manifest |
| --- | --- |
| macOS | `inkdown-mac/Info.plist` (`CFBundleShortVersionString`, `CFBundleVersion`) |
| Windows | `inkdown-windows/src/Inkdown.Windows/Inkdown.Windows.csproj` (`<Version>`) |
| Linux | `inkdown-linux/Cargo.toml` (`version`) |
| Web | `inkdown-web/package.json` (`version`) |

After bumping one, run `python3 wiki/scripts/refresh-status.py` to update the wiki table.

## Changelog rules

From [CONTRIBUTING.md](../CONTRIBUTING.md):

- Every user-visible or behaviour-changing edit gets an entry in `CHANGELOG.md` in the same pass.
- Start each bullet with `[All]`, `[macOS]`, `[Windows]` or `[Linux]`, and describe behaviour well enough for another edition to implement it.
- New work lives under `## [Unreleased]`; when releasing, move the entries under a dated version heading.
- Never rewrite released history; correct mistakes with a new entry.
- `TODO.md` and `CHANGELOG.md` must agree: a closed TODO item has a changelog entry, and the changelog must not claim unfinished work is fixed.

## Release checklist

1. **Verify** the edition: run its tests and a smoke launch (`scripts/test.sh`, `verify-windows.ps1`, `cargo test`, `npm test`).
2. **Bump** the version in the manifest above.
3. **Changelog**: move the relevant `Unreleased` entries into a dated version section.
4. **Build** the artifacts:
   - macOS: `bash scripts/package.sh` then `bash scripts/package-dmg.sh`.
   - Windows: `scripts/build-installer.ps1` (CI also builds it from a `v*` tag).
   - Linux: `packaging/build-appimage.sh`.
   - Web: `npm run build`.
5. **Sign** where configured (see below).
6. **Tag** the release (for example `v0.1.0` for macOS, `v0.1.2-windows` for Windows) and attach the artifacts.
7. **Refresh the wiki**: `python3 wiki/scripts/refresh-status.py`, then commit.

## macOS signing and notarization

- Set `DEVELOPER_ID_APPLICATION="Developer ID Application: …"` when packaging; the script signs with the hardened runtime and seals resource bundles.
- Set `NOTARY_PROFILE` to a `notarytool` keychain profile; `package-dmg.sh` notarizes and staples the DMG and writes `build/Inkdown.dmg.sha256`.
- Without those variables the build is ad-hoc signed and intended for local use.
- `ENABLE_APP_SANDBOX=1 bash scripts/package.sh release` builds a sandboxed variant.

## Windows signing

Windows builds are produced by CI and signed there, never by hand from an unverified build.

- `.github/workflows/release-windows.yml` runs on `v*` tags and manual dispatch: it tests, builds the installer, optionally signs and verifies, and uploads artifacts.
- Free signing is wired for [SignPath Foundation](https://signpath.org/): the repository owner applies at [signpath.org/apply](https://signpath.org/apply), then configures the secrets/variables in [docs/code-signing.md](../docs/code-signing.md).
- [docs/signpath-checklist.md](../docs/signpath-checklist.md) is the ordered activation checklist; [docs/code-signing-policy.md](../docs/code-signing-policy.md) records roles, build process and the privacy statement.
- Local unsigned builds trigger SmartScreen: **More info → Run anyway**.

## Artifacts

| Edition | Outputs |
| --- | --- |
| macOS | `build/Inkdown.app`, `build/Inkdown.dmg`, `build/Inkdown.dmg.sha256` |
| Windows | Installer `.exe` plus x64/x86 zips and checksums under `release/` (signing via CI) |
| Linux | AppImage under `build/`, `install.sh` installs to `PREFIX` |
| Web | `inkdown-web/dist/` |

`build/`, `release/` and `archive/` are git-ignored; regenerate them from the scripts at any time.

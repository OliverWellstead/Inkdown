# Code signing policy

Free code signing provided by [SignPath.io](https://about.signpath.io/), certificate by [SignPath Foundation](https://signpath.org/).

Inkdown's Windows releases are built from this repository by GitHub Actions and signed from that automated build; binaries are never signed by hand from an unverified build.

## Roles

- **Authors and committers:** the repository maintainers listed under [repository collaborators](https://github.com/OliverWellstead/Inkdown/graphs/contributors). They may change source code and build scripts.
- **Reviewers:** the same maintainers. Every pull request from someone outside that group is reviewed by a maintainer before it is merged.
- **Approvers:** the repository owner, [@OliverWellstead](https://github.com/OliverWellstead). Each signing request is approved by the owner before release signing runs.

## Build and signing process

- Release builds are produced by `.github/workflows/release-windows.yml` from the tagged commit, not from a developer machine.
- Signing happens on that CI build. With SignPath, the finished installer artifact is submitted from the workflow and signed in SignPath's HSM-backed service after the owner approves the request. When a certificate or cloud signer is configured instead, `inkdown-windows/scripts/build-installer.ps1` signs and verifies Inkdown's own binaries and the installer during the build.
- The release artifact is `release/Inkdown-<version>-Setup.exe`; its `.sha256` file is generated after signing, so it always describes the bytes that are published.
- The installer carries `ProductName=Inkdown` and the release version in its version information.

## Privacy

Inkdown is a local-first notebook. It does not transfer any information to other networked systems unless specifically requested by the user or the person installing or operating it: there is no telemetry, no account, and no network access for writing. Documents, settings, and session data stay on the machine in the folder the user chooses.

Bundled third-party components keep their own licences; see [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md). Signing covers Inkdown's own binaries, not third-party runtime DLLs included in the package.

## Related

- [Code signing guide](code-signing.md) — how to obtain and apply a certificate.
- [Release workflow](../.github/workflows/release-windows.yml) — the build that produces the signed artifacts.

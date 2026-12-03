# Inkdown for Windows 0.1.2

Released 2026-12-03 · Windows 10/11 · x64 and x86 in one per-user installer.

## Download

- `Inkdown-0.1.2-Setup.exe` — 58.5 MB
- SHA-256: `5b29530f1e2533f1231ee666f22af31ec594994a0a3f3ebd40da00f51b9881c0`

The suggested tag is `v0.1.2-windows` and the asset name is
`Inkdown-0.1.2-Setup.exe`, matching the README links. The installer is
**unsigned** until the owner completes the SignPath checklist in
[signpath-checklist.md](signpath-checklist.md); publish it only after the signed
artifact comes out of the release workflow if signatures are required.

## Highlights

- **Large-note editing is fast.** Page rebuilds keep their controls and
  reposition them in place; only the edited paragraph is measured again. The
  headless harness measures a one-paragraph edit at ~1.2 ms for 400 paragraphs,
  ~5 ms for 1,000, ~12 ms for 2,000 and ~15 ms for 5,000 (previously ~207 ms at
  400 and ~176 ms at 5,000). Cold opening 5,000 paragraphs takes ~385 ms and
  ~462 MB of managed memory, so extremely large notes still have a one-time load
  cost.
- **Windows shortcuts match macOS** where the command exists: graph, trash,
  export, group/ungroup ink, duplicate, insert graph, import notes, dialog
  `Ctrl+W`, Alt-arrow nudging/resizing, and focus-aware routing that leaves text
  editing keys to the editor and arrows to a focused sidebar row.
- **The window and page layout are stable**: the window is clamped to the
  monitor work area, paragraph spacing and list rows no longer collide, and the
  startup crash that left named controls null is fixed.
- **Both architectures ship in one installer**, installed per user under
  `%LOCALAPPDATA%\Programs\Inkdown` with no administrator prompt, plus Start-menu
  and uninstall entries.

## Install

1. Download `Inkdown-0.1.2-Setup.exe`.
2. Run it and follow the wizard. Windows may show a SmartScreen prompt while the
   installer is unsigned and the publisher has no reputation yet.
3. Start **Inkdown** from the Start menu.

## Verify

```powershell
Get-FileHash .\Inkdown-0.1.2-Setup.exe -Algorithm SHA256
# 5B29530F1E2533F1231EE666F22AF31EC594994A0A3F3EBD40DA00F51B9881C0

(Get-Item .\Inkdown-0.1.2-Setup.exe).VersionInfo |
  Format-List FileVersion, ProductVersion, ProductName
# 0.1.2.0, 0.1.2, Inkdown

Get-AuthenticodeSignature .\Inkdown-0.1.2-Setup.exe | Format-List Status
# NotSigned until the SignPath signing steps are enabled
```

Build checks for this release: `dotnet test` 55/55; the 65-check headless
shortcut/layout harness passes; the x64 and x86 payloads and Inno Setup
installer compile, and the setup reports FileVersion 0.1.2.0.

## Known limits

See the Windows edition's Known limits in [CHANGELOG.md](../CHANGELOG.md). The
installer still has no fully tested upgrade-in-place path, Mermaid support covers
flowcharts/graphs and sequence diagrams, and a physical 32-bit Windows install
has not been tested.

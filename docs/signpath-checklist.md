# SignPath owner checklist

This is the short, ordered version of [code-signing.md](code-signing.md) for the
repository owner. **Nothing has been submitted yet.** The workflow and documents
are ready; the steps below are the ones only the owner can perform.

Definition of done: the `inkdown-windows-installer` artifact downloaded from a
GitHub Actions run contains `Inkdown-<version>-Setup.exe` whose Authenticode
signature is `Valid`, issued through **SignPath Foundation**, with a `.sha256`
that matches the signed bytes.

## 0. Merge the prepared branch first

The signing workflow lives in PR
[#7](https://github.com/OliverWellstead/Inkdown/pull/7). Merge it to `main` before
tagging a release, otherwise the repository being tagged has no SignPath step.
Verify that `.github/workflows/release-windows.yml` on `main` contains
`signpath/github-action-submit-signing-request@v3`.

## 1. Accounts and MFA

1. Sign in at <https://app.signpath.io> with the GitHub account that owns
   `OliverWellstead/Inkdown`.
2. Enable MFA on that GitHub account and on SignPath. SignPath Foundation
   requires MFA for every team member.
3. Confirm you can approve releases in SignPath — the same person can be author,
   reviewer and approver for a solo project, but the roles must be named in
   [code-signing-policy.md](code-signing-policy.md).

## 2. Apply to SignPath Foundation

Open <https://signpath.org/apply> and submit the application. Copy-ready answers:

| Field | Value |
| --- | --- |
| Project | Inkdown |
| Repository | `https://github.com/OliverWellstead/Inkdown` |
| Licence | MIT (`https://github.com/OliverWellstead/Inkdown/blob/main/LICENSE`) |
| Release page | `https://github.com/OliverWellstead/Inkdown/releases` |
| Build system | GitHub Actions, `.github/workflows/release-windows.yml` |
| Artifact to sign | `Inkdown-<version>-Setup.exe` built by that workflow |
| Certificate | SignPath Foundation certificate (not bring-your-own) |
| Code signing policy | `https://github.com/OliverWellstead/Inkdown/blob/main/docs/code-signing-policy.md` |

Project description to paste:

> Inkdown is a local-first mathematical notebook for macOS, Windows, Linux and
> the web, MIT-licensed and built from
> https://github.com/OliverWellstead/Inkdown. The Windows edition is C# 12/.NET
> 8/Avalonia; GitHub Actions builds it on a windows-latest runner with Inno Setup
> and produces one per-user installer for x64 and x86,
> `Inkdown-<version>-Setup.exe`, which is the artifact to be signed. The app has
> no account, telemetry or network requirement for writing; notes stay on the
> user's disk. Roles and the privacy statement are published in the project's
> Code signing policy.

Application review is human. If SignPath asks for the exact artifact, point at
the latest Windows release and the workflow run that produced it.

## 3. Configure the project after approval

In SignPath, with the open-source subscription on the organisation:

1. Copy the **organisation ID** from the organisation settings; it becomes
   `SIGNPATH_ORGANIZATION_ID`.
2. Create/verify the project with slug **`inkdown`**, linked to the GitHub
   repository. Add GitHub as a trusted build system and install/authorise the
   SignPath GitHub App for this repository.
3. Create the artifact configuration **`inkdown-installer`**:
   - start at the ZIP root (`<zip-file>`);
   - include the setup executable, normally `Inkdown-*-Setup.exe` (if SignPath
     displays the archived path, use `release/Inkdown-*-Setup.exe`);
   - do not try to sign the compressed payload inside Inno Setup.
4. Create the signing policy **`release-signing`**:
   - require manual approval for every request;
   - enable origin verification;
   - allow the `main` branch (and any release branches you actually use);
   - keep a separate `test-signing` policy if you want dry runs.
5. Create an API token for a user who is a submitter on `release-signing`. Store
   it only in GitHub, never in the repository.

## 4. Add the GitHub secret and variables

Repository → **Settings → Secrets and variables → Actions**:

Secret:

| Name | Value |
| --- | --- |
| `SIGNPATH_API_TOKEN` | the token from step 3 |

Variables:

| Name | Value |
| --- | --- |
| `SIGNPATH_ORGANIZATION_ID` | organisation ID from SignPath |
| `SIGNPATH_PROJECT_SLUG` | `inkdown` |
| `SIGNPATH_SIGNING_POLICY_SLUG` | `release-signing` |
| `SIGNPATH_ARTIFACT_CONFIGURATION_SLUG` | `inkdown-installer` |

The workflow skips signing while `SIGNPATH_ORGANIZATION_ID` is unset, so an
incomplete setup still produces the unsigned installer rather than failing.

## 5. Produce the first signed release

1. Run **Actions → Windows release → Run workflow** on `main` once as a test, or
   push a new `v*` tag. For this release use **`v0.1.2-windows`**: macOS already
   owns `v0.1.2`, and the README links expect the `-windows` tag. The tag must
   point at a commit on an allowed branch.
2. The job builds the unsigned installer, uploads it, submits the signing
   request, and waits up to one hour.
3. Open the signing request in SignPath and approve it.
4. When the job finishes, download the **`inkdown-windows-installer`** artifact.
   It contains the signed `Inkdown-<version>-Setup.exe` and its regenerated
   `.sha256`.
5. The workflow does not create a GitHub Release. Attach the downloaded installer
   and checksum to the release yourself, and say in the notes that it is signed
   by SignPath Foundation.

## 6. Verify the signature

On Windows, with the downloaded installer:

```powershell
Get-AuthenticodeSignature .\Inkdown-0.1.1-Setup.exe |
  Format-List Status, StatusMessage, SignerCertificate
```

`Status` must be `Valid` and the signer should be **SignPath Foundation**. With
the Windows SDK installed:

```powershell
signtool verify /pa /v Inkdown-0.1.1-Setup.exe
```

Also compare the published `.sha256` with the signed file:

```powershell
(Get-FileHash .\Inkdown-0.1.1-Setup.exe -Algorithm SHA256).Hash.ToLowerInvariant()
```

Do not reuse a checksum from an unsigned build. Signing changes the bytes.

## 7. If something goes wrong

| Symptom | Cause and fix |
| --- | --- |
| Signing step is skipped | `SIGNPATH_ORGANIZATION_ID` is unset; add the variable and rerun. |
| `401`/`403` from SignPath | Token is missing, expired, or its user is not a submitter on `release-signing`. |
| Artifact not found / no matching file | Artifact configuration does not match the ZIP contents; check the root and the `Inkdown-*-Setup.exe` path. |
| Request waits or times out | Approve it in SignPath within the one-hour wait; rerun after approval. |
| Signature is invalid after download | You downloaded the unsigned `inkdown-windows-unsigned` artifact or an old installer; use `inkdown-windows-installer`. |
| Signature valid but SmartScreen still warns | Expected for a new publisher/release; reputation accumulates across signed releases. |

SignPath can decline an application or pause a certificate for a policy
violation. Paid alternatives (Azure Artifact Signing, a commercial OV/EV
certificate) are described in [code-signing.md](code-signing.md).

## 8. What has already been automated

- The release workflow builds x64 and x86 and the unsigned installer.
- It uploads the setup for SignPath, submits it, waits for approval, replaces it
  with the signed copy, and regenerates the SHA-256.
- The signing path stays disabled until the variables above exist.
- The Code signing policy and privacy statement are published and linked from
  the README.

Nothing is signed yet, and no agent can create the SignPath account, complete the
identity/MFA checks, or approve a signing request.

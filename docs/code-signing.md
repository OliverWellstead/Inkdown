# Code signing for Inkdown on Windows

This page is the certificate path for Inkdown's Windows builds: what removes the
"Windows protected your PC" prompt, how to obtain a certificate, and how the
repository signs its installers once you have one.

Everything in the first half is **yours to do**: signing up, proving your
identity, paying, and approving each release cannot be done by an agent or by
the build. The second half is already implemented in this repository; it only
needs credentials.

## 1. What signing does, and what it does not do

- **A self-signed certificate changes nothing on other machines.** Windows only
  trusts certificates chained to a public root, so a self-signed build still
  shows an unknown publisher and still trips SmartScreen.
- **A real certificate is the start of trust, not the end.** Microsoft's current
  guidance is that every non-Store binary begins with no SmartScreen reputation.
  Reputation is built from the file hash and, for signed files, from the
  publisher certificate, so signing every release with the same identity lets
  trust carry forward instead of resetting with each new hash. Extended
  Validation (EV) certificates no longer skip the prompt on their own. Expect
  the first downloads of a new release to prompt even when signed.
- **The Microsoft Store takes a different route entirely.** A Store-installed
  MSIX is re-signed by Microsoft, so users never see the prompt. That is a
  distribution change, not a certificate purchase, and it is the only option
  that guarantees no warning on first install.
- **Antivirus detections are a separate problem.** A signature makes false
  positives less likely over time but does not override a scanner's verdict. If
  Defender flags a build, report the file at
  <https://www.microsoft.com/en-us/wdsi/filesubmission>; that is handled by
  Microsoft's malware analysts, not by a certificate.

So the realistic goal is: remove "Unknown publisher", attribute the app to a
verifiable identity, and accumulate SmartScreen reputation release by release.

## 2. Routes at a glance

| Route | Cost | Publisher users see | Who can use it | CI signing |
| --- | --- | --- | --- | --- |
| **SignPath Foundation** | Free for eligible OSS | `SignPath Foundation` | OSI-licensed, maintained, already-released projects | Yes, from a verified CI build, with a human approval per release |
| **Azure Artifact Signing** (formerly Trusted Signing) | $9.99/month (Basic, 5,000 signatures) | Your validated legal name | Organisations in the US, Canada, EU, UK, Australia, NZ, Japan, South Korea, Singapore, Switzerland, Norway, Israel; individuals in the US and Canada | Yes, no hardware token |
| **OV/EV certificate** | Roughly $150–500/year | Your legal name or company | Anyone who passes the CA's identity checks | Only through the issuer's cloud HSM, or a runner with the token attached |

For Inkdown, which is MIT-licensed, already released, and built in GitHub
Actions, **SignPath Foundation is the recommended route**: it costs nothing, and
the build integration is designed for exactly this shape of project.

## 3. SignPath Foundation (free, recommended)

> **Status in this repository:** the release workflow is already wired for
> SignPath (upload unsigned, sign, replace the installer, recompute its hash).
> Nothing has been submitted, because the application needs the repository
> owner's GitHub and SignPath accounts, MFA, and the owner's approval on every
> signing request. An account without write access to the repository cannot
> complete this route.

### 3.1 Check eligibility first

These are SignPath Foundation's published conditions; Inkdown meets the licence,
release, documentation, and uninstall ones today:

- An OSI-approved licence with no commercial dual licensing. Inkdown is MIT.
- No proprietary or closed components. Every shipped DLL is open source; the
  .NET runtime and Avalonia/SkiaSharp are system/third-party libraries, which
  may be included in a signed package.
- Actively maintained and already released in the form to be signed. This is why
  an existing GitHub Release matters.
- Functionality documented on the download page or store entry. The README
  covers this.
- Only your own binaries, built from your own repository.
- No malware, no hacking/exploit tooling, no privacy-compromising behaviour;
  uninstall must be provided. Inkdown is local-only with an uninstaller.
- Multi-factor authentication for every team member on both GitHub and SignPath.
- Named **authors** (committers), **reviewers** (review every outside PR), and
  **approvers** (approve each signing request) — see
  [code-signing-policy.md](code-signing-policy.md).
- A **Code signing policy** on the project's home page, using that exact phrase,
  with the required attribution line, the role holders, and a privacy statement.
  Both live in this repository and are linked from the README.
- Artifact metadata, if you enforce it: the setup carries `ProductName=Inkdown`
  and the release `ProductVersion`, but the app and Core assemblies carry their
  own assembly metadata (`Inkdown.Core.dll` still reports `Inkdown.Core` /
  `1.0.0`). SignPath's metadata restriction is optional; enable it only for
  files that really share a product name and version.
- Each release is approved manually, and binaries must be built verifiably from
  source in CI.

Be aware of the soft condition: SignPath signs under its own name, so it accepts
projects with some verifiable reputation. A brand-new repository with no
downloads may be declined; a released project with real users is the target
audience.

### 3.2 Apply

1. Create an account at <https://signpath.io> (GitHub sign-in is offered) with
   MFA enabled.
2. Use the application form linked from <https://signpath.org/apply>.
3. Submit, at minimum:
   - Project name: `Inkdown`.
   - Repository: `https://github.com/OliverWellstead/Inkdown`.
   - Licence: MIT, with the `LICENSE` link.
   - The released artifact you want signed: the latest
     `https://github.com/OliverWellstead/Inkdown/releases/...` entry and its
     release binaries.
   - The CI workflow that produces them:
     `.github/workflows/release-windows.yml`.
   - A one-paragraph description of the app and its download page (README).
   - Confirmation that you own the repository and its build scripts, that there
     is no proprietary component, and that you are applying for the
     **SignPath Foundation certificate** rather than bringing your own.
   - Your Code signing policy link:
     `https://github.com/OliverWellstead/Inkdown/blob/main/docs/code-signing-policy.md`.
   - Who fills each role (author/reviewer/approver).
4. Expect a human review. They may ask which artifacts are signed, how releases
   are approved, and whether builds are reproducible from the tagged commit.

Copy-ready description:

> Inkdown is a local-first mathematical notebook for macOS, Windows, Linux and
> the web, MIT-licensed and built from https://github.com/OliverWellstead/Inkdown.
> The Windows edition is C# 12/.NET 8/Avalonia; GitHub Actions builds it on a
> windows-latest runner with Inno Setup and produces a single per-user installer
> for x64 and x86, `Inkdown-<version>-Setup.exe`, which is the artifact we want
> signed. The app has no account, telemetry or network requirement for writing;
> notes stay on the user's disk. Roles and the privacy statement are published in
> the Code signing policy at
> https://github.com/OliverWellstead/Inkdown/blob/main/docs/code-signing-policy.md.

### 3.3 Set up the project after approval

In SignPath, with the OSS subscription attached to your organisation:

1. **Project**: name `Inkdown`, slug e.g. `inkdown`, repository URL set to the
   GitHub repository. Add GitHub as a trusted build system.
2. **Artifact configuration**: upload one built `Inkdown-0.1.1-Setup.exe` as the
   sample. SignPath signs the files contained in the artifact you submit, so for
   this repository the signed file is the setup executable itself. Inno's
   payload is compressed inside it, and the nested `Inkdown.exe`/DLLs cannot be
   signed that way. If you also want the loose payload binaries signed (for the
   portable zips), submit a zip of `build/windows/` and include `Inkdown.exe`
   and `Inkdown*.dll` from it. Do not enforce a single product-name metadata
   restriction over the payload unless the assemblies are standardised first.
3. **Signing policies**: create `release-signing` with origin verification on
   and allowed branches limited to `main` (and `release/*` if you use them).
   Keep a separate `test-signing` policy for dry runs.
4. **API token**: create a token for a user who is a submitter on
   `release-signing`.
5. **GitHub**: add the token as the secret `SIGNPATH_API_TOKEN`, and these
   repository variables (Settings → Secrets and variables → Actions → Variables):
   - `SIGNPATH_ORGANIZATION_ID` — the organisation ID from SignPath.
   - `SIGNPATH_PROJECT_SLUG` — e.g. `inkdown`.
   - `SIGNPATH_SIGNING_POLICY_SLUG` — e.g. `release-signing`.
   - `SIGNPATH_ARTIFACT_CONFIGURATION_SLUG` — e.g. `inkdown-installer`.

   The release workflow skips signing while `SIGNPATH_ORGANIZATION_ID` is unset,
   so tag builds keep producing the unsigned installer until everything exists.

### 3.4 Wire the GitHub Action

SignPath signs **after** the build has finished, in SignPath's HSM-backed
service, with a human approval per request. That means it does **not** sign the
payload binaries before Inno Setup packs them — by the time SignPath sees the
artifact, the setup is already compressed. What gets a signature on this route
is the artifact you submit: `release/Inkdown-<version>-Setup.exe`, plus the loose
payload binaries only if you also submit them as a separate artifact.

The `-SignCommand` / `-SignTool` mode in section 6 (a signer running inside the
build) is a different mechanism and is **not** how SignPath works. With SignPath,
build unsigned (no `INKDOWN_SIGN_*` secrets) and let the action sign.

`.github/workflows/release-windows.yml` implements this already:

1. Build the unsigned installer with `build-installer.ps1`.
2. Upload `release/Inkdown-<version>-Setup.exe` as a workflow artifact (SignPath
   checks that the bytes came from a GitHub-hosted build).
3. Submit it with `signpath/github-action-submit-signing-request@v3`, waiting for
   the owner's approval in SignPath.
4. Copy the signed installer back over `release/`, regenerate its `.sha256` from
   the signed bytes, and upload the final artifact.

The artifact configuration must therefore start at `<zip-file>` (GitHub stores
workflow artifacts as ZIPs) and target the setup executable, e.g.
`Inkdown-*-Setup.exe`. Inno compresses the payload inside the setup, so nested
`Inkdown.exe`/DLLs are not individually signed on this route.

The workflow has no SignPath step yet, because the project slug and policy only
exist after approval. Once approved, replace the final upload step with:

```yaml
- name: Upload unsigned installer
  id: upload
  uses: actions/upload-artifact@v4
  with:
    path: release/Inkdown-*-Setup.exe

- name: Sign with SignPath
  uses: signpath/github-action-submit-signing-request@v3
  with:
    api-token: ${{ secrets.SIGNPATH_API_TOKEN }}
    organization-id: ${{ vars.SIGNPATH_ORGANIZATION_ID }}
    project-slug: inkdown
    signing-policy-slug: release-signing
    github-artifact-id: ${{ steps.upload.outputs.artifact-id }}
    wait-for-completion: true
    output-artifact-directory: release/signed

- name: Recompute checksum of the signed setup
  shell: pwsh
  run: |
    Get-ChildItem release/signed -Filter "Inkdown-*-Setup.exe" | ForEach-Object {
      $hash = (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
      "$hash  $($_.Name)" | Set-Content "$($_.FullName).sha256" -Encoding ASCII
    }

- name: Upload signed installer
  uses: actions/upload-artifact@v4
  with:
    name: inkdown-windows-installer-signed
    path: |
      release/signed/Inkdown-*-Setup.exe
      release/signed/Inkdown-*-Setup.exe.sha256
```

The checksum has to be regenerated: the `.sha256` written by the unsigned build
describes the unsigned bytes, and publishing it beside the signed setup would be
wrong.

### 3.5 What users will see

The publisher is **SignPath Foundation**, not your name — that is the trade for a
free certificate issued to a foundation. Every release needs an approval in the
SignPath UI before it is signed, and a violated policy can get the certificate
paused or revoked.

## 4. Azure Artifact Signing (paid)

Choose this if you want the certificate in your own legal name and you meet the
eligibility rules.

### 4.1 Eligibility and account requirements

- A Microsoft Entra tenant and an Azure subscription.
- **Organisations** in the US, Canada, the EU, the UK, Australia, New Zealand,
  Japan, South Korea, Singapore, Switzerland, Norway, or Israel. Identity
  validation needs the legal entity's name, a business identifier, its address,
  a website owned by the entity, a monitored primary email on a domain the
  entity owns, and a different secondary email on the same domain.
- **Individuals** only in the US or Canada. The Azure billing account must have
  Account Type *Individual*, and its legal name and sold-to address must match
  the government-issued ID used for validation.
- Identity validation is completed in the Azure portal only (not the CLI).

### 4.2 Set up

1. Register the Artifact Signing resource provider in the subscription.
2. Create an Artifact Signing account (Basic SKU: $9.99/month, 5,000
   signatures).
3. Complete **Identity validation** in the portal and wait for approval.
4. Create a **certificate profile** in the account. Its name and the account's
   regional endpoint go into the signing metadata.

### 4.3 Sign from CI without a hardware token

Install SignTool (Windows SDK 10.0.2261.755 or newer), the Artifact Signing dlib
(`Microsoft.ArtifactSigning.Client`), and a metadata file:

```json
{
  "Endpoint": "https://eus.codesigning.azure.net",
  "CodeSigningAccountName": "<account name>",
  "CertificateProfileName": "<profile name>",
  "CorrelationId": "inkdown-release"
}
```

Then sign with:

```powershell
signtool sign /v /fd SHA256 /tr http://timestamp.acs.microsoft.com /td SHA256 `
  /dlib "<dlib>\x64\Azure.CodeSigning.Dlib.dll" /dmdf metadata.json <file>
```

Authentication uses `DefaultAzureCredential`; in GitHub Actions prefer OIDC
federated credentials (no stored client secret) or the
[`azure/artifact-signing-action`](https://github.com/azure/artifact-signing-action).
The endpoint must match the account's region or signing returns 403.

## 5. Local OV/EV certificate (paid, token-bound)

A conventional code-signing certificate from a CA costs roughly $150–500 a year.
Since June 2023 the private key must live in a FIPS 140-2 Level 2 (or better)
HSM or hardware token, so `signtool sign /sha1 <thumbprint>` only works on a
machine where that token is attached. For CI that means signing through the
issuer's cloud HSM (for example DigiCert KeyLocker or SSL.com eSigner) or
running a self-hosted runner with the token — the key cannot travel with the
build, and it should not be exported to a build agent.

## 6. Certificate and external-signer path (implemented)

This is the path for a certificate in a store, or a cloud signer that runs as
part of the build (`signtool` with a dlib, a vendor CLI). It signs the payload
before packing, which SignPath cannot do (section 3.4).

`inkdown-windows/scripts/build-installer.ps1`:

1. Publishes the `win-x64` and `win-x86` folder payloads.
2. Signs every shipped first-party binary — `Inkdown.exe` and `Inkdown*.dll` in
   each payload — **before** Inno Setup packs them.
3. Builds the setup, signs it too, and runs `signtool verify /pa /v` on every
   signed file, so a bad signature fails the build instead of shipping.
4. Writes the SHA-256 of the final setup, after signing.

So the files that carry a signature on this path are, for each RID,
`Inkdown.exe` and every `Inkdown*.dll`, plus the final setup. Third-party DLLs
are not signed.

With nothing configured it prints
`Code signing: skipped (no certificate or signer configured)` and produces
exactly the unsigned output it produced before.

### Parameters and environment variables

| Parameter | Environment variable | Meaning |
| --- | --- | --- |
| `-SignTool` | `INKDOWN_SIGNTOOL` | `signtool.exe` |
| `-Certificate` | `INKDOWN_SIGN_CERTIFICATE` | Thumbprint in the current user's certificate store |
| `-SignCommand` | `INKDOWN_SIGN_COMMAND` | External signer executable that takes a file (cloud HSM, dlib wrapper) |
| `-SignArguments` | `INKDOWN_SIGN_ARGUMENTS` | Arguments for the external signer, default `{file}`; every `{file}` is replaced with the quoted path |
| `-VerifyTool` | `INKDOWN_VERIFY_TOOL` | Verifier, normally `signtool.exe` (required whenever signing is on) |
| `-VerifyArguments` | `INKDOWN_VERIFY_ARGUMENTS` | Defaults to `/pa /v` |
| `-TimestampUrl` | `INKDOWN_TIMESTAMP_URL` | Thumbprint mode only, defaults to `http://timestamp.digicert.com`; empty string skips timestamping. An external signer timestamps from its own arguments |

### Examples

Store certificate on a developer machine:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/build-installer.ps1 `
  -SignTool "C:\Program Files (x86)\Windows Kits\10\bin\10.0.26100.0\x64\signtool.exe" `
  -Certificate 0123456789ABCDEF0123456789ABCDEF01234567
```

Azure Artifact Signing through the generic command path:

```powershell
$env:INKDOWN_SIGN_COMMAND = "C:\Program Files (x86)\Windows Kits\10\bin\10.0.26100.0\x64\signtool.exe"
$env:INKDOWN_SIGN_ARGUMENTS = 'sign /v /fd SHA256 /tr http://timestamp.acs.microsoft.com /td SHA256 /dlib "C:\dlib\x64\Azure.CodeSigning.Dlib.dll" /dmdf "C:\dlib\metadata.json" {file}'
$env:INKDOWN_VERIFY_TOOL = $env:INKDOWN_SIGN_COMMAND
powershell -ExecutionPolicy Bypass -File scripts/build-installer.ps1
```

### CI

`.github/workflows/release-windows.yml` builds and tests on every `v*` tag and
manual run, locates SignTool on the runner (used as the verifier unless
`INKDOWN_VERIFY_TOOL` is set), and calls the script with the signing secrets as
environment variables. Empty secrets mean an unsigned build with the artifact
still uploaded, so forks and unconfigured runs keep working.

Set these repository secrets when you have credentials:
`INKDOWN_SIGN_COMMAND` + `INKDOWN_SIGN_ARGUMENTS` (cloud signer) or
`INKDOWN_SIGNTOOL` + `INKDOWN_SIGN_CERTIFICATE` (certificate installed on a
self-hosted runner), plus `INKDOWN_VERIFY_TOOL` if the automatic one is not
wanted. For SignPath, use its action as shown in section 3.4.

### Checking a signed build

```powershell
signtool verify /pa /v release\Inkdown-0.1.1-Setup.exe
Get-AuthenticodeSignature release\Inkdown-0.1.1-Setup.exe | Format-List Status, SignerCertificate
```

## 7. What still needs a human

- Applying to SignPath or Azure, proving identity, and paying.
- Installing the certificate/token or creating the cloud signing account.
- Approving each release in SignPath.
- Judging the result on a clean Windows machine: the first download of a signed
  build may still prompt until reputation accumulates. That check cannot be
  automated from here, and a Store MSIX (section 1) is the only way to remove
  the first-run prompt outright.

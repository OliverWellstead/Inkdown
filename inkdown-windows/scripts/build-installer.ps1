param(
    [string]$Configuration = "Release",
    [string[]]$Runtime = @("win-x64", "win-x86"),
    [string]$InnoCompiler = "",
    [string]$SignTool = "",
    [string]$Certificate = "",
    [string]$SignCommand = "",
    [string]$SignArguments = "",
    [string]$VerifyTool = "",
    [string]$VerifyArguments = "/pa /v",
    [string]$TimestampUrl = "http://timestamp.digicert.com"
)

# Builds release\Inkdown-<version>-Setup.exe: one per-user installer that carries
# both architectures and installs the one that matches the machine.
#
# Folder builds are used as the payload instead of the single-file executable.
# They start without unzipping native libraries on launch, and a plain set of
# DLLs trips far fewer antivirus heuristics than a self-extracting binary.
#
# Payloads are published to the repository's build\windows\ folder and the setup
# is written to the repository's release\ folder, both beside the edition
# folders. Neither folder is committed.
#
# Code signing is opt-in and has two forms:
#   1. A certificate in the current user's store: pass -SignTool <signtool.exe>
#      and -Certificate <thumbprint>.
#   2. An external signer (cloud HSM, dlib, or any executable that takes a file):
#      pass -SignCommand <exe> and optionally -SignArguments with a {file}
#      placeholder, for example signtool with the Artifact Signing dlib.
# With neither configured the script behaves exactly as it did before signing
# existed: it builds, hashes, and publishes unsigned output with no prompts.
#
# Every shipped first-party PE file (Inkdown.exe and Inkdown*.dll for each RID)
# is signed before Inno Setup packs the payload, then the setup itself is signed.
# Each signature is checked with "signtool verify /pa /v" so a bad one fails the
# build instead of shipping.
#
# Parameters fall back to INKDOWN_SIGNTOOL, INKDOWN_SIGN_CERTIFICATE,
# INKDOWN_SIGN_COMMAND, INKDOWN_SIGN_ARGUMENTS, INKDOWN_VERIFY_TOOL,
# INKDOWN_VERIFY_ARGUMENTS, and INKDOWN_TIMESTAMP_URL so CI can pass secrets
# without putting them on the command line.

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$repo = Split-Path -Parent $root
$project = Join-Path $root "src\Inkdown.Windows\Inkdown.Windows.csproj"
$payloadRoot = Join-Path $repo "build\windows"
$release = Join-Path $repo "release"
$script = Join-Path $root "installer\Inkdown.iss"
$version = (Select-String -Path $project -Pattern '<Version>([^<]+)</Version>').Matches[0].Groups[1].Value

if (-not $SignTool) { $SignTool = $env:INKDOWN_SIGNTOOL }
if (-not $Certificate) { $Certificate = $env:INKDOWN_SIGN_CERTIFICATE }
if (-not $SignCommand) { $SignCommand = $env:INKDOWN_SIGN_COMMAND }
if (-not $SignArguments) { $SignArguments = $env:INKDOWN_SIGN_ARGUMENTS }
if (-not $VerifyTool) { $VerifyTool = $env:INKDOWN_VERIFY_TOOL }
if (-not $VerifyArguments -or $VerifyArguments -eq "/pa /v") {
    if ($env:INKDOWN_VERIFY_ARGUMENTS) { $VerifyArguments = $env:INKDOWN_VERIFY_ARGUMENTS }
}
if (-not $TimestampUrl -or $TimestampUrl -eq "http://timestamp.digicert.com") {
    if ($env:INKDOWN_TIMESTAMP_URL) { $TimestampUrl = $env:INKDOWN_TIMESTAMP_URL }
}

$signByCommand = [bool]$SignCommand
$signByThumbprint = [bool]($SignTool -and $Certificate)
if ($signByCommand -and $signByThumbprint) {
    throw "Configure one signing method: either -SignCommand or -SignTool with -Certificate."
}
if (($SignTool -and -not $Certificate) -or ($Certificate -and -not $SignTool)) {
    throw "Signing with a certificate needs both -SignTool and -Certificate (or INKDOWN_SIGNTOOL and INKDOWN_SIGN_CERTIFICATE)."
}
$signing = $signByCommand -or $signByThumbprint

if ($signing) {
    if (-not $VerifyTool) { $VerifyTool = $SignTool }
    if (-not $VerifyTool -or -not (Test-Path $VerifyTool)) {
        throw "Signing needs a verifier. Pass -VerifyTool <signtool.exe> (or set INKDOWN_VERIFY_TOOL)."
    }
    if ($signByThumbprint -and -not (Test-Path $SignTool)) {
        throw "The signing tool was not found: $SignTool"
    }
    if ($signByCommand -and -not (Test-Path $SignCommand)) {
        throw "The signing command was not found: $SignCommand"
    }
    if (-not $SignArguments) { $SignArguments = "{file}" }
    if ($signByCommand) { Write-Host "Code signing: external signer $SignCommand" }
    else { Write-Host "Code signing: certificate $Certificate" }
} else {
    Write-Host "Code signing: skipped (no certificate or signer configured)"
}

function Invoke-CodeSign([string]$file) {
    if ($signByCommand) {
        $arguments = $SignArguments -replace '\{file\}', ('"' + $file + '"')
        $signer = Start-Process -FilePath $SignCommand -ArgumentList $arguments -NoNewWindow -Wait -PassThru
        if ($signer.ExitCode -ne 0) {
            throw "The signing command failed for $file (exit code $($signer.ExitCode))."
        }
    } else {
        $thumbprintArguments = @("sign", "/sha1", $Certificate, "/fd", "sha256")
        if ($TimestampUrl) { $thumbprintArguments += @("/tr", $TimestampUrl, "/td", "sha256") }
        $thumbprintArguments += $file
        & $SignTool @thumbprintArguments
        if ($LASTEXITCODE -ne 0) { throw "signtool sign failed for $file (exit code $LASTEXITCODE)." }
    }

    $verifyCall = @("verify") + ($VerifyArguments -split '\s+' | Where-Object { $_ }) + @($file)
    & $VerifyTool @verifyCall | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "Signature verification failed for $file." }
    Write-Host "Signed and verified: $file"
}

# Inkdown.exe plus the first-party assemblies that ship beside it. Third-party
# DLLs (Avalonia, SkiaSharp, the runtime) are not ours to sign.
function Get-FirstPartyBinaries([string]$folder) {
    $files = New-Object System.Collections.Generic.List[string]
    $exe = Join-Path $folder "Inkdown.exe"
    if (Test-Path $exe) { $files.Add($exe) }
    Get-ChildItem -Path $folder -Filter "Inkdown*.dll" -File | ForEach-Object { $files.Add($_.FullName) }
    return $files
}

New-Item -ItemType Directory -Force -Path $payloadRoot, $release | Out-Null

foreach ($rid in $Runtime) {
    $output = Join-Path $payloadRoot $rid
    if (Test-Path $output) { Remove-Item -Recurse -Force $output }

    dotnet publish $project `
        -c $Configuration `
        -r $rid `
        --self-contained true `
        -p:PublishSingleFile=false `
        -p:DebugType=None `
        -p:DebugSymbols=false `
        -o $output

    if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed for $rid with exit code $LASTEXITCODE" }
    if (-not (Test-Path (Join-Path $output "Inkdown.exe"))) {
        throw "The $rid publish output does not contain Inkdown.exe"
    }

    if ($signing) {
        foreach ($binary in Get-FirstPartyBinaries $output) { Invoke-CodeSign $binary }
    }
}

if (-not $InnoCompiler) {
    $InnoCompiler = @(
        (Join-Path $env:LOCALAPPDATA "Programs\Inno Setup 6\ISCC.exe"),
        "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
        "C:\Program Files\Inno Setup 6\ISCC.exe"
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1
}
if (-not $InnoCompiler -or -not (Test-Path $InnoCompiler)) {
    throw "Inno Setup 6 was not found. Install it with: winget install --id JRSoftware.InnoSetup -e"
}

& $InnoCompiler "/DAppVersion=$version" $script
if ($LASTEXITCODE -ne 0) { throw "The installer compiler failed with exit code $LASTEXITCODE" }

$setup = Get-ChildItem $release -Filter "Inkdown-*-Setup.exe" |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $setup) { throw "The installer compiler reported success but no setup executable was produced" }

# The payload is already signed; sign the packed setup too.
if ($signing) { Invoke-CodeSign $setup.FullName }

$hash = Get-FileHash $setup.FullName -Algorithm SHA256
"$($hash.Hash.ToLowerInvariant())  $($setup.Name)" | Set-Content "$($setup.FullName).sha256" -Encoding ASCII

Write-Host ""
Write-Host "Version:   $version"
Write-Host "Installer: $($setup.FullName)"
Write-Host "Size:      $([math]::Round($setup.Length / 1MB, 1)) MB"
Write-Host "SHA-256:   $($hash.Hash.ToLowerInvariant())"
if ($signing) { Write-Host "Signed:    yes" } else { Write-Host "Signed:    no" }

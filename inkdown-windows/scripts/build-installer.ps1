param(
    [string]$Configuration = "Release",
    [string[]]$Runtime = @("win-x64", "win-x86"),
    [string]$InnoCompiler = "",
    [string]$SignTool = "",
    [string]$Certificate = ""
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

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$repo = Split-Path -Parent $root
$project = Join-Path $root "src\Inkdown.Windows\Inkdown.Windows.csproj"
$payloadRoot = Join-Path $repo "build\windows"
$release = Join-Path $repo "release"
$script = Join-Path $root "installer\Inkdown.iss"
$version = (Select-String -Path $project -Pattern '<Version>([^<]+)</Version>').Matches[0].Groups[1].Value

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

# Optional code signing: pass -SignTool <signtool.exe> -Certificate <thumbprint>.
if ($SignTool -and $Certificate) {
    & $SignTool sign /sha1 $Certificate /fd sha256 /tr http://timestamp.digicert.com /td sha256 $setup.FullName
    if ($LASTEXITCODE -ne 0) { throw "Signing failed with exit code $LASTEXITCODE" }
}

$hash = Get-FileHash $setup.FullName -Algorithm SHA256
"$($hash.Hash.ToLowerInvariant())  $($setup.Name)" | Set-Content "$($setup.FullName).sha256" -Encoding ASCII

Write-Host ""
Write-Host "Version:   $version"
Write-Host "Installer: $($setup.FullName)"
Write-Host "Size:      $([math]::Round($setup.Length / 1MB, 1)) MB"
Write-Host "SHA-256:   $($hash.Hash.ToLowerInvariant())"

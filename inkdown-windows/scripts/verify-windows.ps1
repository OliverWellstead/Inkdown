param(
    [switch]$Quick,
    [switch]$NoInstall
)

# One command for the whole Windows chain, no intermediate prompts:
#   x64 build -> x86 build -> tests -> keyboard harness -> x86 publish + PE
#   check -> launch x64 and confirm the main window -> unsigned installer ->
#   silent per-user install -> launch the installed app -> SHA-256.
#
# Usage (double-click verify-windows.cmd, or):
#   powershell -NoProfile -ExecutionPolicy Bypass -File inkdown-windows\scripts\verify-windows.ps1
#   ... -NoInstall   build the installer but do not install or launch it
#   ... -Quick       stop after the launches (no installer)
#
# The silent install is per user (Inno PrivilegesRequired=lowest) and writes
# only %LOCALAPPDATA%\Programs\Inkdown. Notes and settings are left alone.

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$repo = Split-Path -Parent $root
$project = Join-Path $root "src\Inkdown.Windows\Inkdown.Windows.csproj"
$tests = Join-Path $root "tests\Inkdown.Core.Tests\Inkdown.Core.Tests.csproj"
$keycheck = Join-Path $repo ".tools\keycheck\KeyCheck.csproj"

$localDotnet = Join-Path $repo ".tools\dotnet\dotnet.exe"
$dotnet = if (Test-Path $localDotnet) { $localDotnet } else { "dotnet" }
# The installer script calls "dotnet" by name; make the local SDK visible to it.
if (Test-Path $localDotnet) {
    $env:PATH = (Split-Path -Parent $localDotnet) + ";" + $env:PATH
}

$script:failures = 0
$script:hash = $null
$script:installed = $false

function Stage([string]$name, [scriptblock]$action) {
    Write-Host ""
    Write-Host "== $name" -ForegroundColor Cyan
    & $action
    if ($LASTEXITCODE -ne 0) {
        throw "$name failed (exit $LASTEXITCODE)"
    }
}

function Get-PeMachine([string]$path) {
    $stream = [IO.File]::OpenRead($path)
    try {
        $reader = New-Object IO.BinaryReader($stream)
        $stream.Position = 0x3C
        $peOffset = $reader.ReadInt32()
        $stream.Position = $peOffset + 4
        return $reader.ReadUInt16()
    }
    finally {
        $stream.Dispose()
    }
}

function Wait-MainWindow([System.Diagnostics.Process]$process, [int]$seconds = 30) {
    $deadline = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $deadline) {
        if ($process.HasExited) { return $null }
        $process.Refresh()
        if ($process.MainWindowHandle -ne [IntPtr]::Zero -and
            -not [string]::IsNullOrWhiteSpace($process.MainWindowTitle)) {
            return $process.MainWindowTitle
        }
        Start-Sleep -Milliseconds 250
    }
    return $null
}

function Assert-MainWindow([string]$label, [string]$exe) {
    if (-not (Test-Path $exe)) { throw "$label executable not found: $exe" }
    $process = Start-Process $exe -PassThru
    $title = Wait-MainWindow $process
    if (-not $title) {
        if (-not $process.HasExited) { Stop-Process -Id $process.Id -Force }
        throw "$label did not show a window"
    }
    if ($title -like "*could not start*" -or $title -notlike "*Inkdown*") {
        if (-not $process.HasExited) { Stop-Process -Id $process.Id -Force }
        throw "$label showed '$title' instead of the main window"
    }
    Write-Host "  $label window: $title" -ForegroundColor Green
    if (-not $process.HasExited) {
        $process.CloseMainWindow() | Out-Null
        if (-not $process.WaitForExit(8000)) {
            Stop-Process -Id $process.Id -Force
            $process.WaitForExit(5000) | Out-Null
        }
    }
}

function Stop-RunningInkdown([string]$reason) {
    # A leftover window from an earlier run (or a user-launched copy) would let
    # the installer hit a locked file and could make a later window check look
    # at the wrong process. Close this edition only; other editions are not
    # touched. The app saves on close, so notes are kept.
    $processes = @(Get-Process -Name Inkdown -ErrorAction SilentlyContinue)
    if ($processes.Count -eq 0) { return }
    Write-Host "  Closing $($processes.Count) running Inkdown process(es) $reason" -ForegroundColor Yellow
    foreach ($process in $processes) {
        try { $process.CloseMainWindow() | Out-Null } catch { }
    }
    foreach ($process in $processes) {
        if (-not $process.WaitForExit(8000)) {
            try { Stop-Process -Id $process.Id -Force } catch { }
            $process.WaitForExit(5000) | Out-Null
        }
    }
}

try {
    Stop-RunningInkdown "before the checks"

    Stage "1/9 Build x64 (Release)" { & $dotnet build $project -c Release --nologo -v q }
    Stage "2/9 Build x86 (Release)" { & $dotnet build $project -c Release -r win-x86 --nologo -v q }
    Stage "3/9 Core tests" { & $dotnet test $tests --nologo -v q }
    Stage "4/9 Keyboard harness" { & $dotnet run --project $keycheck -c Release }

    Write-Host ""
    Write-Host "== 5/9 x86 publish and PE check" -ForegroundColor Cyan
    $x86 = Join-Path $repo ".tools\verify-x86"
    if (Test-Path $x86) { Remove-Item -Recurse -Force $x86 }
    & $dotnet publish $project -c Release -r win-x86 --self-contained true `
        -p:PublishSingleFile=false -p:DebugType=None -p:DebugSymbols=false -o $x86
    if ($LASTEXITCODE -ne 0) { throw "x86 publish failed (exit $LASTEXITCODE)" }

    $expected = @("Inkdown.exe", "libSkiaSharp.dll", "av_libglesv2.dll")
    foreach ($name in $expected) {
        $file = Get-ChildItem -Path $x86 -Recurse -Filter $name | Select-Object -First 1
        if (-not $file) { throw "x86 publish is missing $name" }
        $machine = Get-PeMachine $file.FullName
        if ($machine -ne 0x14C) {
            throw ("{0} is PE machine 0x{1:X} - expected 0x14C (32-bit)" -f $file.Name, $machine)
        }
        Write-Host ("  {0,-22} 0x{1:X} (32-bit)" -f $file.Name, $machine) -ForegroundColor Green
    }

    Write-Host ""
    Write-Host "== 6/9 Launch the x64 build" -ForegroundColor Cyan
    $devExe = Join-Path $root "src\Inkdown.Windows\bin\Release\net8.0\Inkdown.exe"
    Assert-MainWindow "x64 build" $devExe

    if ($Quick) {
        Write-Host ""
        Write-Host "== Installer, silent install and installed launch skipped (-Quick)" -ForegroundColor Yellow
    }
    else {
        Write-Host ""
        Write-Host "== 7/9 Installer (unsigned)" -ForegroundColor Cyan
        & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root "scripts\build-installer.ps1")
        if ($LASTEXITCODE -ne 0) { throw "installer build failed (exit $LASTEXITCODE)" }
        $setup = Get-ChildItem (Join-Path $repo "release") -Filter "Inkdown-*-Setup.exe" |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if (-not $setup) { throw "No setup executable was produced" }
        $script:hash = (Get-FileHash $setup.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        Write-Host "  Installer: $($setup.FullName)"
        Write-Host "  SHA-256:   $($script:hash)"

        if ($NoInstall) {
            Write-Host ""
            Write-Host "== Silent install and installed launch skipped (-NoInstall)" -ForegroundColor Yellow
        }
        else {
            Write-Host ""
            Write-Host "== 8/9 Silent per-user install" -ForegroundColor Cyan
            Stop-RunningInkdown "before the silent install"
            $install = Start-Process -FilePath $setup.FullName `
                -ArgumentList "/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/SP-" `
                -PassThru -Wait
            if ($install.ExitCode -ne 0) { throw "installer exited with $($install.ExitCode)" }
            $installedExe = Join-Path $env:LOCALAPPDATA "Programs\Inkdown\Inkdown.exe"
            if (-not (Test-Path $installedExe)) { throw "installed app not found at $installedExe" }
            Write-Host "  Installed: $installedExe" -ForegroundColor Green

            Write-Host ""
            Write-Host "== 9/9 Launch the installed app" -ForegroundColor Cyan
            Assert-MainWindow "installed app" $installedExe
            $script:installed = $true
        }
    }

    Write-Host ""
    Write-Host "ALL AUTOMATED STAGES PASSED" -ForegroundColor Green
    if ($script:hash) {
        Write-Host "Installer SHA-256: $($script:hash)"
    }
}
catch {
    $script:failures++
    Write-Host ""
    Write-Host "AUTOMATED CHECKS FAILED: $($_.Exception.Message)" -ForegroundColor Red
}
finally {
    Write-Host ""
    Write-Host "What only you can do:" -ForegroundColor Cyan
    Write-Host "  1. If you launch the unsigned installer from Explorer, SmartScreen shows"
    Write-Host '     "Windows protected your PC": choose More info -> Run anyway.'
    Write-Host "  2. Optional: apply and approve code signing at signpath.org (identity + MFA)."
    Write-Host "  3. Pushing or publishing needs GitHub write access for your account."
}

if ($script:failures -gt 0) { exit 1 }
exit 0

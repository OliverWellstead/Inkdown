param(
    [string]$Configuration = "Release",
    [string]$Runtime = "win-x64"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$project = Join-Path $root "src\Inkdown.Windows\Inkdown.Windows.csproj"
$output = Join-Path $root "dist\Inkdown-$Runtime"
$zip = Join-Path $root "dist\Inkdown-2.0.0-$Runtime.zip"

if (Test-Path $output) { Remove-Item -Recurse -Force $output }
if (Test-Path $zip) { Remove-Item -Force $zip }

dotnet publish $project `
    -c $Configuration `
    -r $Runtime `
    --self-contained true `
    -p:PublishSingleFile=true `
    -p:IncludeNativeLibrariesForSelfExtract=true `
    -p:DebugType=None `
    -p:DebugSymbols=false `
    -o $output

if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed with exit code $LASTEXITCODE" }
if (-not (Test-Path (Join-Path $output "Inkdown.exe"))) {
    throw "The publish output does not contain Inkdown.exe"
}

Copy-Item (Join-Path (Split-Path -Parent $root) "README.md") (Join-Path $output "README.md")
Compress-Archive -Path (Join-Path $output "*") -DestinationPath $zip -CompressionLevel Optimal
$hash = Get-FileHash $zip -Algorithm SHA256
"$($hash.Hash.ToLowerInvariant())  $(Split-Path -Leaf $zip)" |
    Set-Content "$zip.sha256" -Encoding ASCII

Write-Host ""
Write-Host "Portable application: $output\Inkdown.exe"
Write-Host "Release archive:      $zip"
Write-Host "SHA-256:              $($hash.Hash.ToLowerInvariant())"

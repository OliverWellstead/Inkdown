param(
    [string]$Configuration = "Release",
    [string[]]$Runtime = @("win-x64", "win-x86")
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$repo = Split-Path -Parent $root
$project = Join-Path $root "src\Inkdown.Windows\Inkdown.Windows.csproj"
$version = (Select-String -Path $project -Pattern '<Version>([^<]+)</Version>').Matches[0].Groups[1].Value
$buildRoot = Join-Path $repo "build\windows"
$release = Join-Path $repo "release"

New-Item -ItemType Directory -Force -Path $buildRoot, $release | Out-Null

foreach ($rid in $Runtime) {
    $output = Join-Path $buildRoot "Inkdown-$rid"
    $zip = Join-Path $release "Inkdown-$version-$rid.zip"

    if (Test-Path $output) { Remove-Item -Recurse -Force $output }
    if (Test-Path $zip) { Remove-Item -Force $zip }
    if (Test-Path "$zip.sha256") { Remove-Item -Force "$zip.sha256" }

    dotnet publish $project `
        -c $Configuration `
        -r $rid `
        --self-contained true `
        -p:PublishSingleFile=true `
        -p:IncludeNativeLibrariesForSelfExtract=true `
        -p:DebugType=None `
        -p:DebugSymbols=false `
        -o $output

    if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed for $rid with exit code $LASTEXITCODE" }
    if (-not (Test-Path (Join-Path $output "Inkdown.exe"))) {
        throw "The $rid publish output does not contain Inkdown.exe"
    }

    Copy-Item (Join-Path $repo "README.md") (Join-Path $output "README.md")
    Compress-Archive -Path (Join-Path $output "*") -DestinationPath $zip -CompressionLevel Optimal
    $hash = Get-FileHash $zip -Algorithm SHA256
    "$($hash.Hash.ToLowerInvariant())  $(Split-Path -Leaf $zip)" |
        Set-Content "$zip.sha256" -Encoding ASCII

    Write-Host ""
    Write-Host "Portable application ($rid): $output\Inkdown.exe"
    Write-Host "Release archive:            $zip"
    Write-Host "SHA-256:                    $($hash.Hash.ToLowerInvariant())"
}

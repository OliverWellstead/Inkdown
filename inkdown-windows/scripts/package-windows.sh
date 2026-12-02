#!/usr/bin/env bash
# Cross-publishes the self-contained Windows build and creates the release zip.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="$ROOT/src/Inkdown.Windows/Inkdown.Windows.csproj"
OUTPUT="$ROOT/dist/Inkdown-win-x64"
ZIP="$ROOT/dist/Inkdown-2.0.0-win-x64.zip"

rm -rf "$OUTPUT" "$ZIP" "$ZIP.sha256"
mkdir -p "$ROOT/dist"

dotnet publish "$PROJECT" \
  -c Release \
  -r win-x64 \
  --self-contained true \
  -p:PublishSingleFile=true \
  -p:IncludeNativeLibrariesForSelfExtract=true \
  -p:DebugType=None \
  -p:DebugSymbols=false \
  -o "$OUTPUT"

test -f "$OUTPUT/Inkdown.exe" || {
  echo "publish did not produce Inkdown.exe" >&2
  exit 1
}

cp "$ROOT/../README.md" "$OUTPUT/README.md"
(
  cd "$OUTPUT"
  zip -q -r -9 "$ZIP" .
)
if command -v sha256sum >/dev/null 2>&1; then
  (cd "$ROOT/dist" && sha256sum "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")
else
  (cd "$ROOT/dist" && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")
fi

echo
echo "Portable application: $OUTPUT/Inkdown.exe"
echo "Release archive:      $ZIP"
cat "$ZIP.sha256"

#!/usr/bin/env bash
# Cross-publishes the self-contained Windows builds and creates the release zips.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO="$(cd "$ROOT/.." && pwd)"
PROJECT="$ROOT/src/Inkdown.Windows/Inkdown.Windows.csproj"
VERSION="$(sed -n 's:.*<Version>\([^<]*\)</Version>.*:\1:p' "$PROJECT" | head -n 1)"
RIDS="${RIDS:-win-x64 win-x86}"

mkdir -p "$REPO/build/windows" "$REPO/release"

for RID in $RIDS; do
  OUTPUT="$REPO/build/windows/Inkdown-$RID"
  ZIP="$REPO/release/Inkdown-$VERSION-$RID.zip"

  rm -rf "$OUTPUT" "$ZIP" "$ZIP.sha256"

  dotnet publish "$PROJECT" \
    -c Release \
    -r "$RID" \
    --self-contained true \
    -p:PublishSingleFile=true \
    -p:IncludeNativeLibrariesForSelfExtract=true \
    -p:DebugType=None \
    -p:DebugSymbols=false \
    -o "$OUTPUT"

  test -f "$OUTPUT/Inkdown.exe" || {
    echo "publish did not produce Inkdown.exe for $RID" >&2
    exit 1
  }

  cp "$REPO/README.md" "$OUTPUT/README.md"
  (
    cd "$OUTPUT"
    zip -q -r -9 "$ZIP" .
  )
  if command -v sha256sum >/dev/null 2>&1; then
    (cd "$REPO/release" && sha256sum "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")
  else
    (cd "$REPO/release" && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")
  fi

  echo
  echo "Portable application ($RID): $OUTPUT/Inkdown.exe"
  echo "Release archive:            $ZIP"
  cat "$ZIP.sha256"
done

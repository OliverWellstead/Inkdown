#!/usr/bin/env bash
# Build a self-contained Inkdown AppImage on a Linux host.
#
# Requirements: Rust, pkg-config, a C toolchain, OpenGL/X11/Wayland development
# headers, curl (or wget) and FUSE. Set LINUXDEPLOY to an existing linuxdeploy
# AppImage to avoid the download. APPIMAGE_EXTRACT_AND_RUN=1 is used so the
# build also works in containers without FUSE.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION="$(grep -m1 -E '^version[[:space:]]*=' Cargo.toml | cut -d'"' -f2)"
PACKAGE="${INKDOWN_PACKAGE:-inkdown}"
BINARY="$ROOT/target/release/$PACKAGE"
ARCH="${ARCH:-$(uname -m)}"
APPDIR="$ROOT/build/Inkdown.AppDir"
TOOLS="$ROOT/build/tools"
OUT="$ROOT/build/Inkdown-$VERSION-$ARCH.AppImage"
LINUXDEPLOY="${LINUXDEPLOY:-$TOOLS/linuxdeploy-$ARCH.AppImage}"

if ! command -v cargo >/dev/null 2>&1; then
  echo "cargo is required (install Rust from https://rustup.rs)." >&2
  exit 1
fi

echo "Building Inkdown $VERSION ($PACKAGE) for $ARCH…"
cargo build --release --locked -p "$PACKAGE"

rm -rf "$APPDIR"
install -d "$APPDIR/usr/bin" \
  "$APPDIR/usr/share/applications" \
  "$APPDIR/usr/share/icons/hicolor/scalable/apps" \
  "$APPDIR/usr/share/metainfo" \
  "$APPDIR/usr/share/mime/packages"
install -m755 "$BINARY" "$APPDIR/usr/bin/inkdown"
install -m644 "$ROOT/assets/inkdown.desktop" \
  "$APPDIR/usr/share/applications/inkdown.desktop"
install -m644 "$ROOT/assets/inkdown.svg" \
  "$APPDIR/usr/share/icons/hicolor/scalable/apps/inkdown.svg"
install -m644 "$ROOT/assets/io.github.inkdown.Inkdown.metainfo.xml" \
  "$APPDIR/usr/share/metainfo/io.github.inkdown.Inkdown.metainfo.xml"
install -m644 "$ROOT/assets/inkdown.xml" \
  "$APPDIR/usr/share/mime/packages/inkdown.xml"

if [ ! -x "$LINUXDEPLOY" ]; then
  mkdir -p "$TOOLS"
  URL="https://github.com/linuxdeploy/linuxdeploy/releases/download/continuous/linuxdeploy-$ARCH.AppImage"
  echo "Fetching linuxdeploy from $URL"
  if command -v curl >/dev/null 2>&1; then
    curl -fL --retry 3 -o "$LINUXDEPLOY" "$URL"
  elif command -v wget >/dev/null 2>&1; then
    wget -O "$LINUXDEPLOY" "$URL"
  else
    echo "Install curl or wget, or set LINUXDEPLOY to a linuxdeploy AppImage." >&2
    exit 1
  fi
  chmod +x "$LINUXDEPLOY"
fi

# linuxdeploy writes the AppImage into the current directory. Work from build/
# so a failed run cannot leave a stray file beside the sources.
cd "$ROOT/build"
rm -f ./*.AppImage
APPIMAGE_EXTRACT_AND_RUN=1 "$LINUXDEPLOY" \
  --appdir "$APPDIR" \
  --desktop-file "$APPDIR/usr/share/applications/inkdown.desktop" \
  --icon-file "$APPDIR/usr/share/icons/hicolor/scalable/apps/inkdown.svg" \
  --output appimage

generated="$(find "$ROOT/build" -maxdepth 1 -name '*.AppImage' -print -quit)"
if [ -z "$generated" ]; then
  echo "linuxdeploy did not produce an AppImage." >&2
  exit 1
fi
mv "$generated" "$OUT"
chmod +x "$OUT"
echo "Built $OUT"

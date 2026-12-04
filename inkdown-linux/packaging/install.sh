#!/usr/bin/env bash
# Install a built Inkdown binary and its desktop integration.
#
#   ./packaging/install.sh [path-to-inkdown]
#
# PREFIX defaults to /usr/local; DESTDIR is honoured for package builders.
# The script does not call sudo; run it with the privileges needed for PREFIX.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BINARY="${1:-${INKDOWN_BINARY:-$ROOT/target/release/inkdown}}"
PREFIX="${PREFIX:-/usr/local}"
DESTDIR="${DESTDIR:-}"

if [ ! -x "$BINARY" ]; then
  echo "No executable at $BINARY. Run: cargo build --release --locked" >&2
  exit 1
fi

BINDIR="$DESTDIR$PREFIX/bin"
APPS="$DESTDIR$PREFIX/share/applications"
ICONS="$DESTDIR$PREFIX/share/icons/hicolor/scalable/apps"
META="$DESTDIR$PREFIX/share/metainfo"
MIME="$DESTDIR$PREFIX/share/mime/packages"

install -d "$BINDIR" "$APPS" "$ICONS" "$META" "$MIME"
install -m755 "$BINARY" "$BINDIR/inkdown"
install -m644 "$ROOT/assets/inkdown.desktop" "$APPS/inkdown.desktop"
install -m644 "$ROOT/assets/inkdown.svg" "$ICONS/inkdown.svg"
install -m644 "$ROOT/assets/io.github.inkdown.Inkdown.metainfo.xml" \
  "$META/io.github.inkdown.Inkdown.metainfo.xml"
install -m644 "$ROOT/assets/inkdown.xml" "$MIME/inkdown.xml"

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$APPS" >/dev/null 2>&1 || true
fi
if command -v update-mime-database >/dev/null 2>&1; then
  update-mime-database "$DESTDIR$PREFIX/share/mime" >/dev/null 2>&1 || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q "$DESTDIR$PREFIX/share/icons/hicolor" >/dev/null 2>&1 || true
fi

echo "Installed Inkdown to $BINDIR/inkdown"
echo "Launch it from your application menu, or run: inkdown"

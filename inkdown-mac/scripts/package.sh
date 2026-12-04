#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

CONFIG="${1:-release}"
SCRATCH="${SCRATCH_PATH:-$ROOT/.build}"
APP="$ROOT/build/Inkdown.app"
ICON_BASE="$ROOT/build/AppIcon-1024.png"
ICONSET="$ROOT/build/Inkdown.iconset"

echo "Building the Rust vault backend…"
bash "$ROOT/scripts/build-backend.sh"

echo "Building Inkdown ($CONFIG)…"
swift build -c "$CONFIG" --scratch-path "$SCRATCH" --product Inkdown

# SwiftPM's generated `Bundle.module` accessor looks in the .app root, but a
# signed app keeps its resource bundles in Contents/Resources. SwiftPM rewrites
# the accessor on every build, so patching it does not stick. The dependencies'
# own resource lookups are compiled from these checkouts, so patch those instead
# and leave Bundle.module as the fallback for `swift run` and the tests.
patch_dependency_bundles() {
    local swiftmath="$SCRATCH/checkouts/SwiftMath/Sources/SwiftMath"
    local markdownengine="$SCRATCH/checkouts/swift-markdown-engine/Sources/MarkdownEngineCodeBlocks"

    if [[ ! -d "$swiftmath" || ! -d "$markdownengine" ]]; then
        echo "Missing dependency sources under $SCRATCH/checkouts" >&2
        exit 1
    fi

    find "$swiftmath" -name '*.swift' ! -name 'InkdownBundleShim.swift' -exec \
        perl -pi -e 's/\bBundle\.module\b/SwiftMathResources.bundle/g' {} +
    cat > "$swiftmath/InkdownBundleShim.swift" <<'SWIFTMATH'
import Foundation

enum SwiftMathResources {
    /// Use the copy inside the packaged app; fall back to SwiftPM's bundle.
    static let bundle: Bundle = {
        if let resources = Bundle.main.resourceURL,
           let packaged = Bundle(url: resources.appendingPathComponent("SwiftMath_SwiftMath.bundle")) {
            return packaged
        }
        return Bundle.module
    }()
}
SWIFTMATH

    find "$markdownengine" -name '*.swift' ! -name 'InkdownBundleShim.swift' -exec \
        perl -pi -e 's/\bBundle\.module\b/MarkdownEngineCodeBlocksResources.bundle/g' {} +
    cat > "$markdownengine/InkdownBundleShim.swift" <<'MDENGINE'
import Foundation

enum MarkdownEngineCodeBlocksResources {
    /// Use the copy inside the packaged app; fall back to SwiftPM's bundle.
    static let bundle: Bundle = {
        if let resources = Bundle.main.resourceURL,
           let packaged = Bundle(url: resources.appendingPathComponent("MarkdownEngine_MarkdownEngineCodeBlocks.bundle")) {
            return packaged
        }
        return Bundle.module
    }()
}
MDENGINE
}
patch_dependency_bundles
swift build -c "$CONFIG" --scratch-path "$SCRATCH" --product Inkdown

BIN_DIR="$(swift build -c "$CONFIG" --scratch-path "$SCRATCH" --show-bin-path)"

echo "Assembling Inkdown.app…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Inkdown" "$APP/Contents/MacOS/Inkdown"
cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# The resource lookups resolve these under Contents/Resources, which also
# lets codesign seal every file in the bundle.
if [[ -d "$BIN_DIR/SwiftMath_SwiftMath.bundle" ]]; then
    cp -R "$BIN_DIR/SwiftMath_SwiftMath.bundle" "$APP/Contents/Resources/SwiftMath_SwiftMath.bundle"
else
    echo "SwiftMath font bundle was not produced by the build" >&2
    exit 1
fi

# SwiftPM resource bundles for Mermaid and the editor's highlight.js bridge.
if [[ -d "$BIN_DIR/Inkdown_Inkdown.bundle" ]]; then
    cp -R "$BIN_DIR/Inkdown_Inkdown.bundle" "$APP/Contents/Resources/Inkdown_Inkdown.bundle"
else
    echo "Inkdown resource bundle (Mermaid) was not produced by the build" >&2
    exit 1
fi
if [[ -d "$BIN_DIR/MarkdownEngine_MarkdownEngineCodeBlocks.bundle" ]]; then
    cp -R "$BIN_DIR/MarkdownEngine_MarkdownEngineCodeBlocks.bundle" "$APP/Contents/Resources/MarkdownEngine_MarkdownEngineCodeBlocks.bundle"
else
    echo "Highlight.js resource bundle was not produced by the build" >&2
    exit 1
fi

echo "Rendering app icon…"
swift "$ROOT/scripts/make-icon.swift" "$ICON_BASE" >/dev/null

rm -rf "$ICONSET"
mkdir -p "$ICONSET"
make_size() {
    local pixels="$1"
    local name="$2"
    sips -z "$pixels" "$pixels" "$ICON_BASE" --out "$ICONSET/$name" >/dev/null
}
make_size 16 icon_16x16.png
make_size 32 icon_16x16@2x.png
make_size 32 icon_32x32.png
make_size 64 icon_32x32@2x.png
make_size 128 icon_128x128.png
make_size 256 icon_128x128@2x.png
make_size 256 icon_256x256.png
make_size 512 icon_256x256@2x.png
make_size 512 icon_512x512.png
make_size 1024 icon_512x512@2x.png
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/Inkdown.icns"

if [[ -f "$SCRATCH/checkouts/SwiftMath/LICENSE" ]]; then
    cp "$SCRATCH/checkouts/SwiftMath/LICENSE" "$APP/Contents/Resources/SwiftMath-LICENSE.txt"
fi
if [[ -f "$SCRATCH/checkouts/swift-markdown-engine/LICENSE" ]]; then
    cp "$SCRATCH/checkouts/swift-markdown-engine/LICENSE" "$APP/Contents/Resources/MarkdownEngine-LICENSE.txt"
fi
if [[ -f "$ROOT/../THIRD_PARTY_NOTICES.md" ]]; then
    cp "$ROOT/../THIRD_PARTY_NOTICES.md" "$APP/Contents/Resources/THIRD_PARTY_NOTICES.md"
fi
if [[ -f "$ROOT/../LICENSE" ]]; then
    cp "$ROOT/../LICENSE" "$APP/Contents/Resources/LICENSE.txt"
fi

chmod -R u+w "$APP"
xattr -cr "$APP" 2>/dev/null || true
find "$APP" -name '._*' -delete 2>/dev/null || true

# Sign after the resource bundles are in place so the signature seals them.
# Set DEVELOPER_ID_APPLICATION="Developer ID Application: …" for a
# distributable build. Without an identity the bundle is still ad-hoc signed,
# which seals its resources but is not accepted by Gatekeeper on another Mac.
ENTITLEMENTS="$ROOT/Inkdown.entitlements"
if [[ "${ENABLE_APP_SANDBOX:-0}" == "1" ]]; then
    ENTITLEMENTS="$ROOT/Inkdown-Sandbox.entitlements"
    echo "App Sandbox enabled (user-selected notes folder + security-scoped bookmark)."
fi
sign_app() {
    local target="$1"
    if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
        codesign --force --deep --options runtime --timestamp \
            --entitlements "$ENTITLEMENTS" \
            --sign "$DEVELOPER_ID_APPLICATION" \
            "$target"
    else
        codesign --force --deep --entitlements "$ENTITLEMENTS" --sign - "$target"
    fi
}

if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
    echo "Signing with ${DEVELOPER_ID_APPLICATION}…"
fi

# Folders managed by a File Provider (Desktop or Documents with iCloud Drive's
# "Desktop & Documents Folders" enabled) re-attach FinderInfo to directories
# immediately after it is removed, and codesign rejects any bundle carrying that
# "detritus". Sign an identical copy in an unmanaged scratch directory and move
# the sealed bundle back; attributes added afterwards do not affect the seal.
if ! sign_app "$APP" 2>/dev/null; then
    echo "Signing in place failed; the build folder looks File Provider-managed."
    echo "Signing a copy in a scratch directory…"
    STAGING="$(mktemp -d "${TMPDIR:-/tmp}/inkdown-sign.XXXXXX")"
    ditto "$APP" "$STAGING/Inkdown.app"
    xattr -cr "$STAGING/Inkdown.app" 2>/dev/null || true
    find "$STAGING/Inkdown.app" -name '._*' -delete 2>/dev/null || true
    sign_app "$STAGING/Inkdown.app" || {
        echo "Signing failed in the scratch directory too." >&2
        rm -rf "$STAGING"
        exit 1
    }
    codesign --verify --deep --strict "$STAGING/Inkdown.app" || {
        echo "Code signature verification failed." >&2
        rm -rf "$STAGING"
        exit 1
    }
    rm -rf "$APP"
    mv "$STAGING/Inkdown.app" "$APP"
    rm -rf "$STAGING"
    # The provider may re-attach FinderInfo the moment the sealed bundle appears.
    # It is metadata, not part of the code seal; strip it for a clean verification.
    xattr -d com.apple.FinderInfo "$APP" 2>/dev/null || true
fi

if ! codesign --verify --deep --strict "$APP" 2>/dev/null; then
    if xattr -lr "$APP" 2>/dev/null | grep -q com.apple.FinderInfo; then
        echo "note: this folder re-attaches FinderInfo (File Provider metadata)." >&2
        echo "      The code seal is intact; verified without --strict." >&2
        codesign --verify --deep "$APP" || {
            echo "Code signature verification failed." >&2
            exit 1
        }
    else
        echo "Code signature verification failed." >&2
        exit 1
    fi
fi

echo
echo "Built $APP"
echo "Run it with: open \"$APP\""
if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
    echo "Signed with the hardened runtime; notarize the DMG before distribution."
else
    echo "No DEVELOPER_ID_APPLICATION set: this is an ad-hoc signed build for local use."
fi

#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if ! command -v hdiutil >/dev/null 2>&1; then
    echo "hdiutil is required to build DMGs (macOS only)." >&2
    exit 1
fi

for tool in osascript sips tiffutil SetFile strings; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "$tool is required to style the DMG installer window." >&2
        exit 1
    fi
done

CONFIG="${1:-release}"

# The Finder window content is the artwork size; the extra height is the title
# bar. Icons are centred at (170, 196) and (490, 196) inside that content.
WINDOW_WIDTH=660
WINDOW_HEIGHT=420
WINDOW_FRAME_HEIGHT=448

ARTWORK_DIR="$ROOT/build/.dmg-art"
mkdir -p "$ARTWORK_DIR"

CURRENT_MOUNT=""
cleanup() {
    local status=$?
    if [[ -n "$CURRENT_MOUNT" ]]; then
        hdiutil detach -quiet "$CURRENT_MOUNT" -force 2>/dev/null || true
    fi
    exit "$status"
}
trap cleanup EXIT

"$ROOT/scripts/package.sh" "$CONFIG"

render_background() {
    local theme="$1"
    local name="$2"
    local retina="$ARTWORK_DIR/$name@2x.png"
    local standard="$ARTWORK_DIR/$name.png"
    local retina_dpi="$ARTWORK_DIR/$name-2x-dpi.png"
    local standard_dpi="$ARTWORK_DIR/$name-1x-dpi.png"
    local tiff="$ARTWORK_DIR/$name.tiff"

    echo "Rendering the $name installer artwork…" >&2
    swift "$ROOT/scripts/make-dmg-background.swift" "$theme" "$retina" >/dev/null
    sips -z "$WINDOW_HEIGHT" "$WINDOW_WIDTH" "$retina" --out "$standard" >/dev/null

    # tiffutil needs the two representations to describe the same point size:
    # 72 dpi for the 1× image and 144 dpi for the 2× image.
    sips -s dpiWidth 72 -s dpiHeight 72 "$standard" --out "$standard_dpi" >/dev/null
    sips -s dpiWidth 144 -s dpiHeight 144 "$retina" --out "$retina_dpi" >/dev/null
    tiffutil -cathidpicheck "$standard_dpi" "$retina_dpi" -out "$tiff" >/dev/null
    printf '%s' "$tiff"
}

make_dmg() {
    local app_path="$1"
    local volume_name="$2"
    local theme="$3"
    local dmg_path="$4"
    local app_name
    app_name="$(basename "$app_path")"
    local slug="${volume_name// /-}"
    local staging="$ROOT/build/.dmg-$slug"
    local rw_image="$ROOT/build/.dmg-$slug-rw.dmg"
    local mount_point="/Volumes/$volume_name"
    local background
    background="$(render_background "$theme" "$slug")"

    if [[ ! -d "$app_path" ]]; then
        echo "Missing app bundle: $app_path" >&2
        exit 1
    fi
    if [[ -e "$mount_point" ]]; then
        echo "Unmount the existing “${volume_name}” volume before building its DMG." >&2
        exit 1
    fi

    rm -rf "$staging" "$rw_image"
    mkdir -p "$staging/.background"
    cp -R "$app_path" "$staging/"
    ln -s /Applications "$staging/Applications"
    cp "$background" "$staging/.background/background.tiff"

    # Finder can inherit or add an invisible flag while writing icon positions
    # in the image, which leaves the app missing from the installer window.
    # Clear both the Finder and BSD flags before and after that layout step.
    SetFile -a v "$staging/$app_name" 2>/dev/null || true
    chflags nohidden "$staging/$app_name" 2>/dev/null || true

    echo "Creating the $volume_name disk image…"
    hdiutil create -quiet \
        -volname "$volume_name" \
        -srcfolder "$staging" \
        -fs HFS+ \
        -format UDRW \
        -ov \
        "$rw_image"

    hdiutil attach -quiet -readwrite -noverify -noautoopen "$rw_image"
    if [[ ! -d "$mount_point" ]]; then
        echo "The disk image did not mount at $mount_point." >&2
        exit 1
    fi
    CURRENT_MOUNT="$mount_point"
    # Let Finder finish registering the freshly mounted volume before asking
    # it to open and configure the window.
    sleep 2

    # Finder writes the window bounds, icon positions, and background choice
    # into the image's .DS_Store. A just-mounted volume occasionally rejects
    # the background image, so reopen and retry a couple of times.
    apply_layout() {
        osascript <<APPLESCRIPT
tell application "Finder"
    set screenBounds to bounds of window of desktop
    set windowLeft to ((item 3 of screenBounds) - $WINDOW_WIDTH) div 2
    set windowTop to ((item 4 of screenBounds) - $WINDOW_FRAME_HEIGHT) div 2
    tell disk "$volume_name"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {windowLeft, windowTop, windowLeft + $WINDOW_WIDTH, windowTop + $WINDOW_FRAME_HEIGHT}
        delay 1
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 128
        set text size of viewOptions to 13
        set background picture of viewOptions to file ".background:background.tiff"
        set position of item "$app_name" of container window to {170, 196}
        set position of item "Applications" of container window to {490, 196}
        update without registering applications
        delay 2
        close
    end tell
end tell
APPLESCRIPT
    }

    local attempt layout_applied=0
    for attempt in 1 2 3; do
        if apply_layout; then
            layout_applied=1
            break
        fi
        echo "Finder was not ready for the installer layout (attempt $attempt of 3); retrying…" >&2
        osascript -e "tell application \"Finder\" to tell disk \"$volume_name\" to close" 2>/dev/null || true
        sleep 2
    done

    if [[ "$layout_applied" -ne 1 ]]; then
        echo "Finder could not apply the installer-window layout." >&2
        echo "Allow your terminal to control Finder in System Settings → Privacy & Security → Automation, then retry." >&2
        exit 1
    fi

    SetFile -a v "$mount_point/$app_name" 2>/dev/null || true
    chflags nohidden "$mount_point/$app_name" 2>/dev/null || true

    if ! strings "$mount_point/.DS_Store" 2>/dev/null | grep -q 'background.tiff'; then
        echo "Finder did not record the installer background in .DS_Store." >&2
        exit 1
    fi

    # hdiutil drops .VolumeIcon.icns when copying the staging folder, so the
    # volume icon is installed after mounting and marked as custom.
    if [[ -f "$app_path/Contents/Resources/Inkdown.icns" ]]; then
        cp "$app_path/Contents/Resources/Inkdown.icns" "$mount_point/.VolumeIcon.icns"
        SetFile -a C "$mount_point"
    fi

    sync
    sleep 1
    hdiutil detach -quiet "$mount_point" || {
        sleep 2
        hdiutil detach -quiet "$mount_point" -force
    }
    CURRENT_MOUNT=""

    rm -f "$dmg_path"
    echo "Compressing ${volume_name}.dmg…"
    hdiutil convert -quiet "$rw_image" \
        -format UDZO \
        -imagekey zlib-level=9 \
        -o "$dmg_path"
    hdiutil verify "$dmg_path" >/dev/null

    if [[ -n "${NOTARY_PROFILE:-}" ]]; then
        echo "Submitting ${volume_name}.dmg for notarization…"
        xcrun notarytool submit "$dmg_path" \
            --keychain-profile "$NOTARY_PROFILE" --wait
        xcrun stapler staple "$dmg_path"
        xcrun stapler validate "$dmg_path"
    fi

    shasum -a 256 "$dmg_path" > "$dmg_path.sha256"
    rm -f "$rw_image"
    rm -rf "$staging"

    echo "Built $dmg_path"
    echo "SHA-256: $(cut -d' ' -f1 "$dmg_path.sha256")"
}

make_dmg "$ROOT/build/Inkdown.app" "Inkdown" "green" "$ROOT/build/Inkdown.dmg"

echo
echo "Built the Mac DMG:"
echo "  $ROOT/build/Inkdown.dmg"
echo "It opens as a styled installer window with the app beside an Applications shortcut."
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    echo "The DMG was notarized and stapled; its SHA-256 checksum is beside it."
else
    echo "NOTARY_PROFILE is not set: the DMG is not notarized and is intended for local use."
fi

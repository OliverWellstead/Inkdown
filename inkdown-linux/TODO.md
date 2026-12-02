# Inkdown for Linux — remaining parity work

The macOS app in `../inkdown-mac` remains the reference. Items are ordered by
user impact; none of them blocks the current native build.

## Export and rich content

- [x] PDF export with charts, graphs and ink drawn as vectors, matching the
      macOS print page sizes and margins.
- [ ] Bundle a Mermaid renderer (or a native layout subset) instead of showing
      the fenced source.
- [ ] Render sanitised raw HTML in an isolated preview surface.
- [ ] Embed PDF, audio and video attachments with native controls.
- [ ] Add a properties inspector for YAML frontmatter.

## Canvas

- [ ] Lasso selection, grouping/ungrouping, snapping and moving/resizing canvas
      objects with keyboard modifiers.
- [ ] Eraser splitting rather than whole-stroke deletion.
- [ ] CSV file picker feeding the existing chart CSV decoder.
- [ ] Resize handles for images, charts, graphs and text boxes.

## History and navigation

- [ ] Scroll-to-paragraph for search hits and outline headings.
- [ ] Recent-vault switcher and copy-library-into-empty-folder flow.
- [ ] Command-line file association: open a `.inkdown` path from the desktop.

## Platform polish

- [ ] Screen-reader/AT-SPI bridge and high-contrast/reduced-transparency
      preferences.
- [ ] Optional CJK/complex-script fallback fonts on distros with minimal font
      sets.
- [ ] Background saves so a slow or network-mounted vault never stutters the UI.

## Verification still required on Linux

- [ ] Build and launch the release binary on X11 and Wayland.
- [ ] Build the AppImage with `packaging/build-appimage.sh` and launch it inside
      a clean container with FUSE (`APPIMAGE_EXTRACT_AND_RUN=1` works without
      FUSE).
- [ ] Exercise file dialogs through the XDG desktop portal on GNOME and KDE.
- [ ] Open an exported PDF in a Linux viewer (Evince, Okular, Firefox) and check
      pagination, embedded images and vector charts.
- [ ] Verify font discovery on Fedora, Debian/Ubuntu and Arch.

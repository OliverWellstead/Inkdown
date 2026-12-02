import CoreGraphics

/// Page geometry for the continuous canvas.
///
/// The measure is a property of the document, not of the zoom level: changing
/// the page zoom scales the whole page (text, ink, charts, and floats) and
/// never re-wraps the prose. Before this split, zooming changed the column
/// width in page points, so the text re-flowed while hand-drawn ink stayed at
/// its stored coordinates and no longer lined up with the words it marked.
/// Window resizes still re-fit the measure, because the canvas is not a fixed
/// sheet of paper.
enum CanvasPageGeometry {
    /// Screen gutter on each side at 100%. It scales with the page, like the
    /// rest of the content.
    static let gutter: CGFloat = 32
    static let minimumWidth: CGFloat = 160

    /// The prose column in page points for a window of `availableWidth`.
    /// `readingLineWidthCap` narrows the measure for the dyslexia aids.
    static func pageWidth(for availableWidth: CGFloat, readingLineWidthCap: CGFloat? = nil) -> CGFloat {
        let full = max(minimumWidth, availableWidth - gutter * 2)
        guard let readingLineWidthCap else { return full }
        return min(full, max(minimumWidth, readingLineWidthCap))
    }

    /// The left edge of the prose column in page points. A measure narrower
    /// than the window is centred.
    static func margin(for availableWidth: CGFloat, pageWidth: CGFloat) -> CGFloat {
        let full = max(minimumWidth, availableWidth - gutter * 2)
        return gutter + max(0, (full - pageWidth) / 2)
    }

    /// The unscaled page size. The viewport is at least `available / scale` so
    /// zooming out does not leave an empty canvas under the note; long notes
    /// and floating objects extend it.
    static func documentSize(
        available: CGSize,
        scale: CGFloat,
        contentWidth: CGFloat,
        contentHeight: CGFloat,
        pageWidth: CGFloat,
        margin: CGFloat
    ) -> CGSize {
        let scale = max(0.1, scale)
        return CGSize(
            width: max(pageWidth + margin * 2, contentWidth + margin),
            height: max(available.height / scale, contentHeight + 96 / scale)
        )
    }
}

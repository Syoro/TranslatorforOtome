import AppKit

/// TextKit updates only glyph bounds by default. On a transparent overlay the
/// previous glyphs (including our outer stroke) need an explicit alpha clear.
final class SubtitleTextView: NSTextView {
    var displayRevision = 0
    private var loggedRevision = -1
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        if let context = NSGraphicsContext.current?.cgContext {
            context.saveGState()
            context.clear(dirtyRect)
            context.restoreGState()
        }
        if loggedRevision != displayRevision {
            loggedRevision = displayRevision
            DiagnosticLog.shared.record("subtitle_surface_cleared", fields: [
                "display_revision": displayRevision,
                "view_width": bounds.width, "view_height": bounds.height,
                "dirty_width": dirtyRect.width, "dirty_height": dirtyRect.height
            ])
        }
        super.draw(dirtyRect)
    }
}

/// A long subtitle can shrink its document view when replaced by a short one.
/// Clear the clip surface too, so the uncovered area cannot retain old lines.
final class SubtitleClipView: NSClipView {
    override var isOpaque: Bool { false }

    override func setBoundsOrigin(_ newOrigin: NSPoint) {
        super.setBoundsOrigin(newOrigin)
        // Modern NSClipView ignores copiesOnScroll. Explicitly redraw the
        // entire visible document after scrolling instead of relying on it.
        needsDisplay = true
        if let document = documentView { document.setNeedsDisplay(document.visibleRect) }
    }

    override func draw(_ dirtyRect: NSRect) {
        if let context = NSGraphicsContext.current?.cgContext {
            context.saveGState()
            context.clear(dirtyRect)
            context.restoreGState()
        }
        super.draw(dirtyRect)
    }
}

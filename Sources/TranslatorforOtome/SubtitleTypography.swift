import AppKit

/// Use a normal, readable Chinese typeface. The outline is a rendering effect,
/// rather than a hollow font whose counters would stay transparent.
enum SubtitleTypography {
    static let lineSpacing: CGFloat = 3

    static func font(size: CGFloat) -> NSFont {
        for name in ["PingFangSC-Medium", "HeitiSC-Medium", "HiraginoSansGB-W6"] {
            if let font = NSFont(name: name, size: size) { return font }
        }
        return NSFont.systemFont(ofSize: size, weight: .semibold)
    }

    static func threeLineTextHeight(fontSize: CGFloat) -> CGFloat {
        let manager = NSLayoutManager()
        let lineHeight = manager.defaultLineHeight(for: font(size: fontSize))
        return ceil(lineHeight * 3 + lineSpacing * 2 + 16)
    }

    static func initialContentSize(fontSize: CGFloat, width: CGFloat = 420) -> NSSize {
        // Three text rows + text insets, 26pt icon row, 8pt gap and 12pt margins.
        NSSize(width: width, height: threeLineTextHeight(fontSize: fontSize) + 26 + 8 + 24)
    }
}

/// Draw the colored stroke first and the solid white glyph last. The second pass
/// covers the inward half of the stroke, leaving a single fine outer contour.
final class SubtitleLayoutManager: NSLayoutManager {
    var outlineColor: NSColor = .systemBlue
    /// Visible width outside the white glyph, in points.
    var outlineWidth: CGFloat = 0.7
    var needsDrawDiagnostic = true
    var displayRevision = 0

    override func showCGGlyphs(_ glyphs: UnsafePointer<CGGlyph>, positions: UnsafePointer<CGPoint>, count glyphCount: Int, font: NSFont, textMatrix: CGAffineTransform, attributes: [NSAttributedString.Key: Any], in context: CGContext) {
        // TextKit supplies the actual fallback font, positions and configured
        // graphics context. Keep that configuration instead of recreating a
        // Core Text font and replacing its text matrix (which hid the glyphs).
        context.saveGState()
        defer { context.restoreGState() }
        if outlineWidth > 0 {
            context.setLineJoin(.round)
            context.setLineCap(.round)
            context.setLineWidth(outlineWidth * 2)
            context.setStrokeColor((outlineColor.usingColorSpace(.sRGB) ?? .systemBlue).cgColor)
            context.setTextDrawingMode(.stroke)
            super.showCGGlyphs(glyphs, positions: positions, count: glyphCount, font: font, textMatrix: textMatrix, attributes: attributes, in: context)
        }
        context.setFillColor(NSColor.white.cgColor)
        context.setTextDrawingMode(.fill)
        super.showCGGlyphs(glyphs, positions: positions, count: glyphCount, font: font, textMatrix: textMatrix, attributes: attributes, in: context)
        if needsDrawDiagnostic && glyphCount > 0 {
            needsDrawDiagnostic = false
            DiagnosticLog.shared.record("subtitle_draw", fields: [
                "glyph_count": glyphCount, "font": font.fontName,
                "font_size": font.pointSize, "outline_width": outlineWidth,
                "renderer": "textkit-native", "display_revision": displayRevision
            ])
        }
    }
}

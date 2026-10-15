import AppKit
import CoreText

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

    override func showCGGlyphs(_ glyphs: UnsafePointer<CGGlyph>, positions: UnsafePointer<CGPoint>, count glyphCount: Int, font: NSFont, textMatrix: CGAffineTransform, attributes: [NSAttributedString.Key: Any], in context: CGContext) {
        let actualFont = CTFontCreateWithName(font.fontName as CFString, font.pointSize, nil)
        context.saveGState()
        context.textMatrix = textMatrix
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.setLineWidth(min(1.8, max(1, font.pointSize * 0.055)))
        context.setStrokeColor((outlineColor.usingColorSpace(.sRGB) ?? .systemBlue).cgColor)
        context.setTextDrawingMode(.stroke)
        CTFontDrawGlyphs(actualFont, glyphs, positions, glyphCount, context)
        context.setFillColor(NSColor.white.cgColor)
        context.setTextDrawingMode(.fill)
        CTFontDrawGlyphs(actualFont, glyphs, positions, glyphCount, context)
        context.restoreGState()
    }
}

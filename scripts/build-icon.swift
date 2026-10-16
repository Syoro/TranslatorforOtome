import AppKit
import Foundation

// Deterministic typographic icon; no downloaded artwork or external fonts.
guard CommandLine.arguments.count == 2 else {
    fputs("Usage: build-icon output-directory\n", stderr)
    exit(1)
}
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let iconset = directory.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
let side = 1024
let master = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                              colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let drawing = NSGraphicsContext(bitmapImageRep: master)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = drawing
NSColor(srgbRed: 0.25, green: 0.43, blue: 0.63, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 32, y: 32, width: 960, height: 960), xRadius: 212, yRadius: 212).fill()
let face = "^_−☆"
var fontSize: CGFloat = 280
var attributes: [NSAttributedString.Key: Any] = [:]
var textSize = NSSize.zero
repeat {
    let font = NSFont(name: "HelveticaNeue-Medium", size: fontSize) ?? NSFont.systemFont(ofSize: fontSize, weight: .medium)
    attributes = [.font: font, .foregroundColor: NSColor.white]
    textSize = (face as NSString).size(withAttributes: attributes)
    if textSize.width <= 790 { break }
    fontSize -= 2
} while fontSize > 120
(face as NSString).draw(at: NSPoint(x: (1024 - textSize.width) / 2, y: (1024 - textSize.height) / 2 + 12), withAttributes: attributes)
NSGraphicsContext.restoreGraphicsState()
guard let cgImage = master.cgImage else { throw CocoaError(.fileWriteUnknown) }
func writePNG(pixels: Int, name: String, folder: URL) throws {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
    context.interpolationQuality = .high
    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
    guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try png.write(to: folder.appendingPathComponent(name), options: .atomic)
}
for points in [16, 32, 128, 256, 512] {
    try writePNG(pixels: points, name: "icon_\(points)x\(points).png", folder: iconset)
    try writePNG(pixels: points * 2, name: "icon_\(points)x\(points)@2x.png", folder: iconset)
}
try writePNG(pixels: 1024, name: "AppIcon.png", folder: directory)
try writePNG(pixels: 256, name: "AppIconPreview.png", folder: directory)
print("[icon] generated solid blue icon with \(face)")

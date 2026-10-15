import AppKit
import Foundation
import TranslationCore

func elapsed<T>(_ action: () throws -> T) rethrows -> (T, Double) {
    let start = DispatchTime.now().uptimeNanoseconds
    let value = try action()
    return (value, Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
}
func median(_ samples: [Double]) -> Double { samples.sorted()[samples.count / 2] }
func image(text: String, scale: CGFloat) -> CGImage {
    let width = Int(1280 * scale), height = Int(240 * scale)
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(NSColor(white: 0.08, alpha: 1).cgColor)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineBreakMode = .byCharWrapping
    text.draw(in: CGRect(x: 24 * scale, y: 30 * scale, width: CGFloat(width) - 48 * scale, height: CGFloat(height) - 60 * scale), withAttributes: [.font: NSFont.systemFont(ofSize: 36 * scale), .foregroundColor: NSColor.white, .paragraphStyle: paragraph])
    NSGraphicsContext.restoreGraphicsState()
    return context.makeImage()!
}

guard CommandLine.arguments.count == 2 else { fatalError("Usage: benchmark database.sqlite") }
let (store, loadTime) = try elapsed { try TranslationStore.load(url: URL(fileURLWithPath: CommandLine.arguments[1])) }
guard let entry = store.entries.first(where: { (24...50).contains($0.source.count) }) else { fatalError("No suitable source text") }
let expected = TranslationStore.normalize(entry.source)
var cases: [[String: Any]] = []
for scale: CGFloat in [0.5, 1, 2] {
    let sample = image(text: entry.source, scale: scale)
    var durations: [Double] = []
    var exact = 0
    for _ in 0..<7 {
        let (text, duration) = try elapsed { try recognizeJapanese(sample) }
        durations.append(duration)
        if TranslationStore.normalize(text) == expected { exact += 1 }
    }
    cases.append(["width": sample.width, "height": sample.height, "first_ms": durations[0], "warm_median_ms": median(Array(durations.dropFirst())), "exact_count": exact, "runs": durations.count])
}
var exactTimes: [Double] = [], fuzzyTimes: [Double] = []
let fuzzy = "X" + entry.source.dropFirst()
for _ in 0..<30 {
    let (_, exactTime) = elapsed { store.match(entry.source) }
    let (_, fuzzyTime) = elapsed { store.match(fuzzy) }
    exactTimes.append(exactTime)
    fuzzyTimes.append(fuzzyTime)
}
let result: [String: Any] = [
    "kind": "synthetic baseline; not a real game screenshot or end-to-end capture measurement",
    "entries": store.entries.count,
    "database_load_ms": loadTime,
    "ocr": cases,
    "exact_match_median_ms": median(exactTimes),
    "fuzzy_match_median_ms": median(fuzzyTimes),
    "automatic_poll_interval_ms": 800,
    "required_identical_ocr_results": 2
]
let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
print(String(decoding: data, as: UTF8.self))

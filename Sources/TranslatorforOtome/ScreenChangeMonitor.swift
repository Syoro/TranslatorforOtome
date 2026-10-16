import Foundation
import CoreGraphics

/// Only two small grayscale samples are retained, never full screenshots.
struct FrameFingerprint {
    let pixels: [UInt8]
    let width: Int
    let height: Int
    let originalWidth: Int
    let originalHeight: Int

    func difference(from other: FrameFingerprint) -> (mean: Double, fraction: Double) {
        guard width == other.width, height == other.height,
              originalWidth == other.originalWidth, originalHeight == other.originalHeight,
              pixels.count == other.pixels.count, !pixels.isEmpty else { return (1, 1) }
        var total = 0
        var changed = 0
        for index in pixels.indices {
            let delta = abs(Int(pixels[index]) - Int(other.pixels[index]))
            total += delta
            if delta > 20 { changed += 1 }
        }
        return (Double(total) / Double(pixels.count * 255), Double(changed) / Double(pixels.count))
    }
}

func makeFrameFingerprint(_ image: CGImage) -> FrameFingerprint? {
    let width = min(192, image.width)
    let height = min(96, max(1, Int((Double(image.height) * Double(width) / Double(image.width)).rounded())))
    var pixels = [UInt8](repeating: 0, count: width * height)
    let rendered = pixels.withUnsafeMutableBytes { bytes -> Bool in
        guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
        context.interpolationQuality = .low
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return true
    }
    guard rendered else { return nil }
    return FrameFingerprint(pixels: pixels, width: width, height: height,
                            originalWidth: image.width, originalHeight: image.height)
}

struct FrameDecision {
    let recognize: Bool
    let stable: Bool
    let reason: String
    let quietMilliseconds: Double
    let meanDifference: Double?
    let changedFraction: Double?
}

struct ScreenChangeMonitor {
    private var previous: FrameFingerprint?
    private var recognized: FrameFingerprint?
    private var firstObservedAt: UInt64?
    private var lastChangedAt: UInt64?
    private var lastRecognitionAt: UInt64?
    private var recognitionWasStable = false

    // A little less than one 500ms observation interval tolerates timer jitter.
    private static let quietMilliseconds: Double = 450
    private static let typingProbeMilliseconds: Double = 1000

    private func similar(_ difference: (mean: Double, fraction: Double)) -> Bool {
        difference.mean <= 0.003 && difference.fraction <= 0.004
    }

    mutating func observe(_ frame: FrameFingerprint?, at now: UInt64, needsConfirmation: Bool) -> FrameDecision {
        guard let frame else {
            return FrameDecision(recognize: true, stable: false, reason: "analysis_unavailable",
                                 quietMilliseconds: 0, meanDifference: nil, changedFraction: nil)
        }
        guard let previous else {
            self.previous = frame
            firstObservedAt = now
            lastChangedAt = now
            return FrameDecision(recognize: false, stable: false, reason: "first_observation",
                                 quietMilliseconds: 0, meanDifference: nil, changedFraction: nil)
        }
        let difference = frame.difference(from: previous)
        self.previous = frame
        if !similar(difference) { lastChangedAt = now }
        let quiet = Double(now - (lastChangedAt ?? now)) / 1_000_000
        let stable = similar(difference) && quiet >= Self.quietMilliseconds
        let repeated = recognized.map { similar(frame.difference(from: $0)) } ?? false
        if stable {
            // A failed/empty stable image also stays deduplicated. A fuzzy
            // candidate awaiting its second independent OCR must be retried.
            let skip = repeated && recognitionWasStable && !needsConfirmation
            return FrameDecision(recognize: !skip, stable: true,
                                 reason: skip ? "unchanged_frame" : needsConfirmation ? "candidate_confirmation" : "stable_frame",
                                 quietMilliseconds: quiet, meanDifference: difference.mean, changedFraction: difference.fraction)
        }
        // Once a candidate passed the match thresholds, use the very next
        // observation to confirm it instead of waiting another typing-probe cycle.
        if needsConfirmation {
            return FrameDecision(recognize: true, stable: false, reason: "candidate_recheck",
                                 quietMilliseconds: quiet, meanDifference: difference.mean, changedFraction: difference.fraction)
        }
        let sinceStart = Double(now - (firstObservedAt ?? now)) / 1_000_000
        let sinceRecognition = lastRecognitionAt.map { Double(now - $0) / 1_000_000 } ?? sinceStart
        let probe = sinceStart >= Self.typingProbeMilliseconds && sinceRecognition >= Self.typingProbeMilliseconds
        return FrameDecision(recognize: probe, stable: false, reason: probe ? "typing_probe" : "waiting_for_frame",
                             quietMilliseconds: quiet, meanDifference: difference.mean, changedFraction: difference.fraction)
    }

    mutating func recordRecognition(_ frame: FrameFingerprint?, stable: Bool, at now: UInt64) {
        recognized = frame
        lastRecognitionAt = now
        recognitionWasStable = stable
    }
}

import AppKit

/// Borderless subtitle mode must remain focusable so a click can restore chrome.
final class SubtitleWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

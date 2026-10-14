import AppKit
import ScreenCaptureKit
import Vision

struct CaptureRegion {
    let displayID: CGDirectDisplayID
    // Display-local points, with origin at the top left. ScreenCaptureKit handles pixels.
    let rect: CGRect
}

enum CaptureError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let text): return text }
    }
}

enum RecognitionStage: String {
    case capture = "截图"
    case ocr = "OCR"
}

func recognitionFailureMessage(_ error: Error, stage: RecognitionStage) -> String {
    let nsError = error as NSError
    let diagnostic = "\(nsError.domain) / \(nsError.code)"
    var underlying: NSError? = nsError
    var permissionDenied = false
    // Only ScreenCaptureKit's explicit refusal is a permission failure.
    // Capture configuration, disconnected displays, and Vision errors must keep their own cause.
    for _ in 0..<4 {
        guard let current = underlying else { break }
        if current.domain == SCStreamErrorDomain && current.code == SCStreamError.Code.userDeclined.rawValue {
            permissionDenied = true
            break
        }
        underlying = current.userInfo[NSUnderlyingErrorKey] as? NSError
    }
    if stage == .capture && permissionDenied {
        return "截图权限被系统拒绝（\(diagnostic)）。更新签名后旧授权可能失效：请完全退出应用，在系统设置中关闭再打开本应用的屏幕录制开关，然后重新启动；仍无效时移除旧项并添加当前 .app。"
    }
    return "\(stage.rawValue)失败：\(error.localizedDescription)（\(diagnostic)）"
}

func captureRegion(_ region: CaptureRegion) async throws -> CGImage {
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    guard let display = content.displays.first(where: { $0.displayID == region.displayID }) else {
        throw CaptureError.message("所选显示器已断开，请重新框选。")
    }
    let ownApplications = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
    let filter = SCContentFilter(display: display, excludingApplications: ownApplications, exceptingWindows: [])
    let config = SCStreamConfiguration()
    config.sourceRect = region.rect
    config.width = max(1, Int(region.rect.width * Double(filter.pointPixelScale)))
    config.height = max(1, Int(region.rect.height * Double(filter.pointPixelScale)))
    config.showsCursor = false
    return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
}

func recognizeJapanese(_ image: CGImage) throws -> String {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["ja-JP", "en-US"]
    request.usesLanguageCorrection = true
    let languages = try request.supportedRecognitionLanguages()
    guard languages.contains("ja-JP") else {
        throw CaptureError.message("当前系统的 Vision 不支持日文 OCR。")
    }
    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    // Group baselines before sorting horizontally to avoid a non-transitive comparator.
    let observations = (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
    var lines: [[VNRecognizedTextObservation]] = []
    for observation in observations {
        if let last = lines.last, let anchor = last.first,
           abs(anchor.boundingBox.midY - observation.boundingBox.midY) < min(anchor.boundingBox.height, observation.boundingBox.height) * 0.5 {
            lines[lines.count - 1].append(observation)
        } else { lines.append([observation]) }
    }
    return lines.map { line in
        line.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
            .compactMap { $0.topCandidates(1).first?.string }.joined()
    }.joined(separator: "\n")
}

final class SelectionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class SelectionView: NSView {
    var onSelect: ((CGRect?) -> Void)?
    private var start: CGPoint?
    private var selection = CGRect.zero
    override var acceptsFirstResponder: Bool { true }
    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        selection = .zero
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let end = convert(event.locationInWindow, from: nil)
        selection = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(start.x - end.x), height: abs(start.y - end.y)).intersection(bounds)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        guard selection.width >= 20, selection.height >= 20 else { onSelect?(nil); return }
        onSelect?(CGRect(x: selection.minX, y: bounds.height - selection.maxY, width: selection.width, height: selection.height))
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onSelect?(nil) } else { super.keyDown(with: event) }
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.35).setFill()
        bounds.fill()
        NSColor.systemYellow.setStroke()
        let border = NSBezierPath(rect: selection)
        border.lineWidth = 3
        border.stroke()
        let message = "拖动框选对白文字（不含姓名）；Esc 取消。选区须位于同一显示器。"
        message.draw(at: CGPoint(x: 24, y: bounds.height - 60), withAttributes: [.font: NSFont.systemFont(ofSize: 20), .foregroundColor: NSColor.white])
    }
}

@MainActor
final class RegionSelector {
    private var panels: [SelectionPanel] = []
    private var completion: ((CaptureRegion?) -> Void)?
    func begin(completion: @escaping (CaptureRegion?) -> Void) {
        cancel()
        self.completion = completion
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let panel = SelectionPanel(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            panel.level = .screenSaver
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let view = SelectionView(frame: CGRect(origin: .zero, size: screen.frame.size))
            view.onSelect = { [weak self] rect in
                self?.finish(rect.map { CaptureRegion(displayID: number.uint32Value, rect: $0) })
            }
            panel.contentView = view
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(view)
            panels.append(panel)
        }
        if panels.isEmpty { finish(nil) }
    }
    private func finish(_ result: CaptureRegion?) {
        let callback = completion
        completion = nil
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        callback?(result)
    }
    func cancel() { finish(nil) }
}

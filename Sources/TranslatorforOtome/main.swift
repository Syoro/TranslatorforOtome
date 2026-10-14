import AppKit
import TranslationCore
import UniformTypeIdentifiers

// A CLI path lets file loading and matching be checked without capture permission.
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--check-file" {
    do {
        let store = try TranslationStore.load(url: URL(fileURLWithPath: CommandLine.arguments[2]))
        print("可用记录：\(store.entries.count)")
        if CommandLine.arguments.count >= 4 {
            if let match = store.match(CommandLine.arguments[3]) {
                print("\(match.exact ? "精确" : "模糊")匹配（\(Int(match.score * 100))%）：\(match.entry.translation)")
            } else { print("未找到可靠匹配"); exit(2) }
        }
        exit(0)
    } catch { fputs("\(error.localizedDescription)\n", stderr); exit(1) }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSSplitViewDelegate {
    private var window: NSWindow!
    private var preferences = AppearancePreferences.load()
    private var preferencesController: PreferencesWindowController?
    private var textScrollViews: [NSScrollView] = []
    private let contentStack = NSStackView()
    private let regularControls = NSStackView()
    private let compactControls = NSStackView()
    private var compactAutoItem: NSMenuItem?
    private let dialogueSplit = NSSplitView(frame: NSRect(x: 0, y: 0, width: 600, height: 320))
    private let fileLabel = NSTextField(labelWithString: "尚未加载预翻译文件")
    private let regionLabel = NSTextField(labelWithString: "尚未框选对白区域")
    private let status = NSTextField(wrappingLabelWithString: "选择预翻译文件，再框选已有投屏画面中的对白。")
    private let original = NSTextView()
    private let translation = NSTextView()
    private let autoButton = NSButton(title: "开始自动识别", target: nil, action: nil)
    private let selector = RegionSelector()
    private var store: TranslationStore?
    private var region: CaptureRegion?
    private var timer: Timer?
    private var busy = false
    private var generation = UUID()
    private var stableText = ""
    private var lastShown = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        window = NSWindow(contentRect: NSRect(x: 100, y: 150, width: 640, height: 520), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "TranslatorforOtome"
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.delegate = self
        let content = contentStack
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 8
        content.detachesHiddenViews = true
        content.translatesAutoresizingMaskIntoConstraints = false
        window.contentView!.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor, constant: 12),
            content.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor, constant: -12),
            content.topAnchor.constraint(equalTo: window.contentView!.topAnchor, constant: 12),
            content.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor, constant: -12)
        ])
        let controls = regularControls
        controls.spacing = 8
        for (title, action) in [("打开预翻译文件", #selector(openFile)), ("框选对白区域", #selector(selectRegion)), ("识别一次", #selector(scanOnce))] {
            let button = NSButton(title: title, target: self, action: action)
            controls.addArrangedSubview(button)
        }
        autoButton.target = self
        autoButton.action = #selector(toggleAutomatic)
        controls.addArrangedSubview(autoButton)
        controls.addArrangedSubview(NSButton(title: "偏好设置…", target: self, action: #selector(openPreferences)))
        content.addArrangedSubview(controls)
        configureCompactControls()
        content.addArrangedSubview(compactControls)
        fileLabel.lineBreakMode = .byTruncatingMiddle
        content.addArrangedSubview(fileLabel)
        content.addArrangedSubview(regionLabel)
        content.addArrangedSubview(status)
        dialogueSplit.isVertical = false
        dialogueSplit.dividerStyle = .thin
        dialogueSplit.delegate = self
        dialogueSplit.setAccessibilityLabel("原文与译文分隔线")
        dialogueSplit.addSubview(dialoguePane(title: "识别原文", text: original, fontSize: preferences.originalFontSize, height: 128))
        dialogueSplit.addSubview(dialoguePane(title: "预翻译译文", text: translation, fontSize: preferences.translationFontSize, height: 191))
        content.addArrangedSubview(dialogueSplit)
        NSLayoutConstraint.activate([
            dialogueSplit.widthAnchor.constraint(equalTo: content.widthAnchor),
            dialogueSplit.heightAnchor.constraint(greaterThanOrEqualToConstant: 100),
            status.widthAnchor.constraint(equalTo: content.widthAnchor),
            fileLabel.widthAnchor.constraint(equalTo: content.widthAnchor)
        ])
        window.minSize = NSSize(width: 260, height: 220)
        updateCompactLayout()
        applyAppearance()
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func configureCompactControls() {
        let menu = NSMenu()
        menu.addItem(withTitle: "操作…", action: nil, keyEquivalent: "")
        for (title, action) in [
            ("打开预翻译文件…", #selector(openFile)),
            ("框选对白区域", #selector(selectRegion)),
            ("识别一次", #selector(scanOnce)),
            ("开始自动识别", #selector(toggleAutomatic)),
            ("偏好设置…", #selector(openPreferences)),
            ("显示当前状态…", #selector(showCurrentStatus)),
            ("恢复标准窗口", #selector(restoreWindowSize))
        ] {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            if action == #selector(toggleAutomatic) { compactAutoItem = item }
        }
        let popup = NSPopUpButton(frame: .zero, pullsDown: true)
        popup.menu = menu
        popup.setAccessibilityLabel("操作菜单")
        compactControls.addArrangedSubview(popup)
    }

    func windowDidResize(_ notification: Notification) { updateCompactLayout() }

    private func updateCompactLayout() {
        guard let view = window?.contentView else { return }
        let compact = view.bounds.width < 600 || view.bounds.height < 360
        regularControls.isHidden = compact
        compactControls.isHidden = !compact
        for information in [fileLabel, regionLabel, status] {
            information.isHidden = compact
        }
    }

    @objc private func showCurrentStatus() {
        let alert = NSAlert()
        alert.messageText = "当前状态"
        alert.informativeText = "\(fileLabel.stringValue)\n\(regionLabel.stringValue)\n\(status.stringValue)"
        alert.runModal()
    }

    @objc private func showCompactWindow() {
        window.setContentSize(NSSize(width: 260, height: 198))
        updateCompactLayout()
    }

    @objc private func restoreWindowSize() {
        window.setContentSize(NSSize(width: 640, height: 520))
        updateCompactLayout()
    }

    private func dialoguePane(title: String, text: NSTextView, fontSize: CGFloat, height: CGFloat) -> NSView {
        let pane = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: height))
        let stack = NSStackView(views: [NSTextField(labelWithString: title), textScroll(text, fontSize: fontSize)])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        pane.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            stack.topAnchor.constraint(equalTo: pane.topAnchor, constant: 3),
            stack.bottomAnchor.constraint(equalTo: pane.bottomAnchor, constant: -3),
            stack.arrangedSubviews[1].widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        return pane
    }

    func splitView(_ splitView: NSSplitView, resizeSubviewsWithOldSize oldSize: NSSize) {
        guard splitView.subviews.count == 2 else { return }
        let available = max(0, splitView.bounds.height - splitView.dividerThickness)
        let oldAvailable = oldSize.height - splitView.dividerThickness
        let fraction = oldAvailable > 0 ? splitView.subviews[0].frame.height / oldAvailable : 0.4
        let minimum = min(45, available / 2)
        let firstHeight = min(available - minimum, max(minimum, available * fraction))
        splitView.subviews[0].frame = NSRect(x: 0, y: 0, width: splitView.bounds.width, height: firstHeight)
        splitView.subviews[1].frame = NSRect(x: 0, y: firstHeight + splitView.dividerThickness, width: splitView.bounds.width, height: available - firstHeight)
    }

    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        min(45, (splitView.bounds.height - splitView.dividerThickness) / 2)
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        splitView.bounds.height - splitView.dividerThickness - min(45, (splitView.bounds.height - splitView.dividerThickness) / 2)
    }

    func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool { false }

    private func textScroll(_ text: NSTextView, fontSize: CGFloat) -> NSScrollView {
        text.frame = NSRect(x: 0, y: 0, width: 600, height: 100)
        text.isEditable = false
        text.isSelectable = true
        text.font = NSFont.systemFont(ofSize: fontSize)
        text.textContainerInset = NSSize(width: 8, height: 8)
        text.autoresizingMask = [.width]
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.textContainer?.widthTracksTextView = true
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.documentView = text
        textScrollViews.append(scroll)
        return scroll
    }

    private func buildMenu() {
        let bar = NSMenu()
        let appItem = NSMenuItem()
        bar.addItem(appItem)
        let appMenu = NSMenu()
        let settings = appMenu.addItem(withTitle: "偏好设置…", action: #selector(openPreferences), keyEquivalent: ",")
        settings.target = self
        let compact = appMenu.addItem(withTitle: "小窗口", action: #selector(showCompactWindow), keyEquivalent: "0")
        compact.target = self
        let standard = appMenu.addItem(withTitle: "恢复标准窗口", action: #selector(restoreWindowSize), keyEquivalent: "1")
        standard.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 TranslatorforOtome", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let editItem = NSMenuItem()
        bar.addItem(editItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        NSApp.mainMenu = bar
    }

    @objc private func openPreferences() {
        if preferencesController == nil {
            preferencesController = PreferencesWindowController(preferences: preferences) { [weak self] updated in
                self?.preferences = updated
                self?.applyAppearance()
            }
        }
        preferencesController?.showWindow(nil)
        preferencesController?.window?.makeKeyAndOrderFront(nil)
    }

    private func applyAppearance() {
        // Keep text and controls fully opaque; only the window's backing color has alpha.
        window.isOpaque = false
        window.alphaValue = 1
        window.backgroundColor = preferences.backgroundColor.withAlphaComponent(preferences.backgroundOpacity)
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: preferences.foregroundColor == NSColor.white ? .darkAqua : .aqua)
        for scroll in textScrollViews {
            scroll.drawsBackground = false
            scroll.contentView.drawsBackground = false
        }
        for text in [original, translation] {
            text.drawsBackground = false
            text.textColor = preferences.foregroundColor
        }
        original.font = NSFont.systemFont(ofSize: preferences.originalFontSize)
        translation.font = NSFont.systemFont(ofSize: preferences.translationFontSize)
        window.contentView?.needsDisplay = true
        window.invalidateShadow()
    }

    @objc private func openFile() {
        stopAutomatic()
        generation = UUID()
        let panel = NSOpenPanel()
        panel.title = "选择预翻译 SQLite 或 JSON"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType.json] + ["sqlite", "sqlite3", "db"].compactMap { UTType(filenameExtension: $0) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let token = generation
        status.stringValue = "正在读取文件…"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try TranslationStore.load(url: url) }
            DispatchQueue.main.async {
                guard self.generation == token else { return }
                switch result {
                case .success(let loaded):
                    self.store = loaded
                    self.fileLabel.stringValue = "\(url.lastPathComponent) · \(loaded.entries.count) 条"
                    self.stableText = ""
                    self.lastShown = ""
                    self.original.string = ""
                    self.translation.string = ""
                    self.status.stringValue = "文件已加载；可框选区域或开始识别。"
                case .failure(let error):
                    self.status.stringValue = "加载失败：\(error.localizedDescription) 原有文件仍可使用。"
                }
            }
        }
    }

    @objc private func selectRegion() {
        stopAutomatic()
        generation = UUID()
        selector.begin { [weak self] selected in
            guard let self, let selected else { return }
            self.region = selected
            self.stableText = ""
            self.lastShown = ""
            self.original.string = ""
            self.translation.string = ""
            self.regionLabel.stringValue = "选区：\(Int(selected.rect.width)) × \(Int(selected.rect.height)) 点"
            self.status.stringValue = "区域已选择；请避开姓名、菜单与其他对白。"
        }
    }

    @objc private func scanOnce() { scan(automatic: false) }

    @objc private func toggleAutomatic() {
        if timer != nil { stopAutomatic(); return }
        guard store != nil, region != nil else { status.stringValue = "请先加载文件并框选区域。"; return }
        stableText = ""
        lastShown = ""
        autoButton.title = "停止自动识别"
        compactAutoItem?.title = "停止自动识别"
        timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scan(automatic: true) }
        }
        scan(automatic: true)
    }

    private func stopAutomatic() {
        timer?.invalidate()
        timer = nil
        autoButton.title = "开始自动识别"
        compactAutoItem?.title = "开始自动识别"
        generation = UUID()
    }

    private func scan(automatic: Bool) {
        guard !busy else { return }
        guard let store, let region else { status.stringValue = "请先加载文件并框选区域。"; return }
        busy = true
        let token = generation
        Task {
            defer { busy = false }
            var failureStage = RecognitionStage.capture
            do {
                let image = try await captureRegion(region)
                failureStage = .ocr
                let text = try await Task.detached(priority: .userInitiated) { try recognizeJapanese(image) }.value
                guard generation == token else { return }
                let normalized = TranslationStore.normalize(text)
                if normalized.isEmpty {
                    stableText = ""
                    lastShown = ""
                    original.string = ""
                    translation.string = ""
                    status.stringValue = "选区内未识别到文字。"
                    return
                }
                original.string = text
                if automatic && normalized != stableText {
                    stableText = normalized
                    lastShown = ""
                    translation.string = ""
                    status.stringValue = "等待文字稳定…"
                    return
                }
                if automatic && normalized == lastShown { return }
                let match = await Task.detached(priority: .userInitiated) { store.match(text) }.value
                guard generation == token else { return }
                lastShown = normalized
                if let match {
                    translation.string = match.entry.translation
                    status.stringValue = match.exact ? "精确匹配" : "模糊匹配 · \(Int(match.score * 100))% · 请核对原文"
                } else {
                    translation.string = "未找到可靠译文"
                    status.stringValue = "可能缺少记录、OCR 有误或候选过于接近；可重新框选。"
                }
            } catch {
                guard generation == token else { return }
                stopAutomatic()
                translation.string = ""
                status.stringValue = recognitionFailureMessage(error, stage: failureStage)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { stopAutomatic(); selector.cancel() }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}

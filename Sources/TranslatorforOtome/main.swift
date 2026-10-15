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
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var preferences = AppearancePreferences.load()
    private var preferencesController: PreferencesWindowController?
    private let translation = NSTextView()
    private let subtitleLayoutManager = SubtitleLayoutManager()
    private let autoButton = NSButton()
    private let statusButton = NSButton()
    private var translationScroll: NSScrollView!
    private let selector = RegionSelector()
    private var store: TranslationStore?
    private var region: CaptureRegion?
    private var timer: Timer?
    private var busy = false
    private var generation = UUID()
    private var fileLoadGeneration = UUID()
    private var stableText = ""
    private var lastShown = ""
    private var fileSummary = "尚未加载预翻译文件"
    private var regionSummary = "尚未框选对白区域"
    private var statusText = "选择预翻译文件，再框选已有投屏画面中的对白。"
    private static let lastFileKey = "lastTranslationFilePath"

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        let initialSize = SubtitleTypography.initialContentSize(fontSize: preferences.translationFontSize)
        window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 100, y: 150), size: initialSize), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "TranslatorforOtome"
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.delegate = self
        window.isMovableByWindowBackground = true

        let content = NSStackView()
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 8
        content.translatesAutoresizingMaskIntoConstraints = false
        window.contentView!.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor, constant: 12),
            content.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor, constant: -12),
            content.topAnchor.constraint(equalTo: window.contentView!.topAnchor, constant: 12),
            content.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor, constant: -12)
        ])
        let controls = NSStackView()
        controls.spacing = 8
        controls.heightAnchor.constraint(equalToConstant: 26).isActive = true
        controls.setHuggingPriority(.required, for: .vertical)
        controls.addArrangedSubview(iconButton(symbol: "folder", help: "打开或替换预翻译文件", action: #selector(openFile)))
        controls.addArrangedSubview(iconButton(symbol: "viewfinder", help: "框选对白区域", action: #selector(selectRegion)))
        controls.addArrangedSubview(iconButton(symbol: "text.viewfinder", help: "识别一次", action: #selector(scanOnce)))
        configureIcon(autoButton, symbol: "play.fill", help: "开始自动识别", action: #selector(toggleAutomatic))
        controls.addArrangedSubview(autoButton)
        controls.addArrangedSubview(iconButton(symbol: "gearshape", help: "偏好设置（Command+,）", action: #selector(openPreferences)))
        configureIcon(statusButton, symbol: "info.circle", help: "查看文件、选区和当前状态", action: #selector(showCurrentStatus))
        controls.addArrangedSubview(statusButton)
        content.addArrangedSubview(controls)

        translation.frame = NSRect(x: 0, y: 0, width: initialSize.width - 24, height: SubtitleTypography.threeLineTextHeight(fontSize: preferences.translationFontSize))
        translation.textContainer?.replaceLayoutManager(subtitleLayoutManager)
        translation.isEditable = false
        translation.isSelectable = true
        translation.isRichText = true
        translation.drawsBackground = false
        translation.textContainerInset = NSSize(width: 10, height: 8)
        translation.autoresizingMask = [.width]
        translation.isVerticallyResizable = true
        translation.isHorizontallyResizable = false
        translation.textContainer?.widthTracksTextView = true
        translationScroll = NSScrollView()
        translationScroll.hasVerticalScroller = true
        translationScroll.scrollerStyle = .overlay
        translationScroll.borderType = .noBorder
        translationScroll.drawsBackground = false
        translationScroll.contentView.drawsBackground = false
        translationScroll.documentView = translation
        content.addArrangedSubview(translationScroll)
        NSLayoutConstraint.activate([
            translationScroll.widthAnchor.constraint(equalTo: content.widthAnchor),
            translationScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 40)
        ])
        window.minSize = NSSize(width: 260, height: 140)
        applyAppearance()
        setTranslation("请选择预翻译文件")
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        restoreLastFile()
    }

    private func iconButton(symbol: String, help: String, action: Selector) -> NSButton {
        let button = NSButton()
        configureIcon(button, symbol: symbol, help: help, action: action)
        return button
    }

    private func configureIcon(_ button: NSButton, symbol: String, help: String, action: Selector) {
        button.title = ""
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: help)
        button.image = image?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)) ?? NSImage(named: NSImage.actionTemplateName)
        button.imagePosition = .imageOnly
        button.contentTintColor = .controlAccentColor
        button.bezelStyle = .texturedRounded
        button.wantsLayer = true
        button.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.85).cgColor
        button.layer?.cornerRadius = 5
        button.target = self
        button.action = action
        button.toolTip = help
        button.setAccessibilityLabel(help)
        if !button.constraints.contains(where: { $0.identifier == "toolbar-icon-width" }) {
            let width = button.widthAnchor.constraint(equalToConstant: 28)
            width.identifier = "toolbar-icon-width"
            width.isActive = true
            button.heightAnchor.constraint(equalToConstant: 26).isActive = true
        }
    }

    private func setStatus(_ text: String) {
        statusText = text
        statusButton.toolTip = "当前状态：\n" + text
    }

    private func setTranslation(_ text: String) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = SubtitleTypography.lineSpacing
        let attributes: [NSAttributedString.Key: Any] = [
            .font: SubtitleTypography.font(size: preferences.translationFontSize),
            .foregroundColor: NSColor.white,
            .paragraphStyle: paragraph
        ]
        subtitleLayoutManager.outlineColor = preferences.outlineColor
        translation.typingAttributes = attributes
        translation.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    @objc private func showCurrentStatus() {
        let alert = NSAlert()
        alert.messageText = "当前状态"
        alert.informativeText = "\(fileSummary)\n\(regionSummary)\n\(statusText)"
        alert.runModal()
    }

    @objc private func showCompactWindow() {
        window.setContentSize(SubtitleTypography.initialContentSize(fontSize: preferences.translationFontSize, width: 260))
    }
    @objc private func restoreWindowSize() {
        window.setContentSize(SubtitleTypography.initialContentSize(fontSize: preferences.translationFontSize))
    }

    private func buildMenu() {
        let bar = NSMenu()
        let appItem = NSMenuItem()
        bar.addItem(appItem)
        let appMenu = NSMenu()
        for (title, action, key) in [
            ("偏好设置…", #selector(openPreferences), ","),
            ("小窗口", #selector(showCompactWindow), "0"),
            ("恢复标准窗口", #selector(restoreWindowSize), "1")
        ] {
            let item = appMenu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
        }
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
        window.isOpaque = false
        window.alphaValue = 1
        window.backgroundColor = preferences.backgroundColor.withAlphaComponent(preferences.backgroundOpacity)
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        translation.drawsBackground = false
        translationScroll.drawsBackground = false
        translationScroll.contentView.drawsBackground = false
        setTranslation(translation.string)
        window.contentView?.needsDisplay = true
        window.invalidateShadow()
    }

    @objc private func openFile() {
        stopAutomatic()
        let panel = NSOpenPanel()
        panel.title = "选择预翻译 SQLite 或 JSON"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType.json] + ["sqlite", "sqlite3", "db"].compactMap { UTType(filenameExtension: $0) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        loadFile(url, restoring: false)
    }

    private func restoreLastFile() {
        guard let path = UserDefaults.standard.string(forKey: Self.lastFileKey), !path.isEmpty else { return }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            setStatus("上次使用的预翻译文件或所在目录不存在，请重新导入。")
            return
        }
        loadFile(URL(fileURLWithPath: path), restoring: true)
    }

    private func loadFile(_ url: URL, restoring: Bool) {
        stopAutomatic()
        fileLoadGeneration = UUID()
        let token = fileLoadGeneration
        setStatus(restoring ? "正在恢复上次使用的预翻译文件…" : "正在读取文件…")
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try TranslationStore.load(url: url) }
            DispatchQueue.main.async {
                guard self.fileLoadGeneration == token else { return }
                switch result {
                case .success(let loaded):
                    self.generation = UUID()
                    self.store = loaded
                    self.fileSummary = "\(url.lastPathComponent) · \(loaded.entries.count) 条"
                    UserDefaults.standard.set(url.path, forKey: Self.lastFileKey)
                    self.stableText = ""
                    self.lastShown = ""
                    self.setTranslation("")
                    self.setStatus("文件已加载；可框选区域或开始识别。")
                case .failure(let error):
                    if restoring || self.store == nil {
                        self.store = nil
                        self.fileSummary = "尚未加载预翻译文件"
                        self.setTranslation("请选择预翻译文件")
                        self.setStatus("未能载入预翻译文件，请重新导入：\(error.localizedDescription)")
                    } else {
                        self.setStatus("加载失败：\(error.localizedDescription) 原有文件仍可使用。")
                    }
                }
            }
        }
    }

    @objc private func selectRegion() {
        stopAutomatic()
        selector.begin { [weak self] selected in
            guard let self, let selected else { return }
            self.region = selected
            self.stableText = ""
            self.lastShown = ""
            self.setTranslation("")
            self.regionSummary = "选区：\(Int(selected.rect.width)) × \(Int(selected.rect.height)) 点"
            self.setStatus("区域已选择；请避开姓名、菜单与其他对白。")
        }
    }

    @objc private func scanOnce() { scan(automatic: false) }

    @objc private func toggleAutomatic() {
        if timer != nil { stopAutomatic(); return }
        guard store != nil, region != nil else {
            setStatus("请先加载文件并框选区域。")
            if store == nil { setTranslation("请选择预翻译文件") }
            else { setTranslation("请先框选对白区域") }
            return
        }
        stableText = ""
        lastShown = ""
        configureIcon(autoButton, symbol: "pause.fill", help: "停止自动识别", action: #selector(toggleAutomatic))
        timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scan(automatic: true) }
        }
        scan(automatic: true)
    }

    private func stopAutomatic() {
        timer?.invalidate()
        timer = nil
        configureIcon(autoButton, symbol: "play.fill", help: "开始自动识别", action: #selector(toggleAutomatic))
        generation = UUID()
    }

    private func scan(automatic: Bool) {
        guard !busy else { return }
        guard let store, let region else {
            setStatus("请先加载文件并框选区域。")
            if self.store == nil { setTranslation("请选择预翻译文件") }
            else { setTranslation("请先框选对白区域") }
            return
        }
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
                    setTranslation("")
                    setStatus("选区内未识别到文字。")
                    return
                }
                if automatic && normalized != stableText {
                    stableText = normalized
                    lastShown = ""
                    setTranslation("")
                    setStatus("等待文字稳定…")
                    return
                }
                if automatic && normalized == lastShown { return }
                let match = await Task.detached(priority: .userInitiated) { store.match(text) }.value
                guard generation == token else { return }
                lastShown = normalized
                if let match {
                    setTranslation(match.entry.translation)
                    setStatus(match.exact ? "精确匹配" : "模糊匹配 · \(Int(match.score * 100))% · 请核对游戏原文")
                } else {
                    setTranslation("未找到可靠译文")
                    setStatus("可能缺少记录、OCR 有误或候选过于接近；可重新框选。")
                }
            } catch {
                guard generation == token else { return }
                stopAutomatic()
                setTranslation("识别失败，请点击状态图标查看详情")
                setStatus(recognitionFailureMessage(error, stage: failureStage))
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

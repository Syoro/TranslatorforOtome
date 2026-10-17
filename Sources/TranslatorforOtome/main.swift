import AppKit
import QuartzCore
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
    private var toolbarStack: NSStackView?
    private var controlsVisible = true
    private var updatingWindowPresentation = false
    private static let focusedWindowStyle: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
    private var preferences = AppearancePreferences.load()
    private var preferencesController: PreferencesWindowController?
    private let translation = SubtitleTextView()
    private let subtitleLayoutManager = SubtitleLayoutManager()
    private var toolbarButtons: [NSButton] = []
    private let autoButton = NSButton()
    private let statusButton = NSButton()
    private var translationScroll: NSScrollView!
    private var updatingTranslationLayout = false
    private var hasDisplayedTranslation = false
    private var frameMonitor = ScreenChangeMonitor()
    private var pendingRejection: String?
    private let selector = RegionSelector()
    private var store: TranslationStore?
    private var region: CaptureRegion?
    private var timer: Timer?
    private var busy = false
    private var generation = UUID()
    private var fileLoadGeneration = UUID()
    private var stableText = ""
    private var candidateSource = ""
    private var candidateSupport = 0
    private var lastShown = ""
    private var pendingTextSince: UInt64?
    private var fileSummary = "尚未加载预翻译文件"
    private var regionSummary = "尚未框选对白区域"
    private var statusText = "选择预翻译文件，再框选已有投屏画面中的对白。"
    private static let scanInterval: TimeInterval = 0.5
    private static let lastFileKey = "lastTranslationFilePath"

    func applicationDidFinishLaunching(_ notification: Notification) {
        DiagnosticLog.shared.record("app_start", fields: [
            "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown",
            "build": Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown",
            "bundle_id": Bundle.main.bundleIdentifier ?? "unknown",
            "app_path": Bundle.main.bundleURL.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"),
            "system": ProcessInfo.processInfo.operatingSystemVersionString
        ])
        NSSetUncaughtExceptionHandler { exception in
            DiagnosticLog.shared.record("uncaught_exception", level: "error", fields: [
                "name": exception.name.rawValue,
                "call_stack": exception.callStackSymbols
            ])
        }
        buildMenu()
        let initialSize = SubtitleTypography.initialContentSize(fontSize: preferences.translationFontSize)
        window = SubtitleWindow(contentRect: NSRect(origin: NSPoint(x: 100, y: 150), size: initialSize), styleMask: Self.focusedWindowStyle, backing: .buffered, defer: false)
        window.title = "预制菜装盘大师"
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
        toolbarStack = controls
        controls.spacing = 8
        controls.widthAnchor.constraint(equalToConstant: 6 * 28 + 5 * 8).isActive = true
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
        // Keep the toolbar's layout space while hiding its child stack, so
        // subtitles do not jump when focus moves between the game and this app.
        let toolbarHost = NSView()
        controls.translatesAutoresizingMaskIntoConstraints = false
        toolbarHost.addSubview(controls)
        NSLayoutConstraint.activate([
            toolbarHost.widthAnchor.constraint(equalToConstant: 6 * 28 + 5 * 8),
            toolbarHost.heightAnchor.constraint(equalToConstant: 26),
            controls.leadingAnchor.constraint(equalTo: toolbarHost.leadingAnchor),
            controls.topAnchor.constraint(equalTo: toolbarHost.topAnchor)
        ])
        toolbarHost.setContentHuggingPriority(.required, for: .vertical)
        content.addArrangedSubview(toolbarHost)

        translation.frame = NSRect(x: 0, y: 0, width: initialSize.width - 24, height: SubtitleTypography.threeLineTextHeight(fontSize: preferences.translationFontSize))
        translation.textContainer?.replaceLayoutManager(subtitleLayoutManager)
        translation.isEditable = false
        translation.isSelectable = true
        translation.isRichText = true
        translation.drawsBackground = false
        translation.wantsLayer = true
        translation.layerContentsRedrawPolicy = .onSetNeedsDisplay
        translation.layer?.backgroundColor = NSColor.clear.cgColor
        translation.textContainerInset = NSSize(width: 10, height: 8)
        translation.autoresizingMask = [.width]
        translation.isVerticallyResizable = true
        translation.isHorizontallyResizable = false
        translation.maxSize = NSSize(width: initialSize.width - 24, height: .greatestFiniteMagnitude)
        translation.textContainer?.containerSize = NSSize(width: initialSize.width - 44, height: .greatestFiniteMagnitude)
        translation.textContainer?.heightTracksTextView = false
        translation.textContainer?.maximumNumberOfLines = 0
        translation.textContainer?.lineBreakMode = .byCharWrapping
        translation.textContainer?.widthTracksTextView = true
        translationScroll = NSScrollView()
        let subtitleClip = SubtitleClipView()
        subtitleClip.drawsBackground = false
        subtitleClip.wantsLayer = true
        subtitleClip.layerContentsRedrawPolicy = .onSetNeedsDisplay
        subtitleClip.layer?.backgroundColor = NSColor.clear.cgColor
        translationScroll.contentView = subtitleClip
        translationScroll.wantsLayer = true
        translationScroll.layer?.backgroundColor = NSColor.clear.cgColor
        translationScroll.hasVerticalScroller = true
        translationScroll.hasHorizontalScroller = false
        translationScroll.autohidesScrollers = true
        translationScroll.scrollerStyle = .overlay
        translationScroll.borderType = .noBorder
        translationScroll.drawsBackground = false
        translationScroll.contentView.drawsBackground = false
        translationScroll.documentView = translation
        translationScroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(translationViewportChanged(_:)),
                                               name: NSView.frameDidChangeNotification,
                                               object: translationScroll.contentView)
        content.addArrangedSubview(translationScroll)
        NSLayoutConstraint.activate([
            translationScroll.widthAnchor.constraint(equalTo: content.widthAnchor),
            translationScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 40)
        ])
        window.minSize = NSSize(width: 260, height: 140)
        window.contentView?.layoutSubtreeIfNeeded()
        synchronizeTranslationWidth()
        applyAppearance()
        setPlaceholder("请选择预翻译文件")
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        updateWindowPresentation()
        DiagnosticLog.shared.record("window_ready", fields: [
            "content_width": initialSize.width, "content_height": initialSize.height,
            "font": SubtitleTypography.font(size: preferences.translationFontSize).fontName,
            "font_size": preferences.translationFontSize, "background_opacity": preferences.backgroundOpacity,
            "outline_width": preferences.outlineWidth,
            "icon_opacity": preferences.iconOpacity, "toolbar_buttons": toolbarButtons.count,
            "progressive_enabled": preferences.progressiveEnabled, "progressive_coverage": preferences.progressiveCoverage, "matching_similarity": preferences.matchingSimilarity
        ])
        restoreLastFile()
    }

    func windowDidBecomeKey(_ notification: Notification) { updateWindowPresentation() }
    func windowDidResignKey(_ notification: Notification) { updateWindowPresentation() }
    func windowDidDeminiaturize(_ notification: Notification) { updateWindowPresentation(force: true) }
    func windowDidExitFullScreen(_ notification: Notification) { updateWindowPresentation(force: true) }
    func applicationDidBecomeActive(_ notification: Notification) { updateWindowPresentation() }
    func applicationDidResignActive(_ notification: Notification) { updateWindowPresentation() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil)
        updateWindowPresentation(force: true)
        return true
    }

    private func updateWindowPresentation(force: Bool = false) {
        guard let window, let toolbarStack, translationScroll != nil,
              !updatingWindowPresentation, !window.isMiniaturized else { return }
        let focused = window.isKeyWindow && NSApp.isActive
        guard force || focused != controlsVisible else { return }
        updatingWindowPresentation = true
        defer { updatingWindowPresentation = false }
        controlsVisible = focused
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        // Preserve the content's screen rectangle, rather than the outer frame:
        // removing a titlebar must not move or resize the subtitle viewport.
        if !window.styleMask.contains(.fullScreen) {
            let contentRect = window.contentRect(forFrameRect: window.frame)
            let style: NSWindow.StyleMask = focused ? Self.focusedWindowStyle : [.borderless]
            let minimumFrame = NSRect(x: 0, y: 0, width: 260, height: 140)
            let minimumContent = NSWindow.contentRect(forFrameRect: minimumFrame, styleMask: Self.focusedWindowStyle).size
            window.minSize = focused ? minimumFrame.size : minimumContent
            window.styleMask = style
            window.setFrame(NSWindow.frameRect(forContentRect: contentRect, styleMask: style), display: true)
        }
        window.titleVisibility = focused ? .visible : .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(kind)?.isHidden = !focused
        }
        toolbarStack.isHidden = !focused
        window.hasShadow = focused
        window.isMovableByWindowBackground = focused
        window.backgroundColor = focused ? preferences.backgroundColor.withAlphaComponent(preferences.backgroundOpacity) : .clear
        translationScroll.hasVerticalScroller = focused
        window.contentView?.layoutSubtreeIfNeeded()
        synchronizeTranslationWidth()
        translation.needsDisplay = true
        translationScroll.contentView.needsDisplay = true
        window.contentView?.needsDisplay = true
        window.invalidateShadow()
        DiagnosticLog.shared.record("window_presentation_changed", fields: [
            "focused": focused, "controls_visible": focused, "subtitle_only": !focused,
            "content_width": window.contentView?.bounds.width ?? 0,
            "content_height": window.contentView?.bounds.height ?? 0
        ])
    }

    private func iconButton(symbol: String, help: String, action: Selector) -> NSButton {
        let button = NSButton()
        configureIcon(button, symbol: symbol, help: help, action: action)
        return button
    }

    private func configureIcon(_ button: NSButton, symbol: String, help: String, action: Selector) {
        button.title = ""
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: help)
        button.image = image?.withSymbolConfiguration(iconConfiguration()) ?? NSImage(named: NSImage.actionTemplateName)
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.imageScaling = .scaleProportionallyDown
        button.contentTintColor = preferences.outlineColor
        button.alphaValue = preferences.iconOpacity
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .vertical)
        if !toolbarButtons.contains(where: { $0 === button }) { toolbarButtons.append(button) }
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

    private func iconConfiguration() -> NSImage.SymbolConfiguration {
        NSImage.SymbolConfiguration(pointSize: 18, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [preferences.outlineColor]))
    }

    private func setStatus(_ text: String) {
        statusText = text
        statusButton.toolTip = "当前状态：\n" + text
    }

    @objc private func translationViewportChanged(_ notification: Notification) {
        synchronizeTranslationWidth()
    }

    private func synchronizeTranslationWidth() {
        guard let scroll = translationScroll, !updatingTranslationLayout else { return }
        let viewport = scroll.contentView.bounds.size
        guard viewport.width > 0 else { return }
        updatingTranslationLayout = true
        defer { updatingTranslationLayout = false }
        translation.minSize = NSSize(width: 0, height: max(0, viewport.height))
        translation.maxSize = NSSize(width: viewport.width, height: .greatestFiniteMagnitude)
        translation.setFrameSize(NSSize(width: viewport.width, height: max(viewport.height, translation.frame.height)))
        translation.textContainer?.containerSize = NSSize(width: max(1, viewport.width - translation.textContainerInset.width * 2),
                                                         height: .greatestFiniteMagnitude)
        translation.sizeToFit()
        translation.needsDisplay = true
    }

    /// Recognition state must never overwrite a successfully displayed subtitle.
    private func setPlaceholder(_ text: String) {
        guard !hasDisplayedTranslation else { return }
        setTranslation(text)
    }

    private func setTranslation(_ text: String) {
        // Submit content, layout and surface invalidation in one transaction;
        // there is no empty-string frame between the old and new subtitle.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let previousCharacterCount = translation.string.count
        let previousViewHeight = translation.bounds.height
        translation.displayRevision += 1
        let contentChanged = translation.string != text
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = SubtitleTypography.lineSpacing
        paragraph.lineBreakMode = .byCharWrapping
        let attributes: [NSAttributedString.Key: Any] = [
            .font: SubtitleTypography.font(size: preferences.translationFontSize),
            .foregroundColor: NSColor.white,
            .paragraphStyle: paragraph
        ]
        subtitleLayoutManager.outlineColor = preferences.outlineColor
        subtitleLayoutManager.outlineWidth = preferences.outlineWidth
        subtitleLayoutManager.needsDrawDiagnostic = true
        subtitleLayoutManager.displayRevision = translation.displayRevision
        translation.typingAttributes = attributes
        translation.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attributes))
        synchronizeTranslationWidth()
        if contentChanged { translation.scrollRangeToVisible(NSRange(location: 0, length: 0)) }
        // Invalidate the full viewport, not just the new glyph bounds: the old
        // subtitle may have been wider, taller, scrolled or thickly outlined.
        translation.needsDisplay = true
        translationScroll?.contentView.needsDisplay = true
        translationScroll?.needsDisplay = true
        window.contentView?.needsDisplay = true
        window.invalidateShadow()
        DiagnosticLog.shared.record("translation_updated", fields: [
            "character_count": text.count, "view_width": translation.bounds.width,
            "view_height": translation.bounds.height, "outline_width": preferences.outlineWidth,
            "font_size": preferences.translationFontSize,
            "viewport_width": translationScroll?.contentView.bounds.width ?? 0,
            "container_width": translation.textContainer?.containerSize.width ?? 0,
            "wrapping": "character", "display_revision": translation.displayRevision,
            "previous_character_count": previousCharacterCount, "previous_view_height": previousViewHeight,
            "redraw": "clear_full_viewport"
        ])
    }

    @objc private func showCurrentStatus() {
        let alert = NSAlert()
        alert.messageText = "当前状态"
        alert.informativeText = "\(fileSummary)\n\(regionSummary)\n\(statusText)\n\n日志：\(DiagnosticLog.fileURL.path)"
        alert.runModal()
    }

    @objc private func openLogsFolder() {
        DiagnosticLog.shared.record("logs_folder_opened")
        NSWorkspace.shared.open(DiagnosticLog.directoryURL)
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
            ("打开日志文件夹", #selector(openLogsFolder), "l"),
            ("小窗口", #selector(showCompactWindow), "0"),
            ("恢复标准窗口", #selector(restoreWindowSize), "1")
        ] {
            let item = appMenu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
        }
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 预制菜装盘大师", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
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
                guard let self else { return }
                if self.preferences.progressiveEnabled != updated.progressiveEnabled || self.preferences.progressiveCoverage != updated.progressiveCoverage || self.preferences.matchingSimilarity != updated.matchingSimilarity {
                    self.generation = UUID()
                    self.frameMonitor = ScreenChangeMonitor()
                    self.pendingRejection = nil
                    self.stableText = ""
                    self.resetCandidateSupport()
                    self.lastShown = ""
                    self.pendingTextSince = nil
                }
                self.preferences = updated
                self.applyAppearance()
                DiagnosticLog.shared.record("appearance_changed", fields: [
                    "font_size": updated.translationFontSize,
                    "background_opacity": updated.backgroundOpacity,
                    "outline_rgb": updated.outlineRGB,
                    "outline_width": updated.outlineWidth,
                    "icon_opacity": updated.iconOpacity,
                    "progressive_enabled": updated.progressiveEnabled,
                    "progressive_coverage": updated.progressiveCoverage,
                    "matching_similarity": updated.matchingSimilarity
                ])
            }
        }
        preferencesController?.showWindow(nil)
        preferencesController?.window?.makeKeyAndOrderFront(nil)
    }

    private func applyAppearance() {
        window.isOpaque = false
        window.alphaValue = 1
        window.backgroundColor = controlsVisible ? preferences.backgroundColor.withAlphaComponent(preferences.backgroundOpacity) : .clear
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        translation.drawsBackground = false
        translationScroll.drawsBackground = false
        translationScroll.contentView.drawsBackground = false
        for button in toolbarButtons {
            button.contentTintColor = preferences.outlineColor
            button.image = button.image?.withSymbolConfiguration(iconConfiguration())
            button.alphaValue = preferences.iconOpacity
            button.needsDisplay = true
        }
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
        guard let path = UserDefaults.standard.string(forKey: Self.lastFileKey), !path.isEmpty else {
            DiagnosticLog.shared.record("file_restore_skipped", fields: ["reason": "no_saved_file"])
            return
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            DiagnosticLog.shared.record("file_restore_missing", level: "warning", fields: ["file_name": URL(fileURLWithPath: path).lastPathComponent, "is_directory": isDirectory.boolValue])
            setStatus("上次使用的预翻译文件或所在目录不存在，请重新导入。")
            return
        }
        loadFile(URL(fileURLWithPath: path), restoring: true)
    }

    private func loadFile(_ url: URL, restoring: Bool) {
        stopAutomatic()
        fileLoadGeneration = UUID()
        let token = fileLoadGeneration
        let started = DispatchTime.now().uptimeNanoseconds
        DiagnosticLog.shared.record("file_load_started", fields: ["file_name": url.lastPathComponent, "restoring": restoring])
        setStatus(restoring ? "正在恢复上次使用的预翻译文件…" : "正在读取文件…")
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try TranslationStore.load(url: url) }
            DispatchQueue.main.async {
                guard self.fileLoadGeneration == token else {
                    DiagnosticLog.shared.record("file_load_discarded", fields: ["reason": "newer_load_started"])
                    return
                }
                switch result {
                case .success(let loaded):
                    self.generation = UUID()
                    self.frameMonitor = ScreenChangeMonitor()
                    self.pendingRejection = nil
                    self.store = loaded
                    DiagnosticLog.shared.record("file_load_completed", fields: [
                        "file_name": url.lastPathComponent, "entries": loaded.entries.count,
                        "restoring": restoring, "elapsed_ms": DiagnosticLog.milliseconds(since: started)
                    ])
                    self.fileSummary = "\(url.lastPathComponent) · \(loaded.entries.count) 条"
                    UserDefaults.standard.set(url.path, forKey: Self.lastFileKey)
                    self.stableText = ""
                    self.resetCandidateSupport()
                    self.lastShown = ""
                    self.setPlaceholder("等待对白…")
                    self.setStatus("文件已加载；可框选区域或开始识别。")
                case .failure(let error):
                    DiagnosticLog.shared.failure("file_load_failed", error: error, fields: [
                        "file_name": url.lastPathComponent, "restoring": restoring,
                        "elapsed_ms": DiagnosticLog.milliseconds(since: started), "kept_previous": !restoring && self.store != nil
                    ])
                    if restoring || self.store == nil {
                        self.store = nil
                        self.fileSummary = "尚未加载预翻译文件"
                        self.setPlaceholder("请选择预翻译文件")
                        self.setStatus("未能载入预翻译文件，请重新导入：\(error.localizedDescription)")
                    } else {
                        self.setStatus("加载失败：\(error.localizedDescription) 原有文件仍可使用。")
                    }
                }
            }
        }
    }

    @objc private func selectRegion() {
        DiagnosticLog.shared.record("region_selection_started")
        stopAutomatic()
        selector.begin { [weak self] selected in
            guard let self else { return }
            guard let selected else {
                DiagnosticLog.shared.record("region_selection_cancelled")
                return
            }
            DiagnosticLog.shared.record("region_selected", fields: [
                "display_id": selected.displayID, "x": selected.rect.minX, "y": selected.rect.minY,
                "width": selected.rect.width, "height": selected.rect.height
            ])
            self.region = selected
            self.stableText = ""
            self.resetCandidateSupport()
            self.lastShown = ""
            self.setPlaceholder("等待对白…")
            self.regionSummary = "选区：\(Int(selected.rect.width)) × \(Int(selected.rect.height)) 点"
            self.setStatus("区域已选择；请避开姓名、菜单与其他对白。")
        }
    }

    @objc private func scanOnce() { scan(automatic: false) }

    @objc private func toggleAutomatic() {
        if timer != nil { stopAutomatic(); return }
        guard store != nil, region != nil else {
            setStatus("请先加载文件并框选区域。")
            if store == nil { setPlaceholder("请选择预翻译文件") }
            else { setPlaceholder("请先框选对白区域") }
            return
        }
        stableText = ""
        frameMonitor = ScreenChangeMonitor()
        pendingRejection = nil
        resetCandidateSupport()
        lastShown = ""
        configureIcon(autoButton, symbol: "pause.fill", help: "停止自动识别", action: #selector(toggleAutomatic))
        DiagnosticLog.shared.record("automatic_started", fields: ["poll_interval_ms": Int(Self.scanInterval * 1000), "required_candidate_support": 2, "matching_similarity": preferences.matchingSimilarity, "frame_stability_enabled": true, "typing_probe_interval_ms": 1000])
        timer = Timer.scheduledTimer(withTimeInterval: Self.scanInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scan(automatic: true) }
        }
        scan(automatic: true)
    }

    private func stopAutomatic() {
        if timer != nil { DiagnosticLog.shared.record("automatic_stopped") }
        resetCandidateSupport()
        timer?.invalidate()
        timer = nil
        configureIcon(autoButton, symbol: "play.fill", help: "开始自动识别", action: #selector(toggleAutomatic))
        generation = UUID()
        frameMonitor = ScreenChangeMonitor()
        pendingRejection = nil
    }

    private func resetCandidateSupport() {
        candidateSource = ""
        candidateSupport = 0
        pendingTextSince = nil
    }

    private func rejectionDescription(_ reason: String) -> String {
        switch reason {
        case "too_short": return "有效文字不足 8 字，等待更多文字"
        case "low_similarity": return "最佳候选未达到匹配相似度"
        case "low_coverage": return "已出现内容尚未达到提前显示比例"
        case "ambiguous": return "多个候选分数接近，等待更多文字"
        case "exact_conflict", "ocr_key_conflict": return "相同原文或比较键对应多个译文"
        default: return "没有达到搜索下限的候选；可能有错漏、选区混入其他文字或文件缺少记录"
        }
    }

    private func scan(automatic: Bool) {
        guard !busy else {
            DiagnosticLog.shared.record("scan_skipped_busy", level: "debug", fields: ["automatic": automatic])
            return
        }
        guard let store, let region else {
            setStatus("请先加载文件并框选区域。")
            if self.store == nil { setPlaceholder("请选择预翻译文件") }
            else { setPlaceholder("请先框选对白区域") }
            return
        }
        busy = true
        let token = generation
        let scanStarted = DispatchTime.now().uptimeNanoseconds
        let scanID = UUID().uuidString
        let progressiveEnabled = preferences.progressiveEnabled
        let progressiveCoverage = preferences.progressiveCoverage
        let matchingSimilarity = preferences.matchingSimilarity
        Task {
            var metrics: [String: Any] = ["scan_id": scanID, "automatic": automatic, "translation_replaced": false]
            metrics["had_previous_translation"] = hasDisplayedTranslation
            var outcome = "cancelled"
            defer {
                busy = false
                metrics["total_ms"] = DiagnosticLog.milliseconds(since: scanStarted)
                metrics["outcome"] = outcome
                DiagnosticLog.shared.record("scan_completed", fields: metrics)
            }
            var failureStage = RecognitionStage.capture
            do {
                let captureStarted = DispatchTime.now().uptimeNanoseconds
                metrics["preflight_allowed"] = CGPreflightScreenCaptureAccess()
                let image = try await captureRegion(region)
                metrics["capture_ms"] = DiagnosticLog.milliseconds(since: captureStarted)
                metrics["image_width"] = image.width
                metrics["image_height"] = image.height
                metrics["image_buffer_bytes"] = image.bytesPerRow * image.height
                let analysisStarted = DispatchTime.now().uptimeNanoseconds
                let fingerprint = await Task.detached(priority: .userInitiated) { makeFrameFingerprint(image) }.value
                guard generation == token else { return }
                metrics["frame_analysis_ms"] = DiagnosticLog.milliseconds(since: analysisStarted)
                var stableFrame = true
                var quietMilliseconds = Double.infinity
                if automatic {
                    let decision = frameMonitor.observe(fingerprint, at: DispatchTime.now().uptimeNanoseconds,
                                                        needsConfirmation: candidateSupport == 1)
                    stableFrame = decision.stable
                    quietMilliseconds = decision.quietMilliseconds
                    metrics["frame_reason"] = decision.reason
                    metrics["frame_stable"] = stableFrame
                    metrics["frame_quiet_ms"] = decision.quietMilliseconds
                    metrics["frame_mean_difference"] = decision.meanDifference
                    metrics["frame_changed_fraction"] = decision.changedFraction
                    if !decision.recognize {
                        outcome = decision.reason == "unchanged_frame" ? "unchanged_frame" : "waiting_for_frame"
                        if decision.reason == "unchanged_frame" {
                            if let pendingRejection, quietMilliseconds >= 1000 {
                                outcome = "no_reliable_match"
                                setStatus(pendingRejection + "；保留当前译文。")
                                self.pendingRejection = nil
                            }
                        } else {
                            pendingRejection = nil
                            setStatus("对白画面仍在变化，等待稳定；保留当前译文。")
                        }
                        return
                    }
                }
                pendingRejection = nil
                failureStage = .ocr
                let ocrStarted = DispatchTime.now().uptimeNanoseconds
                let text = try await Task.detached(priority: .userInitiated) { try recognizeJapanese(image) }.value
                guard generation == token else { return }
                frameMonitor.recordRecognition(fingerprint, stable: stableFrame, at: DispatchTime.now().uptimeNanoseconds)
                metrics["ocr_ms"] = DiagnosticLog.milliseconds(since: ocrStarted)
                metrics["recognized_characters"] = text.count
                let normalized = TranslationStore.normalize(text)
                if normalized.isEmpty {
                    outcome = "no_text"
                    pendingTextSince = nil
                    stableText = ""
                    resetCandidateSupport()
                    lastShown = ""
                    setPlaceholder("等待对白…")
                    setStatus("选区内暂未识别到文字；保留当前译文。")
                    return
                }
                if automatic && normalized == lastShown { outcome = "unchanged"; return }
                let matchStarted = DispatchTime.now().uptimeNanoseconds
                let evaluation = await Task.detached(priority: .userInitiated) {
                    store.evaluate(text, allowPrefix: progressiveEnabled, minimumCoverage: progressiveCoverage,
                                   threshold: matchingSimilarity)
                }.value
                guard generation == token else { return }
                metrics["match_ms"] = DiagnosticLog.milliseconds(since: matchStarted)
                metrics["match_reason"] = evaluation.reason
                metrics["candidate_count"] = evaluation.candidateCount
                metrics["searched_candidates"] = evaluation.searchedCandidates
                metrics["best_score"] = evaluation.bestScore
                metrics["runner_up_score"] = evaluation.runnerUpScore
                metrics["best_coverage"] = evaluation.bestCoverage
                metrics["matching_similarity"] = matchingSimilarity
                metrics["minimum_coverage"] = progressiveCoverage
                if let match = evaluation.match {
                    let direct = match.comparison == "exact" || match.comparison == "ocr_key"
                    if automatic && !direct {
                        if candidateSource == match.entry.source { candidateSupport = min(2, candidateSupport + 1) }
                        else {
                            candidateSource = match.entry.source
                            candidateSupport = 1
                            pendingTextSince = DispatchTime.now().uptimeNanoseconds
                        }
                        metrics["candidate_support"] = candidateSupport
                        if candidateSupport < 2 {
                            outcome = "waiting_for_candidate"
                            stableText = normalized
                            lastShown = ""
                            setStatus("已找到候选，等待下一次识别确认…")
                            return
                        }
                    } else {
                        candidateSource = match.entry.source
                        candidateSupport = 2
                    }
                    if let pendingTextSince { metrics["stability_wait_ms"] = DiagnosticLog.milliseconds(since: pendingTextSince) }
                    pendingTextSince = nil
                    stableText = normalized
                    lastShown = normalized
                    outcome = match.comparison == "exact" ? "exact_match" : match.comparison == "ocr_key" ? "ocr_key_match" : match.partial ? "fuzzy_prefix_match" : "fuzzy_match"
                    metrics["match_score"] = match.score
                    metrics["comparison"] = match.comparison
                    metrics["prefix_coverage"] = match.coverage
                    metrics["translation_characters"] = match.entry.translation.count
                    metrics["translation_replaced"] = !hasDisplayedTranslation || translation.string != match.entry.translation
                    hasDisplayedTranslation = true
                    if translation.string != match.entry.translation { setTranslation(match.entry.translation) }
                    if match.exact { setStatus("精确匹配") }
                    else if match.comparison == "ocr_key" { setStatus("OCR 比较键匹配 · 已兼容外层引号与标点差异") }
                    else if match.partial {
                        setStatus("模糊前缀 · 相似度 \(Int((match.score * 100).rounded()))% · 已出现 \(Int((match.coverage * 100).rounded()))% · 请核对游戏原文")
                    } else { setStatus("模糊匹配 · \(Int((match.score * 100).rounded()))% · 请核对游戏原文") }
                } else {
                    resetCandidateSupport()
                    let explanation = rejectionDescription(evaluation.reason)
                    stableText = normalized
                    lastShown = automatic && !stableFrame ? "" : normalized
                    setPlaceholder("等待可匹配的对白…")
                    if automatic && (!stableFrame || quietMilliseconds < 1000) {
                        if stableFrame { pendingRejection = explanation }
                        metrics["rejection_deferred"] = true
                        outcome = "waiting_for_dialogue"
                        setStatus("对白仍在显示，等待后续文字；保留当前译文。")
                    } else {
                        outcome = "no_reliable_match"
                        setStatus(explanation + "；保留当前译文。")
                    }
                }
            } catch {
                guard generation == token else { return }
                outcome = "error"
                metrics["failed_stage"] = failureStage.rawValue
                DiagnosticLog.shared.failure("scan_failed", error: error, fields: [
                    "scan_id": scanID, "stage": failureStage.rawValue,
                    "elapsed_ms": DiagnosticLog.milliseconds(since: scanStarted),
                    "preflight_allowed": CGPreflightScreenCaptureAccess()
                ])
                stopAutomatic()
                setPlaceholder("识别已停止，请点击状态图标查看详情")
                setStatus(recognitionFailureMessage(error, stage: failureStage))
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) {
        stopAutomatic()
        selector.cancel()
        DiagnosticLog.shared.record("app_terminate")
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}

import AppKit

struct AppearancePreferences: Codable {
    var backgroundRGB: [Double]? = nil
    var backgroundOpacity: Double = 0
    var outlineRGB: [Double] = [0.1, 0.6, 1]
    var outlineWidth: Double = 0.7
    var iconOpacity: Double = 1
    var progressiveEnabled: Bool = true
    var progressiveCoverage: Double = 0.70
    var matchingSimilarity: Double = 0.85
    var translationFontSize: Double = 22
    private static let storageKey = "appearancePreferences.v2"

    private enum CodingKeys: String, CodingKey {
        case backgroundRGB, backgroundOpacity, outlineRGB, outlineWidth, translationFontSize
        case iconOpacity, progressiveEnabled, progressiveCoverage, matchingSimilarity
    }

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        backgroundRGB = try values.decodeIfPresent([Double].self, forKey: .backgroundRGB)
        backgroundOpacity = try values.decodeIfPresent(Double.self, forKey: .backgroundOpacity) ?? 0
        outlineRGB = try values.decodeIfPresent([Double].self, forKey: .outlineRGB) ?? [0.1, 0.6, 1]
        outlineWidth = try values.decodeIfPresent(Double.self, forKey: .outlineWidth) ?? 0.7
        iconOpacity = try values.decodeIfPresent(Double.self, forKey: .iconOpacity) ?? 1
        progressiveEnabled = try values.decodeIfPresent(Bool.self, forKey: .progressiveEnabled) ?? true
        progressiveCoverage = try values.decodeIfPresent(Double.self, forKey: .progressiveCoverage) ?? 0.70
        matchingSimilarity = try values.decodeIfPresent(Double.self, forKey: .matchingSimilarity) ?? 0.85
        translationFontSize = try values.decodeIfPresent(Double.self, forKey: .translationFontSize) ?? 22
    }

    var backgroundColor: NSColor { color(backgroundRGB, fallback: .windowBackgroundColor) }
    var outlineColor: NSColor { color(outlineRGB, fallback: .systemBlue) }

    private func color(_ rgb: [Double]?, fallback: NSColor) -> NSColor {
        guard let rgb, rgb.count == 3 else { return fallback }
        return NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
    }

    static func load() -> AppearancePreferences {
        var value = Self()
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode(Self.self, from: data) {
            value = saved
        } else if let data = UserDefaults.standard.data(forKey: "appearancePreferences.v1"),
                  let legacy = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            // Preserve the old font and background color; the new overlay starts transparent.
            value.backgroundRGB = legacy["backgroundRGB"] as? [Double]
            value.translationFontSize = legacy["translationFontSize"] as? Double ?? 22
        }
        value.backgroundOpacity = clamp(value.backgroundOpacity, to: 0...1, fallback: 0)
        value.iconOpacity = clamp(value.iconOpacity, to: 0...1, fallback: 1)
        value.progressiveCoverage = clamp(value.progressiveCoverage, to: 0.50...0.95, fallback: 0.70)
        value.matchingSimilarity = clamp(value.matchingSimilarity, to: 0.70...1, fallback: 0.85)
        value.outlineWidth = clamp(value.outlineWidth, to: 0...4, fallback: 0.7)
        value.translationFontSize = clamp(value.translationFontSize, to: 8...72, fallback: 22)
        if let rgb = value.backgroundRGB {
            value.backgroundRGB = rgb.count == 3 ? rgb.map { clamp($0, to: 0...1, fallback: 0.5) } : nil
        }
        value.outlineRGB = value.outlineRGB.count == 3 ? value.outlineRGB.map { clamp($0, to: 0...1, fallback: 0.5) } : Self().outlineRGB
        value.save()
        return value
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>, fallback: Double) -> Double {
        value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : fallback
    }
}

@MainActor
final class PreferencesWindowController: NSWindowController, NSTextFieldDelegate {
    private var preferences: AppearancePreferences
    private let onChange: (AppearancePreferences) -> Void
    private let backgroundWell = NSColorWell()
    private let outlineWell = NSColorWell()
    private let opacitySlider = NSSlider(value: 0, minValue: 0, maxValue: 100, target: nil, action: nil)
    private let opacityLabel = NSTextField(labelWithString: "0%")
    private let outlineSlider = NSSlider(value: 0.7, minValue: 0, maxValue: 4, target: nil, action: nil)
    private let outlineWidthField = NSTextField()
    private let iconOpacitySlider = NSSlider(value: 100, minValue: 0, maxValue: 100, target: nil, action: nil)
    private let iconOpacityLabel = NSTextField(labelWithString: "100%")
    private let progressiveToggle = NSButton(checkboxWithTitle: "逐字对白提前显示", target: nil, action: nil)
    private let coverageSlider = NSSlider(value: 70, minValue: 50, maxValue: 95, target: nil, action: nil)
    private let coverageLabel = NSTextField(labelWithString: "70%")
    private let similaritySlider = NSSlider(value: 85, minValue: 70, maxValue: 100, target: nil, action: nil)
    private let similarityLabel = NSTextField(labelWithString: "85%")
    private let translationField = NSTextField()
    private let translationStepper = NSStepper()
    private let settingsStack = NSStackView()
    private let moreSection = NSStackView()
    private let moreButton = NSButton(title: "更多", target: nil, action: nil)
    private var moreExpanded = false

    init(preferences: AppearancePreferences, onChange: @escaping (AppearancePreferences) -> Void) {
        self.preferences = preferences
        self.onChange = onChange
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 520, height: 610), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "偏好设置"
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        super.init(window: panel)
        buildInterface()
        refreshControls()
        resizeToFitSettings()
        panel.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func buildInterface() {
        let stack = settingsStack
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        window!.contentView!.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: window!.contentView!.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: window!.contentView!.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: window!.contentView!.topAnchor, constant: 24)
        ])
        configureWell(backgroundWell, name: "窗口底色", action: #selector(backgroundChanged))
        configureWell(outlineWell, name: "译文描边颜色", action: #selector(outlineChanged))
        stack.addArrangedSubview(row("窗口底色", controls: [backgroundWell, NSButton(title: "选择颜色…", target: self, action: #selector(chooseBackground))]))
        opacitySlider.target = self
        opacitySlider.action = #selector(opacityChanged)
        opacitySlider.isContinuous = true
        opacitySlider.setAccessibilityLabel("底色不透明度")
        opacitySlider.widthAnchor.constraint(equalToConstant: 200).isActive = true
        opacityLabel.widthAnchor.constraint(equalToConstant: 44).isActive = true
        stack.addArrangedSubview(row("底色不透明度", controls: [opacitySlider, opacityLabel]))
        stack.addArrangedSubview(row("译文描边颜色", controls: [outlineWell, NSButton(title: "选择颜色…", target: self, action: #selector(chooseOutline))]))
        outlineSlider.target = self
        outlineSlider.action = #selector(outlineSliderChanged)
        outlineSlider.isContinuous = true
        outlineSlider.setAccessibilityLabel("译文描边粗细")
        outlineSlider.widthAnchor.constraint(equalToConstant: 140).isActive = true
        let widthFormatter = NumberFormatter()
        widthFormatter.numberStyle = .decimal
        widthFormatter.usesGroupingSeparator = false
        widthFormatter.minimumFractionDigits = 0
        widthFormatter.maximumFractionDigits = 1
        widthFormatter.minimum = 0
        widthFormatter.maximum = 4
        outlineWidthField.formatter = widthFormatter
        outlineWidthField.delegate = self
        outlineWidthField.target = self
        outlineWidthField.action = #selector(outlineWidthChanged)
        outlineWidthField.setAccessibilityLabel("译文描边粗细数值，0 至 4 点")
        outlineWidthField.widthAnchor.constraint(equalToConstant: 56).isActive = true
        stack.addArrangedSubview(row("译文描边粗细", controls: [outlineSlider, outlineWidthField, NSTextField(labelWithString: "pt")]))
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.allowsFloats = false
        formatter.usesGroupingSeparator = false
        formatter.minimum = 8
        formatter.maximum = 72
        translationField.formatter = formatter
        translationField.delegate = self
        translationField.target = self
        translationField.action = #selector(fontChanged)
        translationField.setAccessibilityLabel("译文字号")
        translationField.widthAnchor.constraint(equalToConstant: 64).isActive = true
        translationStepper.minValue = 8
        translationStepper.maxValue = 72
        translationStepper.increment = 1
        translationStepper.valueWraps = false
        translationStepper.target = self
        translationStepper.action = #selector(stepperChanged)
        translationStepper.setAccessibilityLabel("译文字号微调")
        stack.addArrangedSubview(row("译文字号", controls: [translationField, translationStepper, NSTextField(labelWithString: "pt")]))
        configurePercentSlider(iconOpacitySlider, label: iconOpacityLabel, name: "图标不透明度", action: #selector(iconOpacityChanged))
        stack.addArrangedSubview(row("图标不透明度", controls: [iconOpacitySlider, iconOpacityLabel]))
        progressiveToggle.target = self
        progressiveToggle.action = #selector(progressiveChanged)
        stack.addArrangedSubview(progressiveToggle)
        moreButton.target = self
        moreButton.action = #selector(toggleMore)
        moreButton.isBordered = false
        moreButton.imagePosition = .imageLeading
        moreButton.alignment = .left
        moreButton.setAccessibilityLabel("展开更多设置")
        updateMoreButton()
        stack.addArrangedSubview(moreButton)
        moreSection.orientation = .vertical
        moreSection.alignment = .leading
        moreSection.spacing = 18
        moreSection.widthAnchor.constraint(equalToConstant: 472).isActive = true
        stack.addArrangedSubview(moreSection)
        stack.setVisibilityPriority(.notVisible, for: moreSection)
        configurePercentSlider(coverageSlider, label: coverageLabel, name: "提前显示比例", action: #selector(coverageChanged))
        moreSection.addArrangedSubview(row("提前显示比例", controls: [coverageSlider, coverageLabel]))
        configurePercentSlider(similaritySlider, label: similarityLabel, name: "匹配相似度", action: #selector(similarityChanged))
        moreSection.addArrangedSubview(row("匹配相似度", controls: [similaritySlider, similarityLabel]))
        let explanation = NSTextField(wrappingLabelWithString: "相似度越低越容忍错漏，也更容易误配；提前比例控制整句出现多少。模糊匹配至少 8 个有效字符，候选接近时等待。图标隐藏后可用 ⌘, 打开设置。")
        explanation.widthAnchor.constraint(equalToConstant: 472).isActive = true
        moreSection.addArrangedSubview(explanation)
        moreSection.addArrangedSubview(NSTextField(labelWithString: "白色字心。描边 0 pt 为关闭；底色不透明度 0% 为全透明。"))
        moreSection.addArrangedSubview(NSButton(title: "恢复默认", target: self, action: #selector(restoreDefaults)))
    }

    private func updateMoreButton() {
        moreButton.image = NSImage(systemSymbolName: moreExpanded ? "chevron.down" : "chevron.right", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        moreButton.setAccessibilityLabel(moreExpanded ? "收起更多设置" : "展开更多设置")
    }

    @objc private func toggleMore() {
        if moreExpanded { window?.makeFirstResponder(moreButton) }
        moreExpanded.toggle()
        settingsStack.setVisibilityPriority(moreExpanded ? .mustHold : .notVisible, for: moreSection)
        updateMoreButton()
        resizeToFitSettings()
        DiagnosticLog.shared.record("preferences_more_toggled", fields: ["expanded": moreExpanded])
    }

    private func resizeToFitSettings() {
        guard let window else { return }
        window.contentView?.layoutSubtreeIfNeeded()
        let size = NSSize(width: 520, height: ceil(settingsStack.fittingSize.height) + 48)
        let targetSize = window.frameRect(forContentRect: NSRect(origin: .zero, size: size)).size
        var frame = window.frame
        frame.origin.y += frame.height - targetSize.height
        frame.size = targetSize
        window.setFrame(frame, display: true, animate: false)
    }

    private func configurePercentSlider(_ slider: NSSlider, label: NSTextField, name: String, action: Selector) {
        slider.target = self
        slider.action = action
        slider.isContinuous = true
        slider.setAccessibilityLabel(name)
        slider.widthAnchor.constraint(equalToConstant: 200).isActive = true
        label.widthAnchor.constraint(equalToConstant: 44).isActive = true
    }

    private func configureWell(_ well: NSColorWell, name: String, action: Selector) {
        well.supportsAlpha = false
        well.target = self
        well.action = action
        well.setAccessibilityLabel(name)
        well.widthAnchor.constraint(equalToConstant: 64).isActive = true
        well.heightAnchor.constraint(equalToConstant: 28).isActive = true
    }

    private func row(_ title: String, controls: [NSView]) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.widthAnchor.constraint(equalToConstant: 100).isActive = true
        let row = NSStackView(views: [label] + controls)
        row.spacing = 10
        return row
    }

    private func refreshControls() {
        backgroundWell.color = preferences.backgroundColor
        outlineWell.color = preferences.outlineColor
        outlineSlider.doubleValue = preferences.outlineWidth
        outlineWidthField.doubleValue = preferences.outlineWidth
        opacitySlider.doubleValue = preferences.backgroundOpacity * 100
        opacityLabel.stringValue = "\(Int(opacitySlider.doubleValue.rounded()))%"
        translationField.integerValue = Int(preferences.translationFontSize)
        translationStepper.doubleValue = preferences.translationFontSize
        iconOpacitySlider.doubleValue = preferences.iconOpacity * 100
        iconOpacityLabel.stringValue = "\(Int(iconOpacitySlider.doubleValue.rounded()))%"
        progressiveToggle.state = preferences.progressiveEnabled ? .on : .off
        coverageSlider.doubleValue = preferences.progressiveCoverage * 100
        coverageLabel.stringValue = "\(Int(coverageSlider.doubleValue.rounded()))%"
        coverageSlider.isEnabled = preferences.progressiveEnabled
        similaritySlider.doubleValue = preferences.matchingSimilarity * 100
        similarityLabel.stringValue = "\(Int((preferences.matchingSimilarity * 100).rounded()))%"
    }

    private func publish() {
        preferences.save()
        onChange(preferences)
    }

    private func chooseColor(_ well: NSColorWell) {
        NSColorPanel.shared.showsAlpha = false
        NSColorPanel.shared.color = well.color
        well.activate(true)
        NSColorPanel.shared.makeKeyAndOrderFront(nil)
    }

    @objc private func chooseBackground() { chooseColor(backgroundWell) }
    @objc private func chooseOutline() { chooseColor(outlineWell) }

    @objc private func backgroundChanged() {
        guard let color = backgroundWell.color.usingColorSpace(.sRGB) else { return }
        preferences.backgroundRGB = [Double(color.redComponent), Double(color.greenComponent), Double(color.blueComponent)]
        publish()
    }

    @objc private func outlineChanged() {
        guard let color = outlineWell.color.usingColorSpace(.sRGB) else { return }
        preferences.outlineRGB = [Double(color.redComponent), Double(color.greenComponent), Double(color.blueComponent)]
        publish()
    }

    @objc private func opacityChanged() {
        preferences.backgroundOpacity = opacitySlider.doubleValue / 100
        opacityLabel.stringValue = "\(Int(opacitySlider.doubleValue.rounded()))%"
        publish()
    }

    @objc private func iconOpacityChanged() {
        preferences.iconOpacity = iconOpacitySlider.doubleValue.rounded() / 100
        iconOpacityLabel.stringValue = "\(Int((preferences.iconOpacity * 100).rounded()))%"
        publish()
    }

    @objc private func progressiveChanged() {
        preferences.progressiveEnabled = progressiveToggle.state == .on
        coverageSlider.isEnabled = preferences.progressiveEnabled
        publish()
    }

    @objc private func coverageChanged() {
        preferences.progressiveCoverage = coverageSlider.doubleValue.rounded() / 100
        coverageLabel.stringValue = "\(Int((preferences.progressiveCoverage * 100).rounded()))%"
        publish()
    }

    @objc private func similarityChanged() {
        preferences.matchingSimilarity = similaritySlider.doubleValue.rounded() / 100
        similarityLabel.stringValue = "\(Int((preferences.matchingSimilarity * 100).rounded()))%"
        publish()
    }

    @objc private func fontChanged() {
        updateFont(Double(min(72, max(8, translationField.integerValue))))
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        if field === outlineWidthField { outlineWidthChanged() }
        else if field === translationField { fontChanged() }
    }

    @objc private func outlineSliderChanged() { updateOutlineWidth(outlineSlider.doubleValue) }
    @objc private func outlineWidthChanged() { updateOutlineWidth(outlineWidthField.doubleValue) }

    private func updateOutlineWidth(_ value: Double) {
        let finite = value.isFinite ? value : 0.7
        preferences.outlineWidth = (min(4, max(0, finite)) * 10).rounded() / 10
        outlineSlider.doubleValue = preferences.outlineWidth
        outlineWidthField.doubleValue = preferences.outlineWidth
        publish()
    }
    @objc private func stepperChanged() { updateFont(translationStepper.doubleValue) }

    private func updateFont(_ value: Double) {
        preferences.translationFontSize = value
        translationField.integerValue = Int(value)
        translationStepper.doubleValue = value
        publish()
    }

    @objc private func restoreDefaults() {
        window?.makeFirstResponder(nil)
        backgroundWell.deactivate()
        outlineWell.deactivate()
        NSColorPanel.shared.orderOut(nil)
        preferences = AppearancePreferences()
        refreshControls()
        publish()
    }
}

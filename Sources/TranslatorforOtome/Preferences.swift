import AppKit

struct AppearancePreferences: Codable {
    var backgroundRGB: [Double]? = nil
    var backgroundOpacity: Double = 0
    var outlineRGB: [Double] = [0.1, 0.6, 1]
    var translationFontSize: Double = 22
    private static let storageKey = "appearancePreferences.v2"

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
    private let translationField = NSTextField()
    private let translationStepper = NSStepper()

    init(preferences: AppearancePreferences, onChange: @escaping (AppearancePreferences) -> Void) {
        self.preferences = preferences
        self.onChange = onChange
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 330), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "偏好设置"
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        super.init(window: panel)
        buildInterface()
        refreshControls()
        panel.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func buildInterface() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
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
        stack.addArrangedSubview(NSTextField(labelWithString: "白色文字内里，彩色描边。底色不透明度 0% 为完全透明。"))
        stack.addArrangedSubview(NSButton(title: "恢复默认", target: self, action: #selector(restoreDefaults)))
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
        opacitySlider.doubleValue = preferences.backgroundOpacity * 100
        opacityLabel.stringValue = "\(Int(opacitySlider.doubleValue.rounded()))%"
        translationField.integerValue = Int(preferences.translationFontSize)
        translationStepper.doubleValue = preferences.translationFontSize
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

    @objc private func fontChanged() {
        updateFont(Double(min(72, max(8, translationField.integerValue))))
    }

    func controlTextDidEndEditing(_ notification: Notification) { fontChanged() }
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

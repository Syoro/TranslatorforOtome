import AppKit

struct AppearancePreferences: Codable {
    var backgroundRGB: [Double]? = nil
    var backgroundOpacity: Double = 1
    var originalFontSize: Double = 16
    var translationFontSize: Double = 22
    private static let storageKey = "appearancePreferences.v1"

    var backgroundColor: NSColor {
        guard let rgb = backgroundRGB, rgb.count == 3 else { return .windowBackgroundColor }
        return NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
    }

    var foregroundColor: NSColor {
        guard let color = backgroundColor.usingColorSpace(.sRGB) else { return .labelColor }
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent) + 0.0722 * linear(color.blueComponent)
        return luminance > 0.179 ? .black : .white
    }

    static func load() -> AppearancePreferences {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              var value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        value.backgroundOpacity = clamp(value.backgroundOpacity, to: 0...1, fallback: 1)
        value.originalFontSize = clamp(value.originalFontSize, to: 8...72, fallback: 16)
        value.translationFontSize = clamp(value.translationFontSize, to: 8...72, fallback: 22)
        if let rgb = value.backgroundRGB {
            value.backgroundRGB = rgb.count == 3 ? rgb.map { clamp($0, to: 0...1, fallback: 0.5) } : nil
        }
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
    private let colorWell = NSColorWell()
    private let opacitySlider = NSSlider(value: 100, minValue: 0, maxValue: 100, target: nil, action: nil)
    private let opacityLabel = NSTextField(labelWithString: "100%")
    private let originalField = NSTextField()
    private let translationField = NSTextField()
    private let originalStepper = NSStepper()
    private let translationStepper = NSStepper()

    init(preferences: AppearancePreferences, onChange: @escaping (AppearancePreferences) -> Void) {
        self.preferences = preferences
        self.onChange = onChange
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: false)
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
        colorWell.supportsAlpha = false
        colorWell.target = self
        colorWell.action = #selector(colorChanged)
        colorWell.setAccessibilityLabel("窗口底色")
        colorWell.widthAnchor.constraint(equalToConstant: 64).isActive = true
        colorWell.heightAnchor.constraint(equalToConstant: 28).isActive = true
        stack.addArrangedSubview(row("窗口底色", controls: [colorWell, NSButton(title: "选择颜色…", target: self, action: #selector(chooseColor))]))
        opacitySlider.target = self
        opacitySlider.action = #selector(opacityChanged)
        opacitySlider.isContinuous = true
        opacitySlider.setAccessibilityLabel("底色不透明度")
        opacitySlider.widthAnchor.constraint(equalToConstant: 200).isActive = true
        opacityLabel.widthAnchor.constraint(equalToConstant: 44).isActive = true
        stack.addArrangedSubview(row("底色不透明度", controls: [opacitySlider, opacityLabel]))
        configureFontField(originalField, stepper: originalStepper, name: "原文字号", tag: 0)
        configureFontField(translationField, stepper: translationStepper, name: "译文字号", tag: 1)
        stack.addArrangedSubview(row("原文字号", controls: [originalField, originalStepper, NSTextField(labelWithString: "pt")]))
        stack.addArrangedSubview(row("译文字号", controls: [translationField, translationStepper, NSTextField(labelWithString: "pt")]))
        stack.addArrangedSubview(NSTextField(labelWithString: "仅底色透明；文字保持清晰。修改实时生效并自动保存。"))
        stack.addArrangedSubview(NSButton(title: "恢复默认", target: self, action: #selector(restoreDefaults)))
    }

    private func row(_ title: String, controls: [NSView]) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.widthAnchor.constraint(equalToConstant: 100).isActive = true
        let row = NSStackView(views: [label] + controls)
        row.spacing = 10
        return row
    }

    private func configureFontField(_ field: NSTextField, stepper: NSStepper, name: String, tag: Int) {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.allowsFloats = false
        formatter.usesGroupingSeparator = false
        formatter.minimum = 8
        formatter.maximum = 72
        field.formatter = formatter
        field.delegate = self
        field.target = self
        field.action = #selector(fontFieldChanged(_:))
        field.tag = tag
        field.setAccessibilityLabel(name)
        field.widthAnchor.constraint(equalToConstant: 64).isActive = true
        stepper.minValue = 8
        stepper.maxValue = 72
        stepper.increment = 1
        stepper.valueWraps = false
        stepper.tag = tag
        stepper.target = self
        stepper.action = #selector(fontStepperChanged(_:))
        stepper.setAccessibilityLabel(name + "微调")
    }

    private func refreshControls() {
        colorWell.color = preferences.backgroundColor
        opacitySlider.doubleValue = preferences.backgroundOpacity * 100
        opacityLabel.stringValue = "\(Int(opacitySlider.doubleValue.rounded()))%"
        originalField.integerValue = Int(preferences.originalFontSize)
        translationField.integerValue = Int(preferences.translationFontSize)
        originalStepper.doubleValue = preferences.originalFontSize
        translationStepper.doubleValue = preferences.translationFontSize
    }

    private func publish() {
        preferences.save()
        onChange(preferences)
    }

    @objc private func chooseColor() {
        NSColorPanel.shared.showsAlpha = false
        NSColorPanel.shared.color = colorWell.color
        colorWell.activate(true)
        NSColorPanel.shared.makeKeyAndOrderFront(nil)
    }

    @objc private func colorChanged() {
        guard let color = colorWell.color.usingColorSpace(.sRGB) else { return }
        preferences.backgroundRGB = [Double(color.redComponent), Double(color.greenComponent), Double(color.blueComponent)]
        publish()
    }

    @objc private func opacityChanged() {
        preferences.backgroundOpacity = opacitySlider.doubleValue / 100
        opacityLabel.stringValue = "\(Int(opacitySlider.doubleValue.rounded()))%"
        publish()
    }

    @objc private func fontFieldChanged(_ field: NSTextField) {
        let value = Double(min(72, max(8, field.integerValue)))
        updateFont(value, tag: field.tag)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        fontFieldChanged(field)
    }

    @objc private func fontStepperChanged(_ stepper: NSStepper) {
        updateFont(stepper.doubleValue, tag: stepper.tag)
    }

    private func updateFont(_ value: Double, tag: Int) {
        if tag == 0 {
            preferences.originalFontSize = value
            originalField.integerValue = Int(value)
            originalStepper.doubleValue = value
        } else {
            preferences.translationFontSize = value
            translationField.integerValue = Int(value)
            translationStepper.doubleValue = value
        }
        publish()
    }

    @objc private func restoreDefaults() {
        window?.makeFirstResponder(nil)
        colorWell.deactivate()
        NSColorPanel.shared.orderOut(nil)
        preferences = AppearancePreferences()
        refreshControls()
        publish()
    }
}

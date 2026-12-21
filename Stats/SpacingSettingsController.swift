import AppKit

/// Window for trying menu bar spacing without rebuilding. It may later hold the rest of Settings.
final class SpacingSettingsController: NSWindowController {
    var onChange: (() -> Void)?

    private var spacing = MenuBarSpacing.load()
    private let edgeValue = NSTextField(labelWithString: "")
    private let cpuNetworkValue = NSTextField(labelWithString: "")
    private let ratesValue = NSTextField(labelWithString: "")
    private let edgeSlider = NSSlider()
    private let cpuNetworkSlider = NSSlider()
    private let ratesSlider = NSSlider()

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 200),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Settings"
        window.isReleasedWhenClosed = false
        self.init(window: window)
        window.contentView = makeContent()
        show(spacing)
    }

    func showWindow() {
        spacing = MenuBarSpacing.load()
        show(spacing)
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }

    private func makeContent() -> NSView {
        configure(edgeSlider, value: spacing.edgePadding)
        configure(cpuNetworkSlider, value: spacing.cpuNetwork)
        configure(ratesSlider, value: spacing.rates)

        let reset = NSButton(title: "Reset", target: self, action: #selector(resetSpacing(_:)))
        reset.bezelStyle = .rounded

        let stack = NSStackView(views: [
            row(title: "Pill edge padding", slider: edgeSlider, value: edgeValue),
            row(title: "CPU and network", slider: cpuNetworkSlider, value: cpuNetworkValue),
            row(title: "Download and upload", slider: ratesSlider, value: ratesValue),
            reset,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 22),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -22),
            edgeSlider.widthAnchor.constraint(equalToConstant: 180),
            cpuNetworkSlider.widthAnchor.constraint(equalToConstant: 180),
            ratesSlider.widthAnchor.constraint(equalToConstant: 180),
        ])
        let size = NSSize(width: stack.fittingSize.width + 48, height: stack.fittingSize.height + 44)
        content.setFrameSize(size)
        window?.setContentSize(size)
        return content
    }

    private func configure(_ slider: NSSlider, value: Double) {
        slider.minValue = 0
        slider.maxValue = 24
        slider.doubleValue = value
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(spacingChanged(_:))
    }

    private func row(title: String, slider: NSSlider, value: NSTextField) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.widthAnchor.constraint(equalToConstant: 150).isActive = true
        value.alignment = .right
        value.widthAnchor.constraint(equalToConstant: 28).isActive = true
        let row = NSStackView(views: [label, slider, value])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        return row
    }

    @objc private func spacingChanged(_ sender: NSSlider) {
        spacing.edgePadding = edgeSlider.doubleValue.rounded()
        spacing.cpuNetwork = cpuNetworkSlider.doubleValue.rounded()
        spacing.rates = ratesSlider.doubleValue.rounded()
        spacing.save()
        show(spacing)
        onChange?()
    }

    @objc private func resetSpacing(_ sender: Any?) {
        spacing = .default
        spacing.save()
        show(spacing)
        onChange?()
    }

    private func show(_ spacing: MenuBarSpacing) {
        edgeSlider.doubleValue = spacing.edgePadding
        cpuNetworkSlider.doubleValue = spacing.cpuNetwork
        ratesSlider.doubleValue = spacing.rates
        edgeValue.stringValue = "\(Int(spacing.edgePadding))"
        cpuNetworkValue.stringValue = "\(Int(spacing.cpuNetwork))"
        ratesValue.stringValue = "\(Int(spacing.rates))"
    }
}

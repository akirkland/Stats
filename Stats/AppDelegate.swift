import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var cpuItem: NSStatusItem?
    private var networkItem: NSStatusItem?
    private var cpuDetailItem: NSMenuItem?
    private var networkDetailItem: NSMenuItem?
    private let cpuSampler = CPUSampler()
    private let networkSampler = NetworkSampler()
    private var cpuWindow = SampleWindow(capacity: 3)
    private var downloadWindow = SampleWindow(capacity: 3)
    private var uploadWindow = SampleWindow(capacity: 3)
    private var displayedCPU: Double?
    private var displayedDownload: Double?
    private var displayedUpload: Double?
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        applyVisibility()
        primeSamplers()

        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
    }

    private func refresh() {
        let cpu = cpuSampler.sample()
        let network = networkSampler.sample()
        displayedCPU = cpuWindow.add(cpu.percent)
        displayedDownload = downloadWindow.add(network.downloadBytesPerSecond)
        displayedUpload = uploadWindow.add(network.uploadBytesPerSecond)
        paint()
    }

    /// First reading only establishes a baseline, so it stays out of the average.
    private func primeSamplers() {
        _ = cpuSampler.sample()
        _ = networkSampler.sample()
    }

    private func paint() {
        cpuItem?.button?.title = Self.cpuTitle(displayedCPU)
        networkItem?.button?.title = Self.networkTitle(
            download: displayedDownload,
            upload: displayedUpload
        )
        cpuDetailItem?.title = Self.cpuDetail(displayedCPU)
        networkDetailItem?.title = Self.networkDetail(
            download: displayedDownload,
            upload: displayedUpload
        )
    }

    @objc private func toggleCPU(_ sender: Any?) {
        setVisibility(cpu: !showsCPU, network: showsNetwork)
    }

    @objc private func toggleNetwork(_ sender: Any?) {
        setVisibility(cpu: showsCPU, network: !showsNetwork)
    }

    @objc private func quit(_ sender: Any?) {
        NSApp.terminate(nil)
    }

    @objc func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(toggleCPU(_:)):
            return !showsCPU || showsNetwork
        case #selector(toggleNetwork(_:)):
            return !showsNetwork || showsCPU
        default:
            return true
        }
    }

    private func setVisibility(cpu visibleCPU: Bool, network visibleNetwork: Bool) {
        var visibleCPU = visibleCPU
        if !visibleCPU && !visibleNetwork {
            visibleCPU = true
        }
        showsCPU = visibleCPU
        showsNetwork = visibleNetwork
        applyVisibility()
    }

    /// Network is created first so it sits to the right of the CPU item.
    private func applyVisibility() {
        removeItem(&cpuItem, detail: &cpuDetailItem)
        removeItem(&networkItem, detail: &networkDetailItem)

        if showsNetwork {
            let network = makeStatusItem(
                title: Self.networkTitle(download: nil, upload: nil),
                detailTitle: "Download —, upload —"
            )
            networkItem = network.item
            networkDetailItem = network.detail
        }
        if showsCPU {
            let cpu = makeStatusItem(title: Self.cpuTitle(nil), detailTitle: "CPU —")
            cpuItem = cpu.item
            cpuDetailItem = cpu.detail
        }
        paint()
    }

    private func removeItem(_ item: inout NSStatusItem?, detail: inout NSMenuItem?) {
        if let item {
            NSStatusBar.system.removeStatusItem(item)
        }
        item = nil
        detail = nil
    }

    private func makeStatusItem(title: String, detailTitle: String) -> (item: NSStatusItem, detail: NSMenuItem) {
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let textWidth = (title as NSString).size(withAttributes: [.font: font]).width
        let item = NSStatusBar.system.statusItem(withLength: ceil(textWidth) + Self.statusItemPadding)
        item.button?.title = title
        item.button?.font = font

        let detail = NSMenuItem(title: detailTitle, action: nil, keyEquivalent: "")
        detail.isEnabled = false

        let showCPU = visibilityItem(
            title: "Show CPU",
            shown: showsCPU,
            canHide: showsNetwork,
            action: #selector(toggleCPU(_:))
        )
        let showNetwork = visibilityItem(
            title: "Show Network",
            shown: showsNetwork,
            canHide: showsCPU,
            action: #selector(toggleNetwork(_:))
        )

        let quit = NSMenuItem(title: "Quit", action: #selector(quit(_:)), keyEquivalent: "q")
        quit.target = self

        let menu = NSMenu()
        menu.addItem(detail)
        menu.addItem(.separator())
        menu.addItem(showCPU)
        menu.addItem(showNetwork)
        menu.addItem(.separator())
        menu.addItem(quit)
        item.menu = menu
        return (item, detail)
    }

    private func visibilityItem(title: String, shown: Bool, canHide: Bool, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = shown ? .on : .off
        item.isEnabled = !shown || canHide
        return item
    }

    private var showsCPU: Bool {
        get { UserDefaults.standard.object(forKey: Self.showCPUKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.showCPUKey) }
    }

    private var showsNetwork: Bool {
        get { UserDefaults.standard.object(forKey: Self.showNetworkKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.showNetworkKey) }
    }

    private static let showCPUKey = "showCPU"
    private static let showNetworkKey = "showNetwork"

    private static func cpuTitle(_ percent: Double?) -> String {
        guard let percent else { return padded("—", width: cpuTitleWidth) }
        return padded(String(format: "%d%%", clampedPercent(percent)), width: cpuTitleWidth)
    }

    private static func cpuDetail(_ percent: Double?) -> String {
        guard let percent else { return "CPU —" }
        return "CPU \(clampedPercent(percent))%"
    }

    private static func networkTitle(download: Double?, upload: Double?) -> String {
        let down = download.map(compact) ?? "—"
        let up = upload.map(compact) ?? "—"
        return "↓\(padded(down, width: rateTitleWidth)) ↑\(padded(up, width: rateTitleWidth))"
    }

    /// Leading spaces keep every title the same width, so the status item does not move.
    private static func padded(_ text: String, width: Int) -> String {
        guard text.count < width else { return text }
        return String(repeating: " ", count: width - text.count) + text
    }

    private static func networkDetail(download: Double?, upload: Double?) -> String {
        guard let download, let upload else { return "Download —, upload —" }
        return "Download \(spelled(download)), upload \(spelled(upload))"
    }

    private static func clampedPercent(_ percent: Double) -> Int {
        min(100, max(0, Int(percent.rounded())))
    }

    private static func compact(_ bytesPerSecond: Double) -> String {
        let value = max(0, bytesPerSecond)
        for (scale, suffix) in byteScales where value >= scale {
            return magnitude(value / scale) + suffix
        }
        return String(format: "%.0f", value)
    }

    private static func spelled(_ bytesPerSecond: Double) -> String {
        let value = max(0, bytesPerSecond)
        for (scale, suffix) in spelledScales where value >= scale {
            return magnitude(value / scale) + " " + suffix
        }
        return String(format: "%.0f B/s", value)
    }

    private static func magnitude(_ value: Double) -> String {
        if value >= 10 {
            return String(format: "%.0f", value)
        }
        return String(format: "%.1f", value)
    }

    /// "100%" is the widest CPU title.
    private static let cpuTitleWidth = 4
    /// "1000G" is the widest compact rate.
    private static let rateTitleWidth = 5
    /// Extra points on top of the text width so the label is not flush with the item edges.
    private static let statusItemPadding: CGFloat = 12

    private static let byteScales: [(Double, String)] = [
        (1_000_000_000, "G"),
        (1_000_000, "M"),
        (1_000, "K"),
    ]

    private static let spelledScales: [(Double, String)] = [
        (1_000_000_000, "GB/s"),
        (1_000_000, "MB/s"),
        (1_000, "KB/s"),
    ]
}

/// Mean of the most recent samples. The window fills one sample at a time.
private struct SampleWindow {
    private var values: [Double] = []
    let capacity: Int

    mutating func add(_ value: Double?) -> Double? {
        guard let value else { return average }
        values.append(value)
        if values.count > capacity {
            values.removeFirst(values.count - capacity)
        }
        return average
    }

    private var average: Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }
}

@main
enum StatsMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        app.run()
    }
}

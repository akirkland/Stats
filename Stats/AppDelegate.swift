import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var cpuItem: NSStatusItem?
    private var networkItem: NSStatusItem?
    private var cpuDetailItem: NSMenuItem?
    private var networkDetailItem: NSMenuItem?
    private let cpuSampler = CPUSampler()
    private let networkSampler = NetworkSampler()
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Network is created first so it sits to the right of the CPU item.
        let network = makeStatusItem(detailTitle: "Download —, upload —")
        let cpu = makeStatusItem(detailTitle: "CPU —")
        cpuItem = cpu.item
        cpuDetailItem = cpu.detail
        networkItem = network.item
        networkDetailItem = network.detail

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
        cpuItem?.button?.title = Self.cpuTitle(cpu.percent)
        networkItem?.button?.title = Self.networkTitle(
            download: network.downloadBytesPerSecond,
            upload: network.uploadBytesPerSecond
        )
        cpuDetailItem?.title = Self.cpuDetail(cpu.percent)
        networkDetailItem?.title = Self.networkDetail(
            download: network.downloadBytesPerSecond,
            upload: network.uploadBytesPerSecond
        )
    }

    @objc private func quit(_ sender: Any?) {
        NSApp.terminate(nil)
    }

    private func makeStatusItem(detailTitle: String) -> (item: NSStatusItem, detail: NSMenuItem) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "—"
        item.button?.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

        let detail = NSMenuItem(title: detailTitle, action: nil, keyEquivalent: "")
        detail.isEnabled = false

        let quit = NSMenuItem(title: "Quit", action: #selector(quit(_:)), keyEquivalent: "q")
        quit.target = self

        let menu = NSMenu()
        menu.addItem(detail)
        menu.addItem(.separator())
        menu.addItem(quit)
        item.menu = menu
        return (item, detail)
    }

    private static func cpuTitle(_ percent: Double?) -> String {
        guard let percent else { return "—" }
        return "\(clampedPercent(percent))%"
    }

    private static func cpuDetail(_ percent: Double?) -> String {
        guard let percent else { return "CPU —" }
        return "CPU \(clampedPercent(percent))%"
    }

    private static func networkTitle(download: Double?, upload: Double?) -> String {
        guard let download, let upload else { return "—" }
        return "↓\(compact(download)) ↑\(compact(upload))"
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

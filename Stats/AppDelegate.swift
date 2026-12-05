import AppKit
import Sparkle

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var cpuItem: NSStatusItem?
    private var networkItem: NSStatusItem?
    private var cpuDetailItem: NSMenuItem?
    private var networkDetailItem: NSMenuItem?
    private var cpuPeakItem: NSMenuItem?
    private var networkPeakItem: NSMenuItem?
    private let cpuSampler = CPUSampler()
    private let networkSampler = NetworkSampler()
    private let publicAddresses = PublicAddressLookup()
    private var publicAddressItem: NSMenuItem?
    private var publicAddressView: PublicAddressView?
    private var cpuWindow = SampleWindow(capacity: 3)
    private var downloadWindow = SampleWindow(capacity: 3)
    private var uploadWindow = SampleWindow(capacity: 3)
    private var cpuHistory = History(capacity: History.peakLength)
    private var downloadHistory = History(capacity: History.peakLength)
    private var uploadHistory = History(capacity: History.peakLength)
    private var cpuGraph: HistoryGraphView?
    private var networkGraph: HistoryGraphView?
    private var displayedCPU: Double?
    private var displayedDownload: Double?
    private var displayedUpload: Double?
    private var timer: Timer?
    private var addressTimer: Timer?
    /// Lives for the process. Debug builds leave it unstarted so a DerivedData
    /// copy never schedules a replacement of itself.
    private let updaterController: SPUStandardUpdaterController = {
        #if DEBUG
        let startScheduledChecks = false
        #else
        let startScheduledChecks = true
        #endif
        return SPUStandardUpdaterController(
            startingUpdater: startScheduledChecks,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        applyVisibility()
        primeSamplers()
        publicAddresses.onChange = { [weak self] in
            self?.paintPublicAddress()
        }
        publicAddresses.refresh()

        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        // The outside address changes with the route, not with each throughput sample.
        let addressTimer = Timer(timeInterval: 5 * 60, repeats: true) { [weak self] _ in
            self?.publicAddresses.refresh()
        }
        addressTimer.tolerance = 30
        RunLoop.main.add(addressTimer, forMode: .common)
        self.addressTimer = addressTimer
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        addressTimer?.invalidate()
    }

    private func refresh() {
        let cpu = cpuSampler.sample()
        let network = networkSampler.sample()
        displayedCPU = cpuWindow.add(cpu.percent)
        displayedDownload = downloadWindow.add(network.downloadBytesPerSecond)
        displayedUpload = uploadWindow.add(network.uploadBytesPerSecond)
        cpuHistory.add(cpu.percent)
        downloadHistory.add(network.downloadBytesPerSecond)
        uploadHistory.add(network.uploadBytesPerSecond)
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
        cpuPeakItem?.title = Self.cpuPeak(cpuHistory.peak)
        networkPeakItem?.title = Self.networkPeak(
            download: downloadHistory.peak,
            upload: uploadHistory.peak
        )
        let recentCPU = cpuHistory.recent(History.graphLength)
        let recentUpload = uploadHistory.recent(History.graphLength)
        let recentDownload = downloadHistory.recent(History.graphLength)
        cpuGraph?.show([
            GraphSeries(title: nil, values: recentCPU, color: .controlAccentColor, limit: 100),
        ])
        let graphScale = max(recentUpload.max() ?? 0, recentDownload.max() ?? 0)
        networkGraph?.show([
            GraphSeries(title: "Upload", values: recentUpload, color: .systemOrange, limit: graphScale, smooth: true),
            GraphSeries(title: "Download", values: recentDownload, color: .systemBlue, limit: graphScale, smooth: true),
        ])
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

    @objc private func copyPublicAddress(_ sender: NSMenuItem) {
        guard let view = sender.view as? PublicAddressView,
              let event = NSApp.currentEvent,
              let address = view.address(for: event) else { return }
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(address, forType: .string)
    }

    @objc func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(toggleCPU(_:)):
            return !showsCPU || showsNetwork
        case #selector(toggleNetwork(_:)):
            return !showsNetwork || showsCPU
        case #selector(copyPublicAddress(_:)):
            return !publicAddresses.addresses.isEmpty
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
        cpuGraph = nil
        networkGraph = nil
        cpuPeakItem = nil
        networkPeakItem = nil
        publicAddressItem = nil
        publicAddressView = nil
        removeItem(&cpuItem, detail: &cpuDetailItem)
        removeItem(&networkItem, detail: &networkDetailItem)

        if showsNetwork {
            let network = makeStatusItem(
                title: Self.networkTitle(download: nil, upload: nil),
                detailTitle: "Download —, upload —",
                graph: .network
            )
            networkItem = network.item
            networkDetailItem = network.detail
        }
        if showsCPU {
            let cpu = makeStatusItem(
                title: Self.cpuTitle(nil),
                detailTitle: "CPU —",
                graph: .cpu
            )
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

    func menuWillOpen(_ menu: NSMenu) {
        let width = max(menu.size.width, Self.graphWidth)
        for item in menu.items {
            if let graph = item.view as? HistoryGraphView {
                graph.frame.size.width = width
                graph.needsDisplay = true
            }
            if let address = item.view as? PublicAddressView {
                address.fit(width: width)
            }
        }
        if menu.items.contains(where: { $0.view is PublicAddressView }) {
            publicAddresses.refreshIfStale()
        }
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        for entry in menu.items {
            entry.view?.needsDisplay = true
        }
    }

    private func makeStatusItem(
        title: String,
        detailTitle: String,
        graph kind: MenuGraph
    ) -> (item: NSStatusItem, detail: NSMenuItem) {
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let textWidth = (title as NSString).size(withAttributes: [.font: font]).width
        let item = NSStatusBar.system.statusItem(withLength: ceil(textWidth) + Self.statusItemPadding)
        item.button?.title = title
        item.button?.font = font

        let detail = NSMenuItem(title: detailTitle, action: nil, keyEquivalent: "")
        detail.isEnabled = false

        let peakTitle = kind == .cpu
            ? Self.cpuPeak(nil)
            : Self.networkPeak(download: nil, upload: nil)
        let peak = NSMenuItem(title: peakTitle, action: nil, keyEquivalent: "")
        peak.isEnabled = false
        switch kind {
        case .cpu:
            cpuPeakItem = peak
        case .network:
            networkPeakItem = peak
        }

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

        let checkForUpdates = NSMenuItem(
            title: "Check for Updates…",
            action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
            keyEquivalent: ""
        )
        checkForUpdates.target = updaterController

        let quit = NSMenuItem(title: "Quit", action: #selector(quit(_:)), keyEquivalent: "q")
        quit.target = self

        let menu = NSMenu()
        menu.delegate = self
        menu.minimumWidth = Self.graphWidth
        menu.addItem(detail)
        menu.addItem(peak)
        if kind == .network {
            menu.addItem(makePublicAddressItem())
        }
        menu.addItem(graphItem(kind))
        menu.addItem(.separator())
        menu.addItem(showCPU)
        menu.addItem(showNetwork)
        menu.addItem(.separator())
        menu.addItem(checkForUpdates)
        menu.addItem(quit)
        item.menu = menu
        return (item, detail)
    }

    private func makePublicAddressItem() -> NSMenuItem {
        let view = PublicAddressView(frame: .zero)
        view.show(publicAddresses.addresses, width: Self.graphWidth)
        let item = NSMenuItem()
        item.view = view
        item.target = self
        item.action = #selector(copyPublicAddress(_:))
        item.isEnabled = !publicAddresses.addresses.isEmpty
        publicAddressItem = item
        publicAddressView = view
        return item
    }

    private func paintPublicAddress() {
        guard let item = publicAddressItem, let view = publicAddressView else { return }
        let width = max(view.frame.width, Self.graphWidth)
        let height = view.frame.height
        view.show(publicAddresses.addresses, width: width)
        item.isEnabled = !publicAddresses.addresses.isEmpty
        if view.frame.height != height {
            item.menu?.update()
        }
    }

    private func graphItem(_ kind: MenuGraph) -> NSMenuItem {
        let showsLabels = kind == .network
        let seriesCount = showsLabels ? 2 : 1
        let graph = HistoryGraphView(frame: NSRect(
            x: 0,
            y: 0,
            width: Self.graphWidth,
            height: HistoryGraphView.height(seriesCount: seriesCount, showsLabels: showsLabels)
        ))
        graph.capacity = History.graphLength
        switch kind {
        case .cpu:
            cpuGraph = graph
        case .network:
            networkGraph = graph
        }
        let item = NSMenuItem()
        item.view = graph
        return item
    }

    private enum MenuGraph {
        case cpu
        case network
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

    private static func cpuPeak(_ percent: Double?) -> String {
        guard let percent else { return "Peak —, last 5 minutes" }
        return "Peak \(clampedPercent(percent))%, last 5 minutes"
    }

    private static func networkTitle(download: Double?, upload: Double?) -> String {
        let down = download.map(compact) ?? "—"
        let up = upload.map(compact) ?? "—"
        return "↓\(padded(down, width: rateTitleWidth, trailing: true)) ↑\(padded(up, width: rateTitleWidth, trailing: true))"
    }

    /// Padding keeps every title the same width, so the status item does not move.
    /// Network rates pad on the right so each arrow stays next to its number.
    private static func padded(_ text: String, width: Int, trailing: Bool = false) -> String {
        guard text.count < width else { return text }
        let spaces = String(repeating: " ", count: width - text.count)
        return trailing ? text + spaces : spaces + text
    }

    private static func networkDetail(download: Double?, upload: Double?) -> String {
        guard let download, let upload else { return "Download —, upload —" }
        return "Download \(spelled(download)), upload \(spelled(upload))"
    }

    private static func networkPeak(download: Double?, upload: Double?) -> String {
        let down = download.map(spelled) ?? "—"
        let up = upload.map(spelled) ?? "—"
        return "Peak download \(down), upload \(up)"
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
    private static let graphWidth: CGFloat = 260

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

/// Per-second samples. The graph uses the newest slice; the peak uses the whole window.
private struct History {
    static let graphLength = 30
    static let peakLength = 5 * 60
    private(set) var samples: [Double] = []
    let capacity: Int

    mutating func add(_ value: Double?) {
        guard let value else { return }
        samples.append(value)
        if samples.count > capacity {
            samples.removeFirst(samples.count - capacity)
        }
    }

    var peak: Double? {
        samples.max()
    }

    func recent(_ count: Int) -> [Double] {
        Array(samples.suffix(count))
    }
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

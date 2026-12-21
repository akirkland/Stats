import AppKit
import Sparkle

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var cpuItem: NSStatusItem?
    private var networkItem: NSStatusItem?
    /// Set only while Compact is on and both readings are visible.
    private var combinedItem: NSStatusItem?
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
    private let spacingSettings = SpacingSettingsController()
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
        spacingSettings.onChange = { [weak self] in
            self?.paint()
        }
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
        let spacing = MenuBarSpacing.load()
        if combinedItem != nil {
            show(combinedSegments(spacing: spacing), on: combinedItem)
        } else {
            show(cpuSegments(), on: cpuItem)
            show(networkSegments(spacing: spacing), on: networkItem)
        }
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

    @objc private func toggleCompact(_ sender: Any?) {
        compact.toggle()
        applyVisibility()
    }

    @objc private func quit(_ sender: Any?) {
        NSApp.terminate(nil)
    }

    @objc private func showSettings(_ sender: Any?) {
        spacingSettings.showWindow()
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
    /// Compact puts both readings in one item, so that order only matters when they are separate.
    private func applyVisibility() {
        cpuGraph = nil
        networkGraph = nil
        cpuPeakItem = nil
        networkPeakItem = nil
        publicAddressItem = nil
        publicAddressView = nil
        removeItem(&combinedItem)
        removeItem(&cpuItem, detail: &cpuDetailItem)
        removeItem(&networkItem, detail: &networkDetailItem)

        if compact && showsCPU && showsNetwork {
            combinedItem = makeCombinedStatusItem()
        } else {
            if showsNetwork {
                let network = makeStatusItem(
                    detailTitle: "Download —, upload —",
                    graph: .network
                )
                networkItem = network.item
                networkDetailItem = network.detail
            }
            if showsCPU {
                let cpu = makeStatusItem(
                    detailTitle: "CPU —",
                    graph: .cpu
                )
                cpuItem = cpu.item
                cpuDetailItem = cpu.detail
            }
        }
        paint()
    }

    private func removeItem(_ item: inout NSStatusItem?) {
        if let item {
            NSStatusBar.system.removeStatusItem(item)
        }
        item = nil
    }

    private func removeItem(_ item: inout NSStatusItem?, detail: inout NSMenuItem?) {
        removeItem(&item)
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
        detailTitle: String,
        graph kind: MenuGraph
    ) -> (item: NSStatusItem, detail: NSMenuItem) {
        let item = statusItem()
        let menu = makeMenu()
        let detail = appendReading(kind, detailTitle: detailTitle, to: menu)
        menu.addItem(.separator())
        appendFooter(to: menu)
        item.menu = menu
        return (item, detail)
    }

    /// CPU section, then network, in one status item.
    private func makeCombinedStatusItem() -> NSStatusItem {
        let item = statusItem()
        let menu = makeMenu()
        cpuDetailItem = appendReading(.cpu, detailTitle: "CPU —", to: menu)
        menu.addItem(.separator())
        networkDetailItem = appendReading(
            .network,
            detailTitle: "Download —, upload —",
            to: menu
        )
        menu.addItem(.separator())
        appendFooter(to: menu)
        item.menu = menu
        return item
    }

    private func statusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.font = Self.barFont
        return item
    }

    private func show(_ segments: [(text: String, gapAfter: CGFloat)], on item: NSStatusItem?) {
        guard let item, let button = item.button else { return }
        let title = Self.barTitle(segments)
        button.attributedTitle = title
        item.length = ceil(title.size().width) + CGFloat(MenuBarSpacing.load().edgePadding) * 2
    }

    private func cpuSegments() -> [(text: String, gapAfter: CGFloat)] {
        [(Self.cpuTitle(displayedCPU), 0)]
    }

    private func networkSegments(spacing: MenuBarSpacing) -> [(text: String, gapAfter: CGFloat)] {
        [
            (Self.downloadTitle(displayedDownload), CGFloat(spacing.rates)),
            (Self.uploadTitle(displayedUpload), 0),
        ]
    }

    private func combinedSegments(spacing: MenuBarSpacing) -> [(text: String, gapAfter: CGFloat)] {
        [
            (Self.cpuTitle(displayedCPU), CGFloat(spacing.cpuNetwork)),
            (Self.downloadTitle(displayedDownload), CGFloat(spacing.rates)),
            (Self.uploadTitle(displayedUpload), 0),
        ]
    }

    private static let barFont = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

    /// Kerning after each reading is the gap the settings window adjusts.
    private static func barTitle(_ segments: [(text: String, gapAfter: CGFloat)]) -> NSAttributedString {
        let title = NSMutableAttributedString()
        for segment in segments {
            let piece = NSMutableAttributedString(string: segment.text, attributes: [.font: barFont])
            if segment.gapAfter > 0, piece.length > 0 {
                piece.addAttribute(.kern, value: segment.gapAfter, range: NSRange(location: piece.length - 1, length: 1))
            }
            title.append(piece)
        }
        return title
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.minimumWidth = Self.graphWidth
        return menu
    }

    private func appendReading(_ kind: MenuGraph, detailTitle: String, to menu: NSMenu) -> NSMenuItem {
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

        menu.addItem(detail)
        menu.addItem(peak)
        if kind == .network {
            menu.addItem(makePublicAddressItem())
        }
        menu.addItem(graphItem(kind))
        return detail
    }

    private func appendFooter(to menu: NSMenu) {
        menu.addItem(visibilityItem(
            title: "Show CPU",
            shown: showsCPU,
            canHide: showsNetwork,
            action: #selector(toggleCPU(_:))
        ))
        menu.addItem(visibilityItem(
            title: "Show Network",
            shown: showsNetwork,
            canHide: showsCPU,
            action: #selector(toggleNetwork(_:))
        ))
        menu.addItem(compactItem())
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings(_:)), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())

        let checkForUpdates = NSMenuItem(
            title: "Check for Updates…",
            action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
            keyEquivalent: ""
        )
        checkForUpdates.target = updaterController
        menu.addItem(checkForUpdates)

        let quit = NSMenuItem(title: "Quit", action: #selector(quit(_:)), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    private func compactItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Compact", action: #selector(toggleCompact(_:)), keyEquivalent: "")
        item.target = self
        item.state = compact ? .on : .off
        return item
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

    private var compact: Bool {
        get { UserDefaults.standard.object(forKey: Self.compactKey) as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: Self.compactKey) }
    }

    private static let showCPUKey = "showCPU"
    private static let showNetworkKey = "showNetwork"
    private static let compactKey = "compact"

    /// Padded on the left to the width of `100%`, so the percent stays beside the network reading.
    private static func cpuTitle(_ percent: Double?) -> String {
        let text: String
        if let percent {
            text = String(format: "%d%%", clampedPercent(percent))
        } else {
            text = "—"
        }
        return pad(text, to: 4, leading: true)
    }

    private static func cpuDetail(_ percent: Double?) -> String {
        guard let percent else { return "CPU —" }
        return "CPU \(clampedPercent(percent))%"
    }

    private static func cpuPeak(_ percent: Double?) -> String {
        guard let percent else { return "Peak —, last 5 minutes" }
        return "Peak \(clampedPercent(percent))%, last 5 minutes"
    }

    private static func downloadTitle(_ download: Double?) -> String {
        rateTitle(arrow: "↓", download)
    }

    private static func uploadTitle(_ upload: Double?) -> String {
        rateTitle(arrow: "↑", upload)
    }

    /// The rate is padded on the right to the width of `1000G`, so the arrows stay put.
    private static func rateTitle(arrow: String, _ bytesPerSecond: Double?) -> String {
        let rate = bytesPerSecond.map(compact) ?? "—"
        return arrow + pad(rate, to: 5, leading: false)
    }

    private static func pad(_ text: String, to length: Int, leading: Bool) -> String {
        guard text.count < length else { return text }
        let spaces = String(repeating: " ", count: length - text.count)
        return leading ? spaces + text : text + spaces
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

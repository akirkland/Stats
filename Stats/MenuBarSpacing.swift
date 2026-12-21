import Foundation

/// Point spacing for the menu bar pills. Saved so a tuning session survives a relaunch.
struct MenuBarSpacing: Equatable {
    /// Inset between each end of the pill and the reading beside it.
    var edgePadding: Double
    /// Gap between the CPU reading and the network reading when they share a pill.
    var cpuNetwork: Double
    /// Gap between the download reading and the upload reading.
    var rates: Double

    static let `default` = MenuBarSpacing(edgePadding: 2, cpuNetwork: 16, rates: 8)

    static func load() -> MenuBarSpacing {
        let defaults = UserDefaults.standard
        return MenuBarSpacing(
            edgePadding: defaults.object(forKey: edgeKey) as? Double ?? Self.default.edgePadding,
            cpuNetwork: defaults.object(forKey: cpuNetworkKey) as? Double ?? Self.default.cpuNetwork,
            rates: defaults.object(forKey: ratesKey) as? Double ?? Self.default.rates
        )
    }

    func save() {
        let defaults = UserDefaults.standard
        defaults.set(edgePadding, forKey: Self.edgeKey)
        defaults.set(cpuNetwork, forKey: Self.cpuNetworkKey)
        defaults.set(rates, forKey: Self.ratesKey)
    }

    private static let edgeKey = "spacing.edgePadding"
    private static let cpuNetworkKey = "spacing.cpuNetwork"
    private static let ratesKey = "spacing.rates"
}

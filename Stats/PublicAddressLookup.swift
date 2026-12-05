import Foundation
import Network

struct PublicAddresses: Equatable {
    var v4: String?
    var v6: String?
    var isEmpty: Bool { v4 == nil && v6 == nil }
}

/// Outside addresses from Cloudflare's trace endpoint.
/// Each family is requested on its own so the result is the address that family actually uses.
final class PublicAddressLookup {
    private(set) var addresses = PublicAddresses()
    var onChange: (() -> Void)?

    private var pending = 0
    private var sawSuccess = false
    private var failed: Set<Family> = []
    private var lastAttempt: Date?
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 5
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.waitsForConnectivity = false
        session = URLSession(configuration: config)
    }

    func refresh() {
        guard pending == 0 else { return }
        lastAttempt = Date()
        sawSuccess = false
        failed.removeAll()
        pending = Family.allCases.count
        for family in Family.allCases {
            let session = session
            Task {
                let value = await Self.fetch(family, session: session)
                await MainActor.run { [weak self] in
                    self?.finish(family, value: value)
                }
            }
        }
    }

    /// Menu opens within this window reuse the address already on screen.
    func refreshIfStale() {
        if let lastAttempt, Date().timeIntervalSince(lastAttempt) < 30 { return }
        refresh()
    }

    /// A failed family is dropped only when the other family answered.
    /// When both fail, the last addresses stay so an offline blip does not clear the row.
    private func finish(_ family: Family, value: String?) {
        pending -= 1
        if let value {
            sawSuccess = true
            set(family, value)
        } else {
            failed.insert(family)
        }
        guard pending == 0 else { return }
        if sawSuccess {
            for family in failed {
                set(family, nil)
            }
        }
        failed.removeAll()
    }

    private func set(_ family: Family, _ value: String?) {
        let changed: Bool
        switch family {
        case .v4:
            changed = addresses.v4 != value
            addresses.v4 = value
        case .v6:
            changed = addresses.v6 != value
            addresses.v6 = value
        }
        if changed {
            onChange?()
        }
    }

    private enum Family: CaseIterable {
        case v4
        case v6

        var url: URL {
            switch self {
            case .v4:
                return URL(string: "https://1.1.1.1/cdn-cgi/trace")!
            case .v6:
                return URL(string: "https://[2606:4700:4700::1111]/cdn-cgi/trace")!
            }
        }
    }

    private nonisolated static func fetch(_ family: Family, session: URLSession) async -> String? {
        var request = URLRequest(
            url: family.url,
            cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
            timeoutInterval: 5
        )
        request.setValue("text/plain", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            guard let text = String(data: data, encoding: .utf8) else { return nil }
            return address(in: text, family: family)
        } catch {
            return nil
        }
    }

    private nonisolated static func address(in trace: String, family: Family) -> String? {
        for line in trace.split(whereSeparator: \.isNewline) {
            guard line.hasPrefix("ip=") else { continue }
            let ip = line.dropFirst(3).trimmingCharacters(in: .whitespaces)
            guard !ip.isEmpty else { return nil }
            switch family {
            case .v4:
                guard IPv4Address(ip) != nil else { return nil }
            case .v6:
                guard IPv6Address(ip) != nil else { return nil }
            }
            return String(ip)
        }
        return nil
    }
}

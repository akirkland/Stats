import Darwin
import Foundation

struct NetworkReading {
    var downloadBytesPerSecond: Double?
    var uploadBytesPerSecond: Double?
}

final class NetworkSampler {
    private var previous: (counters: [String: InterfaceBytes], time: ContinuousClock.Instant)?
    private let clock = ContinuousClock()

    func sample() -> NetworkReading {
        let now = clock.now
        let counters = Self.physicalByteCounters()
        defer { previous = (counters, now) }
        guard let previous else {
            return NetworkReading(downloadBytesPerSecond: nil, uploadBytesPerSecond: nil)
        }

        let seconds = previous.time.duration(to: now).seconds
        guard seconds > 0 else {
            return NetworkReading(downloadBytesPerSecond: nil, uploadBytesPerSecond: nil)
        }

        var download: UInt64 = 0
        var upload: UInt64 = 0
        for (name, current) in counters {
            guard let prior = previous.counters[name] else { continue }
            download += UInt64(current.received &- prior.received)
            upload += UInt64(current.sent &- prior.sent)
        }

        return NetworkReading(
            downloadBytesPerSecond: Double(download) / seconds,
            uploadBytesPerSecond: Double(upload) / seconds
        )
    }

    /// `en*` interfaces only, counted once through the link-layer `if_data` record.
    private static func physicalByteCounters() -> [String: InterfaceBytes] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else {
            return [:]
        }
        defer { freeifaddrs(head) }

        var counters: [String: InterfaceBytes] = [:]
        var cursor: UnsafeMutablePointer<ifaddrs>? = head
        while let current = cursor {
            let interface = current.pointee
            cursor = interface.ifa_next
            guard let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK) else {
                continue
            }
            guard let namePointer = interface.ifa_name else { continue }
            let name = String(cString: namePointer)
            guard name.hasPrefix("en") else { continue }
            guard let data = interface.ifa_data else { continue }
            let stats = data.assumingMemoryBound(to: if_data.self).pointee
            counters[name] = InterfaceBytes(received: stats.ifi_ibytes, sent: stats.ifi_obytes)
        }
        return counters
    }
}

private struct InterfaceBytes {
    var received: UInt32
    var sent: UInt32
}

private extension Duration {
    var seconds: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}

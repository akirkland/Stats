import Darwin
import Foundation

struct CPUReading {
    var percent: Double?
}

final class CPUSampler {
    private var previous: host_cpu_load_info?

    func sample() -> CPUReading {
        guard let load = Self.currentLoad() else {
            return CPUReading(percent: nil)
        }
        defer { previous = load }
        guard let previous else {
            return CPUReading(percent: nil)
        }

        let user = load.cpu_ticks.0 &- previous.cpu_ticks.0
        let system = load.cpu_ticks.1 &- previous.cpu_ticks.1
        let idle = load.cpu_ticks.2 &- previous.cpu_ticks.2
        let nice = load.cpu_ticks.3 &- previous.cpu_ticks.3
        let total = user + system + idle + nice
        guard total > 0 else {
            return CPUReading(percent: nil)
        }

        let busy = user + system + nice
        return CPUReading(percent: Double(busy) / Double(total) * 100)
    }

    private static func currentLoad() -> host_cpu_load_info? {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &load) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_CPU_LOAD_INFO, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            return nil
        }
        return load
    }
}

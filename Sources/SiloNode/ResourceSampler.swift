import Darwin

/// CPU and memory of the node and the FFmpeg processes it runs.
struct ResourceUsage: Equatable, Sendable {
    /// Percent of one core, summed over the processes, so it can pass 100.
    /// Nil until a second sample.
    var cpuPercent: Double?
    /// Physical footprint, the figure Activity Monitor shows as Memory.
    var memoryBytes: UInt64
}

/// Measures the node with libproc calls, which start no process: the node's
/// own CPU time and that of its children, the running ones read directly and
/// the finished ones from the node's child times.
struct ResourceSampler {
    private var pid: pid_t = 0
    private var last: (cpu: UInt64, at: UInt64)?

    mutating func reset() {
        last = nil
    }

    mutating func sample(binary: String) -> ResourceUsage? {
        if pid == 0 || Self.path(of: pid) != binary {
            pid = Self.find(binary)
            last = nil
        }
        guard pid > 0, let node = Self.usage(of: pid) else {
            pid = 0
            last = nil
            return nil
        }
        var cpu = node.cpu + node.childrenCPU
        var memory = node.footprint
        for child in Self.children(of: pid) {
            guard let usage = Self.usage(of: child) else { continue }
            cpu += usage.cpu
            memory += usage.footprint
        }
        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        var percent: Double?
        if let last, now > last.at, cpu >= last.cpu {
            percent = Double(cpu - last.cpu) / Double(now - last.at) * 100
        }
        last = (cpu, now)
        return ResourceUsage(cpuPercent: percent, memoryBytes: memory)
    }

    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    /// rusage times are mach ticks, which are not nanoseconds on Apple silicon.
    private static func nanoseconds(_ ticks: UInt64) -> UInt64 {
        ticks * UInt64(timebase.numer) / UInt64(max(timebase.denom, 1))
    }

    private static func usage(of pid: pid_t) -> (cpu: UInt64, childrenCPU: UInt64, footprint: UInt64)? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        guard result == 0 else { return nil }
        return (nanoseconds(info.ri_user_time + info.ri_system_time),
                nanoseconds(info.ri_child_user_time + info.ri_child_system_time),
                info.ri_phys_footprint)
    }

    private static func children(of pid: pid_t) -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: 64)
        let count = pids.withUnsafeMutableBytes { proc_listchildpids(pid, $0.baseAddress, Int32($0.count)) }
        return count > 0 ? Array(pids.prefix(Int(count))) : []
    }

    /// This user's process running `binary`, or 0.
    private static func find(_ binary: String) -> pid_t {
        let uid = UInt32(getuid())
        let needed = proc_listpids(UInt32(PROC_UID_ONLY), uid, nil, 0)
        guard needed > 0 else { return 0 }
        var pids = [pid_t](repeating: 0, count: Int(needed) / MemoryLayout<pid_t>.stride + 32)
        let bytes = pids.withUnsafeMutableBytes { proc_listpids(UInt32(PROC_UID_ONLY), uid, $0.baseAddress, Int32($0.count)) }
        guard bytes > 0 else { return 0 }
        return pids.prefix(Int(bytes) / MemoryLayout<pid_t>.stride).first { $0 > 0 && path(of: $0) == binary } ?? 0
    }

    private static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

/// Facts about this Mac that do not change while the app runs.
enum MacInfo {
    /// The chip, such as "Apple M2 Pro".
    static let chip: String? = {
        var size = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }()
}

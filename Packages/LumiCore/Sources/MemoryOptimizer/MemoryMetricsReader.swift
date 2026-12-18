import Darwin
import Foundation
import LumiCoreFoundation

public enum MemoryPressureLevel: String, Sendable, Equatable {
    case normal
    case warning
    case critical

    public var displayTitle: String {
        switch self {
        case .normal: return "正常"
        case .warning: return "偏高"
        case .critical: return "紧张"
        }
    }

    public static func from(darwinLevel: Int32) -> MemoryPressureLevel {
        switch darwinLevel {
        case 2: return .warning
        case 4: return .critical
        default: return .normal
        }
    }
}

public struct MemorySnapshot: Sendable, Equatable {
    public let totalBytes: UInt64
    public let activeBytes: UInt64
    public let wiredBytes: UInt64
    public let compressedBytes: UInt64
    public let inactiveBytes: UInt64
    public let freeBytes: UInt64
    public let swapUsedBytes: UInt64
    public let swapTotalBytes: UInt64
    public let pressure: MemoryPressureLevel
    public let capturedAt: Date

    public var usedBytes: UInt64 {
        let sum = activeBytes + wiredBytes + compressedBytes
        return min(sum, totalBytes)
    }

    public var availableBytes: UInt64 {
        totalBytes > usedBytes ? totalBytes - usedBytes : 0
    }

    public var usageRatio: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(usedBytes) / Double(totalBytes)
    }

    public init(
        totalBytes: UInt64,
        activeBytes: UInt64,
        wiredBytes: UInt64,
        compressedBytes: UInt64,
        inactiveBytes: UInt64,
        freeBytes: UInt64,
        swapUsedBytes: UInt64,
        swapTotalBytes: UInt64,
        pressure: MemoryPressureLevel,
        capturedAt: Date = Date()
    ) {
        self.totalBytes = totalBytes
        self.activeBytes = activeBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
        self.inactiveBytes = inactiveBytes
        self.freeBytes = freeBytes
        self.swapUsedBytes = swapUsedBytes
        self.swapTotalBytes = swapTotalBytes
        self.pressure = pressure
        self.capturedAt = capturedAt
    }
}

public enum MemoryMetricsError: Error, LocalizedError, Sendable {
    case vmStatisticsUnavailable(Int32)
    case cooldownActive(remainingSeconds: Int)
    case privilegedHelperUnavailable

    public var errorDescription: String? {
        switch self {
        case let .vmStatisticsUnavailable(code):
            return "读取系统内存统计失败（错误码：\(code)）"
        case let .cooldownActive(seconds):
            return "刚刚清理过内存，建议等待 \(seconds) 秒后再试，避免磁盘缓存频繁失效"
        case .privilegedHelperUnavailable:
            return "需要授权特权助手（SMAppService）后才能执行系统级内存释放"
        }
    }
}

public struct MemoryOptimizationReport: Sendable, Equatable {
    public let before: MemorySnapshot
    public let after: MemorySnapshot

    public var freedBytes: Int64 {
        Int64(after.availableBytes) - Int64(before.availableBytes)
    }

    public init(before: MemorySnapshot, after: MemorySnapshot) {
        self.before = before
        self.after = after
    }
}

public struct MemoryMetricsReader: Sendable {
    public init() {}

    public func readSnapshot() throws -> MemorySnapshot {
        let totalBytes = readTotalPhysicalMemory()
        var hostPageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &hostPageSize)
        let pageSize = hostPageSize > 0 ? UInt64(hostPageSize) : UInt64(max(4096, sysconf(_SC_PAGESIZE)))

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )

        let kr: kern_return_t = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPointer in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPointer, &count)
            }
        }

        guard kr == KERN_SUCCESS else {
            throw MemoryMetricsError.vmStatisticsUnavailable(kr)
        }

        let active = UInt64(stats.active_count) * pageSize
        let wired = UInt64(stats.wire_count) * pageSize
        let compressed = UInt64(stats.compressor_page_count) * pageSize
        let inactive = UInt64(stats.inactive_count + stats.purgeable_count) * pageSize
        let free = UInt64(stats.free_count) * pageSize

        let swap = readSwapUsage()
        let pressure = readMemoryPressureLevel()

        return MemorySnapshot(
            totalBytes: totalBytes,
            activeBytes: active,
            wiredBytes: wired,
            compressedBytes: compressed,
            inactiveBytes: inactive,
            freeBytes: free,
            swapUsedBytes: swap.used,
            swapTotalBytes: swap.total,
            pressure: pressure
        )
    }

    private func readTotalPhysicalMemory() -> UInt64 {
        var size = MemoryLayout<UInt64>.size
        var memSize: UInt64 = 0
        if sysctlbyname("hw.memsize", &memSize, &size, nil, 0) == 0 {
            return memSize
        }
        return ProcessInfo.processInfo.physicalMemory
    }

    private func readSwapUsage() -> (used: UInt64, total: UInt64) {
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 {
            return (swap.xsu_used, swap.xsu_total)
        }
        return (0, 0)
    }

    private func readMemoryPressureLevel() -> MemoryPressureLevel {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
            return MemoryPressureLevel.from(darwinLevel: level)
        }
        return .normal
    }
}

public actor MemoryOptimizerService {
    private let reader: MemoryMetricsReader
    private let cooldownInterval: TimeInterval
    private var lastPurgeDate: Date?

    public init(
        reader: MemoryMetricsReader = MemoryMetricsReader(),
        cooldownInterval: TimeInterval = 30
    ) {
        self.reader = reader
        self.cooldownInterval = cooldownInterval
    }

    public func optimize(using executor: (any PrivilegedActionExecutor)?) async throws -> MemoryOptimizationReport {
        if let lastPurgeDate {
            let elapsed = Date().timeIntervalSince(lastPurgeDate)
            if elapsed < cooldownInterval {
                let remaining = max(1, Int(ceil(cooldownInterval - elapsed)))
                throw MemoryMetricsError.cooldownActive(remainingSeconds: remaining)
            }
        }

        guard let executor else {
            throw MemoryMetricsError.privilegedHelperUnavailable
        }

        let before = try reader.readSnapshot()
        try await executor.purgeInactiveMemory()
        // Wait briefly for VM stats counters to settle after purge.
        try? await Task.sleep(nanoseconds: 350_000_000)
        let after = try reader.readSnapshot()
        lastPurgeDate = Date()

        return MemoryOptimizationReport(before: before, after: after)
    }
}

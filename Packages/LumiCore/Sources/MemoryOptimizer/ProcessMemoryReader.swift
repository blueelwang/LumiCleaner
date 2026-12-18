import AppKit
import Darwin
import Foundation

public struct RunningProcessMemory: Identifiable, Sendable, Equatable {
    public var id: Int32 { pid }
    public let pid: Int32
    public let name: String
    public let bundleIdentifier: String?
    public let residentBytes: UInt64
    public let isTerminatable: Bool

    public init(
        pid: Int32,
        name: String,
        bundleIdentifier: String?,
        residentBytes: UInt64,
        isTerminatable: Bool
    ) {
        self.pid = pid
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.residentBytes = residentBytes
        self.isTerminatable = isTerminatable
    }
}

public struct ProcessMemoryReader: Sendable {
    public init() {}

    public func topProcesses(limit: Int = 10) -> [RunningProcessMemory] {
        guard limit > 0 else { return [] }

        let currentPID = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications

        var results: [RunningProcessMemory] = []
        results.reserveCapacity(apps.count)

        for app in apps {
            let pid = app.processIdentifier
            guard pid > 0 else { continue }
            guard let resident = residentMemoryBytes(for: pid), resident > 0 else { continue }

            let name = app.localizedName ?? app.bundleIdentifier ?? "PID \(pid)"
            let bundleID = app.bundleIdentifier
            let isSystem = (bundleID?.hasPrefix("com.apple.") ?? false) || pid == currentPID
            let terminatable = !isSystem && app.activationPolicy == .regular

            results.append(
                RunningProcessMemory(
                    pid: pid,
                    name: name,
                    bundleIdentifier: bundleID,
                    residentBytes: resident,
                    isTerminatable: terminatable
                )
            )
        }

        // Fallback if NSWorkspace has limited entries (e.g. headless test runner).
        if results.isEmpty {
            if let selfMem = residentMemoryBytes(for: currentPID) {
                results.append(
                    RunningProcessMemory(
                        pid: currentPID,
                        name: ProcessInfo.processInfo.processName,
                        bundleIdentifier: Bundle.main.bundleIdentifier,
                        residentBytes: selfMem,
                        isTerminatable: false
                    )
                )
            }
        }

        return Array(
            results
                .sorted { $0.residentBytes > $1.residentBytes }
                .prefix(limit)
        )
    }

    private func residentMemoryBytes(for pid: Int32) -> UInt64? {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.stride)
        let result = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size)
        guard result == size else { return nil }
        return info.pti_resident_size
    }
}

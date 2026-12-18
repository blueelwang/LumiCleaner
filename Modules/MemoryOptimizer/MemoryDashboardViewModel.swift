import AppKit
import Foundation
import LumiCoreFoundation
import MemoryOptimizer
import Observation
import SwiftUI

@MainActor
@Observable
public final class MemoryDashboardViewModel {
    public private(set) var snapshot: MemorySnapshot?
    public private(set) var topProcesses: [RunningProcessMemory] = []
    public private(set) var isOptimizing: Bool = false
    public private(set) var lastReport: MemoryOptimizationReport?
    public private(set) var statusBannerMessage: String?
    public private(set) var statusBannerIsError: Bool = false

    private let metricsReader = MemoryMetricsReader()
    private let processReader = ProcessMemoryReader()
    private let optimizerService = MemoryOptimizerService()
    private let helperClient: PrivilegedHelperClient
    private var monitorTask: Task<Void, Never>?

    public init(helperClient: PrivilegedHelperClient) {
        self.helperClient = helperClient
        refreshNow()
    }

    public var menuBarTitle: String {
        guard let snapshot else { return "内存" }
        let percent = Int((snapshot.usageRatio * 100).rounded())
        return "\(percent)%"
    }

    public var menuBarSymbol: String {
        guard let snapshot else { return "memorychip" }
        switch snapshot.pressure {
        case .normal: return "memorychip"
        case .warning: return "exclamationmark.triangle"
        case .critical: return "flame.fill"
        }
    }

    public var pressureColor: Color {
        guard let snapshot else { return .secondary }
        switch snapshot.pressure {
        case .normal: return .green
        case .warning: return .orange
        case .critical: return .red
        }
    }

    public func startMonitoring() {
        guard monitorTask == nil else { return }
        refreshNow()
        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard let self, !Task.isCancelled else { break }
                self.refreshNow()
            }
        }
    }

    public func stopMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
    }

    public func refreshNow() {
        if let current = try? metricsReader.readSnapshot() {
            snapshot = current
        }
        topProcesses = processReader.topProcesses(limit: 10)
    }

    public func optimizeMemory() async {
        guard !isOptimizing else { return }
        isOptimizing = true
        statusBannerMessage = nil
        statusBannerIsError = false
        defer { isOptimizing = false }

        do {
            let report = try await optimizerService.optimize(using: helperClient)
            lastReport = report
            snapshot = report.after
            topProcesses = processReader.topProcesses(limit: 10)

            let beforeAvail = ByteCountFormatter.string(fromByteCount: Int64(report.before.availableBytes), countStyle: .memory)
            let afterAvail = ByteCountFormatter.string(fromByteCount: Int64(report.after.availableBytes), countStyle: .memory)
            if report.freedBytes > 0 {
                let freed = ByteCountFormatter.string(fromByteCount: report.freedBytes, countStyle: .memory)
                statusBannerMessage = "已释放约 \(freed) 非活跃内存（可用内存：\(beforeAvail) → \(afterAvail)）"
            } else {
                statusBannerMessage = "已完成非活跃内存回收（当前可用内存：\(afterAvail)）"
            }
        } catch {
            statusBannerIsError = true
            statusBannerMessage = error.localizedDescription
        }
    }

    public func terminateApp(pid: Int32) {
        if let app = NSRunningApplication(processIdentifier: pid) {
            app.terminate()
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 800_000_000)
                self?.refreshNow()
            }
        }
    }
}

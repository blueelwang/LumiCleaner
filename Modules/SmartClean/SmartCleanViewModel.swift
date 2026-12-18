import AIAdvisor
import CacheCleaner
import Foundation
import LumiCoreFoundation
import Observation
import SmartClean

public enum SmartCleanSortOption: String, CaseIterable, Identifiable, Sendable {
    case sizeDescending
    case sizeAscending
    case nameAscending
    case nameDescending

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sizeDescending: return "可清理大小（大→小）"
        case .sizeAscending: return "可清理大小（小→大）"
        case .nameAscending: return "名称（A→Z）"
        case .nameDescending: return "名称（Z→A）"
        }
    }
}

@MainActor
@Observable
public final class SmartCleanViewModel {
    public private(set) var scanResult: SmartCleanScanResult?
    public var selectedIDs: Set<String> = []
    public var sortOption: SmartCleanSortOption = .sizeDescending
    public private(set) var aiAdviceByID: [String: AIItemAdvice] = [:]
    public private(set) var lastReport: SmartCleanReport?
    public private(set) var cumulativeFreedBytes: Int64 = 0
    public private(set) var diskAvailableBytes: Int64 = 0
    public private(set) var diskTotalBytes: Int64 = 0

    public private(set) var isScanning: Bool = false
    public private(set) var isCleaning: Bool = false
    public private(set) var isPaused: Bool = false
    public private(set) var isAnalyzingAI: Bool = false
    public private(set) var currentCleaningItemName: String = ""
    public private(set) var cleanProgressFraction: Double = 0
    public private(set) var statusBannerMessage: String?
    public private(set) var statusBannerIsError: Bool = false

    private let database: LocalDatabase?
    public let aiSettings: AISettingsViewModel
    private let helperClient: PrivilegedHelperClient
    private var historyStore: CleanHistoryStore?
    private var executionController: CleanExecutionController?

    public init(
        database: LocalDatabase?,
        aiSettings: AISettingsViewModel,
        helperClient: PrivilegedHelperClient
    ) {
        self.database = database
        self.aiSettings = aiSettings
        self.helperClient = helperClient
        refreshDiskSpace()
    }

    public var sortedSections: [SmartCleanSection] {
        guard let scanResult else { return [] }
        return scanResult.sections.map { section in
            let sorted = section.items.sorted { lhs, rhs in
                switch sortOption {
                case .sizeDescending:
                    return lhs.sizeBytes > rhs.sizeBytes
                case .sizeAscending:
                    return lhs.sizeBytes < rhs.sizeBytes
                case .nameAscending:
                    return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
                case .nameDescending:
                    return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedDescending
                }
            }
            return SmartCleanSection(bucket: section.bucket, items: sorted)
        }
    }

    public var totalSelectedBytes: Int64 {
        guard let scanResult else { return 0 }
        return scanResult.allItems
            .filter { selectedIDs.contains($0.id) }
            .reduce(0) { $0 + $1.sizeBytes }
    }

    public func selectAll() {
        guard let scanResult else { return }
        selectedIDs = Set(scanResult.allItems.map(\.id))
    }

    public func invertSelection() {
        guard let scanResult else { return }
        let all = Set(scanResult.allItems.map(\.id))
        selectedIDs = all.subtracting(selectedIDs)
    }

    public func selectSafeDefaults() {
        guard let scanResult else { return }
        selectedIDs = scanResult.defaultSelectedIDs
    }

    public func toggleSection(_ section: SmartCleanSection) {
        let ids = Set(section.items.map(\.id))
        if ids.isSubset(of: selectedIDs) {
            selectedIDs.subtract(ids)
        } else {
            selectedIDs.formUnion(ids)
        }
    }

    public func loadInitialStats() async {
        refreshDiskSpace()
        if let store = await ensureHistoryStore() {
            cumulativeFreedBytes = await store.totalHistoricalFreedBytes()
        }
    }

    public func scanAll() async {
        guard !isScanning else { return }
        isScanning = true
        lastReport = nil
        statusBannerMessage = nil
        defer { isScanning = false }

        let store = await ensureHistoryStore()
        let coordinator = SmartCleanCoordinator(historyStore: store)
        let result = await coordinator.scanAll(includeBinarySlimming: false)
        scanResult = result
        selectedIDs = result.defaultSelectedIDs
        refreshDiskSpace()
    }

    public func analyzeWithAI() async {
        guard let scanResult, !isAnalyzingAI else { return }
        let items = Array(scanResult.allItems.prefix(40))
        guard !items.isEmpty else { return }
        isAnalyzingAI = true
        statusBannerMessage = nil
        statusBannerIsError = false
        defer { isAnalyzingAI = false }

        let results = await aiSettings.analyzeBatch(items: items)
        var aiCount = 0
        for (id, advice) in results {
            aiAdviceByID[id] = advice
            if advice.source == .aiModel { aiCount += 1 }
        }
        if aiSettings.isAIConfigured {
            if aiCount > 0 {
                statusBannerMessage = "AI 评估完成：已分析 \(results.count) 项（\(aiCount) 项来自大模型）"
            } else {
                statusBannerIsError = true
                statusBannerMessage = "AI 请求失败或超时，已自动回退为本地基础规则评分，请检查 AI 设置页的连接测试"
            }
        } else {
            statusBannerMessage = "已使用本地规则完成基础评分（配置大模型 API Key 后可获得深度 AI 分析）"
        }
    }

    public func togglePauseCleaning() {
        guard isCleaning, let controller = executionController else { return }
        if isPaused {
            isPaused = false
            Task { await controller.resume() }
        } else {
            isPaused = true
            Task { await controller.pause() }
        }
    }

    public func stopCleaning() {
        guard isCleaning, let controller = executionController else { return }
        isPaused = false
        Task { await controller.cancel() }
    }

    public func executeOneClickClean() async {
        guard let scanResult, !selectedIDs.isEmpty, !isCleaning else { return }
        isCleaning = true
        isPaused = false
        cleanProgressFraction = 0
        currentCleaningItemName = ""
        let controller = CleanExecutionController()
        executionController = controller
        defer {
            isCleaning = false
            isPaused = false
            executionController = nil
        }

        let store = await ensureHistoryStore()
        let coordinator = SmartCleanCoordinator(historyStore: store)
        let remover = SafeFileRemover(
            validator: PathSafetyValidator(extraProtectedPathSubstrings: BuiltInCacheRules.globalProtectedSubstrings),
            privilegedExecutor: helperClient
        )

        let report = await coordinator.executeClean(
            sections: scanResult.sections,
            selectedIDs: selectedIDs,
            remover: remover,
            mode: .moveToTrash,
            controller: controller
        ) { [weak self] index, total, item in
            Task { @MainActor in
                self?.currentCleaningItemName = item.displayName
                self?.cleanProgressFraction = total > 0 ? Double(index + 1) / Double(total) : 1.0
            }
        }

        lastReport = report
        if let store {
            cumulativeFreedBytes = await store.totalHistoricalFreedBytes()
        }
        refreshDiskSpace()
    }

    private func ensureHistoryStore() async -> CleanHistoryStore? {
        if let historyStore { return historyStore }
        guard let database else { return nil }
        if let created = try? await CleanHistoryStore(database: database) {
            historyStore = created
            return created
        }
        return nil
    }

    private func refreshDiskSpace() {
        let rootURL = URL(fileURLWithPath: "/")
        if let values = try? rootURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) {
            diskAvailableBytes = values.volumeAvailableCapacityForImportantUsage ?? 0
            diskTotalBytes = Int64(values.volumeTotalCapacity ?? 0)
        }
    }
}

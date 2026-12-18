import AIAdvisor
import AppUninstaller
import BinarySlimmer
import Foundation
import LumiCoreFoundation
import Observation

@MainActor
@Observable
public final class BinarySlimmerViewModel {
    public private(set) var candidates: [SlimmingCandidate] = []
    public private(set) var slimmedHistory: [SlimmingRecord] = []
    public var selectedIDs: Set<String> = []
    public private(set) var aiAdviceByID: [String: AIItemAdvice] = [:]

    public private(set) var isScanning: Bool = false
    public private(set) var isSlimming: Bool = false
    public private(set) var slimmingProgressText: String = ""
    public private(set) var isAnalyzingAI: Bool = false
    public private(set) var bannerMessage: String?
    public private(set) var bannerIsError: Bool = false
    public var showHistorySheet: Bool = false

    private let appScanner = AppInventoryScanner()
    public let aiSettings: AISettingsViewModel
    private let database: LocalDatabase?
    private var recordStore: SlimmingRecordStore?

    public init(aiSettings: AISettingsViewModel, database: LocalDatabase?) {
        self.aiSettings = aiSettings
        self.database = database
    }

    public var totalEstimatedSavingsBytes: Int64 {
        candidates.filter { selectedIDs.contains($0.id) }.reduce(0) { $0 + $1.estimatedSavingsBytes }
    }

    public var totalHistoricalSavedBytes: Int64 {
        slimmedHistory.reduce(0) { $0 + $1.savedBytes }
    }

    private func ensureStore() async -> SlimmingRecordStore? {
        if let recordStore { return recordStore }
        guard let database else { return nil }
        if let created = try? await SlimmingRecordStore(database: database) {
            recordStore = created
            return created
        }
        return nil
    }

    public func scan(preserveBanner: Bool = false) async {
        guard !isScanning else { return }
        isScanning = true
        if !preserveBanner {
            bannerMessage = nil
            bannerIsError = false
        }
        defer { isScanning = false }

        let store = await ensureStore()
        let apps = await appScanner.scanInstalledApps()
        let service = BinarySlimmerService(recordStore: store)
        let found = await service.scanCandidates(from: apps)

        candidates = found
        selectedIDs = selectedIDs.intersection(Set(found.map(\.id)))
        if let store {
            slimmedHistory = await store.fetchAllRecords()
        }
    }

    public func analyzeAllWithAI() async {
        guard !candidates.isEmpty, !isAnalyzingAI else { return }
        isAnalyzingAI = true
        bannerMessage = nil
        bannerIsError = false
        defer { isAnalyzingAI = false }

        let items = Array(candidates.prefix(30)).map { $0.toCleanItem() }
        let results = await aiSettings.analyzeBatch(items: items)
        var aiCount = 0
        for (id, advice) in results {
            aiAdviceByID[id] = advice
            if advice.source == .aiModel { aiCount += 1 }
        }
        if aiSettings.isAIConfigured {
            if aiCount > 0 {
                bannerMessage = "AI 兼容性评估完成：已评估 \(results.count) 个应用"
            } else {
                bannerIsError = true
                bannerMessage = "AI 请求失败，已回退为本地基础规则评分，请检查 AI 配置"
            }
        } else {
            bannerMessage = "已使用本地规则完成兼容性基础评分"
        }
    }

    public func askAI(for candidate: SlimmingCandidate, forceRefresh: Bool = false) async {
        isAnalyzingAI = true
        defer { isAnalyzingAI = false }
        aiAdviceByID[candidate.id] = await aiSettings.analyzeSingle(item: candidate.toCleanItem(), forceRefresh: forceRefresh)
    }

    public func slimSelected() async {
        let targets = candidates.filter { selectedIDs.contains($0.id) }
        guard !targets.isEmpty, !isSlimming else { return }
        isSlimming = true
        bannerMessage = nil
        bannerIsError = false
        defer {
            isSlimming = false
            slimmingProgressText = ""
        }

        let store = await ensureStore()
        let service = BinarySlimmerService(recordStore: store)

        var totalSaved: Int64 = 0
        var succeededIDs: Set<String> = []
        var errors: [String] = []

        for (index, candidate) in targets.enumerated() {
            slimmingProgressText = "正在瘦身「\(candidate.app.name)」(\(index + 1)/\(targets.count))..."
            do {
                let record = try await service.slim(candidate: candidate)
                totalSaved += record.savedBytes
                succeededIDs.insert(candidate.id)
            } catch {
                errors.append("\(candidate.app.name)：\(error.localizedDescription)")
            }
        }

        // Immediately remove succeeded apps from candidate list and refresh history.
        if !succeededIDs.isEmpty {
            candidates.removeAll { succeededIDs.contains($0.id) }
            selectedIDs.subtract(succeededIDs)
        }
        if let store {
            slimmedHistory = await store.fetchAllRecords()
        }

        let savedText = ByteCountFormatter.string(fromByteCount: totalSaved, countStyle: .file)
        if errors.isEmpty {
            bannerIsError = false
            bannerMessage = "已完成 \(succeededIDs.count) 个应用的架构瘦身，共节省 \(savedText)，已移出待瘦身列表并归档至已瘦身历史。"
        } else if !succeededIDs.isEmpty {
            bannerIsError = true
            bannerMessage = "成功 \(succeededIDs.count) 个（节省 \(savedText)），失败 \(errors.count) 个：\(errors.first ?? "")"
        } else {
            bannerIsError = true
            bannerMessage = "瘦身未能完成：\(errors.first ?? "未知错误")"
        }
    }
}

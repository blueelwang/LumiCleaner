import AIAdvisor
import AppUninstaller
import Foundation
import LumiCoreFoundation
import Observation
import OrphanCleaner

@MainActor
@Observable
public final class OrphanCleanerViewModel {
    public private(set) var items: [CleanItem] = []
    public var selectedIDs: Set<String> = []
    public private(set) var aiAdviceByID: [String: AIItemAdvice] = [:]
    public private(set) var isScanning: Bool = false
    public private(set) var isCleaning: Bool = false
    public private(set) var isAnalyzingAI: Bool = false
    public private(set) var bannerMessage: String?
    public private(set) var bannerIsError: Bool = false

    private let appScanner = AppInventoryScanner()
    private let orphanScanner = OrphanLeftoverScanner()
    private let updaterScanner = UpdaterResidueScanner()
    public let aiSettings: AISettingsViewModel
    private let helperClient: PrivilegedHelperClient

    public init(aiSettings: AISettingsViewModel, helperClient: PrivilegedHelperClient) {
        self.aiSettings = aiSettings
        self.helperClient = helperClient
    }

    public var totalSelectedBytes: Int64 {
        items.filter { selectedIDs.contains($0.id) }.reduce(0) { $0 + $1.sizeBytes }
    }

    public func scan(preserveBanner: Bool = false) async {
        guard !isScanning else { return }
        isScanning = true
        if !preserveBanner {
            bannerMessage = nil
            bannerIsError = false
        }
        defer { isScanning = false }

        let installedApps = await appScanner.scanInstalledApps()
        async let orphansTask = orphanScanner.scanOrphans(installedApps: installedApps)
        async let updatersTask = updaterScanner.scanUpdaterResidues()

        let merged = (await updatersTask + orphansTask).sorted { $0.sizeBytes > $1.sizeBytes }
        items = merged
        selectedIDs = Set(merged.filter(\.defaultSelected).map(\.id))
    }

    public func analyzeAllWithAI() async {
        guard !items.isEmpty, !isAnalyzingAI else { return }
        isAnalyzingAI = true
        defer { isAnalyzingAI = false }
        let results = await aiSettings.analyzeBatch(items: Array(items.prefix(40)))
        for (id, advice) in results {
            aiAdviceByID[id] = advice
        }
    }

    public func askAI(for item: CleanItem, forceRefresh: Bool = false) async {
        isAnalyzingAI = true
        defer { isAnalyzingAI = false }
        aiAdviceByID[item.id] = await aiSettings.analyzeSingle(item: item, forceRefresh: forceRefresh)
    }

    public func cleanSelected() async {
        let targets = items.filter { selectedIDs.contains($0.id) }
        guard !targets.isEmpty, !isCleaning else { return }
        isCleaning = true
        bannerMessage = nil
        bannerIsError = false
        defer { isCleaning = false }

        let remover = SafeFileRemover(privilegedExecutor: helperClient)
        let summary = await remover.remove(items: targets, mode: .moveToTrash)
        let freedText = ByteCountFormatter.string(fromByteCount: summary.freedBytes, countStyle: .file)
        if summary.failures.isEmpty {
            bannerMessage = "已清理 \(summary.succeededCount) 项历史残留，释放 \(freedText)"
        } else {
            bannerIsError = true
            bannerMessage = "已清理 \(summary.succeededCount) 项（释放 \(freedText)），\(summary.failures.count) 项失败"
        }
        await scan(preserveBanner: true)
    }
}

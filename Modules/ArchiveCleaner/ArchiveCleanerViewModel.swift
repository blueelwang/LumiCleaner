import AIAdvisor
import AppUninstaller
import ArchiveCleaner
import Foundation
import LumiCoreFoundation
import Observation

public enum ArchiveSortOption: String, CaseIterable, Identifiable, Sendable {
    case sizeDescending
    case oldestCreatedFirst
    case leastRecentlyUsed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sizeDescending: return "按大小（大→小）"
        case .oldestCreatedFirst: return "按创建时间（最早优先）"
        case .leastRecentlyUsed: return "按最近使用（最久未用优先）"
        }
    }
}

@MainActor
@Observable
public final class ArchiveCleanerViewModel {
    public private(set) var entries: [ArchiveEntry] = []
    public var selectedIDs: Set<String> = []
    public var kindFilter: ArchiveKind? = nil
    public var sortOption: ArchiveSortOption = .sizeDescending
    public var minSizeMB: Int = 5
    public private(set) var aiAdviceByID: [String: AIItemAdvice] = [:]

    public private(set) var isScanning: Bool = false
    public private(set) var isCleaning: Bool = false
    public private(set) var isAnalyzingAI: Bool = false
    public private(set) var bannerMessage: String?
    public private(set) var bannerIsError: Bool = false

    private let appScanner = AppInventoryScanner()
    public let aiSettings: AISettingsViewModel
    private let helperClient: PrivilegedHelperClient

    public init(aiSettings: AISettingsViewModel, helperClient: PrivilegedHelperClient) {
        self.aiSettings = aiSettings
        self.helperClient = helperClient
    }

    public var filteredEntries: [ArchiveEntry] {
        let base = kindFilter == nil ? entries : entries.filter { $0.kind == kindFilter }
        return base.sorted { lhs, rhs in
            switch sortOption {
            case .sizeDescending:
                return lhs.item.sizeBytes > rhs.item.sizeBytes
            case .oldestCreatedFirst:
                return (lhs.item.createdAt ?? .distantFuture) < (rhs.item.createdAt ?? .distantFuture)
            case .leastRecentlyUsed:
                return (lhs.item.lastUsedAt ?? .distantFuture) < (rhs.item.lastUsedAt ?? .distantFuture)
            }
        }
    }

    public var totalSelectedBytes: Int64 {
        entries.filter { selectedIDs.contains($0.id) }.reduce(0) { $0 + $1.item.sizeBytes }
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
        let scanner = ArchiveScanner(minimumSizeBytes: Int64(max(0, minSizeMB)) * 1_048_576)
        let scanned = await scanner.scanArchives(installedApps: installedApps)

        entries = scanned
        selectedIDs = Set(scanned.filter(\.item.defaultSelected).map(\.id))
    }

    public func analyzeVisibleWithAI() async {
        let targets = Array(filteredEntries.prefix(40)).map(\.item)
        guard !targets.isEmpty, !isAnalyzingAI else { return }
        isAnalyzingAI = true
        defer { isAnalyzingAI = false }
        let results = await aiSettings.analyzeBatch(items: targets)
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
        let targets = entries.filter { selectedIDs.contains($0.id) }.map(\.item)
        guard !targets.isEmpty, !isCleaning else { return }
        isCleaning = true
        bannerMessage = nil
        bannerIsError = false
        defer { isCleaning = false }

        let remover = SafeFileRemover(privilegedExecutor: helperClient)
        let summary = await remover.remove(items: targets, mode: .moveToTrash)
        let freedText = ByteCountFormatter.string(fromByteCount: summary.freedBytes, countStyle: .file)
        if summary.failures.isEmpty {
            bannerMessage = "已移入废纸篓 \(summary.succeededCount) 个安装包/压缩包，释放 \(freedText)"
        } else {
            bannerIsError = true
            bannerMessage = "已清理 \(summary.succeededCount) 项（释放 \(freedText)），\(summary.failures.count) 项失败"
        }
        await scan(preserveBanner: true)
    }
}

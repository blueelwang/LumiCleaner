import AIAdvisor
import AppKit
import CacheCleaner
import Foundation
import LumiCoreFoundation
import Observation

public enum L2RetentionFilter: Int, CaseIterable, Identifiable, Sendable {
    case all = 0
    case olderThan30Days = 30
    case olderThan90Days = 90
    case olderThan180Days = 180

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .all: return "全部 L2 媒体"
        case .olderThan30Days: return "保留近 30 天"
        case .olderThan90Days: return "保留近 90 天"
        case .olderThan180Days: return "保留近 180 天"
        }
    }

    public var daysThreshold: Int? {
        rawValue == 0 ? nil : rawValue
    }
}

@MainActor
@Observable
public final class CacheCleanerViewModel {
    public private(set) var groups: [AppCacheGroup] = []
    public var selectedIDs: Set<String> = []
    public var domainFilter: CacheAppDomain? = nil
    public var retentionFilter: L2RetentionFilter = .olderThan30Days
    public private(set) var aiAdviceByID: [String: AIItemAdvice] = [:]

    public private(set) var isScanning: Bool = false
    public private(set) var isCleaning: Bool = false
    public private(set) var isAnalyzingAI: Bool = false
    public private(set) var bannerMessage: String?
    public private(set) var bannerIsError: Bool = false
    public var runningConflictApps: [String] = []
    public var showRunningAppsAlert: Bool = false

    private let scanner = AppCacheScanner()
    public let aiSettings: AISettingsViewModel
    private let helperClient: PrivilegedHelperClient

    public init(aiSettings: AISettingsViewModel, helperClient: PrivilegedHelperClient) {
        self.aiSettings = aiSettings
        self.helperClient = helperClient
    }

    public var filteredGroups: [AppCacheGroup] {
        guard let domainFilter else { return groups }
        return groups.filter { $0.domain == domainFilter }
    }

    public var allItems: [CleanItem] {
        groups.flatMap(\.items)
    }

    public var totalSelectedBytes: Int64 {
        allItems.filter { selectedIDs.contains($0.id) }.reduce(0) { $0 + $1.sizeBytes }
    }

    public func scan(preserveBanner: Bool = false) async {
        guard !isScanning else { return }
        isScanning = true
        if !preserveBanner {
            bannerMessage = nil
            bannerIsError = false
        }
        defer { isScanning = false }

        let found = await scanner.scanGroups(l2OlderThanDays: retentionFilter.daysThreshold)
        groups = found
        // Default select L1 safe caches only; L2 media/audio caches stay unchecked by default.
        selectedIDs = Set(found.flatMap(\.items).filter { $0.safetyLevel == .safeL1 }.map(\.id))
    }

    public func analyzeVisibleWithAI() async {
        let targets = Array(filteredGroups.flatMap(\.items).prefix(40))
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

    public func requestCleanSelected() async {
        let selectedItems = allItems.filter { selectedIDs.contains($0.id) }
        guard !selectedItems.isEmpty else { return }

        let targetBundleIDs = Set(selectedItems.compactMap(\.ownerBundleID))
        let running = NSWorkspace.shared.runningApplications.filter { app in
            if let bid = app.bundleIdentifier, targetBundleIDs.contains(bid) {
                return true
            }
            return false
        }

        if !running.isEmpty {
            runningConflictApps = running.compactMap { $0.localizedName ?? $0.bundleIdentifier }
            showRunningAppsAlert = true
            return
        }

        await executeClean(terminateRunningApps: false)
    }

    public func executeClean(terminateRunningApps: Bool) async {
        let targets = allItems.filter { selectedIDs.contains($0.id) }
        guard !targets.isEmpty, !isCleaning else { return }
        isCleaning = true
        bannerMessage = nil
        bannerIsError = false
        defer { isCleaning = false }

        if terminateRunningApps {
            let bundleIDs = Set(targets.compactMap(\.ownerBundleID))
            for bid in bundleIDs {
                for instance in NSRunningApplication.runningApplications(withBundleIdentifier: bid) {
                    instance.terminate()
                }
            }
            try? await Task.sleep(nanoseconds: 600_000_000)
        }

        let extraProtected = BuiltInCacheRules.globalProtectedSubstrings
        let remover = SafeFileRemover(
            validator: PathSafetyValidator(extraProtectedPathSubstrings: extraProtected),
            privilegedExecutor: helperClient
        )
        let summary = await remover.remove(items: targets, mode: .moveToTrash)
        let freedText = ByteCountFormatter.string(fromByteCount: summary.freedBytes, countStyle: .file)

        if summary.failures.isEmpty {
            bannerMessage = "已安全清理 \(summary.succeededCount) 项应用缓存，共释放 \(freedText)（聊天记录与登录态完整保留）"
        } else {
            bannerIsError = true
            bannerMessage = "已清理 \(summary.succeededCount) 项（释放 \(freedText)），\(summary.failures.count) 项跳过：\(summary.failures.first?.reason ?? "")"
        }

        await scan(preserveBanner: true)
    }
}

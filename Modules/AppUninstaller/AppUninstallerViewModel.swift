import AIAdvisor
import AppKit
import AppUninstaller
import Foundation
import LumiCoreFoundation
import Observation

@MainActor
@Observable
public final class AppUninstallerViewModel {
    public private(set) var apps: [InstalledApp] = []
    public var searchText: String = ""
    public var sourceFilter: AppInstallSource? = nil
    public var sortOption: AppSortOption = .sizeDescending

    public var selectedAppID: String?
    public private(set) var relatedItems: [CleanItem] = []
    public var selectedRelatedIDs: Set<String> = []
    public var includeAppBundle: Bool = true
    public var syncHomebrewUninstall: Bool = true

    public private(set) var isScanningApps: Bool = false
    public private(set) var isScanningRelated: Bool = false
    public private(set) var isUninstalling: Bool = false
    public private(set) var isAnalyzingAI: Bool = false

    public private(set) var aiAdviceByAppID: [String: AIItemAdvice] = [:]
    public private(set) var resultBannerMessage: String?
    public private(set) var resultBannerIsError: Bool = false

    private let inventoryScanner = AppInventoryScanner()
    private let relatedFinder = AppRelatedFilesFinder()
    public let aiSettings: AISettingsViewModel
    private let helperClient: PrivilegedHelperClient

    public init(aiSettings: AISettingsViewModel, helperClient: PrivilegedHelperClient) {
        self.aiSettings = aiSettings
        self.helperClient = helperClient
    }

    public var filteredApps: [InstalledApp] {
        AppInventoryQuery.apply(
            to: apps,
            searchText: searchText,
            sourceFilter: sourceFilter,
            sortOption: sortOption
        )
    }

    public var selectedApp: InstalledApp? {
        guard let selectedAppID else { return nil }
        return apps.first { $0.id == selectedAppID }
    }

    public var totalSelectedRemovalBytes: Int64 {
        var total: Int64 = 0
        if includeAppBundle, let app = selectedApp {
            total += app.bundleSizeBytes
        }
        for item in relatedItems where selectedRelatedIDs.contains(item.id) {
            total += item.sizeBytes
        }
        return total
    }

    public func loadAppsIfNeeded() async {
        guard apps.isEmpty && !isScanningApps else { return }
        await scanApps(preserveBanner: true)
    }

    public func scanApps(preserveBanner: Bool = false) async {
        isScanningApps = true
        if !preserveBanner {
            resultBannerMessage = nil
            resultBannerIsError = false
        }
        defer { isScanningApps = false }

        let scanned = await inventoryScanner.scanInstalledApps()
        apps = scanned

        if let currentID = selectedAppID, !scanned.contains(where: { $0.id == currentID }) {
            selectedAppID = scanned.first?.id
        } else if selectedAppID == nil {
            selectedAppID = scanned.first?.id
        }

        if let app = selectedApp {
            await loadRelatedItems(for: app)
        }
    }

    public func selectApp(_ app: InstalledApp) async {
        selectedAppID = app.id
        includeAppBundle = true
        syncHomebrewUninstall = (app.installSource == .homebrew)
        await loadRelatedItems(for: app)
    }

    public func loadRelatedItems(for app: InstalledApp) async {
        isScanningRelated = true
        relatedItems = []
        selectedRelatedIDs = []
        defer { isScanningRelated = false }

        let found = await relatedFinder.findRelatedItems(for: app)
        guard selectedAppID == app.id else { return }
        relatedItems = found
        selectedRelatedIDs = Set(found.map(\.id))
    }

    public func analyzeAllVisibleAppsWithAI() async {
        let targets = Array(filteredApps.prefix(30))
        guard !targets.isEmpty, !isAnalyzingAI else { return }
        isAnalyzingAI = true
        defer { isAnalyzingAI = false }

        let cleanItems = targets.map { $0.toCleanItem() }
        let results = await aiSettings.analyzeBatch(items: cleanItems)
        for (id, advice) in results {
            aiAdviceByAppID[id] = advice
        }
    }

    public func askAI(for app: InstalledApp, forceRefresh: Bool = false) async {
        isAnalyzingAI = true
        defer { isAnalyzingAI = false }
        let advice = await aiSettings.analyzeSingle(item: app.toCleanItem(), forceRefresh: forceRefresh)
        aiAdviceByAppID[app.id] = advice
    }

    public func uninstallSelectedApp(mode: RemovalMode = .moveToTrash) async {
        guard let app = selectedApp, !isUninstalling else { return }
        isUninstalling = true
        resultBannerMessage = nil
        resultBannerIsError = false
        defer { isUninstalling = false }

        var toRemove: [CleanItem] = []
        if includeAppBundle {
            toRemove.append(app.toCleanItem())
        }
        toRemove.append(contentsOf: relatedItems.filter { selectedRelatedIDs.contains($0.id) })

        guard !toRemove.isEmpty else { return }

        let remover = SafeFileRemover(privilegedExecutor: helperClient)
        let executor = AppUninstallExecutor(remover: remover, privilegedExecutor: helperClient)
        let summary = await executor.uninstall(
            app: app,
            selectedItems: toRemove,
            mode: mode,
            syncHomebrewUninstall: syncHomebrewUninstall
        )

        let freedText = ByteCountFormatter.string(fromByteCount: summary.freedBytes, countStyle: .file)
        if summary.failures.isEmpty {
            resultBannerMessage = "已彻底清理「\(app.name)」（\(summary.succeededCount) 项，释放 \(freedText)）"
        } else {
            resultBannerIsError = true
            resultBannerMessage = "「\(app.name)」已清理 \(summary.succeededCount) 项（释放 \(freedText)），\(summary.failures.count) 项失败：\(summary.failures.first?.reason ?? "")"
        }

        await scanApps(preserveBanner: true)
    }
}

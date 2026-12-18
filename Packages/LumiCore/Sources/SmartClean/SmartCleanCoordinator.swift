import AppUninstaller
import ArchiveCleaner
import BinarySlimmer
import CacheCleaner
import Foundation
import LumiCoreFoundation
import OrphanCleaner

public struct SmartCleanCoordinator: Sendable {
    private let appScanner: AppInventoryScanner
    private let orphanScanner: OrphanLeftoverScanner
    private let updaterScanner: UpdaterResidueScanner
    private let cacheScanner: AppCacheScanner
    private let archiveScanner: ArchiveScanner
    private let slimmerService: BinarySlimmerService
    private let historyStore: CleanHistoryStore?

    public init(
        appScanner: AppInventoryScanner = AppInventoryScanner(),
        orphanScanner: OrphanLeftoverScanner = OrphanLeftoverScanner(),
        updaterScanner: UpdaterResidueScanner = UpdaterResidueScanner(),
        cacheScanner: AppCacheScanner = AppCacheScanner(),
        archiveScanner: ArchiveScanner = ArchiveScanner(),
        slimmerService: BinarySlimmerService = BinarySlimmerService(),
        historyStore: CleanHistoryStore? = nil
    ) {
        self.appScanner = appScanner
        self.orphanScanner = orphanScanner
        self.updaterScanner = updaterScanner
        self.cacheScanner = cacheScanner
        self.archiveScanner = archiveScanner
        self.slimmerService = slimmerService
        self.historyStore = historyStore
    }

    public func scanAll(includeBinarySlimming: Bool = false) async -> SmartCleanScanResult {
        let start = Date()
        let installedApps = await appScanner.scanInstalledApps()

        async let orphansTask = orphanScanner.scanOrphans(installedApps: installedApps)
        async let updatersTask = updaterScanner.scanUpdaterResidues()
        async let cachesTask = cacheScanner.scanGroups(l2OlderThanDays: 30)
        async let archivesTask = archiveScanner.scanArchives(installedApps: installedApps)
        async let slimmerTask: [SlimmingCandidate] = includeBinarySlimming
            ? slimmerService.scanCandidates(from: installedApps)
            : []

        let orphanAndUpdaterItems = (await updatersTask + orphansTask)
            .sorted { $0.sizeBytes > $1.sizeBytes }

        let allCacheItems = await cachesTask.flatMap(\.items)
        let l1Caches = allCacheItems.filter { $0.safetyLevel == .safeL1 }.sorted { $0.sizeBytes > $1.sizeBytes }
        let l2Caches = allCacheItems.filter { $0.safetyLevel != .safeL1 }.sorted { $0.sizeBytes > $1.sizeBytes }

        let archiveItems = await archivesTask.map(\.item).sorted { $0.sizeBytes > $1.sizeBytes }
        let slimmerItems = await slimmerTask.map { $0.toCleanItem() }

        var sections: [SmartCleanSection] = []
        if !orphanAndUpdaterItems.isEmpty {
            sections.append(SmartCleanSection(bucket: .orphanAndUpdater, items: orphanAndUpdaterItems))
        }
        if !l1Caches.isEmpty {
            sections.append(SmartCleanSection(bucket: .appCachesSafeL1, items: l1Caches))
        }
        if !l2Caches.isEmpty {
            sections.append(SmartCleanSection(bucket: .appCachesMediaL2, items: l2Caches))
        }
        if !archiveItems.isEmpty {
            sections.append(SmartCleanSection(bucket: .installersAndArchives, items: archiveItems))
        }
        if !slimmerItems.isEmpty {
            sections.append(SmartCleanSection(bucket: .binarySlimming, items: slimmerItems))
        }

        return SmartCleanScanResult(
            sections: sections,
            durationSeconds: Date().timeIntervalSince(start)
        )
    }

    public func executeClean(
        sections: [SmartCleanSection],
        selectedIDs: Set<String>,
        remover: SafeFileRemover,
        mode: RemovalMode = .moveToTrash,
        controller: CleanExecutionController? = nil,
        onProgress: (@Sendable (Int, Int, CleanItem) -> Void)? = nil
    ) async -> SmartCleanReport {
        var bucketByItemID: [String: SmartCleanBucket] = [:]
        var targets: [CleanItem] = []

        for section in sections where section.bucket != .binarySlimming {
            for item in section.items where selectedIDs.contains(item.id) {
                bucketByItemID[item.id] = section.bucket
                targets.append(item)
            }
        }

        let summary = await remover.remove(
            items: targets,
            mode: mode,
            controller: controller,
            onProgress: onProgress
        )

        var bytesByBucket: [SmartCleanBucket: Int64] = [:]
        var countByBucket: [SmartCleanBucket: Int] = [:]
        for succeeded in summary.succeededItems {
            let bucket = bucketByItemID[succeeded.id] ?? .orphanAndUpdater
            bytesByBucket[bucket, default: 0] += max(0, succeeded.sizeBytes)
            countByBucket[bucket, default: 0] += 1
        }

        let breakdowns = SmartCleanBucket.allCases.compactMap { bucket -> BucketBreakdown? in
            let freed = bytesByBucket[bucket] ?? 0
            let count = countByBucket[bucket] ?? 0
            guard count > 0 || freed > 0 else { return nil }
            return BucketBreakdown(bucket: bucket, freedBytes: freed, itemCount: count)
        }
        .sorted { $0.freedBytes > $1.freedBytes }

        if let historyStore {
            await historyStore.record(freedBytes: summary.freedBytes, itemCount: summary.succeededCount)
        }

        return SmartCleanReport(
            totalFreedBytes: summary.freedBytes,
            succeededCount: summary.succeededCount,
            failures: summary.failures,
            breakdowns: breakdowns
        )
    }
}

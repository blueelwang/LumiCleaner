import Foundation
import LumiCoreFoundation
import XCTest
@testable import SmartClean

final class SmartCleanTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LumiCleaner-SmartCleanTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    func testDefaultSelectionOnlySelectsSafeL1Items() {
        let safeCache = CleanItem(
            id: "l1-1",
            path: "/Users/t/Library/Caches/foo",
            displayName: "Foo Cache",
            category: .appCacheL1,
            safetyLevel: .safeL1,
            sizeBytes: 1000
        )
        let l2Media = CleanItem(
            id: "l2-1",
            path: "/Users/t/WeChat/video.mp4",
            displayName: "Video",
            category: .appCacheL2,
            safetyLevel: .reviewL2,
            sizeBytes: 5000
        )
        let normalZip = CleanItem(
            id: "zip-1",
            path: "/Users/t/Downloads/docs.zip",
            displayName: "docs.zip",
            category: .compressedArchive,
            safetyLevel: .reviewL2,
            sizeBytes: 2000
        )
        let matchedDmg = CleanItem(
            id: "dmg-1",
            path: "/Users/t/Downloads/Docker.dmg",
            displayName: "Docker.dmg",
            category: .installerArchive,
            safetyLevel: .safeL1,
            sizeBytes: 8000
        )

        let result = SmartCleanScanResult(
            sections: [
                SmartCleanSection(bucket: .appCachesSafeL1, items: [safeCache]),
                SmartCleanSection(bucket: .appCachesMediaL2, items: [l2Media]),
                SmartCleanSection(bucket: .installersAndArchives, items: [normalZip, matchedDmg])
            ],
            durationSeconds: 0.4
        )

        let defaults = result.defaultSelectedIDs
        XCTAssertTrue(defaults.contains("l1-1"))
        XCTAssertTrue(defaults.contains("dmg-1"))
        XCTAssertFalse(defaults.contains("l2-1"))
        XCTAssertFalse(defaults.contains("zip-1"))
    }

    func testExecuteCleanGeneratesReportAndPersistsCumulativeHistory() async throws {
        let file1 = tempRoot.appendingPathComponent("updater.zip")
        let file2 = tempRoot.appendingPathComponent("cache.bin")
        try Data(repeating: 0x01, count: 1024).write(to: file1)
        try Data(repeating: 0x02, count: 2048).write(to: file2)

        let item1 = CleanItem(
            id: "u1",
            path: file1.path,
            displayName: "updater.zip",
            category: .updaterResidue,
            safetyLevel: .safeL1,
            sizeBytes: 1024
        )
        let item2 = CleanItem(
            id: "c1",
            path: file2.path,
            displayName: "cache.bin",
            category: .appCacheL1,
            safetyLevel: .safeL1,
            sizeBytes: 2048
        )

        let sections = [
            SmartCleanSection(bucket: .orphanAndUpdater, items: [item1]),
            SmartCleanSection(bucket: .appCachesSafeL1, items: [item2])
        ]

        let db = try LocalDatabase(path: tempRoot.appendingPathComponent("history.sqlite").path)
        let historyStore = try await CleanHistoryStore(database: db)
        let coordinator = SmartCleanCoordinator(historyStore: historyStore)
        let remover = SafeFileRemover(validator: PathSafetyValidator(homeDirectory: tempRoot.path))

        let report = await coordinator.executeClean(
            sections: sections,
            selectedIDs: ["u1", "c1"],
            remover: remover,
            mode: .permanentDelete
        )

        XCTAssertEqual(report.totalFreedBytes, 3072)
        XCTAssertEqual(report.succeededCount, 2)
        XCTAssertEqual(report.breakdowns.count, 2)

        let cumulative = await historyStore.totalHistoricalFreedBytes()
        XCTAssertEqual(cumulative, 3072)
    }
}

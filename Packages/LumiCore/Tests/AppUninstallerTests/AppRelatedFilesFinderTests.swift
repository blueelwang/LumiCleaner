import Foundation
import LumiCoreFoundation
import XCTest
@testable import AppUninstaller

final class AppRelatedFilesFinderTests: XCTestCase {
    private var fakeHome: URL!

    override func setUpWithError() throws {
        fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("LumiCleaner-RelatedTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeHome, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let fakeHome {
            try? FileManager.default.removeItem(at: fakeHome)
        }
    }

    func testFindsRelatedLibraryItemsAndIgnoresUnrelatedOrAppleFiles() async throws {
        let fm = FileManager.default
        let appSupportTarget = fakeHome.appendingPathComponent("Library/Application Support/DemoSketch")
        let cacheTarget = fakeHome.appendingPathComponent("Library/Caches/com.demo.sketch")
        let prefTarget = fakeHome.appendingPathComponent("Library/Preferences/com.demo.sketch.plist")
        let unrelatedDir = fakeHome.appendingPathComponent("Library/Application Support/OtherApp")
        let applePref = fakeHome.appendingPathComponent("Library/Preferences/com.apple.finder.plist")

        try fm.createDirectory(at: appSupportTarget, withIntermediateDirectories: true)
        try fm.createDirectory(at: cacheTarget, withIntermediateDirectories: true)
        try fm.createDirectory(at: prefTarget.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createDirectory(at: unrelatedDir, withIntermediateDirectories: true)

        try Data(repeating: 0x01, count: 1024).write(to: appSupportTarget.appendingPathComponent("db.bin"))
        try Data(repeating: 0x02, count: 2048).write(to: cacheTarget.appendingPathComponent("cache.bin"))
        try Data(repeating: 0x03, count: 512).write(to: prefTarget)
        try Data(repeating: 0x04, count: 4096).write(to: unrelatedDir.appendingPathComponent("keep.bin"))
        try Data(repeating: 0x05, count: 256).write(to: applePref)

        let app = InstalledApp(
            bundleID: "com.demo.sketch",
            name: "DemoSketch",
            version: "2.0",
            bundlePath: fakeHome.appendingPathComponent("Applications/DemoSketch.app").path,
            installSource: .manual,
            bundleSizeBytes: 8192
        )

        let finder = AppRelatedFilesFinder(
            homeDirectory: fakeHome.path,
            includeSystemLibrary: false
        )
        let items = await finder.findRelatedItems(for: app)

        let paths = Set(items.map(\.path))
        XCTAssertTrue(paths.contains(appSupportTarget.standardizedFileURL.path))
        XCTAssertTrue(paths.contains(cacheTarget.standardizedFileURL.path))
        XCTAssertTrue(paths.contains(prefTarget.standardizedFileURL.path))
        XCTAssertFalse(paths.contains(unrelatedDir.standardizedFileURL.path))
        XCTAssertFalse(paths.contains(applePref.standardizedFileURL.path))
        XCTAssertEqual(items.reduce(0) { $0 + $1.sizeBytes }, 1024 + 2048 + 512)
    }

    func testUninstallExecutorRemovesSelectedItemsAndReturnsSummary() async throws {
        let appURL = fakeHome.appendingPathComponent("Applications/SampleApp.app")
        let cacheURL = fakeHome.appendingPathComponent("Library/Caches/com.sample.app")
        try FileManager.default.createDirectory(at: appURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cacheURL, withIntermediateDirectories: true)
        try Data(repeating: 0x10, count: 1000).write(to: appURL.appendingPathComponent("bin"))
        try Data(repeating: 0x20, count: 500).write(to: cacheURL.appendingPathComponent("c.dat"))

        let app = InstalledApp(
            bundleID: "com.sample.app",
            name: "SampleApp",
            version: "1.0",
            bundlePath: appURL.path,
            installSource: .manual,
            bundleSizeBytes: 1000
        )
        let relatedItem = CleanItem(
            path: cacheURL.path,
            displayName: "com.sample.app",
            category: .appRelated,
            safetyLevel: .safeL1,
            sizeBytes: 500,
            ownerAppName: "SampleApp",
            ownerBundleID: "com.sample.app"
        )

        let executor = AppUninstallExecutor(
            remover: SafeFileRemover(validator: PathSafetyValidator(homeDirectory: fakeHome.path))
        )
        let summary = await executor.uninstall(
            app: app,
            selectedItems: [app.toCleanItem(), relatedItem],
            mode: .permanentDelete,
            syncHomebrewUninstall: false
        )

        XCTAssertEqual(summary.succeededCount, 2)
        XCTAssertEqual(summary.freedBytes, 1500)
        XCTAssertFalse(FileManager.default.fileExists(atPath: appURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cacheURL.path))
    }
}

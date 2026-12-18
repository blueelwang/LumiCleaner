import AppUninstaller
import Foundation
import LumiCoreFoundation
import XCTest
@testable import OrphanCleaner

final class OrphanCleanerTests: XCTestCase {
    private var fakeHome: URL!

    override func setUpWithError() throws {
        fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("LumiCleaner-OrphanTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeHome, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let fakeHome {
            try? FileManager.default.removeItem(at: fakeHome)
        }
    }

    func testFindsOrphanDirectoryWhileProtectingInstalledAppsAndAppleEntries() async throws {
        let fm = FileManager.default
        let installedDir = fakeHome.appendingPathComponent("Library/Application Support/KeepMeApp")
        let orphanDir = fakeHome.appendingPathComponent("Library/Application Support/GhostDeletedApp")
        let appleDir = fakeHome.appendingPathComponent("Library/Caches/com.apple.Safari")

        try fm.createDirectory(at: installedDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: orphanDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: appleDir, withIntermediateDirectories: true)

        try Data(repeating: 0x01, count: 1024).write(to: installedDir.appendingPathComponent("data"))
        try Data(repeating: 0x02, count: 4096).write(to: orphanDir.appendingPathComponent("old.dat"))
        try Data(repeating: 0x03, count: 512).write(to: appleDir.appendingPathComponent("apple.dat"))

        let installedApps = [
            InstalledApp(
                bundleID: "com.vendor.keepme",
                name: "KeepMeApp",
                version: "1.0",
                bundlePath: "/Applications/KeepMeApp.app",
                installSource: .manual,
                bundleSizeBytes: 1000
            )
        ]

        let scanner = OrphanLeftoverScanner(homeDirectory: fakeHome.path, includeSystemLibrary: false)
        let orphans = await scanner.scanOrphans(installedApps: installedApps)

        let paths = Set(orphans.map(\.path))
        XCTAssertTrue(paths.contains(orphanDir.standardizedFileURL.path))
        XCTAssertFalse(paths.contains(installedDir.standardizedFileURL.path))
        XCTAssertFalse(paths.contains(appleDir.standardizedFileURL.path))
    }

    func testUpdaterScannerDetectsShipItAndOldJetBrainsVersionsOnly() async throws {
        let fm = FileManager.default
        let shipItDir = fakeHome.appendingPathComponent("Library/Caches/com.electron.foo.ShipIt")
        let jbOld = fakeHome.appendingPathComponent("Library/Caches/JetBrains/GoLand2024.3")
        let jbNew = fakeHome.appendingPathComponent("Library/Caches/JetBrains/GoLand2025.2")

        try fm.createDirectory(at: shipItDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: jbOld, withIntermediateDirectories: true)
        try fm.createDirectory(at: jbNew, withIntermediateDirectories: true)

        try Data(repeating: 0xAA, count: 2048).write(to: shipItDir.appendingPathComponent("update.zip"))
        try Data(repeating: 0xBB, count: 8192).write(to: jbOld.appendingPathComponent("index.dat"))
        try Data(repeating: 0xCC, count: 8192).write(to: jbNew.appendingPathComponent("index.dat"))

        let scanner = UpdaterResidueScanner(homeDirectory: fakeHome.path)
        let residues = await scanner.scanUpdaterResidues()

        let paths = Set(residues.map(\.path))
        XCTAssertTrue(paths.contains(shipItDir.standardizedFileURL.path))
        XCTAssertTrue(paths.contains(jbOld.standardizedFileURL.path))
        XCTAssertFalse(paths.contains(jbNew.standardizedFileURL.path), "Latest JetBrains version must be kept")
    }
}

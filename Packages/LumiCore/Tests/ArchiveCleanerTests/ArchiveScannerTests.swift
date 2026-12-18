import AppUninstaller
import Foundation
import LumiCoreFoundation
import XCTest
@testable import ArchiveCleaner

final class ArchiveScannerTests: XCTestCase {
    private var fakeHome: URL!

    override func setUpWithError() throws {
        fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("LumiCleaner-ArchiveTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeHome, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let fakeHome {
            try? FileManager.default.removeItem(at: fakeHome)
        }
    }

    func testClassifiesInstallersAndZipsAndMatchesInstalledApp() async throws {
        let downloads = fakeHome.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)

        let dmgURL = downloads.appendingPathComponent("Docker-Desktop-4.30.dmg")
        let zipURL = downloads.appendingPathComponent("work-specs-2026.zip")
        let tinyZipURL = downloads.appendingPathComponent("tiny.zip")

        try Data(repeating: 0x11, count: 2048).write(to: dmgURL)
        try Data(repeating: 0x22, count: 4096).write(to: zipURL)
        try Data(repeating: 0x33, count: 100).write(to: tinyZipURL)

        let installedApps = [
            InstalledApp(
                bundleID: "com.docker.docker",
                name: "Docker",
                version: "4.30",
                bundlePath: "/Applications/Docker.app",
                installSource: .manual,
                bundleSizeBytes: 500_000_000
            )
        ]

        let scanner = ArchiveScanner(
            searchDirectories: [downloads.path],
            minimumSizeBytes: 1024,
            homeDirectory: fakeHome.path
        )
        let results = await scanner.scanArchives(installedApps: installedApps)

        XCTAssertEqual(results.count, 2)

        let dmg = results.first { $0.fileExtension == "dmg" }
        XCTAssertEqual(dmg?.kind, .installer)
        XCTAssertEqual(dmg?.matchedInstalledAppName, "Docker")
        XCTAssertEqual(dmg?.item.safetyLevel, .safeL1)
        XCTAssertEqual(dmg?.item.defaultSelected, true)
        XCTAssertNotNil(dmg?.item.createdAt)

        let zip = results.first { $0.fileExtension == "zip" }
        XCTAssertEqual(zip?.kind, .compressed)
        XCTAssertEqual(zip?.item.safetyLevel, .reviewL2)
        XCTAssertEqual(zip?.item.defaultSelected, false)
    }
}

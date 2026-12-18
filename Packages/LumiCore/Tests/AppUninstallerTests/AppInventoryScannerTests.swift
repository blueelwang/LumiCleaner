import Foundation
import XCTest
@testable import AppUninstaller

final class AppInventoryScannerTests: XCTestCase {
    private var tempRoot: URL!
    private var appsDir: URL!
    private var caskroomDir: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LumiCleaner-AppTests-\(UUID().uuidString)", isDirectory: true)
        appsDir = tempRoot.appendingPathComponent("Applications", isDirectory: true)
        caskroomDir = tempRoot.appendingPathComponent("Caskroom", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: caskroomDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    private func createFakeApp(
        named appFileName: String,
        bundleID: String,
        displayName: String,
        version: String = "1.0.0",
        isMAS: Bool = false,
        payloadBytes: Int = 2048
    ) throws -> URL {
        let appURL = appsDir.appendingPathComponent(appFileName, isDirectory: true)
        let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contentsURL, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "CFBundleIdentifier": bundleID,
            "CFBundleDisplayName": displayName,
            "CFBundleShortVersionString": version,
            "CFBundleVersion": "100"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contentsURL.appendingPathComponent("Info.plist"))

        let macOSDir = contentsURL.appendingPathComponent("MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        try Data(repeating: 0xAB, count: payloadBytes).write(to: macOSDir.appendingPathComponent("Binary"))

        if isMAS {
            let receiptDir = contentsURL.appendingPathComponent("_MASReceipt", isDirectory: true)
            try FileManager.default.createDirectory(at: receiptDir, withIntermediateDirectories: true)
            try Data("receipt".utf8).write(to: receiptDir.appendingPathComponent("receipt"))
        }

        return appURL
    }

    func testClassifiesHomebrewAppStoreAndManualAppsAccurately() async throws {
        _ = try createFakeApp(named: "ManualTool.app", bundleID: "com.example.manual", displayName: "ManualTool", payloadBytes: 4096)
        _ = try createFakeApp(named: "StoreNote.app", bundleID: "com.example.store", displayName: "StoreNote", isMAS: true, payloadBytes: 2048)
        _ = try createFakeApp(named: "BrewEditor.app", bundleID: "com.example.brew", displayName: "BrewEditor", payloadBytes: 8192)

        // Simulate Homebrew Caskroom metadata referencing BrewEditor.app
        let caskVersionDir = caskroomDir.appendingPathComponent("brew-editor/1.0.0", isDirectory: true)
        try FileManager.default.createDirectory(at: caskVersionDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: caskVersionDir.appendingPathComponent("BrewEditor.app"),
            withIntermediateDirectories: true
        )

        let detector = HomebrewCaskDetector(caskroomDirectories: [caskroomDir.path])
        let scanner = AppInventoryScanner(
            applicationDirectories: [appsDir.path],
            homebrewDetector: detector
        )

        let apps = await scanner.scanInstalledApps()
        XCTAssertEqual(apps.count, 3)

        let byBundle = Dictionary(uniqueKeysWithValues: apps.map { ($0.bundleID, $0) })
        XCTAssertEqual(byBundle["com.example.manual"]?.installSource, .manual)
        XCTAssertEqual(byBundle["com.example.store"]?.installSource, .appStore)
        XCTAssertEqual(byBundle["com.example.brew"]?.installSource, .homebrew)
        XCTAssertEqual(byBundle["com.example.brew"]?.homebrewCaskToken, "brew-editor")
        XCTAssertGreaterThan(byBundle["com.example.brew"]?.bundleSizeBytes ?? 0, 8192)
    }

    func testSortAndFilterQueriesWorkCorrectly() {
        let now = Date()
        let appA = InstalledApp(
            bundleID: "com.alpha.app",
            name: "Alpha",
            version: "1.0",
            bundlePath: "/Applications/Alpha.app",
            installSource: .homebrew,
            homebrewCaskToken: "alpha",
            bundleSizeBytes: 500,
            lastUsedAt: now.addingTimeInterval(-86_400 * 30)
        )
        let appB = InstalledApp(
            bundleID: "com.beta.app",
            name: "Beta",
            version: "2.0",
            bundlePath: "/Applications/Beta.app",
            installSource: .appStore,
            homebrewCaskToken: nil,
            bundleSizeBytes: 2000,
            lastUsedAt: now.addingTimeInterval(-3600)
        )

        let sortedBySize = AppInventoryQuery.apply(
            to: [appA, appB],
            searchText: "",
            sourceFilter: nil,
            sortOption: .sizeDescending
        )
        XCTAssertEqual(sortedBySize.map(\.name), ["Beta", "Alpha"])

        let sortedByLeastUsed = AppInventoryQuery.apply(
            to: [appB, appA],
            searchText: "",
            sourceFilter: nil,
            sortOption: .leastRecentlyUsed
        )
        XCTAssertEqual(sortedByLeastUsed.map(\.name), ["Alpha", "Beta"])

        let filtered = AppInventoryQuery.apply(
            to: [appA, appB],
            searchText: "alp",
            sourceFilter: .homebrew,
            sortOption: .nameAscending
        )
        XCTAssertEqual(filtered.map(\.name), ["Alpha"])
    }
}

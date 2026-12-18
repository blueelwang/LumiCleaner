import Foundation
import LumiCoreFoundation
import XCTest
@testable import CacheCleaner

final class AppCacheScannerTests: XCTestCase {
    private var fakeHome: URL!

    override func setUpWithError() throws {
        let rawTemp = FileManager.default.temporaryDirectory
            .appendingPathComponent("LumiCleaner-CacheTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: rawTemp, withIntermediateDirectories: true)
        fakeHome = rawTemp.resolvingSymlinksInPath()
    }

    override func tearDownWithError() throws {
        if let fakeHome {
            try? FileManager.default.removeItem(at: fakeHome)
        }
    }

    func testWeChatScannerFindsL1AndL2WhileProtectingChatDatabasesAndRespectingAgeFilter() async throws {
        let fm = FileManager.default
        let l1Dir = fakeHome.appendingPathComponent("Library/Containers/com.tencent.xinWeChat/Data/Library/Caches")
        let l2TempDir = fakeHome.appendingPathComponent(
            "Library/Containers/com.tencent.xinWeChat/Data/Library/Application Support/com.tencent.xinWeChat/2.0b4/userhash/Message/MessageTemp"
        )
        let dbDir = fakeHome.appendingPathComponent(
            "Library/Containers/com.tencent.xinWeChat/Data/Library/Application Support/com.tencent.xinWeChat/2.0b4/userhash/Message"
        )

        try fm.createDirectory(at: l1Dir, withIntermediateDirectories: true)
        try fm.createDirectory(at: l2TempDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: dbDir, withIntermediateDirectories: true)

        try Data(repeating: 0x01, count: 1024).write(to: l1Dir.appendingPathComponent("web.cache"))

        let oldVideo = l2TempDir.appendingPathComponent("old-video.mp4")
        let recentImage = l2TempDir.appendingPathComponent("recent-photo.jpg")
        let chatDB = dbDir.appendingPathComponent("msg_0.db")

        try Data(repeating: 0x02, count: 8192).write(to: oldVideo)
        try Data(repeating: 0x03, count: 4096).write(to: recentImage)
        try Data(repeating: 0x04, count: 16384).write(to: chatDB)

        let now = Date()
        let sixtyDaysAgo = now.addingTimeInterval(-60 * 86_400)
        try fm.setAttributes([.modificationDate: sixtyDaysAgo], ofItemAtPath: oldVideo.path)
        try fm.setAttributes([.modificationDate: now], ofItemAtPath: recentImage.path)

        let scanner = AppCacheScanner(homeDirectory: fakeHome.path)
        let groups = await scanner.scanGroups(l2OlderThanDays: 30, referenceDate: now)

        guard let wechat = groups.first(where: { $0.id == "wechat" }) else {
            return XCTFail("Expected WeChat cache group")
        }

        let paths = wechat.items.map(\.path)
        XCTAssertTrue(paths.contains { $0.hasSuffix("/Library/Caches") })
        XCTAssertTrue(paths.contains { $0.hasSuffix("/Message/MessageTemp/old-video.mp4") })
        XCTAssertFalse(paths.contains { $0.hasSuffix("/Message/MessageTemp/recent-photo.jpg") }, "Recent L2 file within 30 days must be kept")
        XCTAssertFalse(paths.contains { $0.contains("msg_0.db") }, "WeChat chat DB must never be scanned")
    }

    func testMusicAndAIAgentRulesScanSafeCachesOnly() async throws {
        let fm = FileManager.default
        let cursorCache = fakeHome.appendingPathComponent("Library/Application Support/Cursor/CachedData")
        let cursorMCP = fakeHome.appendingPathComponent("Library/Application Support/Cursor/User/globalStorage")
        let spotifyAudio = fakeHome.appendingPathComponent("Library/Application Support/Spotify/PersistentCache/Storage")

        try fm.createDirectory(at: cursorCache, withIntermediateDirectories: true)
        try fm.createDirectory(at: cursorMCP, withIntermediateDirectories: true)
        try fm.createDirectory(at: spotifyAudio, withIntermediateDirectories: true)

        try Data(repeating: 0x11, count: 4096).write(to: cursorCache.appendingPathComponent("v8.bin"))
        try Data(repeating: 0x22, count: 4096).write(to: cursorMCP.appendingPathComponent("state.vscdb"))
        try Data(repeating: 0x33, count: 8192).write(to: spotifyAudio.appendingPathComponent("track.cache"))

        let scanner = AppCacheScanner(homeDirectory: fakeHome.path)
        let groups = await scanner.scanGroups()

        let groupIDs = Set(groups.map(\.id))
        XCTAssertTrue(groupIDs.contains("cursor"))
        XCTAssertTrue(groupIDs.contains("spotify"))

        let allPaths = groups.flatMap(\.items).map(\.path)
        XCTAssertFalse(allPaths.contains { $0.contains("globalStorage") })
    }
}

import Foundation
import LumiCoreFoundation
import XCTest
@testable import AIAdvisor

final class MetadataSanitizerTests: XCTestCase {
    func testReplacesRealHomeDirectoryAndUsernameInPaths() {
        let sanitizer = MetadataSanitizer(homeDirectory: "/Users/alice_secret")
        let item = CleanItem(
            path: "/Users/alice_secret/Library/Caches/com.tencent.xinWeChat/Temp/cache.bin",
            displayName: "WeChat Temp",
            category: .appCacheL1,
            safetyLevel: .safeL1,
            sizeBytes: 10_485_760,
            ownerAppName: "WeChat",
            ownerBundleID: "com.tencent.xinWeChat"
        )

        let sanitized = sanitizer.sanitize(item: item)
        XCTAssertEqual(sanitized.sanitizedPath, "~/Library/Caches/com.tencent.xinWeChat/Temp/cache.bin")
        XCTAssertFalse(sanitized.sanitizedPath.contains("alice_secret"))
    }

    func testSanitizesArbitraryUsersPrefixEvenOutsideCurrentHome() {
        let sanitizer = MetadataSanitizer(homeDirectory: "/Users/current")
        let path = sanitizer.sanitizePath("/Users/other_person/Downloads/App-1.2.dmg")

        XCTAssertEqual(path, "~/Downloads/App-1.2.dmg")
        XCTAssertFalse(path.contains("other_person"))
    }
}

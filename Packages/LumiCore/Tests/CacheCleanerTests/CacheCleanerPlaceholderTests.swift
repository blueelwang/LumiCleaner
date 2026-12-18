import XCTest
@testable import CacheCleaner

final class CacheCleanerPlaceholderTests: XCTestCase {
    func testModuleID() {
        XCTAssertEqual(CacheCleanerModule.moduleID, "cache-cleaner")
    }
}

import XCTest
@testable import OrphanCleaner

final class OrphanCleanerPlaceholderTests: XCTestCase {
    func testModuleID() {
        XCTAssertEqual(OrphanCleanerModule.moduleID, "orphan-cleaner")
    }
}

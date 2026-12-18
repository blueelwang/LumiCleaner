import XCTest
@testable import ArchiveCleaner

final class ArchiveCleanerPlaceholderTests: XCTestCase {
    func testModuleID() {
        XCTAssertEqual(ArchiveCleanerModule.moduleID, "archive-cleaner")
    }
}

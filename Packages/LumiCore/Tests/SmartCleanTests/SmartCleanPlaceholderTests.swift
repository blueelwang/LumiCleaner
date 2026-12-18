import XCTest
@testable import SmartClean

final class SmartCleanPlaceholderTests: XCTestCase {
    func testModuleID() {
        XCTAssertEqual(SmartCleanModule.moduleID, "smart-clean")
    }
}

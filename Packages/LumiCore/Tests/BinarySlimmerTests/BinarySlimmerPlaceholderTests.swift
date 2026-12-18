import XCTest
@testable import BinarySlimmer

final class BinarySlimmerPlaceholderTests: XCTestCase {
    func testModuleID() {
        XCTAssertEqual(BinarySlimmerModule.moduleID, "binary-slimmer")
    }
}

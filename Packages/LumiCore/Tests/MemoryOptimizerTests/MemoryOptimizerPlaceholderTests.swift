import XCTest
@testable import MemoryOptimizer

final class MemoryOptimizerPlaceholderTests: XCTestCase {
    func testModuleID() {
        XCTAssertEqual(MemoryOptimizerModule.moduleID, "memory-optimizer")
    }
}

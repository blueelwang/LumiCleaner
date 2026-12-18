import XCTest
@testable import AIAdvisor

final class AIAdvisorPlaceholderTests: XCTestCase {
    func testModuleID() {
        XCTAssertEqual(AIAdvisorModule.moduleID, "ai-advisor")
    }
}

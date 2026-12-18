import XCTest
@testable import LumiCoreFoundation

final class CoreModuleTests: XCTestCase {
    func testBundleIdentifiersMatchPlan() {
        XCTAssertEqual(LumiCoreFoundationInfo.appBundleIdentifier, "com.lumicleaner.app")
        XCTAssertEqual(LumiCoreFoundationInfo.helperBundleIdentifier, "com.lumicleaner.app.helper")
    }
}

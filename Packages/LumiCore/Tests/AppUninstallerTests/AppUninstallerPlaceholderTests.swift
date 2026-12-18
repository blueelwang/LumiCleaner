import XCTest
@testable import AppUninstaller

final class AppUninstallerPlaceholderTests: XCTestCase {
    func testModuleID() {
        XCTAssertEqual(AppUninstallerModule.moduleID, "app-uninstaller")
    }
}

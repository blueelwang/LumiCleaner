import Foundation
import XCTest
@testable import LumiCoreFoundation

final class PathSafetyValidatorTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LumiCleaner-SafetyTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    func testRejectsSystemProtectedDirectories() {
        let validator = PathSafetyValidator(homeDirectory: "/Users/tester")

        let blockedPaths = [
            "/",
            "/System",
            "/System/Applications/Safari.app",
            "/usr",
            "/usr/local/bin",
            "/bin/zsh",
            "/sbin/mount",
            "/Library/Apple/System",
            "/Applications",
            "/Users/tester",
            "/Users/tester/Library",
            "/Users/tester/Downloads",
            "/Users/tester/Desktop",
            "/Users/tester/Documents"
        ]

        for path in blockedPaths {
            let verdict = validator.validate(path: path)
            XCTAssertFalse(verdict.isAllowed, "Expected path to be blocked: \(path)")
        }
    }

    func testRejectsAppleBundleIdentifiersAndSensitiveUserData() {
        let validator = PathSafetyValidator(homeDirectory: "/Users/tester")

        let blockedPaths = [
            "/Users/tester/Library/Preferences/com.apple.finder.plist",
            "/Users/tester/Library/Containers/com.apple.Safari/Data/Library/Caches",
            "/Users/tester/Library/Keychains/login.keychain-db",
            "/Users/tester/.ssh/id_ed25519",
            "/Users/tester/.gnupg/private-keys-v1.d"
        ]

        for path in blockedPaths {
            let verdict = validator.validate(path: path)
            XCTAssertFalse(verdict.isAllowed, "Expected sensitive path to be blocked: \(path)")
        }
    }

    func testRejectsPathTraversalIntoSystemDirectory() {
        let validator = PathSafetyValidator(homeDirectory: "/Users/tester")
        let traversal = "/Users/tester/Downloads/../../../System/Library/CoreServices"

        let verdict = validator.validate(path: traversal)
        XCTAssertFalse(verdict.isAllowed)
        XCTAssertEqual(verdict.reason, .protectedSystemPath)
    }

    func testRejectsSymlinkEscapingToProtectedTarget() throws {
        let validator = PathSafetyValidator(homeDirectory: "/Users/tester")
        let escapeLink = tempRoot.appendingPathComponent("sneaky-link")
        try FileManager.default.createSymbolicLink(
            at: escapeLink,
            withDestinationURL: URL(fileURLWithPath: "/System")
        )

        let verdict = validator.validate(path: escapeLink.path)
        XCTAssertFalse(verdict.isAllowed)
        XCTAssertEqual(verdict.reason, .symlinkEscape)
    }

    func testAllowsRegularCleanablePathsAndRespectsExtraProtectedPatterns() {
        let validator = PathSafetyValidator(
            homeDirectory: "/Users/tester",
            extraProtectedPathSubstrings: ["/Message/", "mcp_config.json"]
        )

        XCTAssertTrue(validator.validate(path: "/Users/tester/Downloads/Installer.dmg").isAllowed)
        XCTAssertTrue(validator.validate(path: "/Users/tester/Library/Caches/com.example.demo").isAllowed)
        XCTAssertTrue(validator.validate(path: "/Users/tester/Library/Application Support/OldVendorApp").isAllowed)

        let wechatDB = "/Users/tester/Library/Containers/com.tencent.xinWeChat/Data/Library/Application Support/com.tencent.xinWeChat/2.0/abc/Message/msg_0.db"
        let mcpConfig = "/Users/tester/.cursor/mcp_config.json"

        XCTAssertFalse(validator.validate(path: wechatDB).isAllowed)
        XCTAssertFalse(validator.validate(path: mcpConfig).isAllowed)
    }
}

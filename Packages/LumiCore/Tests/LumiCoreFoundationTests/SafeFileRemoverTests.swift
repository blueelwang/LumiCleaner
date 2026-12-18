import Foundation
import XCTest
@testable import LumiCoreFoundation

private actor FakePrivilegedExecutor: PrivilegedActionExecutor {
    private(set) var removedPaths: [String] = []
    private(set) var unloadedLabels: [String] = []
    private(set) var purgeCount: Int = 0
    var shouldFailNextRemoval = false

    func removeItem(atPath path: String) async throws {
        if shouldFailNextRemoval {
            shouldFailNextRemoval = false
            throw SafeRemovalError.privilegedOperationFailed("Mock privileged failure")
        }
        removedPaths.append(path)
        if FileManager.default.fileExists(atPath: path) {
            try FileManager.default.removeItem(atPath: path)
        }
    }

    func unloadLaunchJob(label: String, plistPath: String?) async throws {
        unloadedLabels.append(label)
    }

    func purgeInactiveMemory() async throws {
        purgeCount += 1
    }
}

private struct IsolatedTrashHandler: TrashHandling {
    let trashDirectory: URL

    func trashItem(at url: URL) throws {
        try FileManager.default.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
        let dest = trashDirectory.appendingPathComponent("\(UUID().uuidString)-\(url.lastPathComponent)")
        try FileManager.default.moveItem(at: url, to: dest)
    }
}

final class SafeFileRemoverTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LumiCleaner-RemoverTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    func testBlocksProtectedPathAndNeverInvokesPrivilegedHelper() async throws {
        let protectedFile = tempRoot.appendingPathComponent("Message/msg_0.db")
        try FileManager.default.createDirectory(
            at: protectedFile.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("chat-history".utf8).write(to: protectedFile)

        let validator = PathSafetyValidator(extraProtectedPathSubstrings: ["/Message/"])
        let helper = FakePrivilegedExecutor()
        let remover = SafeFileRemover(
            validator: validator,
            privilegedExecutor: helper,
            trashHandler: IsolatedTrashHandler(trashDirectory: tempRoot.appendingPathComponent("Trash"))
        )

        let item = CleanItem(
            path: protectedFile.path,
            displayName: "msg_0.db",
            category: .appCacheL2,
            safetyLevel: .highRisk,
            sizeBytes: 12,
            requiresPrivilege: true
        )

        let summary = await remover.remove(items: [item], mode: .moveToTrash)

        XCTAssertEqual(summary.succeededCount, 0)
        XCTAssertEqual(summary.failures.count, 1)
        XCTAssertEqual(summary.freedBytes, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: protectedFile.path))

        let helperCalls = await helper.removedPaths
        XCTAssertTrue(helperCalls.isEmpty)
    }

    func testMovesSafeFileToTrashAndReportsFreedBytes() async throws {
        let target = tempRoot.appendingPathComponent("old-installer.dmg")
        try Data(repeating: 0x55, count: 2048).write(to: target)

        let trashDir = tempRoot.appendingPathComponent("Trash")
        let remover = SafeFileRemover(
            validator: PathSafetyValidator(),
            trashHandler: IsolatedTrashHandler(trashDirectory: trashDir)
        )

        let item = CleanItem(
            path: target.path,
            displayName: "old-installer.dmg",
            category: .installerArchive,
            safetyLevel: .safeL1,
            sizeBytes: 2048
        )

        let summary = await remover.remove(items: [item], mode: .moveToTrash)

        XCTAssertEqual(summary.succeededCount, 1)
        XCTAssertTrue(summary.failures.isEmpty)
        XCTAssertEqual(summary.freedBytes, 2048)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        let trashedItems = try FileManager.default.contentsOfDirectory(atPath: trashDir.path)
        XCTAssertEqual(trashedItems.count, 1)
    }

    func testDelegatesPrivilegedItemToExecutorAfterSafetyCheck() async throws {
        let target = tempRoot.appendingPathComponent("system-cache.bin")
        try Data(repeating: 0x33, count: 4096).write(to: target)

        let helper = FakePrivilegedExecutor()
        let remover = SafeFileRemover(
            validator: PathSafetyValidator(),
            privilegedExecutor: helper
        )

        let item = CleanItem(
            path: target.path,
            displayName: "system-cache.bin",
            category: .orphanLeftover,
            safetyLevel: .safeL1,
            sizeBytes: 4096,
            requiresPrivilege: true
        )

        let summary = await remover.remove(items: [item], mode: .permanentDelete)

        XCTAssertEqual(summary.succeededCount, 1)
        XCTAssertEqual(summary.freedBytes, 4096)
        let helperCalls = await helper.removedPaths
        XCTAssertEqual(helperCalls.count, 1)
    }

    func testCleanExecutionControllerSupportsPauseResumeAndCancel() async throws {
        let f1 = tempRoot.appendingPathComponent("a.tmp")
        let f2 = tempRoot.appendingPathComponent("b.tmp")
        try Data(repeating: 0x01, count: 100).write(to: f1)
        try Data(repeating: 0x02, count: 200).write(to: f2)

        let items = [
            CleanItem(id: "1", path: f1.path, displayName: "a.tmp", category: .appCacheL1, safetyLevel: .safeL1, sizeBytes: 100),
            CleanItem(id: "2", path: f2.path, displayName: "b.tmp", category: .appCacheL1, safetyLevel: .safeL1, sizeBytes: 200)
        ]

        let controller = CleanExecutionController()
        await controller.pause()

        let remover = SafeFileRemover(validator: PathSafetyValidator(homeDirectory: tempRoot.path))
        let task = Task {
            await remover.remove(items: items, mode: .permanentDelete, controller: controller)
        }

        // Wait briefly while paused: neither file should be deleted yet.
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertTrue(FileManager.default.fileExists(atPath: f1.path))

        // Cancel while paused: task should exit cleanly without deleting files.
        await controller.cancel()
        let summary = await task.value
        XCTAssertEqual(summary.succeededCount, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: f1.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: f2.path))
    }
}

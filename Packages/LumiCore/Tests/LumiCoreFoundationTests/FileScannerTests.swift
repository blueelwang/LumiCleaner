import Foundation
import XCTest
@testable import LumiCoreFoundation

final class FileScannerTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LumiCleaner-ScannerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    func testMeasuresNestedDirectoryExactByteSizeAndFileCount() async throws {
        let subDir = tempRoot.appendingPathComponent("nested/deep", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)

        let fileA = tempRoot.appendingPathComponent("a.bin")
        let fileB = subDir.appendingPathComponent("b.bin")
        try Data(repeating: 0xAA, count: 1024).write(to: fileA)
        try Data(repeating: 0xBB, count: 2048).write(to: fileB)

        let scanner = FileScanner()
        let stats = try await scanner.measure(url: tempRoot)

        XCTAssertEqual(stats.fileCount, 2)
        XCTAssertEqual(stats.totalBytes, 3072)
    }

    func testDoesNotFollowCyclicSymlinks() async throws {
        let childDir = tempRoot.appendingPathComponent("child", isDirectory: true)
        try FileManager.default.createDirectory(at: childDir, withIntermediateDirectories: true)

        let payload = childDir.appendingPathComponent("data.bin")
        try Data(repeating: 0x01, count: 512).write(to: payload)

        let cyclicLink = childDir.appendingPathComponent("loop-to-parent")
        try FileManager.default.createSymbolicLink(at: cyclicLink, withDestinationURL: tempRoot)

        let scanner = FileScanner()
        let stats = try await scanner.measure(url: tempRoot)

        XCTAssertEqual(stats.fileCount, 1)
        XCTAssertEqual(stats.totalBytes, 512)
    }

    func testConcurrentBatchMeasureComputesAllTargets() async throws {
        let dir1 = tempRoot.appendingPathComponent("d1", isDirectory: true)
        let dir2 = tempRoot.appendingPathComponent("d2", isDirectory: true)
        try FileManager.default.createDirectory(at: dir1, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir2, withIntermediateDirectories: true)

        try Data(repeating: 0x11, count: 1000).write(to: dir1.appendingPathComponent("f1"))
        try Data(repeating: 0x22, count: 4000).write(to: dir2.appendingPathComponent("f2"))

        let scanner = FileScanner()
        let results = await scanner.measureBatch(urls: [dir1, dir2], maxConcurrency: 2)

        XCTAssertEqual(results[dir1]?.totalBytes, 1000)
        XCTAssertEqual(results[dir2]?.totalBytes, 4000)
    }
}

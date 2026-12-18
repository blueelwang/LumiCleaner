import XCTest
@testable import MemoryOptimizer

final class MemoryMetricsReaderTests: XCTestCase {
    func testReadsValidSystemMemorySnapshot() throws {
        let reader = MemoryMetricsReader()
        let snapshot = try reader.readSnapshot()

        XCTAssertGreaterThan(snapshot.totalBytes, 0)
        XCTAssertGreaterThan(snapshot.usedBytes, 0)
        XCTAssertLessThanOrEqual(snapshot.usedBytes, snapshot.totalBytes)
        XCTAssertGreaterThanOrEqual(snapshot.usageRatio, 0.0)
        XCTAssertLessThanOrEqual(snapshot.usageRatio, 1.0)
    }

    func testPressureClassificationThresholds() {
        XCTAssertEqual(MemoryPressureLevel.from(darwinLevel: 1), .normal)
        XCTAssertEqual(MemoryPressureLevel.from(darwinLevel: 2), .warning)
        XCTAssertEqual(MemoryPressureLevel.from(darwinLevel: 4), .critical)
        XCTAssertEqual(MemoryPressureLevel.from(darwinLevel: 99), .normal)
    }

    func testReadsTopProcessesSortedDescendingByMemory() {
        let reader = ProcessMemoryReader()
        let processes = reader.topProcesses(limit: 5)

        XCTAssertFalse(processes.isEmpty)
        XCTAssertLessThanOrEqual(processes.count, 5)
        for index in 1..<processes.count {
            XCTAssertGreaterThanOrEqual(processes[index - 1].residentBytes, processes[index].residentBytes)
        }
    }
}

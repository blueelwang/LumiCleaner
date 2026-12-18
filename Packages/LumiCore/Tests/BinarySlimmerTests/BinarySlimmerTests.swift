import AppUninstaller
import Foundation
import LumiCoreFoundation
import XCTest
@testable import BinarySlimmer

final class BinarySlimmerTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("LumiCleaner-SlimmerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    /// Builds a valid 32-bit Mach-O Fat Header binary containing arm64 and x86_64 slices.
    private func makeFatBinaryData(arm64Size: UInt32, x86Size: UInt32) -> Data {
        var data = Data()
        func appendBE(_ value: UInt32) {
            var be = value.bigEndian
            data.append(Data(bytes: &be, count: 4))
        }
        appendBE(0xCAFE_BABE) // FAT_MAGIC
        appendBE(2)           // nfat_arch = 2
        // Slice 1: arm64
        appendBE(0x0100_000C) // CPU_TYPE_ARM64
        appendBE(0)
        appendBE(4096)
        appendBE(arm64Size)
        appendBE(14)
        // Slice 2: x86_64
        appendBE(0x0100_0007) // CPU_TYPE_X86_64
        appendBE(3)
        appendBE(4096 + arm64Size)
        appendBE(x86Size)
        appendBE(12)
        return data
    }

    private func makeThinArm64BinaryData() -> Data {
        var data = Data()
        var magic = UInt32(0xFEED_FACF).littleEndian // MH_MAGIC_64 -> 0xCFFAEDFE big-endian
        var cpuType = UInt32(0x0100_000C).littleEndian
        data.append(Data(bytes: &magic, count: 4))
        data.append(Data(bytes: &cpuType, count: 4))
        data.append(Data(repeating: 0, count: 24))
        return data
    }

    func testMachOHeaderParserDistinguishesUniversalAndThinBinaries() throws {
        let fatURL = tempRoot.appendingPathComponent("UniversalBin")
        let thinURL = tempRoot.appendingPathComponent("ThinBin")
        try makeFatBinaryData(arm64Size: 100_000, x86Size: 120_000).write(to: fatURL)
        try makeThinArm64BinaryData().write(to: thinURL)

        let parser = MachOHeaderParser()
        let fatInfo = try XCTUnwrap(parser.inspect(fileURL: fatURL))
        XCTAssertTrue(fatInfo.isUniversal)
        XCTAssertEqual(fatInfo.removableBytes(keeping: .arm64), 120_000)
        XCTAssertEqual(fatInfo.removableBytes(keeping: .x86_64), 100_000)

        let thinInfo = try XCTUnwrap(parser.inspect(fileURL: thinURL))
        XCTAssertFalse(thinInfo.isUniversal)
        XCTAssertEqual(thinInfo.removableBytes(keeping: .arm64), 0)
    }

    func testSkipsMASAppsThinAppsAndAlreadySlimmedVersions() async throws {
        let fm = FileManager.default

        // 1. Eligible Universal manual app
        let eligibleAppURL = tempRoot.appendingPathComponent("Eligible.app/Contents/MacOS")
        try fm.createDirectory(at: eligibleAppURL, withIntermediateDirectories: true)
        try makeFatBinaryData(arm64Size: 500_000, x86Size: 500_000)
            .write(to: eligibleAppURL.appendingPathComponent("Eligible"))

        // 2. Already thin app (must NOT prompt)
        let thinAppURL = tempRoot.appendingPathComponent("AlreadyThin.app/Contents/MacOS")
        try fm.createDirectory(at: thinAppURL, withIntermediateDirectories: true)
        try makeThinArm64BinaryData().write(to: thinAppURL.appendingPathComponent("AlreadyThin"))

        // 3. MAS Universal app (must be hard-blocked)
        let masAppURL = tempRoot.appendingPathComponent("StoreApp.app/Contents/MacOS")
        try fm.createDirectory(at: masAppURL, withIntermediateDirectories: true)
        try makeFatBinaryData(arm64Size: 500_000, x86Size: 500_000)
            .write(to: masAppURL.appendingPathComponent("StoreApp"))

        let db = try LocalDatabase(path: tempRoot.appendingPathComponent("slim.sqlite").path)
        let store = try await SlimmingRecordStore(database: db)

        let eligibleApp = InstalledApp(
            bundleID: "com.example.eligible",
            name: "Eligible",
            version: "1.0.0",
            buildVersion: "10",
            bundlePath: tempRoot.appendingPathComponent("Eligible.app").path,
            installSource: .manual,
            bundleSizeBytes: 1_000_000
        )
        let thinApp = InstalledApp(
            bundleID: "com.example.thin",
            name: "AlreadyThin",
            version: "1.0.0",
            buildVersion: "1",
            bundlePath: tempRoot.appendingPathComponent("AlreadyThin.app").path,
            installSource: .manual,
            bundleSizeBytes: 500_000
        )
        let masApp = InstalledApp(
            bundleID: "com.example.store",
            name: "StoreApp",
            version: "1.0.0",
            buildVersion: "1",
            bundlePath: tempRoot.appendingPathComponent("StoreApp.app").path,
            installSource: .appStore,
            bundleSizeBytes: 1_000_000
        )

        let service = BinarySlimmerService(recordStore: store, hostArch: .arm64)
        let firstScan = await service.scanCandidates(from: [eligibleApp, thinApp, masApp])

        XCTAssertEqual(firstScan.count, 1)
        XCTAssertEqual(firstScan[0].app.bundleID, "com.example.eligible")
        XCTAssertEqual(firstScan[0].estimatedSavingsBytes, 500_000)
        XCTAssertEqual(firstScan[0].savingsRatio, 0.5, accuracy: 0.001)

        // Record as slimmed for v1.0.0 -> subsequent scan must NOT prompt again.
        await store.save(record: SlimmingRecord(
            bundleID: "com.example.eligible",
            appName: "Eligible",
            shortVersion: "1.0.0",
            buildVersion: "10",
            savedBytes: 500_000
        ))
        let secondScan = await service.scanCandidates(from: [eligibleApp])
        XCTAssertTrue(secondScan.isEmpty, "Already-slimmed version must not be prompted again")

        // When upgraded to v2.0.0 (still Universal), it should re-appear.
        let upgradedApp = InstalledApp(
            bundleID: "com.example.eligible",
            name: "Eligible",
            version: "2.0.0",
            buildVersion: "20",
            bundlePath: eligibleApp.bundlePath,
            installSource: .manual,
            bundleSizeBytes: 1_000_000
        )
        let upgradedScan = await service.scanCandidates(from: [upgradedApp])
        XCTAssertEqual(upgradedScan.count, 1)
    }
}

import Foundation
import XCTest
@testable import LumiCoreFoundation

final class LocalDatabaseTests: XCTestCase {
    private var dbURL: URL!

    override func setUpWithError() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LumiCleaner-DBTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dbURL = dir.appendingPathComponent("lumi.sqlite")
    }

    override func tearDownWithError() throws {
        if let dbURL {
            try? FileManager.default.removeItem(at: dbURL.deletingLastPathComponent())
        }
    }

    func testMigrationsAndParameterizedCRUD() async throws {
        let db = try LocalDatabase(path: dbURL.path)

        try await db.migrate(toVersion: 1) { connection in
            try connection.execute(
                """
                CREATE TABLE clean_history (
                    id TEXT PRIMARY KEY,
                    category TEXT NOT NULL,
                    freed_bytes INTEGER NOT NULL,
                    note TEXT
                );
                """
            )
        }

        let version = try await db.userVersion()
        XCTAssertEqual(version, 1)

        try await db.execute(
            "INSERT INTO clean_history (id, category, freed_bytes, note) VALUES (?, ?, ?, ?);",
            bindings: [.text("run-1"), .text("app_cache_l1"), .integer(1048576), .text("WeChat logs")]
        )

        let rows = try await db.query(
            "SELECT id, category, freed_bytes, note FROM clean_history WHERE id = ?;",
            bindings: [.text("run-1")]
        )

        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0]["id"]?.stringValue, "run-1")
        XCTAssertEqual(rows[0]["category"]?.stringValue, "app_cache_l1")
        XCTAssertEqual(rows[0]["freed_bytes"]?.int64Value, 1048576)
        XCTAssertEqual(rows[0]["note"]?.stringValue, "WeChat logs")
    }

    func testTransactionRollsBackOnError() async throws {
        let db = try LocalDatabase(path: dbURL.path)
        try await db.execute("CREATE TABLE kv (k TEXT PRIMARY KEY, v INTEGER NOT NULL);")

        do {
            try await db.inTransaction { connection in
                try connection.execute(
                    "INSERT INTO kv (k, v) VALUES (?, ?);",
                    bindings: [.text("a"), .integer(1)]
                )
                // Violate primary key constraint to trigger rollback.
                try connection.execute(
                    "INSERT INTO kv (k, v) VALUES (?, ?);",
                    bindings: [.text("a"), .integer(2)]
                )
            }
            XCTFail("Expected duplicate key error inside transaction")
        } catch {
            // Expected failure
        }

        let rows = try await db.query("SELECT k, v FROM kv;")
        XCTAssertTrue(rows.isEmpty, "Transaction rollback should leave table empty")
    }
}

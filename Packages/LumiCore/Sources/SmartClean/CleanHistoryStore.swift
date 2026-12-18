import Foundation
import LumiCoreFoundation

public actor CleanHistoryStore {
    private let database: LocalDatabase

    public init(database: LocalDatabase) async throws {
        self.database = database
        try await database.execute(
            """
            CREATE TABLE IF NOT EXISTS smart_clean_history (
                id TEXT PRIMARY KEY,
                freed_bytes INTEGER NOT NULL,
                item_count INTEGER NOT NULL,
                created_at REAL NOT NULL
            );
            """
        )
    }

    public func record(freedBytes: Int64, itemCount: Int, now: Date = Date()) async {
        guard freedBytes > 0 || itemCount > 0 else { return }
        try? await database.execute(
            """
            INSERT INTO smart_clean_history (id, freed_bytes, item_count, created_at)
            VALUES (?, ?, ?, ?);
            """,
            bindings: [
                .text(UUID().uuidString),
                .integer(max(0, freedBytes)),
                .integer(Int64(max(0, itemCount))),
                .real(now.timeIntervalSince1970)
            ]
        )
    }

    public func totalHistoricalFreedBytes() async -> Int64 {
        guard let rows = try? await database.query(
            "SELECT COALESCE(SUM(freed_bytes), 0) AS total_bytes FROM smart_clean_history;"
        ) else {
            return 0
        }
        return rows.first?["total_bytes"]?.int64Value ?? 0
    }

    public func recentRecords(limit: Int = 20) async -> [CleanHistoryRecord] {
        guard let rows = try? await database.query(
            """
            SELECT id, freed_bytes, item_count, created_at
            FROM smart_clean_history
            ORDER BY created_at DESC
            LIMIT ?;
            """,
            bindings: [.integer(Int64(max(1, limit)))]
        ) else {
            return []
        }

        return rows.compactMap { row in
            guard let id = row["id"]?.stringValue else { return nil }
            return CleanHistoryRecord(
                id: id,
                freedBytes: row["freed_bytes"]?.int64Value ?? 0,
                itemCount: Int(row["item_count"]?.int64Value ?? 0),
                createdAt: Date(timeIntervalSince1970: row["created_at"]?.doubleValue ?? 0)
            )
        }
    }
}

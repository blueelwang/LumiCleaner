import Foundation
import LumiCoreFoundation

public struct SlimmingRecord: Identifiable, Codable, Sendable, Equatable {
    public var id: String { "\(bundleID)::\(shortVersion)::\(buildVersion)" }
    public let bundleID: String
    public let appName: String
    public let shortVersion: String
    public let buildVersion: String
    public let savedBytes: Int64
    public let slimmedAt: Date

    public init(
        bundleID: String,
        appName: String,
        shortVersion: String,
        buildVersion: String,
        savedBytes: Int64,
        slimmedAt: Date = Date()
    ) {
        self.bundleID = bundleID
        self.appName = appName
        self.shortVersion = shortVersion
        self.buildVersion = buildVersion
        self.savedBytes = savedBytes
        self.slimmedAt = slimmedAt
    }
}

/// 持久化记录已瘦身应用及其版本号：同一版本不再重复提示，升级后恢复为 Universal 时自动重新发现。
public actor SlimmingRecordStore {
    private let database: LocalDatabase

    public init(database: LocalDatabase) async throws {
        self.database = database
        try await database.execute(
            """
            CREATE TABLE IF NOT EXISTS slimming_records (
                bundle_id TEXT PRIMARY KEY,
                app_name TEXT NOT NULL,
                short_version TEXT NOT NULL,
                build_version TEXT NOT NULL,
                saved_bytes INTEGER NOT NULL,
                slimmed_at REAL NOT NULL
            );
            """
        )
    }

    public func isAlreadySlimmed(bundleID: String, shortVersion: String, buildVersion: String) async -> Bool {
        guard let rows = try? await database.query(
            """
            SELECT short_version, build_version FROM slimming_records WHERE bundle_id = ?;
            """,
            bindings: [.text(bundleID)]
        ),
        let row = rows.first
        else {
            return false
        }

        return row["short_version"]?.stringValue == shortVersion
            && row["build_version"]?.stringValue == buildVersion
    }

    public func save(record: SlimmingRecord) async {
        try? await database.execute(
            """
            INSERT INTO slimming_records (bundle_id, app_name, short_version, build_version, saved_bytes, slimmed_at)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(bundle_id) DO UPDATE SET
                app_name = excluded.app_name,
                short_version = excluded.short_version,
                build_version = excluded.build_version,
                saved_bytes = excluded.saved_bytes,
                slimmed_at = excluded.slimmed_at;
            """,
            bindings: [
                .text(record.bundleID),
                .text(record.appName),
                .text(record.shortVersion),
                .text(record.buildVersion),
                .integer(record.savedBytes),
                .real(record.slimmedAt.timeIntervalSince1970)
            ]
        )
    }

    public func fetchAllRecords() async -> [SlimmingRecord] {
        guard let rows = try? await database.query(
            """
            SELECT bundle_id, app_name, short_version, build_version, saved_bytes, slimmed_at
            FROM slimming_records
            ORDER BY slimmed_at DESC;
            """
        ) else {
            return []
        }

        return rows.compactMap { row in
            guard let bundleID = row["bundle_id"]?.stringValue,
                  let appName = row["app_name"]?.stringValue,
                  let shortVersion = row["short_version"]?.stringValue,
                  let buildVersion = row["build_version"]?.stringValue
            else {
                return nil
            }
            return SlimmingRecord(
                bundleID: bundleID,
                appName: appName,
                shortVersion: shortVersion,
                buildVersion: buildVersion,
                savedBytes: row["saved_bytes"]?.int64Value ?? 0,
                slimmedAt: Date(timeIntervalSince1970: row["slimmed_at"]?.doubleValue ?? 0)
            )
        }
    }
}

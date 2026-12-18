import Foundation
import LumiCoreFoundation

public actor AIAdviceCache {
    private let database: LocalDatabase
    private let ttlSeconds: TimeInterval

    public init(
        database: LocalDatabase,
        ttlDays: Int = 30
    ) async throws {
        self.database = database
        self.ttlSeconds = TimeInterval(max(1, ttlDays) * 86_400)

        try await database.execute(
            """
            CREATE TABLE IF NOT EXISTS ai_advice_cache (
                cache_key TEXT PRIMARY KEY,
                score INTEGER NOT NULL,
                description TEXT NOT NULL,
                reason TEXT NOT NULL,
                risk_warning TEXT,
                updated_at REAL NOT NULL
            );
            """
        )
    }

    public func lookup(key: String, now: Date = Date()) async -> AIItemAdvice? {
        guard let rows = try? await database.query(
            """
            SELECT score, description, reason, risk_warning, updated_at
            FROM ai_advice_cache
            WHERE cache_key = ?;
            """,
            bindings: [.text(key)]
        ),
        let row = rows.first
        else {
            return nil
        }

        let updatedAt = row["updated_at"]?.doubleValue ?? 0
        if now.timeIntervalSince1970 - updatedAt > ttlSeconds {
            try? await database.execute("DELETE FROM ai_advice_cache WHERE cache_key = ?;", bindings: [.text(key)])
            return nil
        }

        let score = Int(row["score"]?.int64Value ?? 50)
        let description = row["description"]?.stringValue ?? ""
        let reason = row["reason"]?.stringValue ?? ""
        let riskWarning = row["risk_warning"]?.stringValue

        return AIItemAdvice(
            score: score,
            description: description,
            reason: reason,
            riskWarning: riskWarning,
            source: .aiModel
        )
    }

    public func store(key: String, advice: AIItemAdvice, now: Date = Date()) async {
        let riskBinding: SQLiteValue = advice.riskWarning.map { .text($0) } ?? .null
        try? await database.execute(
            """
            INSERT INTO ai_advice_cache (cache_key, score, description, reason, risk_warning, updated_at)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(cache_key) DO UPDATE SET
                score = excluded.score,
                description = excluded.description,
                reason = excluded.reason,
                risk_warning = excluded.risk_warning,
                updated_at = excluded.updated_at;
            """,
            bindings: [
                .text(key),
                .integer(Int64(advice.score)),
                .text(advice.description),
                .text(advice.reason),
                riskBinding,
                .real(now.timeIntervalSince1970)
            ]
        )
    }

    public func clearAll() async {
        try? await database.execute("DELETE FROM ai_advice_cache;")
    }
}

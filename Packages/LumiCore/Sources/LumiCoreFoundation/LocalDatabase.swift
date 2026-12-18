import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum SQLiteValue: Sendable, Equatable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)
    case blob(Data)

    public var stringValue: String? {
        if case let .text(value) = self { return value }
        return nil
    }

    public var int64Value: Int64? {
        if case let .integer(value) = self { return value }
        return nil
    }

    public var doubleValue: Double? {
        switch self {
        case let .real(value): return value
        case let .integer(value): return Double(value)
        default: return nil
        }
    }

    public var dataValue: Data? {
        if case let .blob(value) = self { return value }
        return nil
    }
}

public typealias SQLiteRow = [String: SQLiteValue]

public enum SQLiteError: Error, LocalizedError, Sendable {
    case openFailed(String)
    case prepareFailed(String)
    case executionFailed(String)
    case invalidMigrationVersion(Int)

    public var errorDescription: String? {
        switch self {
        case let .openFailed(msg): return "SQLite 打开失败：\(msg)"
        case let .prepareFailed(msg): return "SQLite 编译语句失败：\(msg)"
        case let .executionFailed(msg): return "SQLite 执行失败：\(msg)"
        case let .invalidMigrationVersion(version): return "非法数据库迁移版本：\(version)"
        }
    }
}

/// 同步连接句柄，仅由 `LocalDatabase` actor 串行调度访问。
public final class SQLiteConnection: @unchecked Sendable {
    private let handle: OpaquePointer

    fileprivate init(handle: OpaquePointer) {
        self.handle = handle
    }

    deinit {
        sqlite3_close(handle)
    }

    public func execute(_ sql: String, bindings: [SQLiteValue] = []) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw SQLiteError.prepareFailed(lastErrorMessage())
        }
        defer { sqlite3_finalize(statement) }

        try bind(bindings, to: statement)

        let rc = sqlite3_step(statement)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else {
            throw SQLiteError.executionFailed(lastErrorMessage())
        }
    }

    public func query(_ sql: String, bindings: [SQLiteValue] = []) throws -> [SQLiteRow] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw SQLiteError.prepareFailed(lastErrorMessage())
        }
        defer { sqlite3_finalize(statement) }

        try bind(bindings, to: statement)

        let columnCount = sqlite3_column_count(statement)
        var rows: [SQLiteRow] = []

        while true {
            let rc = sqlite3_step(statement)
            if rc == SQLITE_ROW {
                var row: SQLiteRow = [:]
                row.reserveCapacity(Int(columnCount))
                for index in 0..<columnCount {
                    guard let namePointer = sqlite3_column_name(statement, index) else { continue }
                    let name = String(cString: namePointer)
                    row[name] = readValue(from: statement, column: index)
                }
                rows.append(row)
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteError.executionFailed(lastErrorMessage())
            }
        }

        return rows
    }

    private func bind(_ bindings: [SQLiteValue], to statement: OpaquePointer) throws {
        for (offset, value) in bindings.enumerated() {
            let index = Int32(offset + 1)
            let rc: Int32
            switch value {
            case .null:
                rc = sqlite3_bind_null(statement, index)
            case let .integer(intVal):
                rc = sqlite3_bind_int64(statement, index, intVal)
            case let .real(doubleVal):
                rc = sqlite3_bind_double(statement, index, doubleVal)
            case let .text(strVal):
                rc = sqlite3_bind_text(statement, index, strVal, -1, sqliteTransient)
            case let .blob(dataVal):
                rc = dataVal.withUnsafeBytes { rawBuffer in
                    sqlite3_bind_blob(
                        statement,
                        index,
                        rawBuffer.baseAddress,
                        Int32(rawBuffer.count),
                        sqliteTransient
                    )
                }
            }
            guard rc == SQLITE_OK else {
                throw SQLiteError.executionFailed(lastErrorMessage())
            }
        }
    }

    private func readValue(from statement: OpaquePointer, column: Int32) -> SQLiteValue {
        switch sqlite3_column_type(statement, column) {
        case SQLITE_INTEGER:
            return .integer(sqlite3_column_int64(statement, column))
        case SQLITE_FLOAT:
            return .real(sqlite3_column_double(statement, column))
        case SQLITE_TEXT:
            if let textPtr = sqlite3_column_text(statement, column) {
                return .text(String(cString: textPtr))
            }
            return .text("")
        case SQLITE_BLOB:
            let byteCount = Int(sqlite3_column_bytes(statement, column))
            if byteCount > 0, let blobPtr = sqlite3_column_blob(statement, column) {
                return .blob(Data(bytes: blobPtr, count: byteCount))
            }
            return .blob(Data())
        default:
            return .null
        }
    }

    private func lastErrorMessage() -> String {
        if let cString = sqlite3_errmsg(handle) {
            return String(cString: cString)
        }
        return "Unknown SQLite error"
    }
}

/// 基于系统原生 `libsqlite3` 的线程安全本地存储封装（零第三方依赖）。
public actor LocalDatabase {
    private let connection: SQLiteConnection

    public init(path: String) throws {
        let dirURL = URL(fileURLWithPath: path).deletingLastPathComponent()
        if path != ":memory:" {
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        }

        var rawHandle: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(path, &rawHandle, flags, nil)
        guard rc == SQLITE_OK, let rawHandle else {
            let msg = rawHandle.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "rc=\(rc)"
            if let rawHandle { sqlite3_close(rawHandle) }
            throw SQLiteError.openFailed(msg)
        }

        let conn = SQLiteConnection(handle: rawHandle)
        try conn.execute("PRAGMA journal_mode = WAL;")
        try conn.execute("PRAGMA foreign_keys = ON;")
        self.connection = conn
    }

    public func userVersion() throws -> Int {
        let rows = try connection.query("PRAGMA user_version;")
        return Int(rows.first?["user_version"]?.int64Value ?? 0)
    }

    public func execute(_ sql: String, bindings: [SQLiteValue] = []) throws {
        try connection.execute(sql, bindings: bindings)
    }

    public func query(_ sql: String, bindings: [SQLiteValue] = []) throws -> [SQLiteRow] {
        try connection.query(sql, bindings: bindings)
    }

    public func inTransaction<T: Sendable>(
        _ body: @Sendable (SQLiteConnection) throws -> T
    ) throws -> T {
        try connection.execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            let result = try body(connection)
            try connection.execute("COMMIT TRANSACTION;")
            return result
        } catch {
            try? connection.execute("ROLLBACK TRANSACTION;")
            throw error
        }
    }

    public func migrate(
        toVersion targetVersion: Int,
        block: @Sendable (SQLiteConnection) throws -> Void
    ) throws {
        guard targetVersion > 0 else {
            throw SQLiteError.invalidMigrationVersion(targetVersion)
        }
        let current = try userVersion()
        guard current < targetVersion else { return }

        try inTransaction { conn in
            try block(conn)
            try conn.execute("PRAGMA user_version = \(targetVersion);")
        }
    }
}

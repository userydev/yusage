import CryptoKit
import Foundation
import SQLite3

public struct DailyTokenSnapshot: Sendable {
    public var days: [String: [Agent: Int64]] = [:]
    public var indexed = 0
    public var fileCount = 0
    public var unreadable = 0
    public init() {}
}

private enum SQLValue {
    case text(String), integer(Int64), real(Double), null
}

private enum IndexError: Error { case sqlite(Int32) }

private final class SQL {
    let db: OpaquePointer
    init(_ url: URL, write: Bool = false) throws {
        var connection: OpaquePointer?
        let flags = write ? SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE : SQLITE_OPEN_READONLY
        let code = sqlite3_open_v2(url.path, &connection, flags, nil)
        guard code == SQLITE_OK, let connection else { sqlite3_close(connection); throw IndexError.sqlite(code) }
        db = connection
        sqlite3_busy_timeout(db, 1500)
    }
    deinit { sqlite3_close(db) }

    func run(_ sql: String, _ args: [SQLValue] = [], row: (OpaquePointer) throws -> Void = { _ in }) throws {
        var statement: OpaquePointer?
        let code = sqlite3_prepare_v2(db, sql, -1, &statement, nil)
        guard code == SQLITE_OK, let statement else { throw IndexError.sqlite(code) }
        defer { sqlite3_finalize(statement) }
        try bind(args, to: statement)
        while true {
            let next = sqlite3_step(statement)
            if next == SQLITE_DONE { return }
            guard next == SQLITE_ROW else { throw IndexError.sqlite(next) }
            try row(statement)
        }
    }

    func bind(_ args: [SQLValue], to statement: OpaquePointer) throws {
        for (i, arg) in args.enumerated() {
            let index = Int32(i + 1)
            let code: Int32
            switch arg {
            case .null: code = sqlite3_bind_null(statement, index)
            case .text(let value):
                code = sqlite3_bind_text(statement, index, value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            case .integer(let value): code = sqlite3_bind_int64(statement, index, value)
            case .real(let value): code = sqlite3_bind_double(statement, index, value)
            }
            guard code == SQLITE_OK else { throw IndexError.sqlite(code) }
        }
    }

    static func text(_ row: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(row, column).map { String(cString: $0) } ?? ""
    }

    func add(_ samples: [TokenSample], to fileID: Int64) throws {
        guard !samples.isEmpty else { return }
        let sql = """
            INSERT INTO samples(file_id,key,stamp,tokens,provisional) VALUES(?,?,?,?,?)
            ON CONFLICT(file_id,key) DO UPDATE SET
                stamp=CASE WHEN excluded.provisional < provisional THEN excluded.stamp ELSE MIN(stamp,excluded.stamp) END,
                tokens=CASE WHEN excluded.provisional < provisional THEN excluded.tokens ELSE MAX(tokens,excluded.tokens) END,
                provisional=excluded.provisional
            WHERE excluded.provisional <= provisional
            """
        var statement: OpaquePointer?
        let code = sqlite3_prepare_v2(db, sql, -1, &statement, nil)
        guard code == SQLITE_OK, let statement else { throw IndexError.sqlite(code) }
        defer { sqlite3_finalize(statement) }
        for sample in samples {
            try bind([.integer(fileID), .text(sample.id), .real(sample.time), .integer(sample.tokens),
                      .integer(sample.provisional ? 1 : 0)], to: statement)
            let next = sqlite3_step(statement)
            guard next == SQLITE_DONE else { throw IndexError.sqlite(next) }
            sqlite3_reset(statement)
        }
    }
}

private struct IndexedFile: Equatable {
    let id, size, inode, offset: Int64
    let legacyTotal: Int64?
    let modified: Double
    let tail: String

    func matches(_ file: TokenFile) -> Bool {
        size == file.size && modified == file.modified && inode == file.inode
    }
}

public actor DailyTokenIndex {
    private let directory: URL
    private let home: URL
    private let environment: [String: String]

    public init(directory: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser,
                environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.directory = directory
        self.home = home
        self.environment = environment
    }

    public func refresh(report: @Sendable (DailyTokenSnapshot) async -> Void) async throws -> DailyTokenSnapshot {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let url = directory.appending(path: "daily-tokens.sqlite")
        let db = try SQL(url, write: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        try db.run("PRAGMA journal_mode=WAL")
        try db.run("PRAGMA synchronous=NORMAL")
        try db.run("""
            CREATE TABLE IF NOT EXISTS sources(id INTEGER PRIMARY KEY,path TEXT NOT NULL UNIQUE,agent TEXT NOT NULL,
            size INTEGER,modified REAL,inode INTEGER,offset INTEGER,previous INTEGER,tail TEXT)
            """)
        try db.run("""
            CREATE TABLE IF NOT EXISTS samples(file_id INTEGER NOT NULL,key TEXT NOT NULL,stamp REAL NOT NULL,
            tokens INTEGER NOT NULL, PRIMARY KEY(file_id,key)) WITHOUT ROWID
            """)
        var version: Int32 = 0
        try db.run("PRAGMA user_version") { version = sqlite3_column_int($0, 0) }
        if version < 3 {
            try db.run("BEGIN IMMEDIATE")
            do {
                try db.run("PRAGMA user_version") { version = sqlite3_column_int($0, 0) }
                if version == 0 {
                    try db.run("UPDATE sources SET modified=-1,offset=0,tail='' WHERE agent IN ('claude','kimi')")
                }
                if version < 3 {
                    try db.run("ALTER TABLE samples ADD COLUMN provisional INTEGER NOT NULL DEFAULT 0")
                    // Rebuild Codex rows created with timestamp-based reconciliation.
                    try db.run("UPDATE sources SET modified=-1,offset=0,tail='' WHERE agent='codex'")
                    try db.run("PRAGMA user_version=3")
                }
                try db.run("COMMIT")
            } catch {
                try? db.run("ROLLBACK")
                throw error
            }
        }
        var dataVersion: Int64 = 0
        try db.run("PRAGMA data_version") { dataVersion = sqlite3_column_int64($0, 0) }
        var snapshot = DailyTokenSnapshot()
        snapshot.days = try totals(db)
        let files = TokenFile.discover(home: home, environment: environment)
        snapshot.fileCount = files.count
        await report(snapshot)
        var lastReport = Date.now
        var changed = false
        for file in files {
            try Task.checkCancellation()
            do { if try index(file, in: db) { changed = true } }
            catch is CancellationError { throw CancellationError() }
            catch { snapshot.unreadable += 1 }
            snapshot.indexed += 1
            if Date.now.timeIntervalSince(lastReport) > 2.5 {
                if changed { snapshot.days = try totals(db); changed = false }
                await report(snapshot)
                lastReport = .now
            }
        }
        // Another connection may have imported every file since our first totals query.
        try db.run("PRAGMA data_version") { if sqlite3_column_int64($0, 0) != dataVersion { changed = true } }
        if changed { snapshot.days = try totals(db) }
        return snapshot
    }

    private func totals(_ db: SQL) throws -> [String: [Agent: Int64]] {
        var days: [String: [Agent: Int64]] = [:]
        try db.run("""
            SELECT date(first_seen,'unixepoch','localtime'),agent,SUM(n) FROM (
                SELECT COALESCE(MIN(stamp) FILTER (WHERE provisional=0), MIN(stamp)) AS first_seen,
                       COALESCE(MAX(tokens) FILTER (WHERE provisional=0), MAX(tokens)) AS n, sources.agent AS agent
                FROM samples
                JOIN sources ON sources.id = samples.file_id GROUP BY sources.agent, samples.key
            ) GROUP BY 1,2
            """) { row in
                if let agent = Agent(rawValue: SQL.text(row, 1)) {
                    days[SQL.text(row, 0), default: [:]][agent] = sqlite3_column_int64(row, 2)
                }
            }
        return days
    }

    private func fingerprint(_ url: URL, size: Int64) -> String {
        guard size > 0, let file = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? file.close() }
        let length = min(size, 1024)
        guard (try? file.seek(toOffset: UInt64(size - length))) != nil,
              let data = try? file.read(upToCount: Int(length)), data.count == length else { return "" }
        return Data(SHA256.hash(data: data)).base64EncodedString()
    }

    private func checkpoint(_ file: TokenFile, in db: SQL) throws -> IndexedFile? {
        var old: IndexedFile?
        try db.run("SELECT id,size,modified,inode,offset,previous,tail FROM sources WHERE path=?", [.text(file.url.path)]) { row in
            old = IndexedFile(id: sqlite3_column_int64(row, 0), size: sqlite3_column_int64(row, 1),
                              inode: sqlite3_column_int64(row, 3), offset: sqlite3_column_int64(row, 4),
                              legacyTotal: sqlite3_column_type(row, 5) == SQLITE_NULL ? nil : sqlite3_column_int64(row, 5),
                              modified: sqlite3_column_double(row, 2), tail: SQL.text(row, 6))
        }
        return old
    }

    private func index(_ discovered: TokenFile, in db: SQL) throws -> Bool {
        var file = discovered
        while true {
            try Task.checkCancellation()
            let old = try checkpoint(file, in: db)
            if old?.matches(file) == true { return false }
            let database = file.input.logFormat == nil && file.input != .grok
            guard let current = TokenFile.inspect(file.url, input: file.input, database: database) else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            file = current
            if let result = try index(file, after: old, in: db) { return result }
            // A concurrent import changed the checkpoint while this file was being parsed.
        }
    }

    private func index(_ file: TokenFile, after old: IndexedFile?, in db: SQL) throws -> Bool? {
        if old?.matches(file) == true { return false }
        let appendOnly = !file.compressed && [.codex, .claude, .kimi].contains(file.input)
        let append = old.map { appendOnly && $0.inode == file.inode && $0.size < file.size && $0.offset <= file.size &&
            !$0.tail.isEmpty && $0.tail == fingerprint(file.url, size: $0.size) } ?? false
        let parser = TokenLogParser(file: file, legacyTotal: append ? old?.legacyTotal : 0)
        let samples: [TokenSample]
        let offset: Int64
        if file.input.logFormat != nil || file.input == .grok {
            offset = try parser.read(file, startingAt: append ? old?.offset ?? 0 : 0)
            samples = parser.samples
        } else {
            samples = try databaseSamples(file)
            offset = 0
        }
        try Task.checkCancellation()
        let tail = appendOnly ? fingerprint(file.url, size: file.size) : ""
        try db.run("BEGIN IMMEDIATE")
        do {
            guard try checkpoint(file, in: db) == old else {
                try db.run("ROLLBACK")
                return nil
            }
            var sourceID: Int64?
            try db.run("""
                INSERT INTO sources(path,agent,size,modified,inode,offset,previous,tail) VALUES(?,?,?,?,?,?,?,?)
                ON CONFLICT(path) DO UPDATE SET size=excluded.size,modified=excluded.modified,inode=excluded.inode,
                offset=excluded.offset,previous=excluded.previous,tail=excluded.tail RETURNING id
                """, [.text(file.url.path), .text(file.input.agent.rawValue), .integer(file.size), .real(file.modified),
                      .integer(file.inode), .integer(offset), parser.legacyTotal.map(SQLValue.integer) ?? .null, .text(tail)]) {
                sourceID = sqlite3_column_int64($0, 0)
            }
            guard let fileID = sourceID else { throw IndexError.sqlite(SQLITE_ERROR) }
            if old != nil && !append { try db.run("DELETE FROM samples WHERE file_id=?", [.integer(fileID)]) }
            try db.add(samples, to: fileID)
            try db.run("COMMIT")
        } catch {
            try? db.run("ROLLBACK")
            throw error
        }
        return !samples.isEmpty || old != nil
    }

    private func databaseSamples(_ file: TokenFile) throws -> [TokenSample] {
        let db = try SQL(file.url)
        let sql: String
        switch file.input {
        case .cursor:
            sql = """
                SELECT json_extract(value,'$.bubbleId'),unixepoch(json_extract(value,'$.createdAt')),
                coalesce(json_extract(value,'$.tokenCount.inputTokens'),0)+coalesce(json_extract(value,'$.tokenCount.outputTokens'),0)
                FROM cursorDiskKV WHERE key GLOB 'bubbleId:*' AND json_valid(value) AND json_extract(value,'$.type')=2
                """
        case .opencode:
            sql = """
                SELECT id,time_created/1000.0,coalesce(nullif(json_extract(data,'$.tokens.total'),0),
                  coalesce(json_extract(data,'$.tokens.input'),0)+coalesce(json_extract(data,'$.tokens.output'),0)+
                  coalesce(json_extract(data,'$.tokens.reasoning'),0)+coalesce(json_extract(data,'$.tokens.cache.read'),0)+
                  coalesce(json_extract(data,'$.tokens.cache.write'),0))
                FROM message WHERE json_valid(data) AND json_extract(data,'$.role')='assistant'
                """
        case .copilot:
            sql = """
                SELECT session_id || '/' || id,unixepoch(created_at),coalesce(input_tokens,0)+coalesce(output_tokens,0)
                FROM assistant_usage_events
                """
        default: return []
        }
        var samples: [TokenSample] = []
        try db.run(sql) { row in
            let id = SQL.text(row, 0), tokens = sqlite3_column_int64(row, 2)
            if !id.isEmpty, sqlite3_column_type(row, 1) != SQLITE_NULL, tokens > 0 {
                samples.append(TokenSample(id: id, time: sqlite3_column_double(row, 1), tokens: tokens))
            }
        }
        return samples
    }
}

import CryptoKit
import Foundation
import os
import SQLite3

public struct DailyTokenSnapshot: Equatable, Sendable {
    public var days: [String: [Agent: Int64]] = [:]
    /// Changes when a committed index update becomes available to analysis readers.
    public fileprivate(set) var revision = 0
    public fileprivate(set) var indexing: Set<Agent> = []
    public var indexed = 0
    public var fileCount = 0
    public var unreadable = 0
    public init() {}
}

enum SQLValue {
    case text(String), integer(Int64), real(Double), null
}

enum IndexError: Error { case sqlite(Int32) }

final class SQL {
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
        let detailSQL = """
            INSERT INTO sample_details(file_id,key,model,input,read,write,output,detailed)
            SELECT ?,?,?,?,?,?,?,? WHERE EXISTS(SELECT 1 FROM samples WHERE file_id=? AND key=? AND tokens=? AND provisional=?)
            ON CONFLICT(file_id,key) DO UPDATE SET model=coalesce(nullif(excluded.model,''),model),
                input=excluded.input,read=excluded.read,write=excluded.write,output=excluded.output,detailed=excluded.detailed
            WHERE excluded.detailed OR NOT detailed OR input+read+write+output<>excluded.input
            """
        var details: OpaquePointer?
        guard sqlite3_prepare_v2(db, detailSQL, -1, &details, nil) == SQLITE_OK, let details else { throw IndexError.sqlite(sqlite3_errcode(db)) }
        defer { sqlite3_finalize(details) }
        for sample in samples {
            try bind([.integer(fileID), .text(sample.id), .real(sample.time), .integer(sample.tokens),
                      .integer(sample.provisional ? 1 : 0)], to: statement)
            let next = sqlite3_step(statement)
            guard next == SQLITE_DONE else { throw IndexError.sqlite(next) }
            sqlite3_reset(statement)
            let p = sample.parts
            try bind([.integer(fileID), .text(sample.id), .text(sample.model ?? ""), .integer(p?.input ?? sample.tokens),
                      .integer(p?.read ?? 0), .integer(p?.write ?? 0), .integer(p?.output ?? 0), .integer(p == nil ? 0 : 1),
                      .integer(fileID), .text(sample.id), .integer(sample.tokens), .integer(sample.provisional ? 1 : 0)], to: details)
            guard sqlite3_step(details) == SQLITE_DONE else { throw IndexError.sqlite(sqlite3_errcode(db)) }
            sqlite3_reset(details)
        }
    }
}

extension TokenFile {
    static func fingerprint(_ url: URL, size: Int64) -> String {
        guard size > 0, let file = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? file.close() }
        let length = min(size, 1024)
        guard (try? file.seek(toOffset: UInt64(size - length))) != nil,
              let data = try? file.read(upToCount: Int(length)), data.count == length else { return "" }
        return Data(SHA256.hash(data: data)).base64EncodedString()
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
    let directory: URL
    private var projects = TokenProjects()
    private nonisolated let indexingStatus = OSAllocatedUnfairLock(initialState: Set<Agent>())
    private var pendingRefreshes: [UUID: Set<Agent>] = [:] {
        didSet {
            let active = pendingRefreshes.values.reduce(into: Set<Agent>()) { $0.formUnion($1) }
            indexingStatus.withLock { $0 = active }
        }
    }
    nonisolated var indexing: Set<Agent> { indexingStatus.withLock { $0 } }

    // data_version is comparable only across reads on the same connection.
    // A separate reader observes our own commits as well as imports by another process.
    private var revisionReader: SQL?
    private var readerFileID: NSNumber?
    private var lastVersion: Int64?
    private var revision = 0

    private func committedRevision(_ url: URL) throws -> Int {
        let fileID = try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? NSNumber
        if revisionReader == nil || fileID != readerFileID {
            revisionReader = try SQL(url)
            readerFileID = fileID
            lastVersion = nil
        }
        try revisionReader?.run("PRAGMA data_version") { row in
            let version = sqlite3_column_int64(row, 0)
            if version != lastVersion { revision += 1; lastVersion = version }
        }
        return revision
    }
    private let home: URL
    private let environment: [String: String]

    public init(directory: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser,
                environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.directory = directory
        self.home = home
        self.environment = environment
    }

    public func refresh(report: @Sendable (DailyTokenSnapshot) async -> Void) async throws -> DailyTokenSnapshot {
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let url = directory.appending(path: "daily-tokens.sqlite")
        let db = try SQL(url, write: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        try db.run("PRAGMA journal_mode=WAL")
        try db.run("PRAGMA synchronous=NORMAL")
        var snapshot = DailyTokenSnapshot()
        snapshot.unreadable = try db.prepareTokenSchema()
        let codex = environment["CODEX_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) } ?? home.appending(path: ".codex")
        try db.updateTitles(codex.appending(path: "session_index.jsonl"))
        var inaccessible = Set<String>()
        let files = TokenFile.discover(home: home, environment: environment, inaccessible: &inaccessible)
        let paths = Set(files.map { $0.url.path })
        var known = Set<String>(), unavailable: [String] = []
        try db.run("SELECT path,size FROM sources") { row in
            let path = SQL.text(row, 0)
            if sqlite3_column_int64(row, 1) >= 0 { known.insert(path) }
            else if sqlite3_column_int64(row, 1) == TokenReread.details && !paths.contains(path) { unavailable.append(path) }
        }
        for path in unavailable {
            try Task.checkCancellation()
            let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
            if inaccessible.contains(where: { normalized == $0 || normalized.hasPrefix($0 + "/") }) {
                snapshot.unreadable += 1
            } else {
                try db.retainTotals(for: path)
            }
        }
        try refreshTotals(&snapshot, url: url, force: true)
        var finished = Set<String>()
        try db.run("SELECT agent FROM indexed_agents") { finished.insert(SQL.text($0, 0)) }
        let firstImport = files.filter { !finished.contains($0.input.agent.rawValue) }
        var pending = Dictionary(grouping: firstImport.filter { !known.contains($0.url.path) }, by: { $0.input.agent }).mapValues(\.count)
        let pass = UUID()
        pendingRefreshes[pass] = Set(pending.keys)
        defer { pendingRefreshes[pass] = nil }
        // Recovery after a previously interrupted pass that had already committed its last file.
        for agent in Set(firstImport.map { $0.input.agent }) where pending[agent] == nil {
            try db.run("INSERT OR IGNORE INTO indexed_agents VALUES(?)", [.text(agent.rawValue)])
        }
        var failed = Set<Agent>()
        snapshot.indexing = indexing
        snapshot.fileCount = files.count
        await report(snapshot)
        var lastReport = Date.now
        var changed = false
        for file in files {
            try Task.checkCancellation()
            do { if try index(file, in: db, rejected: &snapshot.unreadable) { changed = true } }
            catch is CancellationError { throw CancellationError() }
            catch {
                try Task.checkCancellation()
                if error is TokenSourceFailure { try db.retainTotals(for: file.url.path) }
                snapshot.unreadable += 1
                failed.insert(file.input.agent)
            }
            if pending[file.input.agent] != nil && !known.contains(file.url.path) {
                pending[file.input.agent, default: 1] -= 1
                if pending[file.input.agent] == 0 {
                    pendingRefreshes[pass]?.remove(file.input.agent)
                    if !failed.contains(file.input.agent) {
                        try db.run("INSERT OR IGNORE INTO indexed_agents VALUES(?)", [.text(file.input.agent.rawValue)])
                    }
                }
            }
            snapshot.indexed += 1
            if Date.now.timeIntervalSince(lastReport) > 2.5 {
                try refreshTotals(&snapshot, url: url, force: changed)
                changed = false
                snapshot.indexing = indexing
                await report(snapshot)
                lastReport = .now
            }
        }
        try refreshTotals(&snapshot, url: url, force: changed)
        snapshot.indexing = pendingRefreshes.filter { $0.key != pass }.values.reduce(into: []) { $0.formUnion($1) }
        try Task.checkCancellation()
        return snapshot
    }

    private func refreshTotals(_ snapshot: inout DailyTokenSnapshot, url: URL, force: Bool) throws {
        var before = try committedRevision(url)
        guard force || snapshot.revision != before else { return }
        while let reader = revisionReader {
            try Task.checkCancellation()
            let days = try totals(reader)
            let after = try committedRevision(url)
            if before == after {
                snapshot.days = days
                snapshot.revision = after
                return
            }
            before = after
        }
    }

    private func totals(_ db: SQL) throws -> [String: [Agent: Int64]] {
        var days: [String: [Agent: Int64]] = [:]
        try db.run("""
            SELECT date(stamp,'unixepoch','localtime'), agent, SUM(tokens) FROM requests GROUP BY 1,2
            """) { row in
                if let agent = Agent(rawValue: SQL.text(row, 1)) {
                    days[SQL.text(row, 0), default: [:]][agent] = sqlite3_column_int64(row, 2)
                }
            }
        return days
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

    private func index(_ discovered: TokenFile, in db: SQL, rejected: inout Int) throws -> Bool {
        var file = discovered
        while true {
            try Task.checkCancellation()
            let old = try checkpoint(file, in: db)
            if old?.matches(file) == true { return false }
            let database = file.input.logFormat == nil && file.input != .grok
            do {
                guard let current = try TokenFile.inspectSource(file.url, input: file.input, database: database) else {
                    throw CocoaError(.fileReadUnknown)
                }
                file = current
            } catch where TokenSourceFailure.isMissing(error) { throw TokenSourceFailure.missing }
            if let result = try index(file, after: old, in: db, rejected: &rejected) { return result }
            // A concurrent import changed the checkpoint while this file was being parsed.
        }
    }

    private func index(_ file: TokenFile, after old: IndexedFile?, in db: SQL, rejected: inout Int) throws -> Bool? {
        if old?.matches(file) == true { return false }
        let appendOnly = !file.compressed && [.codex, .claude, .kimi].contains(file.input)
        let append = old.map { appendOnly && $0.inode == file.inode && $0.size < file.size && $0.offset <= file.size &&
            !$0.tail.isEmpty && $0.tail == TokenFile.fingerprint(file.url, size: $0.size) } ?? false
        let parser = TokenLogParser(file: file, legacyTotal: append ? old?.legacyTotal : 0)
        if append, let old {
            try db.run("SELECT metadata FROM sources WHERE id=?", [.integer(old.id)]) { r in
                parser.metadata = try JSONDecoder().decode(TokenSession.self, from: Data(SQL.text(r, 0).utf8))
            }
        }
        let samples: [TokenSample]
        let offset: Int64
        do {
            if file.input.logFormat != nil || file.input == .grok {
                offset = try parser.read(file, startingAt: append ? old?.offset ?? 0 : 0)
                samples = parser.samples
            } else {
                samples = try databaseSamples(file, rejected: &parser.rejectedTimestamps)
                offset = 0
            }
        } catch where TokenSourceFailure.isMissing(error) { throw TokenSourceFailure.missing }
        catch IndexError.sqlite(let code) where code == SQLITE_CORRUPT || code == SQLITE_NOTADB {
            throw TokenSourceFailure.corrupt
        }
        if let old, old.size == TokenReread.totals || old.size == TokenReread.details {
            let keys = Set(samples.map(\.id))
            var missing = false
            try db.run("SELECT key FROM samples WHERE file_id=?", [.integer(old.id)]) {
                if !keys.contains(SQL.text($0, 0)) { missing = true }
            }
            if missing {
                guard try validReplacement(file) else { throw TokenSourceFailure.corrupt }
                guard !samples.isEmpty else { throw CocoaError(.fileReadUnknown) }
            }
        }
        try Task.checkCancellation()
        let tail = appendOnly ? TokenFile.fingerprint(file.url, size: file.size) : ""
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
            for sample in samples { parser.metadata.observe(sample.time) }
            let meta = parser.metadata, project = projects.resolve(meta.cwd)
            try db.run("""
                UPDATE sources SET metadata=?,kind=?,title=?,resume_id=?,parent=?,project=?,project_key=?,worktree=?,start=?,end=? WHERE id=?
                """, [.text(String(decoding: try JSONEncoder().encode(meta), as: UTF8.self)), .text(meta.kind.rawValue),
                      meta.title.sql, meta.resumeID.sql, meta.parent.sql, project.name.sql, project.key.sql, project.worktree.sql,
                      meta.start.map(SQLValue.real) ?? .null, meta.end.map(SQLValue.real) ?? .null, .integer(fileID)])
            try db.run("DELETE FROM changed_keys")
            if old != nil && !append {
                try db.run("INSERT INTO changed_keys SELECT key FROM samples WHERE file_id=?", [.integer(fileID)])
                try db.run("DELETE FROM samples WHERE file_id=?", [.integer(fileID)])
                try db.run("DELETE FROM sample_details WHERE file_id=?", [.integer(fileID)])
            }
            try db.add(samples, to: fileID)
            if append {
                for sample in samples { try db.run("INSERT OR IGNORE INTO changed_keys VALUES(?)", [.text(sample.id)]) }
            } else {
                try db.run("INSERT OR IGNORE INTO changed_keys SELECT key FROM samples WHERE file_id=?", [.integer(fileID)])
            }
            try db.reconcile(agent: file.input.agent, append: append)
            try Task.checkCancellation()
            try db.run("COMMIT")
        } catch {
            try? db.run("ROLLBACK")
            throw error
        }
        rejected += parser.rejectedTimestamps
        return !samples.isEmpty || old != nil
    }

    private func validReplacement(_ file: TokenFile) throws -> Bool {
        if file.input.logFormat != nil { return try TokenLogParser.validJSONLines(file) }
        let invalid: String
        switch file.input {
        case .cursor: invalid = "SELECT 1 FROM cursorDiskKV WHERE key GLOB 'bubbleId:*' AND NOT json_valid(value) LIMIT 1"
        case .opencode: invalid = "SELECT 1 FROM message WHERE NOT json_valid(data) LIMIT 1"
        default: return true // Grok decodes the complete document. Copilot reads typed SQLite columns.
        }
        var valid = true
        try SQL(file.url).run(invalid) { _ in valid = false }
        return valid
    }

    private func databaseSamples(_ file: TokenFile, rejected: inout Int) throws -> [TokenSample] {
        let db = try SQL(file.url)
        let sql: String
        switch file.input {
        case .cursor:
            sql = """
                SELECT json_extract(value,'$.bubbleId'),CASE WHEN json_extract(value,'$.createdAt') GLOB '????-??-??*'
                    THEN unixepoch(json_extract(value,'$.createdAt')) ELSE json_extract(value,'$.createdAt') END,
                coalesce(nullif(json_extract(value,'$.tokenCount.totalTokens'),0),
                  coalesce(json_extract(value,'$.tokenCount.inputTokens'),0)+coalesce(json_extract(value,'$.tokenCount.outputTokens'),0))
                ,json_extract(value,'$.tokenCount.inputTokens'), json_extract(value,'$.tokenCount.cacheReadTokens'),
                json_extract(value,'$.tokenCount.cacheWriteTokens'), json_extract(value,'$.tokenCount.outputTokens'),
                coalesce(json_extract(value,'$.modelInfo.modelName'),json_extract(value,'$.model'))
                FROM cursorDiskKV WHERE key GLOB 'bubbleId:*' AND json_valid(value) AND json_extract(value,'$.type')=2
                """
        case .opencode:
            sql = """
                SELECT id,time_created,coalesce(nullif(json_extract(data,'$.tokens.total'),0),
                  coalesce(json_extract(data,'$.tokens.input'),0)+coalesce(json_extract(data,'$.tokens.output'),0)+
                  coalesce(json_extract(data,'$.tokens.reasoning'),0)+coalesce(json_extract(data,'$.tokens.cache.read'),0)+
                  coalesce(json_extract(data,'$.tokens.cache.write'),0))
                ,json_extract(data,'$.tokens.input'),json_extract(data,'$.tokens.cache.read'),json_extract(data,'$.tokens.cache.write'),
                coalesce(json_extract(data,'$.tokens.output'),0)+coalesce(json_extract(data,'$.tokens.reasoning'),0),json_extract(data,'$.modelID')
                FROM message WHERE json_valid(data) AND json_extract(data,'$.role')='assistant'
                """
        case .copilot:
            sql = """
                SELECT session_id || '/' || id,CASE WHEN created_at GLOB '????-??-??*'
                    THEN unixepoch(created_at) ELSE created_at END,coalesce(input_tokens,0)+coalesce(output_tokens,0)
                ,input_tokens,0,0,output_tokens,NULL FROM assistant_usage_events
                """
        default: return []
        }
        var samples: [TokenSample] = []
        try db.run(sql) { row in
            let id = SQL.text(row, 0), tokens = sqlite3_column_int64(row, 2)
            if !id.isEmpty, tokens > 0 {
                let stamp: Double?
                if sqlite3_column_type(row, 1) == SQLITE_TEXT {
                    let text = SQL.text(row, 1)
                    stamp = Double(text).flatMap(unixSeconds) ?? isoDate(text)?.timeIntervalSince1970
                } else { stamp = unixSeconds(sqlite3_column_double(row, 1)) }
                guard let stamp else { rejected += 1; return }
                let input = sqlite3_column_int64(row, 3), read = sqlite3_column_int64(row, 4)
                let write = sqlite3_column_int64(row, 5), output = sqlite3_column_int64(row, 6)
                let parts = file.input == .cursor
                    ? TokenParts.inclusive(input: input, read: read, write: write, output: output, reasoning: nil, total: tokens)
                    : TokenParts(input, read, write, output, total: tokens)
                samples.append(TokenSample(id: id, time: stamp, tokens: tokens,
                                           model: SQL.text(row, 7), parts: parts))
            }
        }
        return samples
    }
}

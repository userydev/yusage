import Foundation
import SQLite3

extension Optional where Wrapped == String {
    var sql: SQLValue { map(SQLValue.text) ?? .null }
}

enum RequestContext {
    static let maximum = 2_000_000
    static func eligible(agent: Agent, size: Int) -> Bool { agent != .grok && size <= maximum }
}

// Negative source sizes invalidate the file checkpoint and persist upgrade progress across restarts.
enum TokenReread {
    static let totals: Int64 = -1       // Only total-token samples are available.
    static let preDedup: Int64 = -2     // v2 could contain an extra status echo.
    static let details: Int64 = -3      // Keep existing details until the file's reread is resolved.
}

struct RequestPosition: Comparable {
    let stamp: Double
    let key: String
    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.stamp == rhs.stamp ? lhs.key.utf8.lexicographicallyPrecedes(rhs.key.utf8) : lhs.stamp < rhs.stamp
    }
}

extension SQL {
    static let tokenSchemaVersion = 8

    @discardableResult
    func prepareTokenSchema() throws -> Int {
        var rejected = 0
        try run("BEGIN IMMEDIATE")
        do {
            var version = 0
            try run("PRAGMA user_version") { version = Int(sqlite3_column_int($0, 0)) }
            guard version <= Self.tokenSchemaVersion else { throw CocoaError(.fileReadUnknown) }
            try run("CREATE TEMP TABLE IF NOT EXISTS changed_keys(key TEXT PRIMARY KEY) WITHOUT ROWID")
            if version < 5 {
                let legacy = try hasColumn("samples", "tokens")
                if legacy {
                    // Keep both original tables until the new calendar is complete. DDL and data
                    // changes share one transaction, including the version bump.
                    try run("ALTER TABLE sources RENAME TO legacy_sources")
                    try run("ALTER TABLE samples RENAME TO legacy_samples")
                    try run("DROP INDEX IF EXISTS sample_key")
                    try run("DROP INDEX IF EXISTS source_parent")
                }
                for table in ["sample_details", "token_sample_details", "token_turn_models", "requests",
                              "thread_titles", "title_checkpoint", "request_spans", "indexed_agents"] {
                    try run("DROP TABLE IF EXISTS \(table)")
                }
                try run("""
                    CREATE TABLE sources(id INTEGER PRIMARY KEY,path TEXT NOT NULL UNIQUE,agent TEXT NOT NULL,
                      size INTEGER,modified REAL,inode INTEGER,offset INTEGER,previous INTEGER,tail TEXT,metadata TEXT,
                      kind TEXT,title TEXT,resume_id TEXT,parent TEXT,project TEXT,project_key TEXT,worktree TEXT,start REAL,end REAL,
                      request_start REAL,request_end REAL,opening_context INTEGER,active_duration REAL NOT NULL DEFAULT 0)
                    """)
                try run("CREATE INDEX source_parent ON sources(agent,parent)")
                try run("""
                    CREATE TABLE samples(file_id INTEGER NOT NULL,key TEXT NOT NULL,stamp REAL NOT NULL,tokens INTEGER NOT NULL,
                      provisional INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(file_id,key)) WITHOUT ROWID
                    """)
                try run("CREATE INDEX sample_key ON samples(key)")
                try run("""
                    CREATE TABLE sample_details(file_id INTEGER,key TEXT,model TEXT,input INTEGER,read INTEGER,write INTEGER,
                      output INTEGER,detailed INTEGER, PRIMARY KEY(file_id,key)) WITHOUT ROWID
                    """)
                try run("""
                    CREATE TABLE requests(agent TEXT,key TEXT,file_id INTEGER,stamp REAL,tokens INTEGER,model TEXT,input INTEGER,
                      read INTEGER,write INTEGER,output INTEGER,detailed INTEGER,context INTEGER,rebuild INTEGER,
                      PRIMARY KEY(agent,key)) WITHOUT ROWID
                    """)
                try run("CREATE INDEX request_file ON requests(file_id,stamp,key)")
                try run("CREATE INDEX request_time ON requests(agent,stamp)")
                try run("CREATE INDEX request_stamp ON requests(stamp)")
                try run("CREATE TABLE thread_titles(id TEXT PRIMARY KEY,title TEXT) WITHOUT ROWID")
                try run("CREATE TABLE title_checkpoint(path TEXT PRIMARY KEY,inode INTEGER,size INTEGER,modified REAL,offset INTEGER,tail TEXT,skipping INTEGER DEFAULT 0)")
                try run("CREATE TABLE indexed_agents(agent TEXT PRIMARY KEY) WITHOUT ROWID")
                try createSpanTable()
                if legacy {
                    // A negative size marks a source awaiting its first successful reread.
                    try run("INSERT INTO sources(id,path,agent,size,kind) SELECT id,path,agent,?, 'main' FROM legacy_sources",
                            [.integer(version < 3 ? TokenReread.preDedup : TokenReread.totals)])
                    let provisional = try hasColumn("legacy_samples", "provisional") ? "provisional" : "0"
                    try run("""
                        INSERT INTO samples SELECT x.file_id,x.key,x.stamp,x.tokens,\(provisional)
                        FROM legacy_samples x JOIN sources s ON s.id=x.file_id
                        """)
                    try run("INSERT INTO sample_details SELECT file_id,key,'',tokens,0,0,0,0 FROM samples")
                    rejected = try repairStoredTimestamps()
                    for agent in Agent.allCases {
                        try run("DELETE FROM changed_keys")
                        try run("INSERT OR IGNORE INTO changed_keys SELECT x.key FROM sources s JOIN samples x ON x.file_id=s.id WHERE agent=?",
                                [.text(agent.rawValue)])
                        try reconcile(agent: agent)
                    }
                    try run("UPDATE sources SET start=request_start,end=request_end")
                    try run("DROP TABLE legacy_samples")
                    try run("DROP TABLE legacy_sources")
                }
            } else if version < 7 {
                if try !hasColumn("sources", "active_duration") {
                    try run("ALTER TABLE sources ADD COLUMN active_duration REAL NOT NULL DEFAULT 0")
                }
                if try !hasColumn("sources", "project_key") {
                    try run("ALTER TABLE sources ADD COLUMN project_key TEXT")
                }
                if try !hasColumn("title_checkpoint", "skipping") {
                    try run("ALTER TABLE title_checkpoint ADD COLUMN skipping INTEGER DEFAULT 0")
                }
                if try !hasColumn("request_spans", "first_key") {
                    try run("ALTER TABLE request_spans ADD COLUMN first_key TEXT")
                }
                // Preserve queryable metadata during an upgrade, then reconcile each source
                // independently on refresh (including files which disappeared between releases).
                try run("UPDATE sources SET size=\(TokenReread.details) WHERE size>=0")
                try run("DELETE FROM indexed_agents")
                rejected = try repairStoredTimestamps()
                var projects = TokenProjects()
                var sources: [(Int64, String?)] = []
                try run("SELECT id,json_extract(metadata,'$.cwd') FROM sources") {
                    sources.append((sqlite3_column_int64($0, 0), sqlite3_column_type($0, 1) == SQLITE_NULL ? nil : SQL.text($0, 1)))
                }
                for (file, cwd) in sources {
                    let project = projects.resolve(cwd)
                    try run("UPDATE sources SET project=?,project_key=?,worktree=? WHERE id=?",
                            [project.name.sql, project.key.sql, project.worktree.sql, .integer(file)])
                    try classifyRequests(file)
                }
            } else if version == 7 {
                rejected = try repairStoredTimestamps()
            }
            if version != Self.tokenSchemaVersion { try run("PRAGMA user_version=\(Self.tokenSchemaVersion)") }

            try Task.checkCancellation()
            try run("COMMIT")
            return rejected
        } catch { try? run("ROLLBACK"); throw error }
    }

    // Earlier versions accepted unscaled numeric clocks during a full import. Repair their
    // saved samples even when the original source is gone. Healthy checkpoints stay valid.
    private func repairStoredTimestamps() throws -> Int {
        let bounds: [SQLValue] = [.real(earliestUsageTimestamp), .real(latestUsageTimestamp)]
        var bad: [Agent: [(file: Int64, key: String, stamp: Double)]] = [:]
        try run("""
            SELECT s.agent,x.file_id,x.key,x.stamp FROM samples x JOIN sources s ON s.id=x.file_id
            WHERE x.stamp<=? OR x.stamp>=?
            """, bounds) { row in
            if let agent = Agent(rawValue: SQL.text(row, 0)) {
                bad[agent, default: []].append((sqlite3_column_int64(row, 1), SQL.text(row, 2), sqlite3_column_double(row, 3)))
            }
        }
        var rejected = 0
        for (agent, rows) in bad {
            try run("DELETE FROM changed_keys")
            for row in rows {
                let key: [SQLValue] = [.integer(row.file), .text(row.key)]
                if let stamp = unixSeconds(row.stamp) {
                    try run("UPDATE samples SET stamp=? WHERE file_id=? AND key=?", [.real(stamp)] + key)
                } else {
                    try run("DELETE FROM samples WHERE file_id=? AND key=?", key)
                    try run("DELETE FROM sample_details WHERE file_id=? AND key=?", key)
                    rejected += 1
                }
                try run("INSERT OR IGNORE INTO changed_keys VALUES(?)", [.text(row.key)])
            }
            try reconcile(agent: agent)
        }

        var sessions: [(Int64, Double?, Double?)] = []
        try run("""
            SELECT id,start,end FROM sources WHERE start<=?1 OR start>=?2 OR end<=?1 OR end>=?2
            """, bounds) { row in
            func normalized(_ i: Int32) -> Double? {
                sqlite3_column_type(row, i) == SQLITE_NULL ? nil : unixSeconds(sqlite3_column_double(row, i))
            }
            sessions.append((sqlite3_column_int64(row, 0), normalized(1), normalized(2)))
        }
        for (id, start, end) in sessions {
            // Include all surviving sample bounds, including an earlier valid request that an
            // out-of-range envelope could previously have hidden.
            try run("""
                UPDATE sources SET start=(SELECT min(value) FROM (SELECT ?1 value UNION ALL SELECT ?2
                    UNION ALL SELECT min(stamp) FROM samples WHERE file_id=?3)),
                    end=(SELECT max(value) FROM (SELECT ?1 value UNION ALL SELECT ?2
                    UNION ALL SELECT max(stamp) FROM samples WHERE file_id=?3)) WHERE id=?3
                """, [start.map(SQLValue.real) ?? .null, end.map(SQLValue.real) ?? .null, .integer(id)])
            try run("UPDATE sources SET metadata=json_set(metadata,'$.start',start,'$.end',end) WHERE id=? AND metadata IS NOT NULL",
                    [.integer(id)])
        }
        return rejected
    }

    func retainTotals(for path: String) throws {
        try Task.checkCancellation()
        var source: (Int64, Agent)?
        try run("""
            SELECT id,agent FROM sources WHERE path=? AND size=\(TokenReread.details)
            """, [.text(path)]) { row in
            if let agent = Agent(rawValue: SQL.text(row, 1)) { source = (sqlite3_column_int64(row, 0), agent) }
        }
        guard let (id, agent) = source else { return }
        try run("BEGIN IMMEDIATE")
        do {
            try run("DELETE FROM changed_keys")
            try run("""
                INSERT INTO changed_keys SELECT key FROM samples WHERE file_id=?1
                  AND EXISTS(SELECT 1 FROM sources WHERE id=?1 AND size=\(TokenReread.details))
                """, [.integer(id)])
            try run("""
                UPDATE sample_details AS d SET model='',input=s.tokens,read=0,write=0,output=0,detailed=0
                FROM samples s WHERE s.file_id=? AND d.file_id=s.file_id AND d.key=s.key AND s.key IN changed_keys
                """, [.integer(id)])
            try reconcile(agent: agent)
            try run("UPDATE sources SET size=\(TokenReread.totals) WHERE id=? AND size=\(TokenReread.details)", [.integer(id)])
            try Task.checkCancellation()
            try run("COMMIT")
        } catch { try? run("ROLLBACK"); throw error }
    }

    private func hasColumn(_ table: String, _ name: String) throws -> Bool {
        var found = false
        try run("SELECT 1 FROM pragma_table_info(?) WHERE name=?", [.text(table), .text(name)]) { _ in found = true }
        return found
    }

    /// Recompute just the keys touched by one import, including promotion of a surviving copy on rewrite.
    func reconcile(agent: Agent, append: Bool = false) throws {
        let arg: [SQLValue] = [.text(agent.rawValue)]
        var affected = Set<Int64>()
        var neighborhoods: [Int64: [Int64: RequestPosition]] = [:]
        var neighbors = Set<String>()
        func collectOwners() throws {
            if append {
                // Capture both the old and new successor when deduplication moves a request.
                try run("""
                    SELECT r.file_id,r.stamp,r.key,n.stamp,n.key FROM requests r LEFT JOIN requests n
                    ON n.agent=r.agent AND n.key=(SELECT key FROM requests WHERE file_id=r.file_id
                        AND (stamp,key)>(r.stamp,r.key) ORDER BY stamp,key LIMIT 1)
                    WHERE r.agent=? AND r.key IN changed_keys
                    """, arg) { row in
                    let file = sqlite3_column_int64(row,0)
                    for col: Int32 in [1,3] where sqlite3_column_type(row,col) != SQLITE_NULL {
                        let point = RequestPosition(stamp: sqlite3_column_double(row,col), key: SQL.text(row,col+1))
                        let quarter = try Self.spanRange(at: point.stamp).lowerBound
                        neighborhoods[file, default: [:]][quarter] = min(neighborhoods[file]?[quarter] ?? point, point)
                        neighbors.insert(point.key)
                    }
                }
                return
            }
            try run("SELECT DISTINCT file_id FROM requests WHERE agent=? AND key IN changed_keys", arg) {
                affected.insert(sqlite3_column_int64($0, 0))
            }
        }
        try collectOwners()
        try run("DELETE FROM requests WHERE agent=? AND key IN changed_keys", arg)
        try run("""
            INSERT INTO requests
            WITH ranked AS (
              SELECT s.agent,x.key,first_value(x.file_id) OVER (PARTITION BY x.key ORDER BY x.provisional,
                    (s.kind='subagent') DESC,x.tokens DESC,s.path) file_id,x.tokens,d.model,d.input,d.read,d.write,d.output,d.detailed,
                min(x.stamp) OVER (PARTITION BY x.key,x.provisional) stamp,
                row_number() OVER (PARTITION BY x.key ORDER BY x.provisional,x.tokens DESC,(s.kind='subagent') DESC,
                    d.detailed DESC,s.path) rank
              FROM changed_keys c CROSS JOIN samples x ON x.key=c.key
              JOIN sources s ON s.id=x.file_id JOIN sample_details d ON d.file_id=x.file_id AND d.key=x.key WHERE s.agent=?
            )
            SELECT agent,key,file_id,stamp,tokens,model,input,read,write,output,detailed,input+read+write,0 FROM ranked WHERE rank=1
            """, arg)
        try collectOwners()
        if append {
            for key in neighbors {
                try run("""
                    UPDATE requests AS r SET rebuild=coalesce((SELECT \(Self.rebuildCondition)
                        FROM (SELECT CASE WHEN detailed THEN context END prior FROM requests WHERE file_id=r.file_id
                              AND (stamp,key)<(r.stamp,r.key) ORDER BY stamp DESC,key DESC LIMIT 1)),0)
                    WHERE r.agent=? AND r.key=?
                    """, arg + [.text(key)])
            }
            for (file, quarters) in neighborhoods {
                for point in quarters.values { try repairSpans(file, from: point) }
                try updateBounds(file)
            }
        } else {
            for file in affected { try classifyRequests(file) }
        }
    }

    private static let rebuildCondition = """
        r.agent<>'grok' AND r.detailed AND r.context BETWEEN 1 AND \(RequestContext.maximum)
        AND prior BETWEEN 30001 AND \(RequestContext.maximum) AND r.read*2<prior
        AND (r.input+r.write)*2>=r.context AND r.context*5>=prior*3
        """

    private func classifyRequests(_ file: Int64) throws {
        // A drop is observed on the first request after compaction. Compare adjacent
        // requests in the whole session before applying any date or model filter.
        try run("""
            WITH ordered AS MATERIALIZED (
                SELECT agent,key,lag(CASE WHEN detailed THEN context END) OVER (ORDER BY stamp,key) AS prior
                FROM requests WHERE file_id=?1
            )
            UPDATE requests AS r SET rebuild=coalesce((\(Self.rebuildCondition)),0)
            FROM ordered AS o WHERE r.agent=o.agent AND r.key=o.key
            """, [.integer(file)])
        try rebuildSpans(file)
    }
}

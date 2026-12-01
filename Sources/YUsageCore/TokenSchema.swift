import Foundation
import SQLite3

extension Optional where Wrapped == String {
    var sql: SQLValue { map(SQLValue.text) ?? .null }
}

enum RequestContext {
    static let maximum = 2_000_000
    static func eligible(agent: Agent, size: Int) -> Bool { agent != .grok && size <= maximum }
}

extension SQL {
    static let tokenSchemaVersion = 6

    func prepareTokenSchema() throws {
        try run("BEGIN IMMEDIATE")
        do {
            var version = 0
            try run("PRAGMA user_version") { version = Int(sqlite3_column_int($0, 0)) }
            if version != 5 && version != Self.tokenSchemaVersion {
                for table in ["sample_details", "token_sample_details", "token_turn_models", "requests", "samples",
                              "sources", "thread_titles", "title_checkpoint", "request_spans", "indexed_agents"] {
                    try run("DROP TABLE IF EXISTS \(table)")
                }
                try run("""
                    CREATE TABLE sources(id INTEGER PRIMARY KEY,path TEXT NOT NULL UNIQUE,agent TEXT NOT NULL,
                      size INTEGER,modified REAL,inode INTEGER,offset INTEGER,previous INTEGER,tail TEXT,metadata TEXT,
                      kind TEXT,title TEXT,resume_id TEXT,parent TEXT,project TEXT,worktree TEXT,start REAL,end REAL,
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
                try run("CREATE TABLE title_checkpoint(path TEXT PRIMARY KEY,inode INTEGER,size INTEGER,modified REAL,offset INTEGER,tail TEXT)")
                try run("CREATE TABLE indexed_agents(agent TEXT PRIMARY KEY) WITHOUT ROWID")
                try createSpanTable()
            } else if try needsSessionBackfill() {
                try run("ALTER TABLE sources ADD COLUMN active_duration REAL NOT NULL DEFAULT 0")
                var projects = TokenProjects()
                var sources: [(Int64, String?)] = []
                try run("SELECT id,json_extract(metadata,'$.cwd') FROM sources") {
                    sources.append((sqlite3_column_int64($0, 0), sqlite3_column_type($0, 1) == SQLITE_NULL ? nil : SQL.text($0, 1)))
                }
                for (file, cwd) in sources {
                    let project = projects.resolve(cwd)
                    if let name = project.name {
                        try run("UPDATE sources SET project=?,worktree=? WHERE id=?", [.text(name), project.worktree.sql, .integer(file)])
                    }
                    try updateActiveDuration(file)
                }
            }
            if version == 5 {
                // Reclassify stored requests and spans even when the original logs have gone away.
                var files: [Int64] = []
                try run("SELECT DISTINCT file_id FROM requests") { files.append(sqlite3_column_int64($0, 0)) }
                for file in files { try classifyRequests(file) }
            }
            if version != Self.tokenSchemaVersion { try run("PRAGMA user_version=\(Self.tokenSchemaVersion)") }
            try run("CREATE TEMP TABLE IF NOT EXISTS changed_keys(key TEXT PRIMARY KEY) WITHOUT ROWID")
            try run("COMMIT")
        } catch { try? run("ROLLBACK"); throw error }
    }

    func needsSessionBackfill() throws -> Bool {
        var missing = true
        try run("SELECT 1 FROM pragma_table_info('sources') WHERE name='active_duration'") { _ in missing = false }
        return missing
    }

    /// Recompute just the keys touched by one import, including promotion of a surviving copy on rewrite.
    func reconcile(agent: Agent) throws {
        let arg: [SQLValue] = [.text(agent.rawValue)]
        var affected = Set<Int64>()
        func collectOwners() throws {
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
        for file in affected { try classifyRequests(file) }
    }

    private func classifyRequests(_ file: Int64) throws {
        // A drop is observed on the first request after compaction. Compare adjacent
        // requests in the whole session before applying any date or model filter.
        try run("""
            WITH ordered AS MATERIALIZED (
                SELECT agent,key,context,lag(context) OVER (ORDER BY stamp,key) AS prior,
                       input+write AS fresh
                FROM requests WHERE file_id=?1
            )
            UPDATE requests AS r SET rebuild=(
                o.agent<>'grok' AND o.context BETWEEN 30001 AND \(RequestContext.maximum)
                AND o.fresh>o.context/2 AND o.prior IS NOT NULL
                AND (o.prior>\(RequestContext.maximum) OR o.context*5>=o.prior*3))
            FROM ordered AS o WHERE r.agent=o.agent AND r.key=o.key
            """, [.integer(file)])
        try rebuildSpans(file)
    }
}

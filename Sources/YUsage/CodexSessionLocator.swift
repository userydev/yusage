import AppKit
import SQLite3
import YUsageCore

/// Read the last local thread opened in Codex Desktop. A write to a different
/// thread (for example by a background task) must not override that selection.
enum CodexSessionLocator {
    struct Session: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let project: String
        let logURL: URL
        let updatedAt: Date
    }

    struct Snapshot: Equatable, Sendable {
        let sessions: [Session]
        /// Nil when the first item is only a recency fallback.
        let focusedID: String?
    }

    static func snapshot(including selectedID: String? = nil) async -> Snapshot {
        await Task.detached(priority: .utility) {
            let path = ProcessInfo.processInfo.environment["CODEX_HOME"] ?? ""
            let home = path.isEmpty ? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex")
                                    : URL(fileURLWithPath: path, isDirectory: true)
            let running = Agent.codex.desktopBundleIdentifier.map {
                !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty
            } ?? false
            return read(home: home, desktopRunning: running, including: selectedID)
        }.value
    }

    static func read(home: URL, desktopRunning: Bool, including selectedID: String? = nil) -> Snapshot {
        let focus = desktopRunning ? desktopThread(home: home) : nil
        let files = (try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []
        let versions = files.compactMap { file -> Int? in
            guard file.hasPrefix("state_"), file.hasSuffix(".sqlite") else { return nil }
            return Int(file.dropFirst("state_".count).dropLast(".sqlite".count))
        }
        guard let version = versions.max() else { return Snapshot(sessions: [], focusedID: nil) }
        let db = home.appending(path: "state_\(version).sqlite")
        let columns = Set(rows(db, "PRAGMA table_info(threads)") { text($0, 1) })
        // The legacy 'title' and 'preview' fields may be the raw first prompt.
        let name = columns.contains("name") ? "substr(name,1,100)" : "NULL"
        let stamp = columns.contains("updated_at_ms") ? "coalesce(updated_at_ms / 1000.0, updated_at)" : "updated_at"
        let main = columns.contains("thread_source") ? "AND coalesce(thread_source,'') NOT IN ('subagent','exec','automation')" : ""
        let query = """
            SELECT id, \(name), cwd, rollout_path, \(stamp) AS stamp
            FROM threads
            WHERE archived = 0 AND source IN ('vscode','cli','appServer','desktop') \(main)
            ORDER BY id IN (?, ?) DESC, stamp DESC, id DESC LIMIT 64
            """
        let root = home.appending(path: "sessions").resolvingSymlinksInPath()
        let limit = 12
        var sessions: [Session] = rows(db, query, bindings: [focus ?? "", selectedID ?? ""], limit: limit + 1) { row in
            let id = text(row, 0)
            guard UUID(uuidString: id) != nil, let logURL = log(text(row, 3), id: id, root: root) else { return nil }
            let title = text(row, 1).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let folder = text(row, 2).split(separator: "/").last.map(String.init)
            return Session(id: id, title: title.isEmpty ? "Codex · " + id.suffix(8) : title, project: folder ?? "—",
                           logURL: logURL, updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(row, 4)))
        }
        // Keep a manual selection available without promoting it to automatic fallback.
        sessions.sort {
            if ($0.id == focus) != ($1.id == focus) { return $0.id == focus }
            return $0.updatedAt > $1.updatedAt
        }
        if sessions.count > limit { sessions.remove(at: sessions.last?.id == selectedID ? limit - 1 : limit) }
        return Snapshot(sessions: sessions, focusedID: sessions.first?.id == focus ? focus : nil)
    }

    private static func desktopThread(home: URL) -> String? {
        struct Route: Decodable { let route: String }
        // Do not guess which account is active when several scopes have routes.
        let sql = "SELECT value FROM settings WHERE key = 'desktop-last-route-v1' LIMIT 2"
        let values = rows(home.appending(path: ".codex-global-state.sqlite"), sql) { text($0, 0) }
        guard values.count == 1,
              let path = try? JSONDecoder().decode(Route.self, from: Data(values[0].utf8)).route,
              path.hasPrefix("/local/"),
              let uuid = UUID(uuidString: String(path.dropFirst("/local/".count))) else { return nil }
        return uuid.uuidString.lowercased()
    }

    private static func log(_ path: String, id: String, root: URL) -> URL? {
        guard path.hasPrefix("/") else { return nil }
        // Codex can compress an inactive thread without updating rollout_path.
        let candidates = path.hasSuffix(".jsonl") ? [path, path + ".zst"] : [path]
        for candidate in candidates {
            let url = URL(fileURLWithPath: candidate, isDirectory: false).resolvingSymlinksInPath()
            let name = url.lastPathComponent
            guard url.path.hasPrefix(root.path + "/"), name.hasPrefix("rollout-"),
                  name.hasSuffix(".jsonl") || name.hasSuffix(".jsonl.zst"),
                  let info = try? FileManager.default.attributesOfItem(atPath: url.path),
                  info[.type] as? FileAttributeType == .typeRegular,
                  FileManager.default.isReadableFile(atPath: url.path),
                  name.contains(id) || (name.hasSuffix(".jsonl") && matchesHeader(url, id: id)) else { continue }
            return url
        }
        return nil
    }

    // A revert can give the rollout a new filename while preserving the thread ID.
    // Only the first session_meta record may establish that identity.
    private static func matchesHeader(_ url: URL, id: String) -> Bool {
        struct Header: Decodable {
            struct Payload: Decodable { let id: String }
            let type: String
            let payload: Payload
        }
        guard let file = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? file.close() }
        var line = Data()
        let limit = 256 * 1024
        while line.count <= limit {
            guard let chunk = try? file.read(upToCount: min(32 * 1024, limit + 1 - line.count)),
                  !chunk.isEmpty else { break }
            if let end = chunk.firstIndex(of: 10) {
                line.append(chunk[..<end])
                break
            }
            line.append(chunk)
        }
        guard line.count <= limit, let header = try? JSONDecoder().decode(Header.self, from: line) else { return false }
        return header.type == "session_meta" && header.payload.id == id
    }

    private static func text(_ row: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(row, column).map { String(cString: $0) } ?? ""
    }

    private static func rows<T>(_ url: URL, _ query: String, bindings: [String] = [], limit: Int = .max,
                                read: (OpaquePointer) -> T?) -> [T] {
        var db: OpaquePointer?, statement: OpaquePointer?
        defer { sqlite3_finalize(statement); sqlite3_close(db) }
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return [] }
        sqlite3_busy_timeout(db, 80)
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        for (index, value) in bindings.enumerated() {
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            guard sqlite3_bind_text(statement, Int32(index + 1), value, -1, transient) == SQLITE_OK else { return [] }
        }
        var result: [T] = []
        while result.count < limit {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: if let value = read(statement) { result.append(value) }
            case SQLITE_DONE: return result
            default: return []
            }
        }
        return result
    }
}

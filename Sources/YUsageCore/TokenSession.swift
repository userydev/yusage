import Foundation
import SQLite3

struct TokenSession: Codable {
    var kind: UsageSessionKind = .main
    var cwd, parent, resumeID, title, model: String?
    var titlePriority = 0
    var start, end: Double?

    init(file: TokenFile) {
        if file.input == .claude {
            resumeID = file.url.deletingPathExtension().lastPathComponent
            if let idx = file.url.pathComponents.lastIndex(of: "subagents"), idx > 0 {
                kind = .subagent
                parent = file.url.pathComponents[idx - 1]
            }
        } else if file.input == .grok {
            let directory = file.url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
            if let path = directory.removingPercentEncoding, path.hasPrefix("/") { cwd = path }
        }
    }

    mutating func observe(_ time: Double?) {
        guard let time else { return }
        start = min(start ?? time, time)
        end = max(end ?? time, time)
    }

    mutating func setTitle(_ value: String, priority: Int) {
        guard !value.isEmpty, priority >= titlePriority else { return }
        title = value
        titlePriority = priority
    }
}

struct TokenProject {
    let name: String?
    let worktree: String?
}

struct TokenProjects {
    private var cache: [String: TokenProject] = [:]

    mutating func resolve(_ path: String?) -> TokenProject {
        guard let path, path.hasPrefix("/") else { return TokenProject(name: nil, worktree: nil) }
        if let cached = cache[path] { return cached }
        let directory = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        var root = directory
        var result = TokenProject(name: nil, worktree: nil)
        while root.path != "/" {
            let marker = root.appending(path: ".git")
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: marker.path, isDirectory: &isDirectory) {
                var common = marker
                if !isDirectory.boolValue {
                    guard let link = line(marker), link.hasPrefix("gitdir:") else { break }
                    let target = String(link.dropFirst(7)).trimmingCharacters(in: .whitespaces)
                    let git = URL(fileURLWithPath: target, relativeTo: root).standardizedFileURL
                    if let relative = line(git.appending(path: "commondir")) {
                        common = URL(fileURLWithPath: relative, relativeTo: URL(fileURLWithPath: git.path, isDirectory: true)).standardizedFileURL
                    } else if git.deletingLastPathComponent().lastPathComponent == "worktrees" {
                        common = git.deletingLastPathComponent().deletingLastPathComponent()
                    } else { common = git }
                }
                let main = common.deletingLastPathComponent()
                result = TokenProject(name: origin(common.appending(path: "config")) ?? main.lastPathComponent, worktree: root.path)
                break
            }
            // A removed Claude worktree still carries its main checkout in its path.
            if root.deletingLastPathComponent().lastPathComponent == "worktrees",
               root.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent == ".claude" {
                let main = root.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                result = TokenProject(name: origin(main.appending(path: ".git/config")) ?? main.lastPathComponent, worktree: root.path)
                break
            }
            root.deleteLastPathComponent()
        }
        cache[path] = result
        return result
    }

    private func line(_ url: URL) -> String? {
        boundedData(url, maximum: 128_000).flatMap { String(data: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func origin(_ config: URL) -> String? {
        var inOrigin = false
        for raw in (line(config) ?? "").split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") { inOrigin = line.lowercased() == "[remote \"origin\"]"; continue }
            let pair = line.split(separator: "=", maxSplits: 1)
            if inOrigin, pair.count == 2, pair[0].trimmingCharacters(in: .whitespaces).lowercased() == "url",
               let last = pair[1].trimmingCharacters(in: CharacterSet(charactersIn: " \"/")).split(whereSeparator: { $0 == "/" || $0 == ":" }).last {
                return last.hasSuffix(".git") ? String(last.dropLast(4)) : String(last)
            }
        }
        return nil
    }
}

extension SQL {
    /// Commit only complete lines so a writer can finish the last record between refreshes.
    func updateTitles(_ url: URL) throws {
        guard let file = TokenFile.inspect(url, input: .codex, database: false),
              let stream = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? stream.close() }
        try run("BEGIN IMMEDIATE")
        do {
            var offset: Int64 = 0
            var unchanged = false
            try run("SELECT inode,size,modified,offset,tail FROM title_checkpoint WHERE path=?", [.text(url.path)]) { r in
                if sqlite3_column_int64(r, 0) == file.inode, sqlite3_column_int64(r, 1) <= file.size {
                    unchanged = sqlite3_column_int64(r, 1) == file.size && sqlite3_column_double(r, 2) == file.modified
                    let oldSize = sqlite3_column_int64(r, 1)
                    if unchanged || (oldSize < file.size && oldSize > 0 && SQL.text(r, 4) == TokenFile.fingerprint(url, size: oldSize)) {
                        offset = sqlite3_column_int64(r, 3)
                    }
                }
            }
            if !unchanged {
                if offset == 0 { try run("DELETE FROM thread_titles") }
                try stream.seek(toOffset: UInt64(offset))
                var pending = Data()
                struct Title: Decodable { let id, thread_name: String }
                let decoder = JSONDecoder()
                var remaining = file.size - offset
                while remaining > 0, let chunk = try stream.read(upToCount: Int(min(256 * 1024, remaining))), !chunk.isEmpty {
                    remaining -= Int64(chunk.count)
                    pending.append(chunk)
                    var start = pending.startIndex
                    for end in pending.indices where pending[end] == 10 {
                        if let row = try? decoder.decode(Title.self, from: pending[start..<end]) {
                            try run("INSERT OR REPLACE INTO thread_titles VALUES(?,?)", [.text(row.id), .text(row.thread_name)])
                        }
                        offset += Int64(end - start + 1)
                        start = end + 1
                    }
                    pending.removeSubrange(pending.startIndex..<start)
                }
                if let row = try? decoder.decode(Title.self, from: pending) {
                    try run("INSERT OR REPLACE INTO thread_titles VALUES(?,?)", [.text(row.id), .text(row.thread_name)])
                }
                try run("INSERT OR REPLACE INTO title_checkpoint VALUES(?,?,?,?,?,?)",
                        [.text(url.path), .integer(file.inode), .integer(file.size), .real(file.modified), .integer(offset), .text(TokenFile.fingerprint(url, size: file.size))])
            }
            try run("COMMIT")
        } catch { try? run("ROLLBACK"); throw error }
    }
}

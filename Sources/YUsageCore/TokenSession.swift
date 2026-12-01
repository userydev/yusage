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
        var directory = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        var missingTree: String?
        if !FileManager.default.fileExists(atPath: directory.path) {
            if let marker = directory.path.range(of: "/.claude/worktrees/", options: .backwards),
               let name = directory.path[marker.upperBound...].split(separator: "/").first {
                missingTree = String(directory.path[..<marker.upperBound]) + name
                directory = URL(fileURLWithPath: String(directory.path[..<marker.lowerBound]), isDirectory: true)
            }
            while directory.path != "/" && !FileManager.default.fileExists(atPath: directory.path) {
                directory.deleteLastPathComponent()
            }
        }

        var result = TokenProject(name: nil, worktree: nil)
        while directory.path != "/" {
            if let common = gitDirectory(at: directory) {
                result = TokenProject(name: repositoryName(common), worktree: missingTree ?? directory.path)
                break
            }
            directory.deleteLastPathComponent()
        }
        cache[path] = result
        return result
    }

    private func gitDirectory(at root: URL) -> URL? {
        var checkout = root
        var prunedCommon: URL?
        var visited = Set<String>()
        while visited.insert(checkout.path).inserted {
            let marker = checkout.appending(path: ".git")
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: marker.path, isDirectory: &isDirectory) else { return prunedCommon }
            if isDirectory.boolValue { return marker }
            guard let link = line(marker), link.hasPrefix("gitdir:") else { return nil }
            let target = String(link.dropFirst(7)).trimmingCharacters(in: .whitespaces)
            let git = URL(fileURLWithPath: target, isDirectory: true, relativeTo: checkout).standardizedFileURL
            if let relative = line(git.appending(path: "commondir")) {
                return URL(fileURLWithPath: relative, isDirectory: true, relativeTo: git).standardizedFileURL
            }
            let parent = git.deletingLastPathComponent()
            let common = parent.deletingLastPathComponent()
            guard parent.lastPathComponent == "worktrees", common.lastPathComponent == ".git" else { return git }
            // A pruned administrative directory still names the owning checkout, which may itself be linked.
            prunedCommon = common
            checkout = common.deletingLastPathComponent()
        }
        return nil
    }

    private func repositoryName(_ common: URL) -> String {
        var git = common
        var visited = Set<String>()
        while visited.insert(git.standardizedFileURL.path).inserted,
              let remote = origin(git.appending(path: "config")) {
            let repository = git.deletingLastPathComponent()
            let local: URL?
            if remote.hasPrefix("file://") {
                local = URL(string: remote)
            } else if !remote.contains(":") {
                local = URL(fileURLWithPath: remote, isDirectory: true, relativeTo: repository)
            } else {
                local = nil
            }
            if let local, let next = gitDirectory(at: local.standardizedFileURL) {
                git = next
                continue
            }
            if let last = remote.split(whereSeparator: { $0 == "/" || $0 == ":" }).last {
                return last.hasSuffix(".git") ? String(last.dropLast(4)) : String(last)
            }
            break
        }
        return git.deletingLastPathComponent().lastPathComponent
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
            if inOrigin, pair.count == 2, pair[0].trimmingCharacters(in: .whitespaces).lowercased() == "url" {
                return pair[1].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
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

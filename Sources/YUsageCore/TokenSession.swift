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
    var key: String? = nil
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
                let repository = repositoryIdentity(common)
                result = TokenProject(key: repository.key, name: repository.name, worktree: missingTree ?? directory.path)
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

    private func repositoryIdentity(_ common: URL) -> (key: String, name: String) {
        var git = common
        var visited = Set<String>()
        while visited.insert(git.standardizedFileURL.path).inserted,
              let remote = remoteURL(git.appending(path: "config")) {
            let repository = git.lastPathComponent == ".git" ? git.deletingLastPathComponent() : git
            let local: URL?
            if remote.hasPrefix("file://") {
                local = URL(string: remote)
            } else if !remote.contains(":") {
                local = URL(fileURLWithPath: remote, isDirectory: true, relativeTo: repository)
            } else {
                local = nil
            }
            if let local {
                let root = local.standardizedFileURL
                if let next = gitDirectory(at: root) { git = next; continue }
                if FileManager.default.fileExists(atPath: root.appending(path: "HEAD").path) {
                    git = root
                    continue
                }
                git = root.pathExtension == "git" ? root : root.appending(path: ".git")
                break
            }
            // Remove credentials, transport and default ports. Repository paths can be case-sensitive.
            let address: String
            if remote.contains("://") { address = remote }
            else if let colon = remote.firstIndex(of: ":") {
                address = "ssh://" + remote[..<colon] + "/" + remote[remote.index(after: colon)...]
            } else { break }
            guard let parts = URLComponents(string: address), let host = parts.host?.lowercased() else { break }
            var path = parts.path.split(separator: "/").joined(separator: "/")
            if path.hasSuffix(".git") { path.removeLast(4) }
            guard let name = path.split(separator: "/").last else { break }
            let defaults = ["ssh": 22, "http": 80, "https": 443, "git": 9418]
            let port = parts.port.flatMap { $0 == defaults[parts.scheme ?? ""] ? nil : ":\($0)" } ?? ""
            let canonical = host == "github.com" ? path.lowercased() : path
            return (host + port + "/" + canonical, String(name))
        }
        let local = git.standardizedFileURL.resolvingSymlinksInPath()
        let name = local.lastPathComponent == ".git" ? local.deletingLastPathComponent().lastPathComponent : local.deletingPathExtension().lastPathComponent
        return (local.path, name)
    }

    private func line(_ url: URL) -> String? {
        boundedData(url, maximum: 128_000).flatMap { String(data: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func remoteURL(_ config: URL) -> String? {
        var section = "", fallback: String?
        for raw in (line(config) ?? "").split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") { section = line.lowercased(); continue }
            let pair = line.split(separator: "=", maxSplits: 1)
            if section.hasPrefix("[remote \""), pair.count == 2, pair[0].trimmingCharacters(in: .whitespaces).lowercased() == "url" {
                let value = pair[1].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                guard !value.isEmpty else { continue }
                if section == "[remote \"origin\"]" { return value }
                fallback = fallback ?? value
            }
        }
        return fallback
    }
}

private struct TitleCheckpoint: Equatable {
    let inode, size, offset: Int64
    let modified: Double
    let tail: String
    let skipping: Bool
}

extension SQL {
    private func titleCheckpoint(_ path: String) throws -> TitleCheckpoint? {
        var result: TitleCheckpoint?
        try run("SELECT inode,size,offset,modified,tail,skipping FROM title_checkpoint WHERE path=?", [.text(path)]) { r in
            result = TitleCheckpoint(inode: sqlite3_column_int64(r, 0), size: sqlite3_column_int64(r, 1),
                                     offset: sqlite3_column_int64(r, 2), modified: sqlite3_column_double(r, 3),
                                     tail: SQL.text(r, 4), skipping: sqlite3_column_int(r, 5) != 0)
        }
        return result
    }

    func updateTitles(_ url: URL) throws {
        let old = try titleCheckpoint(url.path)
        guard let file = TokenFile.inspect(url, input: .codex, database: false),
              !(old?.inode == file.inode && old?.size == file.size && old?.modified == file.modified),
              let stream = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? stream.close() }
        let append = old.map { $0.inode == file.inode && $0.size < file.size && !$0.tail.isEmpty &&
            $0.tail == TokenFile.fingerprint(url, size: $0.size) } ?? false
        var offset = append ? old!.offset : 0
        var skipping = append && old!.skipping
        try stream.seek(toOffset: UInt64(offset))
        var pending = Data(), titles: [String: String] = [:]
        struct Title: Decodable { let id, thread_name: String }
        let decoder = JSONDecoder()
        func decodeLine() {
            if !skipping, let row = try? decoder.decode(Title.self, from: pending) { titles[row.id] = row.thread_name }
        }
        var position = offset
        while position < file.size {
            try Task.checkCancellation()
            guard let chunk = try stream.read(upToCount: Int(min(256 * 1024, file.size - position))), !chunk.isEmpty else { return }
            var start = chunk.startIndex
            while start < chunk.endIndex {
                let newline = chunk[start...].firstIndex(of: 10)
                let end = newline ?? chunk.endIndex
                if !skipping {
                    if pending.count + end - start <= 256 * 1024 { pending.append(chunk[start..<end]) }
                    else { pending.removeAll(); skipping = true }
                }
                let next = newline.map { $0 + 1 } ?? end
                position += Int64(next - start)
                if newline != nil {
                    decodeLine()
                    pending.removeAll(keepingCapacity: true)
                    skipping = false
                    offset = position
                } else if skipping { offset = position }
                start = next
            }
        }
        decodeLine()
        let tail = TokenFile.fingerprint(url, size: file.size)
        try run("BEGIN IMMEDIATE")
        do {
            // A competing reader may already have published a newer checkpoint.
            if try titleCheckpoint(url.path) == old {
                if !append { try run("DELETE FROM thread_titles") }
                for (id, title) in titles {
                    try run("INSERT OR REPLACE INTO thread_titles VALUES(?,?)", [.text(id), .text(title)])
                }
                try run("INSERT OR REPLACE INTO title_checkpoint(path,inode,size,modified,offset,tail,skipping) VALUES(?,?,?,?,?,?,?)",
                        [.text(url.path), .integer(file.inode), .integer(file.size), .real(file.modified), .integer(offset),
                         .text(tail), .integer(skipping ? 1 : 0)])
            }
            try run("COMMIT")
        } catch { try? run("ROLLBACK"); throw error }
    }
}

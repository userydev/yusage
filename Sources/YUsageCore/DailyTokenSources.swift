import Foundation
import UsageLogReader

struct TokenSample {
    let id: String
    let time: Double
    let tokens: Int64
    var provisional = false
    var model: String?
    var parts: TokenParts?
}

struct TokenParts {
    let input, read, write, output: Int64

    init?(_ input: Int64?, _ read: Int64?, _ write: Int64?, _ output: Int64?, total: Int64) {
        let values = [input, read, write, output].map { $0 ?? 0 }
        var remaining = total
        for value in values {
            guard value >= 0, value <= remaining else { return nil }
            remaining -= value
        }
        guard remaining == 0 else { return nil }
        (self.input, self.read, self.write, self.output) = (values[0], values[1], values[2], values[3])
    }

    // Some versions count reasoning inside output, others report it separately.
    static func inclusive(input: Int64?, read: Int64?, write: Int64?, output: Int64?, reasoning: Int64?, total: Int64) -> Self? {
        guard let input, input >= 0, input <= total, let output, output >= 0, output <= total - input else { return nil }
        let read = read ?? 0, write = write ?? 0
        guard read >= 0, read <= input, write >= 0, write <= input - read,
              total - input == output || total - input - output == reasoning else { return nil }
        return Self(input - read - write, read, write, total - input, total: total)
    }
}

enum TokenInput: Equatable {
    case codex, claude, antigravity, grok, cursor, opencode, copilot, kimi

    var agent: Agent {
        switch self {
        case .codex: .codex
        case .claude: .claude
        case .antigravity: .antigravity
        case .grok: .grok
        case .cursor: .cursor
        case .opencode: .opencode
        case .copilot: .copilot
        case .kimi: .kimi
        }
    }

    var logFormat: YULogFormat? {
        switch self {
        case .codex: YUCodexLog
        case .claude: YUClaudeLog
        case .antigravity: YUAntigravityLog
        case .kimi: YUKimiLog
        default: nil
        }
    }
}

struct TokenFile {
    let url: URL
    let input: TokenInput
    let size: Int64
    let modified: Double
    let inode: Int64
    let compressed: Bool

    static func inspect(_ url: URL, input: TokenInput, database: Bool) -> Self? {
        let fm = FileManager.default
        guard let info = try? fm.attributesOfItem(atPath: url.path), info[.type] as? FileAttributeType == .typeRegular,
              let bytes = info[.size] as? NSNumber, let stamp = info[.modificationDate] as? Date else { return nil }
        let wal = database ? try? fm.attributesOfItem(atPath: url.path + "-wal") : nil
        return Self(url: url, input: input, size: bytes.int64Value + ((wal?[.size] as? NSNumber)?.int64Value ?? 0),
                    modified: max(stamp, wal?[.modificationDate] as? Date ?? .distantPast).timeIntervalSince1970,
                    inode: (info[.systemFileNumber] as? NSNumber)?.int64Value ?? 0, compressed: url.pathExtension == "zst")
    }

    static func discover(home: URL, environment: [String: String]) -> [Self] {
        let fm = FileManager.default
        var result: [Self] = []
        var paths: Set<String> = []
        func root(_ name: String, _ fallback: String) -> URL {
            guard let value = environment[name], !value.isEmpty else { return home.appending(path: fallback) }
            return URL(fileURLWithPath: value, isDirectory: true)
        }
        func add(_ url: URL, _ input: TokenInput, database: Bool = false) {
            guard paths.insert(url.path).inserted, let file = inspect(url, input: input, database: database) else { return }
            result.append(file)
        }
        func walk(_ dir: URL, _ input: TokenInput, matches: (String) -> Bool) {
            guard let entries = fm.enumerator(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return }
            for case let url as URL in entries where matches(url.lastPathComponent) { add(url, input) }
        }
        let codex = root("CODEX_HOME", ".codex")
        for name in ["sessions", "archived_sessions"] {
            walk(codex.appending(path: name), .codex) {
                $0.hasPrefix("rollout-") && ($0.hasSuffix(".jsonl") || $0.hasSuffix(".jsonl.zst"))
            }
        }
        walk(root("CLAUDE_CONFIG_DIR", ".claude").appending(path: "projects"), .claude) { $0.hasSuffix(".jsonl") }
        for folder in [".gemini/antigravity/brain", ".gemini/antigravity-cli/brain"] {
            let dir = home.appending(path: folder)
            for session in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] {
                add(session.appending(path: ".system_generated/logs/transcript.jsonl"), .antigravity)
            }
        }
        walk(home.appending(path: ".grok/sessions"), .grok) { $0 == "usage.json" }
        walk(root("KIMI_SHARE_DIR", ".kimi").appending(path: "sessions"), .kimi) { $0 == "wire.jsonl" }
        add(home.appending(path: "Library/Application Support/Cursor/User/globalStorage/state.vscdb"), .cursor, database: true)
        add(root("XDG_DATA_HOME", ".local/share").appending(path: "opencode/opencode.db"), .opencode, database: true)
        add(home.appending(path: ".copilot/session-store.db"), .copilot, database: true)
        return result.sorted { $0.modified > $1.modified }
    }
}

private struct CodexLine: Decodable {
    struct Usage: Decodable {
        let total_tokens: Int64
        let input_tokens, cached_input_tokens, cache_write_input_tokens, output_tokens, reasoning_output_tokens: Int64?
        func parts(_ total: Int64) -> TokenParts? {
            TokenParts.inclusive(input: input_tokens, read: cached_input_tokens, write: cache_write_input_tokens,
                                 output: output_tokens, reasoning: reasoning_output_tokens, total: total)
        }
    }
    struct Payload: Decodable {
        struct Info: Decodable { let total_token_usage: Usage?; let last_token_usage: Usage? }
        let type, response_id, model, cwd, id, timestamp: String?
        let usage: Usage?
        let info: Info?
    }
    let type: String
    let timestamp: String
    let payload: Payload
}

private struct ClaudeLine: Decodable {
    struct Message: Decodable {
        struct Usage: Decodable {
            let input_tokens, output_tokens, cache_read_input_tokens, cache_creation_input_tokens, total_tokens: Int64?
        }
        let id: String?
        let model: String?
        let usage: Usage?
    }
    let type: String
    let timestamp, cwd, sessionId, customTitle, aiTitle, autoTitle, summary: String?
    let message: Message?
}

private struct AntigravityLine: Decodable {
    let type: String
    let step_index: Int
    let created_at: String
    let model: String?
    let input_tokens, output_tokens, cache_read_tokens, cache_write_tokens, total_tokens: Int64?
}

private struct GrokUsage: Decodable {
    struct Turn: Decodable {
        let turnNumber: Int
        let endedAt: String
        let totalTokens: Int64
        let inputTokens, cachedReadTokens, cacheCreationTokens, outputTokens, reasoningTokens: Int64?
        let primaryModelId: String?
    }
    let sessionId: String
    let turns: [Turn]
}

final class TokenLogParser {
    let input: TokenInput
    let session: String
    // A nil checkpoint means this log has switched to authoritative per-response records.
    var legacyTotal: Int64?
    var metadata: TokenSession
    var samples: [TokenSample] = []
    private let json = JSONDecoder()
    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let whole = Date.ISO8601FormatStyle()

    init(file: TokenFile, legacyTotal: Int64?) {
        metadata = TokenSession(file: file)
        self.input = file.input
        self.legacyTotal = legacyTotal
        session = file.url.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
    }

    func date(_ text: String) -> Double? {
        let style = text.utf8.contains(46) ? Self.fractional : Self.whole
        return (try? style.parse(text))?.timeIntervalSince1970
    }

    private func append(_ id: String, _ stamp: String, _ tokens: Int64, _ parts: TokenParts? = nil, model: String? = nil) {
        guard tokens > 0, !id.isEmpty, let time = date(stamp) else { return }
        samples.append(TokenSample(id: id, time: time, tokens: tokens, model: model, parts: parts))
    }

    func parse(_ data: Data) {
        switch input {
        case .codex:
            guard let row = try? json.decode(CodexLine.self, from: data) else { return }
            let p = row.payload
            if row.type == "session_meta" {
                guard metadata.resumeID == nil else { return }
                if let stamp = p.timestamp { metadata.observe(date(stamp)) }
                metadata.resumeID = p.id
                metadata.cwd = p.cwd
                metadata.observe(date(row.timestamp))
                if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let payload = obj["payload"] as? [String: Any] {
                    let source = payload["source"] as? [String: Any]
                    let sub = source?["subagent"] as? [String: Any]
                    if payload["thread_source"] as? String == "subagent" || sub != nil {
                        metadata.kind = .subagent
                        metadata.parent = (sub?["thread_spawn"] as? [String: Any])?["parent_thread_id"] as? String
                    } else if payload["source"] as? String == "exec" {
                        metadata.kind = .script
                    }
                }
            } else if row.type == "turn_context" {
                metadata.cwd = metadata.cwd ?? p.cwd
                metadata.model = p.model ?? metadata.model
                metadata.observe(date(row.timestamp))
            } else if row.type == "token_usage_record", let id = p.response_id, !id.isEmpty, let usage = p.usage {
                append(id, row.timestamp, usage.total_tokens, usage.parts(usage.total_tokens), model: metadata.model)
                // token_count is a status echo; its baseline can lag behind after a fork or compaction.
                legacyTotal = nil
            } else if row.type == "event_msg", p.type == "token_count", let info = p.info,
                      let previous = legacyTotal {
                let delta: Int64
                let identityTotal: Int64
                if let total = info.total_token_usage?.total_tokens {
                    guard total >= 0, total != previous else { return }
                    delta = previous > 0 && total > previous ? total - previous : info.last_token_usage?.total_tokens ?? total
                    identityTotal = total
                    legacyTotal = total
                } else if let last = info.last_token_usage?.total_tokens {
                    delta = last
                    identityTotal = last
                } else { return }
                guard delta > 0, let time = date(row.timestamp) else { return }
                if let id = p.response_id, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    // The authoritative record can arrive in another import or a fork.
                    samples.append(TokenSample(id: id, time: time, tokens: delta, provisional: true, model: metadata.model, parts: info.last_token_usage?.parts(delta)))
                } else {
                    samples.append(TokenSample(id: "legacy-\(row.timestamp)-\(identityTotal)", time: time, tokens: delta, model: metadata.model, parts: info.last_token_usage?.parts(delta)))
                }
            }
        case .claude:
            guard let row = try? json.decode(ClaudeLine.self, from: data) else { return }
            metadata.cwd = metadata.cwd ?? row.cwd
            metadata.resumeID = row.sessionId ?? metadata.resumeID
            if let title = row.customTitle { metadata.setTitle(title, priority: 3) }
            if let title = row.aiTitle ?? row.autoTitle { metadata.setTitle(title, priority: 2) }
            if let title = row.summary { metadata.setTitle(title, priority: 1) }
            guard let stamp = row.timestamp else { return }
            guard row.type == "assistant", let message = row.message, let id = message.id, let u = message.usage else {
                metadata.observe(date(stamp))
                return
            }
            let n = u.total_tokens ?? Self.sum([u.input_tokens, u.cache_read_input_tokens, u.cache_creation_input_tokens, u.output_tokens])
            append(id, stamp, n, TokenParts(u.input_tokens, u.cache_read_input_tokens, u.cache_creation_input_tokens,
                                                   u.output_tokens, total: n), model: message.model)
        case .antigravity:
            guard let r = try? json.decode(AntigravityLine.self, from: data), r.type == "PLANNER_RESPONSE" else { return }
            let n = r.total_tokens ?? Self.sum([r.input_tokens, r.output_tokens, r.cache_read_tokens, r.cache_write_tokens])
            append("\(session)/\(r.step_index)", r.created_at, n,
                   TokenParts(r.input_tokens, r.cache_read_tokens, r.cache_write_tokens, r.output_tokens, total: n), model: r.model)
        case .kimi:
            // Kimi's wire log records the token counters on StatusUpdate envelopes.
            guard let row = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let timestamp = row["timestamp"] as? NSNumber, let message = row["message"] as? [String: Any],
                  message["type"] as? String == "StatusUpdate", let payload = message["payload"] as? [String: Any],
                  let usage = payload["token_usage"] as? [String: Any] else { return }
            let fields = ["input_other", "input_cache_read", "input_cache_creation", "output"].map { (usage[$0] as? NSNumber)?.int64Value }
            let tokens = Self.sum(fields)
            let id = (payload["message_id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "\(timestamp)-\(tokens)"
            if tokens > 0 { samples.append(TokenSample(id: id, time: timestamp.doubleValue, tokens: tokens, model: payload["model"] as? String,
                                                     parts: TokenParts(fields[0], fields[1], fields[2], fields[3], total: tokens))) }
        default: break
        }
    }

    private static func sum(_ parts: [Int64?]) -> Int64 {
        var sum: Int64 = 0
        for case let n? in parts {
            guard n >= 0, n <= Int64.max - sum else { return 0 }
            sum += n
        }
        return sum
    }

    // Only used when an upgrade finds different request IDs. Distinguish an intact
    // replacement log from a partially readable file before discarding historical rows.
    static func validJSONLines(_ file: TokenFile) -> Bool {
        var consumed: Int64 = 0
        return yu_read_usage(file.url.path, file.compressed ? 1 : 0, 0, YUValidateJSONLines, nil, { _, bytes, count in
            guard !Task.isCancelled, let bytes else { return 0 }
            return autoreleasepool {
                let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: bytes), count: count, deallocator: .none)
                struct Record: Decodable {}
                return (try? JSONDecoder().decode(Record.self, from: data)) != nil ? 1 : 0
            }
        }, { _, _, _ in 1 }, &consumed) != 0
    }

    func read(_ file: TokenFile, startingAt offset: Int64) throws -> Int64 {
        if file.input == .grok {
            let summary = try json.decode(GrokUsage.self, from: Data(contentsOf: file.url))
            for turn in summary.turns {
                let parts = TokenParts.inclusive(input: turn.inputTokens, read: turn.cachedReadTokens, write: turn.cacheCreationTokens,
                                                 output: turn.outputTokens, reasoning: turn.reasoningTokens, total: turn.totalTokens)
                append("\(summary.sessionId)/\(turn.turnNumber)", turn.endedAt, turn.totalTokens, parts, model: turn.primaryModelId)
            }
            return file.size
        }
        guard let format = file.input.logFormat else { return file.size }
        var consumed: Int64 = 0
        let ok = yu_read_usage(file.url.path, file.compressed ? 1 : 0, offset, format, Unmanaged.passUnretained(self).toOpaque(), { context, bytes, count in
            guard !Task.isCancelled, let context, let bytes else { return 0 }
            let parser = Unmanaged<TokenLogParser>.fromOpaque(context).takeUnretainedValue()
            autoreleasepool {
                parser.parse(Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: bytes), count: count, deallocator: .none))
            }
            return 1
        }, { context, bytes, count in
            guard !Task.isCancelled, let context, let bytes else { return -1 }
            let parser = Unmanaged<TokenLogParser>.fromOpaque(context).takeUnretainedValue()
            struct Envelope: Decodable { let timestamp: String }
            let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: bytes), count: count, deallocator: .none)
            guard let envelope = try? parser.json.decode(Envelope.self, from: data),
                  let time = parser.date(envelope.timestamp) else { return 0 }
            parser.metadata.observe(time)
            return 1
        }, &consumed)
        guard ok != 0 else { throw CocoaError(.fileReadUnknown) }
        return consumed
    }
}

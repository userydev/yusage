import Foundation
import UsageLogReader

struct TokenSample {
    let id: String
    let time: Double
    let tokens: Int64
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
    struct Usage: Decodable { let total_tokens: Int64 }
    struct Payload: Decodable {
        struct Info: Decodable { let total_token_usage: Usage?; let last_token_usage: Usage? }
        let type: String?
        let response_id: String?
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
            let input_tokens, output_tokens, cache_read_input_tokens, cache_creation_input_tokens: Int64?
        }
        let id: String
        let usage: Usage?
    }
    let type: String
    let timestamp: String
    let message: Message?
}

private struct AntigravityLine: Decodable {
    let type: String
    let step_index: Int
    let created_at: String
    let input_tokens, output_tokens, cache_read_tokens, cache_write_tokens: Int64?
}

private struct GrokUsage: Decodable {
    struct Turn: Decodable { let turnNumber: Int; let endedAt: String; let totalTokens: Int64 }
    let sessionId: String
    let turns: [Turn]
}

final class TokenLogParser {
    let input: TokenInput
    let session: String
    // A nil checkpoint means this log has switched to authoritative per-response records.
    var legacyTotal: Int64?
    var samples: [TokenSample] = []
    private var lastLegacyResponseID: String?
    private let json = JSONDecoder()
    private let fractional = ISO8601DateFormatter()
    private let whole = ISO8601DateFormatter()

    init(file: TokenFile, legacyTotal: Int64?) {
        self.input = file.input
        self.legacyTotal = legacyTotal
        session = file.url.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func date(_ text: String) -> Double? {
        (fractional.date(from: text) ?? whole.date(from: text))?.timeIntervalSince1970
    }

    private func append(_ id: String, _ stamp: String, _ tokens: Int64) {
        guard tokens > 0, !id.isEmpty, let time = date(stamp) else { return }
        samples.append(TokenSample(id: id, time: time, tokens: tokens))
    }

    func parse(_ data: Data) {
        switch input {
        case .codex:
            guard let row = try? json.decode(CodexLine.self, from: data) else { return }
            let p = row.payload
            if row.type == "token_usage_record", let id = p.response_id, !id.isEmpty, let usage = p.usage {
                if usage.total_tokens > 0, let time = date(row.timestamp) {
                    if legacyTotal != nil, let last = samples.last {
                        // An ID-less status must also match the usage and timestamp
                        // (allow subsecond skew between the two log writes).
                        let matches = lastLegacyResponseID.map { $0 == id } ??
                            (last.tokens == usage.total_tokens && abs(time - last.time) < 1)
                        if matches { samples.removeLast() }
                    }
                    samples.append(TokenSample(id: id, time: time, tokens: usage.total_tokens))
                }
                // token_count is a status echo; its baseline can lag behind after a fork or compaction.
                legacyTotal = nil
            } else if row.type == "event_msg", p.type == "token_count", let info = p.info,
                      let previous = legacyTotal, let total = info.total_token_usage?.total_tokens, total >= 0, total != previous {
                let delta = previous > 0 && total > previous ? total - previous : info.last_token_usage?.total_tokens ?? total
                legacyTotal = total
                guard delta > 0, let time = date(row.timestamp) else { return }
                lastLegacyResponseID = p.response_id
                samples.append(TokenSample(id: "legacy-\(row.timestamp)-\(total)", time: time, tokens: delta))
            }
        case .claude:
            guard let row = try? json.decode(ClaudeLine.self, from: data), row.type == "assistant",
                  let message = row.message, let u = message.usage else { return }
            append(message.id, row.timestamp,
                   Self.sum([u.input_tokens, u.output_tokens, u.cache_read_input_tokens, u.cache_creation_input_tokens]))
        case .antigravity:
            guard let r = try? json.decode(AntigravityLine.self, from: data), r.type == "PLANNER_RESPONSE" else { return }
            append("\(session)/\(r.step_index)", r.created_at, Self.sum([r.input_tokens, r.output_tokens, r.cache_read_tokens, r.cache_write_tokens]))
        case .kimi:
            // Kimi's wire log records the token counters on StatusUpdate envelopes.
            guard let row = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let timestamp = row["timestamp"] as? NSNumber, let message = row["message"] as? [String: Any],
                  message["type"] as? String == "StatusUpdate", let payload = message["payload"] as? [String: Any],
                  let usage = payload["token_usage"] as? [String: Any] else { return }
            let tokens = Self.sum(["input_other", "input_cache_read", "input_cache_creation", "output"].map { (usage[$0] as? NSNumber)?.int64Value })
            let id = (payload["message_id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "\(timestamp)-\(tokens)"
            if tokens > 0 { samples.append(TokenSample(id: id, time: timestamp.doubleValue, tokens: tokens)) }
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

    func read(_ file: TokenFile, startingAt offset: Int64) throws -> Int64 {
        if file.input == .grok {
            let summary = try json.decode(GrokUsage.self, from: Data(contentsOf: file.url))
            for turn in summary.turns { append("\(summary.sessionId)/\(turn.turnNumber)", turn.endedAt, turn.totalTokens) }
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
        }, &consumed)
        guard ok != 0 else { throw CocoaError(.fileReadUnknown) }
        return consumed
    }
}

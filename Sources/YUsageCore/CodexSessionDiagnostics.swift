import Foundation
import UsageLogReader

/// A local snapshot. No prompts, command lines or tool output are retained.
public struct CodexSessionDiagnostics: Hashable, Sendable {
    public enum Status: Hashable, Sendable { case running, completed, interrupted, failed, unknown }

    /// Cache reads and writes are subsets of input. Reasoning is a subset of output.
    public struct Usage: Hashable, Sendable {
        public var total, input, cached, written, output, reasoning, unclassified: Int64
    }

    /// Visible text only, rounded up at four UTF-8 bytes per token. These figures
    /// describe the source text once, not its cost across repeated model requests.
    public struct Estimates: Hashable, Sendable {
        public var base = 0, developer = 0, project = 0, skills = 0, environment = 0
        public var memory = 0, tools = 0
        public var availableSkills = 0
        public var loadedSkills: [String] = []
        public var toolOutput = 0, toolCalls = 0, user = 0
        public var largestToolOutput = 0
        public var largestToolName: String?
    }

    public var status: Status = .unknown
    public var updatedAt: Date?
    public var model: String?
    public var requests = 0, compactions = 0
    public var contextWindow: Int64?
    public var openingInput: Int64?
    public var usage = Usage(total: 0, input: 0, cached: 0, written: 0, output: 0, reasoning: 0, unclassified: 0)
    public var last: Usage?
    public var estimates = Estimates()
    public var isPartial = false, isFork = false
    public init() {}
}

/// One checkpoint per visible session. Polls of unchanged files only stat the log.
/// Appends reuse the indexer's tail check, including when a log was replaced in place.
public actor CodexSessionReader {
    private var checkpoint: (file: TokenFile, tail: String, parser: DiagnosticParser)?
    public init() {}

    public func read(_ url: URL) throws -> CodexSessionDiagnostics {
        try Task.checkCancellation()
        guard let file = try TokenFile.inspectSource(url, input: .codex, database: false) else {
            throw TokenSourceFailure.missing
        }
        var start: Int64 = 0
        let parser: DiagnosticParser
        if let old = checkpoint, file.url == old.file.url, file.inode == old.file.inode,
           file.size == old.file.size, file.modified == old.file.modified {
            return old.parser.result
        } else if let old = checkpoint, !file.compressed, file.url == old.file.url,
                  file.inode == old.file.inode, file.size > old.file.size, !old.tail.isEmpty,
                  old.tail == TokenFile.fingerprint(url, size: old.file.size) {
            parser = old.parser
            start = old.file.size
        } else {
            parser = DiagnosticParser(file)
        }
        // A cancelled scan must never leave a partially mutated checkpoint behind.
        checkpoint = nil
        let complete: Bool
        if file.compressed {
            try parser.readArchive(url)
            complete = false
        } else {
            complete = try parser.read(file, from: start)
        }
        try Task.checkCancellation()
        let tail = complete ? TokenFile.fingerprint(url, size: file.size) : ""
        checkpoint = (file, tail, parser)
        return parser.result
    }
}

private typealias Object = [String: Any]

private final class DiagnosticParser {
    private(set) var result = CodexSessionDiagnostics()
    private let meter: TokenLogParser
    private var seen = Set<String>()
    private var provisional: [String: CodexSessionDiagnostics.Usage] = [:]
    private var firstID, lastID: String?
    private var ordinal = 0, historyEnd = 0
    private var threadID: String?
    private var baseID: String?
    private var calls: [String: String] = [:]

    init(_ file: TokenFile) { meter = TokenLogParser(file: file, legacyTotal: 0) }

    // Keep the live tail bounded even when an image is much larger than the text log.
    private static let limit = 2 * 1024 * 1024

    func read(_ file: TokenFile, from start: Int64) throws -> Bool {
        let stream = try FileHandle(forReadingFrom: file.url)
        defer { try? stream.close() }
        try stream.seek(toOffset: UInt64(start))
        let newline = Data([10])
        var remaining = file.size - start, line = Data(), oversized = false
        while remaining > 0 {
            try Task.checkCancellation()
            guard let data = try stream.read(upToCount: Int(min(remaining, 256 * 1024))), !data.isEmpty else {
                throw CocoaError(.fileReadUnknown)
            }
            remaining -= Int64(data.count)
            var index = data.startIndex
            while index < data.endIndex {
                let end = data[index...].range(of: newline)?.lowerBound ?? data.endIndex
                if line.count + end - index > Self.limit { oversized = true }
                if !oversized { line.append(data[index..<end]) }
                guard end < data.endIndex else { break }
                if oversized { ordinal += 1; result.isPartial = true }
                else if !line.isEmpty { autoreleasepool { parse(line) } }
                line.removeAll(keepingCapacity: true)
                oversized = false
                index = end + 1
            }
        }
        // A final valid object without a newline can be displayed. Never append to
        // its parsed state, since an open writer may still change that last line.
        if oversized { result.isPartial = true }
        else if !line.isEmpty { parse(line) }
        return line.isEmpty && !oversized
    }

    func readArchive(_ url: URL) throws {
        var consumed: Int64 = 0
        let status = yu_read_usage(url.path, 1, 0, YUValidateJSONLines, Unmanaged.passUnretained(self).toOpaque(), { context, bytes, count in
            guard !Task.isCancelled, let context, let bytes else { return -1 }
            let parser = Unmanaged<DiagnosticParser>.fromOpaque(context).takeUnretainedValue()
            autoreleasepool {
                parser.parse(Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: bytes), count: count, deallocator: .none))
            }
            return 1
        }, { _, _, _ in 1 }, &consumed)
        try Task.checkCancellation()
        guard status == YUReadOK else { throw TokenSourceFailure.corrupt }
    }

    private func parse(_ data: Data) {
        defer { ordinal += 1 }
        guard data.count <= Self.limit, let record = try? JSONSerialization.jsonObject(with: data) as? Object,
              let type = record["type"] as? String, let payload = record["payload"] as? Object else {
            result.isPartial = true
            return
        }
        if type == "session_meta" {
            guard ordinal == 0 else { return } // Forks include a copy of their parent's metadata.
            threadID = payload["id"] as? String
            historyEnd = payload["subagent_history_start_ordinal"] as? Int ?? 0
            result.isFork = historyEnd > 0 || payload["forked_from_id"] as? String != nil
            let base = payload["base_instructions"]
            if let text = (base as? Object)?["text"] as? String ?? base as? String {
                result.estimates.base = estimate(text)
                baseID = opaqueID(text)
            }
        }
        let foreign = (payload["thread_id"] as? String).map { threadID != nil && threadID != $0 } ?? false
        let inherited = foreign || (ordinal < historyEnd && ordinal > 0)
        if type == "response_item" {
            inspectItem(payload, inherited: inherited)
        }
        guard !inherited else { return }
        if let date = isoDate(record["timestamp"] as? String)
            ?? (record["timestamp"] as? Double).flatMap(unixSeconds).flatMap({ epoch($0) }) {
            result.updatedAt = date
        }
        switch type {
        case "token_usage_record", "turn_context":
            if let model = payload["model"] as? String { result.model = String(model.prefix(100)) }
            if type == "token_usage_record" { measure(data, usage: payload["usage"] as? Object, response: true) }
        case "compacted": result.compactions += 1
        case "event_msg":
            let info = payload["info"] as? Object
            if let window = (info ?? payload)["model_context_window"] as? Int64, window > 0 {
                result.contextWindow = window
            }
            switch payload["type"] as? String {
            case "task_started", "turn_started": result.status = .running
            case "task_complete", "turn_complete":
                result.status = payload["error"].map { $0 is NSNull ? .completed : .failed } ?? .completed
            case "task_failed", "turn_failed": result.status = .failed
            case "turn_aborted": result.status = .interrupted
            case "token_count": measure(data, usage: info?["last_token_usage"] as? Object)
            case "item_completed": inspectCommand(payload["item"] as? Object)
            default: break
            }
        default: break
        }
    }

    /// Retain the same legacy delta, response priority and inclusive usage semantics
    /// as the daily index. A response can replace an earlier status across polls.
    private func measure(_ data: Data, usage: Object?, response: Bool = false) {
        meter.parse(data)
        guard let sample = meter.samples.popLast() else {
            if response || meter.rejectedTimestamps > 0 { result.isPartial = true }
            return
        }
        let replacing = sample.provisional ? nil : provisional[sample.id]
        guard replacing != nil || !seen.contains(sample.id) else { return }
        let old = replacing?.total ?? 0
        guard sample.tokens <= Int64.max - (result.usage.total - old) else {
            result.isPartial = true
            return
        }

        let parts = sample.parts
        let output = parts?.output ?? 0
        let reasoning = usage?["reasoning_output_tokens"] as? Int64 ?? 0
        let amount = CodexSessionDiagnostics.Usage(
            total: sample.tokens, input: parts == nil ? 0 : sample.tokens - output,
            cached: parts?.read ?? 0, written: parts?.write ?? 0, output: output,
            reasoning: (0...output).contains(reasoning) ? reasoning : 0,
            unclassified: parts == nil ? sample.tokens : 0
        )
        if firstID == nil { firstID = sample.id }
        if firstID == sample.id { result.openingInput = parts == nil ? nil : amount.input }
        seen.insert(sample.id)
        provisional[sample.id] = sample.provisional ? amount : nil
        result.requests = seen.count
        // A late correction to a previous request does not change request order.
        if replacing == nil || lastID == sample.id {
            result.last = amount
            lastID = sample.id
        }
        result.usage.total += amount.total - old
        result.usage.input += amount.input - (replacing?.input ?? 0)
        result.usage.cached += amount.cached - (replacing?.cached ?? 0)
        result.usage.written += amount.written - (replacing?.written ?? 0)
        result.usage.output += amount.output - (replacing?.output ?? 0)
        result.usage.reasoning += amount.reasoning - (replacing?.reasoning ?? 0)
        result.usage.unclassified += amount.unclassified - (replacing?.unclassified ?? 0)
    }

    private func inspectItem(_ item: Object, inherited: Bool) {
        let id = item["call_id"] as? String
        switch item["type"] as? String {
        case "message":
            let role = item["role"] as? String
            guard role == "developer" || role == "user" || role == "system" else { return }
            for block in item["content"] as? [Object] ?? [] {
                guard let text = block["text"] as? String else { continue }
                inspectText(text, user: role == "user", inherited: inherited)
            }
        case "function_call", "custom_tool_call":
            if !inherited, let id, id.utf8.count <= 256, let name = identifier(item["name"] as? String) {
                calls[id] = name
            }
        case "function_call_output", "custom_tool_call_output":
            guard !inherited else { return }
            let name = id.flatMap { calls.removeValue(forKey: $0) }
            let output = item["output"]
            let size = (output as? String).map(estimate) ?? (output as? [Object] ?? [])
                .compactMap { $0["text"] as? String }.reduce(0) { $0 + estimate($1) }
            result.estimates.toolCalls += 1
            result.estimates.toolOutput += size
            if size > result.estimates.largestToolOutput {
                result.estimates.largestToolOutput = size
                result.estimates.largestToolName = name
            }
        default: break
        }
    }

    private func inspectText(_ text: String, user: Bool, inherited: Bool) {
        let opening = result.requests == 0
        if text.hasPrefix("# AGENTS.md instructions") || text.hasPrefix("<instructions>") {
            if opening { result.estimates.project += estimate(text) }
        } else if text.hasPrefix("<environment_context>") {
            if opening { result.estimates.environment += estimate(text) }
        } else if text.hasPrefix("<skills_instructions>") || text.hasPrefix("## Skills\n") {
            if opening {
                result.estimates.skills += estimate(text)
                result.estimates.availableSkills += text.split(whereSeparator: \.isNewline).filter {
                    $0.hasPrefix("- ") && $0.contains("(file:") && $0.contains("SKILL.md")
                }.count
            }
        } else if text.hasPrefix("<skill>"), let match = text.firstMatch(of: /<name>([^<]+)<\/name>/) {
            if !inherited { recordSkill(String(match.1)) }
        } else if user {
            if !inherited { result.estimates.user += estimate(text) }
        } else if opening {
            // Desktop often mirrors the full base text in a developer message.
            if baseID != nil && opaqueID(text) == baseID { return }
            if text.hasPrefix("## Memory") || text.contains("MEMORY_SUMMARY BEGINS") {
                result.estimates.memory += estimate(text)
            } else if text.hasPrefix("<tools>") {
                result.estimates.tools += estimate(text)
            } else {
                result.estimates.developer += estimate(text)
            }
        }
    }

    /// A catalog entry or a mention in a prompt does not constitute a skill load.
    private func inspectCommand(_ item: Object?) {
        guard item?["type"] as? String == "CommandExecution", item?["status"] as? String == "completed",
              item?["exit_code"] as? Int == 0 else { return }
        for command in item?["parsed_cmd"] as? [Object] ?? [] where command["type"] as? String == "read" {
            guard let path = command["path"] as? String else { continue }
            let components = path.split(separator: "/")
            if components.last == "SKILL.md", let skill = components.dropLast().last { recordSkill(String(skill)) }
        }
    }

    private func recordSkill(_ value: String) {
        guard let name = identifier(value), !result.estimates.loadedSkills.contains(name) else { return }
        result.estimates.loadedSkills.append(name)
    }

    private func identifier(_ value: String?) -> String? {
        guard let value, (1...96).contains(value.utf8.count),
              value.wholeMatch(of: /[A-Za-z0-9_+:.\-]+/) != nil else { return nil }
        return value
    }

    private func estimate(_ text: String) -> Int { (text.utf8.count + 3) / 4 }
}

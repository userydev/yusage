import Foundation

extension Dictionary where Key == String, Value == String {
    var displayText: String? { self["zh-Hans"] ?? self["en"] ?? sorted { $0.key < $1.key }.first?.value }
}

public enum CuratedResetFeed {
    public static let maxBytes = 256 * 1024

    static func cleanText(_ text: String) -> String {
        text.components(separatedBy: CharacterSet.controlCharacters.union(.newlines))
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func cleanAuthor(_ text: String) -> String { String(cleanText(text).prefix(40)) }

    static func isMirror(_ url: URL, for agent: Agent) -> Bool {
        if url.host == "bsky.app" { return ResetPostParser.origin(url, agent: agent) != nil }
        guard agent == .antigravity, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "https", parts.host == "geminireset.com", parts.user == nil, parts.password == nil,
              parts.port == nil, parts.query == nil else { return false }
        return parts.percentEncodedPath.range(of: #"^/resets/[A-Za-z0-9_-]+/?$"#, options: .regularExpression) != nil
            || (parts.percentEncodedPath == "/history/" && parts.fragment?.hasPrefix("e-") == true)
    }

    public struct Validation {
        public let leads: [PublicCreditLead]
        public let diagnostics: [String]
        public var isValid: Bool { leads.count == diagnostics.count }
    }

    private struct Invalid: LocalizedError {
        let errorDescription: String?
        init(_ reason: String) { errorDescription = reason }
    }

    private struct Document: Decodable {
        let schemaVersion: Int
        let updatedAt: String
        let items: [Row]
    }

    private struct Row: Decodable {
        let id: String
        let result: Result<PublicCreditLead, Error>

        private enum Keys: CodingKey { case id }

        init(from decoder: Decoder) throws {
            id = (try? decoder.container(keyedBy: Keys.self).decode(String.self, forKey: .id)) ?? "?"
            result = Result { try Item(from: decoder).lead() }
        }
    }

    public static func validate(_ data: Data) throws -> Validation {
        guard data.count <= maxBytes else { throw Invalid("精选源超过 256 KB") }
        let doc = try JSONDecoder().decode(Document.self, from: data)
        guard doc.schemaVersion == 1 else { throw Invalid("不支持的 schemaVersion \(doc.schemaVersion)") }
        guard isoDate(doc.updatedAt) != nil else { throw Invalid("updatedAt 不是有效的 ISO 时间") }
        var leads: [PublicCreditLead] = []
        var diagnostics: [String] = []
        var ids: Set<String> = []
        for (offset, row) in doc.items.enumerated() {
            let label = "[\(offset + 1)] \(row.id)"
            do {
                let lead = try row.result.get()
                guard ids.insert(row.id).inserted else { throw Invalid("重复 id") }
                leads.append(lead)
                diagnostics.append("\(label) 通过")
            } catch let DecodingError.keyNotFound(key, _) {
                diagnostics.append("\(label) 跳过，缺少 \(key.stringValue)")
            } catch let DecodingError.dataCorrupted(context) {
                diagnostics.append("\(label) 跳过，\(context.codingPath.last?.stringValue ?? "条目") 的值无效")
            } catch let DecodingError.typeMismatch(_, context) {
                diagnostics.append("\(label) 跳过，\(context.codingPath.last?.stringValue ?? "条目") 类型不符")
            } catch {
                diagnostics.append("\(label) 跳过，\(error.localizedDescription)")
            }
        }
        return Validation(leads: leads, diagnostics: diagnostics)
    }

    private struct Item: Decodable {
        let id: String
        let agent: Agent
        let category: NoticeCategory
        let stage: PublicResetStage
        let publishedAt: String
        let effectiveAt: String?
        let approximate: Bool?
        let timeZone: String?
        let scope, note, retracted: [String: String]?
        let sourceURL: URL
        let aliases: [URL]?
        let author, quote: String?

        func canonical(_ url: URL, mirrorOnly: Bool = false) throws -> URL {
            guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw Invalid("URL 无效") }
            parts.host = parts.host?.lowercased()
            parts.scheme = parts.scheme?.lowercased()
            guard let canonical = parts.url else { throw Invalid("URL 无效") }
            if CuratedResetFeed.isMirror(canonical, for: agent) { return canonical }
            guard !mirrorOnly else { throw Invalid("别名必须是该 Agent 的 Bluesky 镜像或 GeminiReset 事件链接") }
            if let original = ResetPostParser.origin(canonical, agent: agent) { return original.url }
            guard CreditAnnouncement.allows(canonical, for: agent) else { throw Invalid("原帖或别名不在 \(agent.name) 白名单中") }
            return canonical.standardized
        }

        func lead() throws -> PublicCreditLead {
            guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, id.count <= 160 else { throw Invalid("id 无效") }
            guard category != .cardArrival else { throw Invalid("精选源不接受 cardArrival") }
            guard let published = isoDate(publishedAt) else { throw Invalid("publishedAt 无效") }
            let effective = isoDate(effectiveAt)
            guard effectiveAt == nil || effective != nil else { throw Invalid("effectiveAt 无效") }
            let zone = timeZone.flatMap(TimeZone.init(identifier:))
            guard timeZone == nil || zone != nil else { throw Invalid("timeZone 无效") }
            for values in [scope, note, retracted].compactMap({ $0 }) {
                guard !values.isEmpty, values.values.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 80 })
                else { throw Invalid("多语言文本须为 1 至 80 字") }
            }
            guard (quote?.count ?? 0) <= 200 else { throw Invalid("quote 超过 200 字") }
            let quote = quote.map(CuratedResetFeed.cleanText)
            let url = try canonical(sourceURL)
            guard ResetPostParser.validPostTime(url, published: published) else { throw Invalid("雪花 ID 与 publishedAt 相差至少 2 秒") }
            let handle = ResetPostParser.origin(url, agent: agent)?.author ?? (author ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "@"))
            let aliases = try (aliases ?? []).map { try canonical($0, mirrorOnly: true) }
            return PublicCreditLead(source: .curated, sourceURL: url, author: CuratedResetFeed.cleanAuthor(handle), publishedAt: published, stage: stage,
                scope: scope?.displayText, deliveryAt: effective, timing: nil, mirrorSignature: nil, legacyID: nil,
                agent: agent, category: category, quote: quote, approximate: approximate, timeZone: zone,
                aliases: aliases.isEmpty ? nil : aliases, curatedID: id, localizedScope: scope, localizedNote: note, localizedRetraction: retracted)
        }
    }
}

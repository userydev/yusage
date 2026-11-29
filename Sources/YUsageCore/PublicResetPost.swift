import Foundation

public enum PublicResetSource: String, CaseIterable, Codable, Sendable {
    case tibo, tiboMirror, usageBar, claudeDevs, varun, geminiReset

    public var agent: Agent {
        switch self {
        case .tibo, .tiboMirror, .usageBar: .codex
        case .claudeDevs: .claude
        case .varun, .geminiReset: .antigravity
        }
    }

    public var label: String {
        switch self {
        case .tibo: "Tibo · X"
        case .tiboMirror: "Tibo · Bluesky 镜像"
        case .usageBar: "UsageBar"
        case .claudeDevs: "ClaudeDevs · X"
        case .varun: "Varun Mohan · X"
        case .geminiReset: "GeminiReset"
        }
    }

    public var pageURL: URL {
        switch self {
        case .tibo: URL(string: "https://x.com/thsottiaux")!
        case .tiboMirror: URL(string: "https://bsky.app/profile/thsottiaux-bot.eurosky.social")!
        case .usageBar: URL(string: "https://github.com/abdelrahmanmagdii/usage-tracker#tibo-watch")!
        case .claudeDevs: URL(string: "https://x.com/ClaudeDevs")!
        case .varun: URL(string: "https://x.com/_mohansolo")!
        case .geminiReset: URL(string: "https://geminireset.com/methodology/")!
        }
    }

    var fxTwitterAuthorID: String? {
        switch self {
        case .tibo: "1953337039510003712"
        case .claudeDevs: "2024518793679294464"
        case .varun: "1086145626633494528"
        case .tiboMirror, .usageBar, .geminiReset: nil
        }
    }

    public var usesFxTwitter: Bool { fxTwitterAuthorID != nil }

    var feedURL: URL {
        switch self {
        case .tibo, .claudeDevs, .varun:
            URL(string: "https://api.fxtwitter.com/2/profile/\(pageURL.lastPathComponent)/statuses?count=20&with_replies=1")!
        case .tiboMirror:
            URL(string: "https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed?actor=thsottiaux-bot.eurosky.social&limit=50")!
        case .usageBar:
            URL(string: "https://raw.githubusercontent.com/abdelrahmanmagdii/usage-tracker/main/data/resets.json")!
        case .geminiReset:
            URL(string: "https://geminireset.com/feed.xml")!
        }
    }

    var interval: TimeInterval {
        switch self {
        case .tibo, .claudeDevs, .varun, .geminiReset: 600
        case .tiboMirror: 900
        case .usageBar: 3_600
        }
    }
}

enum PublicResetStage: String, Codable {
    case announced, rollout
}

public struct PublicCreditLead: Codable, Equatable, Sendable {
    public let source: PublicResetSource
    public let sourceURL: URL
    public let author: String
    public let publishedAt: Date
    let stage: PublicResetStage
    public internal(set) var scope: String?
    public internal(set) var deliveryAt: Date?
    public let timing: String?
    let mirrorSignature: String?
    let legacyID: String?

    public var agent: Agent { source.agent }
    public var isAnnouncement: Bool { stage == .announced }
    var isOriginalLink: Bool { sourceURL.host == "x.com" }
    var noticeID: String { "public-\(agent.rawValue)-" + opaqueID(sourceURL.absoluteString) }
    var oldNoticeID: String? { legacyID.map { "public-codex-" + opaqueID($0) } }

    func isTimely(at now: Date) -> Bool {
        guard publishedAt <= now else { return false }
        if let deliveryAt, deliveryAt <= now { return false }
        if now.timeIntervalSince(publishedAt) <= 12 * 3_600 { return true }
        guard let deliveryAt else { return false }
        return deliveryAt > now && deliveryAt.timeIntervalSince(now) <= 14 * 86_400
    }

    func samePost(as other: Self) -> Bool {
        if sourceURL == other.sourceURL { return true }
        // The Bluesky bot splits long X posts into parts timestamped seconds apart.
        return agent == .codex && other.agent == agent && !(isOriginalLink && other.isOriginalLink)
            && stage == other.stage && mirrorSignature != nil && mirrorSignature == other.mirrorSignature
            && abs(publishedAt.timeIntervalSince(other.publishedAt)) <= 2
    }

    // Keep the cross-source identity after a row rolls out of the 80-item visible history.
    private func relayKey(second: Int, original: Bool) -> String? {
        mirrorSignature.map { "relay-" + opaqueID("\(author):\(stage.rawValue):\(second):\(original):\($0)") }
    }
    var mirrorKey: String? { relayKey(second: Int(publishedAt.timeIntervalSince1970), original: isOriginalLink) }
    func hasSeenMirror(in seen: [String: Date]) -> Bool {
        guard mirrorSignature != nil else { return false }
        func hasNearby(original: Bool) -> Bool {
            (-2...2).contains { offset in
                guard let key = relayKey(second: Int(publishedAt.timeIntervalSince1970) + offset, original: original) else { return false }
                return seen[key] != nil
            }
        }
        // A prior mirror must never fold two known, different X post IDs together.
        return isOriginalLink ? hasNearby(original: false) && !hasNearby(original: true)
            : hasNearby(original: true) || hasNearby(original: false)
    }

    func merged(with old: Self?) -> Self {
        guard let old else { return self }
        // Prefer a link to the original post; keep the more precise time and scope across copies.
        let preferOld = old.isOriginalLink != isOriginalLink ? old.isOriginalLink
            : old.source != source && (old.source.fxTwitterAuthorID != nil || old.source == .tiboMirror)
        var best = preferOld ? old : self
        let other = preferOld ? self : old
        if best.stage == other.stage {
            best.deliveryAt = best.deliveryAt ?? other.deliveryAt
            best.scope = best.scope ?? other.scope
        }
        return best
    }

    func notice(id: String, observedAt: Date) -> UsageNotice {
        let subject = agent == .antigravity ? "额外额度重置" : "重置卡发放"
        let title = "\(agent.name) \(subject)" + (stage == .announced ? "预告" : "公告")
        let via = source.usesFxTwitter ? "FxTwitter" : source.label
        let accountTime = agent == .antigravity ? "个人额度以 /quota 为准" : "个人到账以账户库存为准"
        let time = deliveryAt.map { "预计 " + $0.formatted(date: .abbreviated, time: .shortened) } ?? timing
            ?? (stage == .announced ? "具体时间未公布" : accountTime)
        let body = "@\(author)（\(via)） · \(scope ?? "适用范围未说明") · \(time)"
        return UsageNotice(id: id, agent: agent, kind: .announcement, title: title, body: body,
                           observedAt: observedAt, sourceURL: sourceURL, publication: self)
    }
}

enum ResetPostParser {
    static let relay = "thsottiaux-bot.eurosky.social"
    static let relayDID = "did:plc:rcelwndiefenpjvnm6uood4t"
    static let googleAuthors = ["_mohansolo", "_anshulr", "antigravity"]

    static func origin(_ url: URL, agent: Agent) -> (url: URL, author: String)? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false), parts.scheme == "https",
              parts.user == nil, parts.password == nil, parts.port == nil, parts.query == nil, parts.fragment == nil else { return nil }
        let path = parts.percentEncodedPath.components(separatedBy: "/")
        if ["x.com", "twitter.com"].contains(parts.host), path.count == 4, path[2] == "status",
           (18...20).contains(path[3].utf8.count), path[3].utf8.allSatisfy({ (48...57).contains($0) }) {
            let allowed: [String] = switch agent {
            case .codex: ["thsottiaux"]
            case .claude: ["ClaudeDevs"]
            case .antigravity: googleAuthors
            default: []
            }
            guard let handle = allowed.first(where: { $0.caseInsensitiveCompare(path[1]) == .orderedSame }),
                  let original = URL(string: "https://x.com/\(handle)/status/\(path[3])") else { return nil }
            return (original, handle)
        }
        if agent == .codex, parts.host == "bsky.app", path.count == 5, path[1] == "profile", path[3] == "post",
           [relay, "thsottiaux-mirr.selfhosted.social"].contains(path[2]),
           path[4].range(of: #"^[a-zA-Z0-9_-]{1,64}$"#, options: .regularExpression) != nil {
            return (url, "thsottiaux")
        }
        return nil
    }

    static func parse(source: PublicResetSource, url: URL, text: String, published: Date,
                      delivery: Date? = nil, plans: [String] = [], legacyID: String? = nil) -> PublicCreditLead? {
        guard let origin = origin(url, agent: source.agent), text.utf8.count <= 32_000 else { return nil }
        if origin.url.host == "x.com" {
            guard let id = UInt64(origin.url.lastPathComponent) else { return nil }
            let postTime = Double((id >> 22) + 1_288_834_974_657) / 1_000
            guard abs(published.timeIntervalSince1970 - postTime) < 2 else { return nil }
        }
        let normalized = text.lowercased().replacingOccurrences(of: "’", with: "'")
        let clauses = normalized.matches(of: /[^.!?\n]+[.!?]?/).map { String($0.output) }
        if source == .claudeDevs {
            guard let card = claudeCard(in: clauses) else { return nil }
            let deadline = /\b(?:use|apply) it(?: any ?time)? (?:before|until|by) ([a-z]+ \d{1,2} at \d{1,2}(?::\d{2})?\s*[ap]m (?:pt|pst|pdt|utc))\b/.ignoresCase()
            let timing = text.firstMatch(of: deadline).map { "使用截止 " + $0.1 }
            let scheduled = card.stage == .announced ? scheduledTime(card.clause, published: published, reported: delivery) : nil
            return PublicCreditLead(source: source, sourceURL: origin.url, author: origin.author, publishedAt: published,
                stage: card.stage, scope: card.scope, deliveryAt: scheduled, timing: timing, mirrorSignature: nil, legacyID: nil)
        }
        let card = source.agent == .codex
        let action = card
            ? #"\b(?:banked|saved) resets?\b"#
            : #"\b(?:(?:will|going to) (?:issue a |do a )?reset|(?:we(?:'ve| have)? (?:just |also )?|we're (?:also )?)reset(?:ting)?|gone ahead and reset|resetting|reset everyone|rolled out quota resets)\b"#
        guard let clause = clauses.first(where: { $0.matches(action) && !$0.hasSuffix("?")
            && !$0.matches(#"\b(?:perhaps|maybe|hopefully|might|hypothetically|if|wish|could|not|never|won't|can't|isn't|aren't)\b|\bno (?:more |new |extra )?(?:banked|saved|resets?|plans)\b"#)
        }) else { return nil }

        let stage: PublicResetStage
        if card {
            // An explicit future verb wins even when the post says the card "will go live".
            if clause.matches(#"\b(?:will|'ll|adding|loading|coming|incoming|giving|going to|landing|issuing|tomorrow)\b"#)
                && !clause.matches(#"\b(?:has been|is now|already) (?:activated|issued|granted|live|online)\b"#) {
                stage = .announced
            } else if clause.matches(#"\b(?:online|activated|issued|landed|live|shipped|granted|added)\b|\bwe have\b"#) {
                stage = .rollout
            } else if clause.matches(#"\blands?\b"#) {
                stage = .announced
            } else { return nil }
        } else {
            guard normalized.matches(#"\b(?:quota[s]?|rate limits?)\b"#),
                  !normalized.matches(#"\bgemini (?:cli|api)\b"#),
                  !clause.matches(#"\b(?:every|each) (?:\d+ |five |few )?(?:hours?|days?|weeks?|months?)\b|\b(?:normally|regularly|automatically)\b"#),
                  clause.matches(#"\b(?:quotas?|rate limits?|(?:issue|do) a reset)\b"#),
                  normalized.contains("antigravity") || normalized.contains("gemini quota") || source == .geminiReset else { return nil }
            stage = clause.matches(#"\b(?:will|going to) (?:issue a |do a )?reset\b"#) ? .announced : .rollout
        }

        let scope = audience(clause: clause, post: normalized, plans: plans, card: card)
        // Use only time expressions tied to this reset. A second perk may have a separate expiry.
        let scheduled = stage == .announced ? scheduledTime(clause, published: published, reported: delivery) : nil
        let timing: String?
        if clause.contains("after it's done") { timing = "更新完成后，时刻未公布" }
        else if stage == .announced, let range = clause.range(of: #"\b(?:tomorrow|today|within |in (?:the next |\d)|after |by (?:eod|\d)|at \d).*"#, options: .regularExpression) {
            timing = "原帖时间 " + String(clause[range].prefix(90)).trimmingCharacters(in: .whitespaces)
        } else { timing = nil }
        let signature = card ? clause.range(of: action, options: .regularExpression).map {
            String(clause[$0.lowerBound...]).components(separatedBy: "(")[0]
                .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
        } : nil
        return PublicCreditLead(source: source, sourceURL: origin.url, author: origin.author, publishedAt: published,
            stage: stage, scope: scope, deliveryAt: scheduled, timing: timing, mirrorSignature: signature, legacyID: legacyID)
    }

    private static func claudeCard(in clauses: [String]) -> (clause: String, stage: PublicResetStage, scope: String?)? {
        let card = #"(?:reset cards?|(?:free (?:full |limit |weekly |five-hour )?|fable |limit )resets?|resets? to (?:use|apply))"#
        let grant = #"\b(?:give|given|giving|grant(?:ed|ing)?|issu(?:e|ed|ing)|receive[ds]?|gets?)\b[^.!?;]{0,100}?\b"# + card + #"\b"#
        let available = #"\b(?:your|the|these) (?:free |full |fable )?reset(?: card)?s? (?:is|are) (?:available (?:now|today)|now available)\b"#
        guard let clause = clauses.first(where: {
            ($0.matches(grant) || $0.matches(available)) && !$0.hasSuffix("?")
                && !$0.matches(#"\b(?:perhaps|maybe|might|not|never|won't|can't|could)\b|\bno (?:new |free )?resets?\b"#)
        }) else { return nil }

        let ahead = #"\b(?:will|'ll|going to|plan to) (?:start |be )?(?:give|giving|grant(?:ing)?|issu(?:e|ing)|get(?:ting)?|receiv(?:e|ing))\b"#
        let stage: PublicResetStage = clause.matches(ahead) ? .announced : .rollout
        let labels = ["Pro", "Max", "Ultra", "Team Premium", "Team Standard", "Team", "Enterprise"]
        let plan = "(?:" + labels.joined(separator: "|").lowercased() + #")\b"#
        let plans = plan + #"(?:(?:\s*,\s*(?:(?:and|or)\s+)?|\s+(?:and|or)\s+|\s*/\s*)"# + plan + ")*"
        let range = clause.range(of: "\\b" + plans + #"\s+(?:users|subscribers|accounts|plans)\b"#, options: .regularExpression)
            ?? clause.range(of: #"\b(?:for|on) (?:all )?"# + plans, options: .regularExpression)
        let audience = range.map { String(clause[$0]).matches(of: /\b(?:team premium|team standard|pro|max|ultra|team|enterprise)\b/)
            .map { $0.output.capitalized }.joined(separator: "、") }
        let restricted = clause.matches(#"\b(?:except|excluding|eligible|selected|based on|some)\b"#)
        if restricted { return (clause, stage, audience.map { $0 + " · 适用条件见原帖" } ?? "适用条件见原帖") }
        return (clause, stage, audience)
    }

    private static func scheduledTime(_ clause: String, published: Date, reported: Date?) -> Date? {
        if let match = clause.firstMatch(of: /\bin (\d{1,3}) (hours?|minutes?)\b/), let count = Int(match.1), count > 0 {
            return published.addingTimeInterval(Double(count * (match.2.hasPrefix("hour") ? 3_600 : 60)))
        }
        guard clause.matches(#"\b(?:tomorrow|today)\b|\bat \d{1,2}"#),
              !clause.matches(#"\b(?:within|before|until|by)\b"#), let reported, reported >= published else { return nil }
        return reported
    }

    private static func audience(clause: String, post: String, plans: [String], card: Bool) -> String? {
        let labels = card ? ["Free", "Go", "Plus", "Pro", "Business", "Team", "Enterprise", "Edu"] : ["Free", "Plus", "Pro", "Ultra"]
        if clause.matches(#"\b(?:except|excluding|only if|eligible|selected|some of|subset)\b"#) { return "适用条件见原帖" }
        if card, post.contains("to all the chatgpt business teams") { return "Business 团队" }
        let plan = "(?:" + labels.joined(separator: "|").lowercased() + #")\b"#
        let list = #"\b(?:on|for|to)\s+(?:(?:paid|chatgpt|google ai|antigravity|all|both|the)\s+)*"# + plan
            + #"(?:(?:\s*,\s*(?:and\s+)?|\s+(?:and|or)\s+|\s*/\s*)"# + plan + ")*"
        let named: [String] = clause.range(of: list, options: .regularExpression).map { range in
            let audience = String(clause[range])
            return labels.filter { audience.matches("\\b\($0.lowercased())\\b") }
        } ?? []
        let paid = clause.matches(#"\bpaid (?:users|accounts|plans|tiers)\b|\beveryone's paid accounts\b"#)
        let everyone = clause.matches(#"\beveryone(?:'s|s)?\b|\ball (?:antigravity )?(?:users|accounts|plans)\b"#)
        if named.isEmpty && !paid && clause.matches(#"\b(?:everyone|all users) (?:who|with|using|in|on (?!antigravity\b))\b"#) {
            return "适用条件见原帖"
        }
        var audience = named.isEmpty ? (paid ? "付费计划" : (everyone ? "全部用户" : nil)) : named.joined(separator: "、")
        if card && audience == nil {
            let allowed = labels + ["Paid", "Paid plans"]
            let names = plans.compactMap { plan in allowed.first { $0.caseInsensitiveCompare(plan) == .orderedSame } }
            if !names.isEmpty { audience = names.joined(separator: "、") }
        }
        if !card {
            let models = clause.contains("all models") ? "所有模型" :
                ["Gemini", "Argon"].filter { clause.matches("\\b\($0.lowercased())\\b") }.joined(separator: "、")
            if !models.isEmpty { return (audience ?? "计划未说明") + " · " + models }
        }
        return audience
    }
}

private extension String {
    func matches(_ pattern: String) -> Bool { range(of: pattern, options: .regularExpression) != nil }
}

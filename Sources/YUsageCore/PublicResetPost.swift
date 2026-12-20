import Foundation

public enum PublicResetSource: String, CaseIterable, Codable, Sendable {
    case tibo, tiboMirror, usageBar, claudeDevs, varun, geminiReset, curated

    public static let polled: [Self] = [.tibo, .tiboMirror, .claudeDevs, .geminiReset, .curated]

    public var agent: Agent? {
        switch self {
        case .tibo, .tiboMirror, .usageBar: .codex
        case .claudeDevs: .claude
        case .varun, .geminiReset: .antigravity
        case .curated: nil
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
        case .curated: "YUsage 精选"
        }
    }

    public var pageURL: URL {
        switch self {
        case .tibo: URL(string: "https://x.com/thsottiaux")!
        case .tiboMirror: URL(string: "https://bsky.app/profile/thsottiaux-bot.eurosky.social")!
        case .usageBar: URL(string: "https://github.com/abdelrahmanmagdii/usage-tracker#tibo-watch")!
        case .claudeDevs: URL(string: "https://x.com/ClaudeDevs")!
        case .varun: URL(string: "https://x.com/_mohansolo")!
        case .curated: URL(string: "https://github.com/userydev/yusage/tree/feed")!
        case .geminiReset: URL(string: "https://geminireset.com/methodology/")!
        }
    }

    var fxTwitterAuthorID: String? {
        switch self {
        case .tibo: "1953337039510003712"
        case .claudeDevs: "2024518793679294464"
        case .varun: "1086145626633494528"
        case .tiboMirror, .usageBar, .geminiReset, .curated: nil
        }
    }

    public var usesFxTwitter: Bool { fxTwitterAuthorID != nil }

    public var readingMethod: String? {
        if self == .curated { return "维护者发布，覆盖全部 Agent" }
        return usesFxTwitter ? "经 FxTwitter 读取" : nil
    }

    var feedURL: URL {
        switch self {
        case .tibo, .claudeDevs, .varun:
            URL(string: "https://api.fxtwitter.com/2/profile/\(pageURL.lastPathComponent)/statuses?count=20&with_replies=1")!
        case .tiboMirror:
            URL(string: "https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed?actor=thsottiaux-bot.eurosky.social&limit=50")!
        case .usageBar:
            URL(string: "https://raw.githubusercontent.com/abdelrahmanmagdii/usage-tracker/main/data/resets.json")!
        case .curated:
            URL(string: "https://raw.githubusercontent.com/userydev/yusage/feed/resets.json")!
        case .geminiReset:
            URL(string: "https://geminireset.com/feed.xml")!
        }
    }

    var interval: TimeInterval {
        switch self {
        case .tibo, .claudeDevs, .varun, .geminiReset: 1_800
        case .tiboMirror, .curated: 3_600
        case .usageBar: 3_600
        }
    }
}

enum PublicResetStage: String, Codable {
    case announced, rollout
}

public struct PublicCreditLead: Codable, Equatable, Sendable {
    public let source: PublicResetSource
    public internal(set) var sourceURL: URL
    public let author: String
    public let publishedAt: Date
    let stage: PublicResetStage
    public internal(set) var scope: String?
    public internal(set) var deliveryAt: Date?
    public let timing: String?
    let mirrorSignature: String?
    let legacyID: String?

    public let agent: Agent
    public let category: NoticeCategory
    public internal(set) var quote: String?
    var approximate: Bool?
    var timeZone: TimeZone?
    public internal(set) var timeZoneInferred: Bool?
    var aliases: [URL]?
    var curatedID: String?
    public internal(set) var localizedScope: [String: String]?
    public internal(set) var localizedNote: [String: String]?
    public internal(set) var localizedRetraction: [String: String]?
    var calibrated: Bool?
    var followUp: Bool?
    var deliveryIsDeadline: Bool?

    fileprivate static let undisclosedAudience = "适用范围未公布"

    var urls: Set<URL> {
        let accepted = (aliases ?? []).filter { source != .curated || CuratedResetFeed.isMirror($0, for: agent) }
        return Set(accepted).union([sourceURL])
    }
    var retraction: String? { localizedRetraction?.displayText }

    public var isAnnouncement: Bool { stage == .announced }
    var isOriginalLink: Bool { sourceURL.host == "x.com" }
    var noticeID: String { noticeKey(for: sourceURL) }
    var oldNoticeID: String? { followUp == true ? nil : legacyID.map { "public-codex-" + opaqueID($0) } }

    private func noticeKey(for url: URL) -> String {
        "public-\(agent.rawValue)-" + opaqueID(url.absoluteString) + (followUp == true ? "-follow-up" : "")
    }

    func isTimely(at now: Date) -> Bool {
        guard publishedAt <= now else { return false }
        if isAnnouncement, let deliveryAt {
            return deliveryAt >= now.addingTimeInterval(-86_400) && deliveryAt <= now.addingTimeInterval(14 * 86_400)
        }
        return now.timeIntervalSince(publishedAt) <= 72 * 3600
    }

    func samePost(as other: Self) -> Bool {
        (followUp == true) == (other.followUp == true) && sharesPostURL(with: other)
    }

    func sharesPostURL(with other: Self) -> Bool {
        guard agent == other.agent else { return false }
        return !urls.isDisjoint(with: other.urls) && !conflictsWithOriginal(of: other)
    }

    var originalIDs: Set<String> { Set(urls.filter { $0.host == "x.com" }.map(\.lastPathComponent)) }

    func conflictsWithOriginal(of other: Self) -> Bool {
        originalIDs.union(other.originalIDs).count > 1
    }

    func resemblesMirror(of other: Self) -> Bool {
        guard agent == other.agent, source != .curated, other.source != .curated,
              isOriginalLink != other.isOriginalLink, category == other.category, stage == other.stage else { return false }
        let delay = abs(publishedAt.timeIntervalSince(other.publishedAt))
        if delay <= 2, let mirrorSignature, mirrorSignature == other.mirrorSignature { return true }
        return delay <= 7200 && source != other.source && keywordSignature != nil && keywordSignature == other.keywordSignature
    }

    private var keywordSignature: String? {
        guard let mirrorSignature else { return nil }
        // Ignore word order and articles in a relay, retaining times, qualifiers, plans and model names.
        let stopWords: Set<Substring> = ["a", "an", "the", "is", "are", "at", "on", "for", "to", "and"]
        let words = mirrorSignature.split(separator: " ").filter { !stopWords.contains($0) }
        return words.isEmpty ? nil : words.sorted().joined(separator: " ")
    }

    var identityKeys: [String] {
        var keys = urls.map { noticeKey(for: $0) }
        if let oldNoticeID { keys.append(oldNoticeID) }
        if let curatedID { keys.append("curated-\(agent.rawValue)-" + opaqueID(curatedID)) }
        return keys
    }

    func merged(with old: Self?) -> Self {
        guard let old else { return self }
        let preferOld: Bool
        if source == .curated || old.source == .curated {
            preferOld = source != .curated
        } else {
            preferOld = old.isOriginalLink != isOriginalLink ? old.isOriginalLink
                : old.source != source && (old.source.usesFxTwitter || old.source == .tiboMirror)
        }
        var best = preferOld ? old : self
        let other = preferOld ? self : old
        if best.source != .curated {
            let links = best.urls.union(other.urls).subtracting([best.sourceURL]).sorted { $0.absoluteString < $1.absoluteString }
            best.aliases = links.isEmpty ? nil : links
        }
        if best.deliveryAt != nil && best.deliveryAt == other.deliveryAt {
            best.deliveryIsDeadline = best.deliveryIsDeadline ?? other.deliveryIsDeadline
        }
        if best.source == .curated {
            if old.calibrated == true || best.deliveryAt != other.deliveryAt || best.scope != other.scope
                || best.timeZone != other.timeZone || (best.approximate ?? false) != (other.approximate ?? false) {
                best.calibrated = true
            }
            best.quote = best.quote ?? other.quote
        } else if best.stage == other.stage {
            if best.deliveryAt == nil {
                best.deliveryAt = other.deliveryAt
                best.timeZone = other.timeZone
                best.timeZoneInferred = other.timeZoneInferred
                best.approximate = other.approximate
                best.deliveryIsDeadline = other.deliveryIsDeadline
            }
            best.scope = best.scope ?? other.scope
        }
        return best
    }

    public var hasLimitedAudience: Bool {
        // A model qualifier describes what was reset, independently of the audience.
        if scope == Self.undisclosedAudience { return false }
        if scope?.contains("适用条件见原帖") == true { return true }
        let audience = scope?.components(separatedBy: " · ").first?.lowercased()
        let unrestricted = ["全部用户", "所有用户", "all users", "everyone", "all plans", "所有模型", "gemini", "argon", "gemini、argon"]
        return audience.map { !unrestricted.contains($0) } ?? false
    }

    public var quotaTitle: String {
        if scope == Self.undisclosedAudience {
            return isAnnouncement ? "计划重置额度" : "额度已重置"
        }
        if hasLimitedAudience {
            return isAnnouncement ? "计划重置部分用户额度" : "部分用户额度已重置"
        }
        return isAnnouncement ? "计划全员重置" : "全员额度已重置"
    }

    func notice(id: String, observedAt: Date) -> UsageNotice {
        let subject = category == .quotaReset ? quotaTitle : (isAnnouncement ? "重置卡发放预告" : "重置卡发放公告")
        let body = [author.isEmpty ? nil : "@\(author)", scope, localizedNote?.displayText ?? defaultNote]
            .compactMap { $0 }.joined(separator: " · ")
        return UsageNotice(id: id, agent: agent, kind: .announcement, title: "\(agent.name) \(subject)", body: body,
                           observedAt: observedAt, sourceURL: sourceURL, publication: self)
    }

    var defaultNote: String { category == .quotaReset ? "以本机额度读数为准" : "到账以账户库存为准" }
}

// The old format stored provider identity in the source enum and had no explicit category.
extension PublicCreditLead {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let source = try c.decode(PublicResetSource.self, forKey: .source)
        guard let agent = try c.decodeIfPresent(Agent.self, forKey: .agent) ?? source.agent else {
            throw DecodingError.keyNotFound(CodingKeys.agent, .init(codingPath: c.codingPath, debugDescription: "Missing curated agent"))
        }
        let author = try c.decode(String.self, forKey: .author)
        let quote = try c.decodeIfPresent(String.self, forKey: .quote)
        self.init(source: source, sourceURL: try c.decode(URL.self, forKey: .sourceURL),
                  author: source == .curated ? CuratedResetFeed.cleanAuthor(author) : author, publishedAt: try c.decode(Date.self, forKey: .publishedAt),
                  stage: try c.decode(PublicResetStage.self, forKey: .stage), scope: try c.decodeIfPresent(String.self, forKey: .scope),
                  deliveryAt: try c.decodeIfPresent(Date.self, forKey: .deliveryAt), timing: try c.decodeIfPresent(String.self, forKey: .timing),
                  mirrorSignature: try c.decodeIfPresent(String.self, forKey: .mirrorSignature), legacyID: try c.decodeIfPresent(String.self, forKey: .legacyID),
                  agent: agent, category: try c.decodeIfPresent(NoticeCategory.self, forKey: .category) ?? (agent == .antigravity ? .quotaReset : .cardAnnouncement),
                  quote: source == .curated ? quote.map(CuratedResetFeed.cleanText) : quote, approximate: try c.decodeIfPresent(Bool.self, forKey: .approximate),
                  timeZone: try c.decodeIfPresent(TimeZone.self, forKey: .timeZone), timeZoneInferred: try c.decodeIfPresent(Bool.self, forKey: .timeZoneInferred),
                  aliases: try c.decodeIfPresent([URL].self, forKey: .aliases),
                  curatedID: try c.decodeIfPresent(String.self, forKey: .curatedID), localizedScope: try c.decodeIfPresent([String: String].self, forKey: .localizedScope),
                  localizedNote: try c.decodeIfPresent([String: String].self, forKey: .localizedNote),
                  localizedRetraction: try c.decodeIfPresent([String: String].self, forKey: .localizedRetraction),
                  calibrated: try c.decodeIfPresent(Bool.self, forKey: .calibrated), followUp: try c.decodeIfPresent(Bool.self, forKey: .followUp),
                  deliveryIsDeadline: try c.decodeIfPresent(Bool.self, forKey: .deliveryIsDeadline))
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

    static func validPostTime(_ url: URL, published: Date) -> Bool {
        guard url.host == "x.com" else { return true }
        guard let id = Int64(url.lastPathComponent), id > 0, String(id) == url.lastPathComponent else { return false }
        let difference = abs(published.timeIntervalSince1970 - Double((id >> 22) + 1_288_834_974_657) / 1000)
        return difference < 2
    }

    static func parse(source: PublicResetSource, url: URL, text: String, published: Date,
                      delivery: Date? = nil, plans: [String] = [], legacyID: String? = nil) -> PublicCreditLead? {
        parsePost(source: source, url: url, text: text, published: published,
                  delivery: delivery, plans: plans, legacyID: legacyID).first
    }

    static func parsePost(source: PublicResetSource, url: URL, text: String, published: Date,
                          delivery: Date? = nil, plans: [String] = [], legacyID: String? = nil,
                          referencedPreview: PublicCreditLead? = nil) -> [PublicCreditLead] {
        guard let agent = source.agent, let origin = origin(url, agent: agent),
              validPostTime(origin.url, published: published), text.utf8.count <= 32_000 else { return [] }
        let post = text.lowercased().replacingOccurrences(of: "’", with: "'")
        // A billing correction can mention a compensatory card in a later paragraph (or relay part).
        if agent == .codex, post.matches(#"\b(?:billing (?:mistake|correction|error)|reach your limits \d+% faster|charge you for the difference on past usage)\b"#) { return [] }
        let sentences = text.matches(of: /(?:\d\.(?=\d)|[^.!?\n])+[.!?]?/).map { sentence in
            let quote = String(sentence.output).trimmingCharacters(in: .whitespacesAndNewlines)
            let clause = quote.lowercased().replacingOccurrences(of: "’", with: "'")
            let landing = agent == .codex && isStatement(clause) ? PublicResetTime.landingSchedule(clause, published: published) : nil
            return (quote: quote, clause: clause, landing: landing)
        }
        let nextReset = agent == .codex ? sentences.firstIndex {
            $0.landing != nil || (isStatement($0.clause) && $0.clause.matches(resetAgain))
        } : nil
        var leads: [PublicCreditLead] = []
        for (index, sentence) in sentences.enumerated() {
            let clause = sentence.clause
            let schedulesAnother = index == nextReset
            guard leads.isEmpty || schedulesAnother, isStatement(clause) else { continue }
            let anotherFollows = nextReset.map { $0 > index } == true
            let confirmation = agent == .codex ? tiboConfirmation(in: clause, hasPreview: referencedPreview != nil,
                                                                 anotherFollows: anotherFollows) : nil
            let classification: (NoticeCategory, PublicResetStage, String)?
            if let confirmation {
                let category = confirmation.contextual ? referencedPreview?.category ?? .quotaReset : .quotaReset
                classification = (category, .rollout, confirmation.action)
            } else if sentence.landing != nil {
                classification = (.quotaReset, .announced, #"\breset\b"#)
            } else if schedulesAnother {
                classification = (.quotaReset, .announced, #"\breset again\b"#)
            } else {
                classification = classify(clause: clause, post: post, agent: agent, source: source)
            }
            guard let classification else { continue }
            let (category, stage, action) = classification
            let actionRange = clause.range(of: action, options: .regularExpression)
            let resetEnd = actionRange?.upperBound ?? clause.firstMatch(of: /\breset(?:s|ting)?\b/)?.range.upperBound
            let time = stage == .announced ? sentence.landing ?? PublicResetTime.parse(clause, published: published, reported: delivery,
                inferPacific: category == .quotaReset, afterAction: resetEnd) : nil
            let context = confirmation?.contextual == true ? referencedPreview : nil
            let scope = agent == .claude && category == .cardAnnouncement ? claudeCard(in: [clause])?.scope :
                audience(clause: clause, post: post, plans: plans, agent: agent) ?? context?.scope
                ?? (sentence.landing != nil ? PublicCreditLead.undisclosedAudience : nil)
            let deadline = /\b(?:use|apply) it(?: any ?time)? (?:before|until|by) ([a-z]+ \d{1,2} at \d{1,2}(?::\d{2})?\s*[ap]m (?:pt|pst|pdt|utc))\b/.ignoresCase()
            let timing: String?
            if agent == .claude, category == .cardAnnouncement, let match = text.firstMatch(of: deadline) {
                timing = "使用截止 " + match.1
            } else if clause.contains("after it's done") {
                timing = "更新完成后，时刻未公布"
            } else if stage == .announced, let range = clause.range(of: #"\b(?:tomorrow|today|within |in (?:the next |\d)|after |by (?:eod|\d)|at \d).*"#, options: .regularExpression) {
                timing = "原帖时间 " + String(clause[range].prefix(90))
            } else { timing = nil }
            let start = actionRange?.lowerBound ?? clause.startIndex
            let signature = clause[start...].prefix(while: { $0 != "(" })
                .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
            var quote = sentence.quote
            if schedulesAnother, sentence.landing == nil, let following = sentences.dropFirst(index + 1).first,
               following.clause.matches(#"\b(?:eod|end of (?:the )?day)\b"#) {
                quote += " " + following.quote
            }
            leads.append(PublicCreditLead(source: source, sourceURL: origin.url, author: origin.author, publishedAt: published,
                stage: stage, scope: scope, deliveryAt: time?.date, timing: timing, mirrorSignature: signature,
                legacyID: legacyID, agent: agent, category: category, quote: String(quote.prefix(200)),
                approximate: time?.approximate, timeZone: time?.zone, timeZoneInferred: time?.inferredZone == true ? true : nil,
                followUp: leads.isEmpty ? nil : true, deliveryIsDeadline: time?.isDeadline == true ? true : nil))
            if stage != .rollout || !anotherFollows { break }
        }
        return leads
    }

    private static let resetAgain = #"^(?:(?:today|tomorrow|tonight),?\s+we(?:'ll| will)? reset again|we(?:'ll| will)? reset again (?:today|tomorrow|tonight|by (?:eod|end of day)|in \d+ (?:hours?|minutes?)))(?:[.!]?$|\s+(?:at |by |around |in ).+)$"#

    private static func isStatement(_ clause: String) -> Bool {
        !clause.hasSuffix("?") &&
            !clause.matches(#"\b(?:perhaps|maybe|hopefully|might|hypothetically|if|wish|could|not|never|won't|can't|isn't|aren't|didn't|haven't|hasn't|would|without)\b|\bno (?:more |new |extra |free )?(?:global|full|banked|saved|resets?|plans)\b"#)
    }

    private static func tiboConfirmation(in clause: String, hasPreview: Bool, anotherFollows: Bool)
        -> (action: String, contextual: Bool)? {
        let text = clause.replacingOccurrences(of: #"^@thsottiaux\s+"#, with: "", options: .regularExpression)
        guard !text.matches(#"\b(?:as soon as|when|once|until|before|will|tomorrow|every|each|automatically|normally|routine|in settings|test account|my account)\b"#)
        else { return nil }
        let explicit = #"(?:^|\bconfirm(?:ed|s)(?: that)? )(?:(?:the|our) )?(?:(?:codex|global|full|quota|usage|rate limit) )*resets? (?:(?:is|are|has(?: been)?|have(?: been)?) )?(?:(?:now|all|fully) )?(?:done|complete[d]?|propagated|live)\b"#
        if text.matches(explicit) { return (explicit, false) }
        let limits = #"^(?:(?:the|our|codex) )*(?:usage(?: limits)?|quotas?|(?:rate )?limits?) (?:has|have) (?:just )?been reset\b"#
        if text.matches(limits) { return (limits, false) }
        let propagation = #"^(?:it )?took [^.!?]{1,60} to propagate, but (?:it(?:'s| is) )?all done[.!]?$"#
        if (hasPreview || anotherFollows) && text.matches(propagation) { return (propagation, true) }
        let short = #"^(?:(?:and )?(?:it(?:'s| is) )?)?(?:all (?:done|propagated)|fully propagated|done(?: and dusted)?)[.!]?$"#
        return hasPreview && text.matches(short) ? (short, true) : nil
    }

    private static func classify(clause: String, post: String, agent: Agent, source: PublicResetSource)
        -> (NoticeCategory, PublicResetStage, String)? {
        let banked = #"\b(?:banked|saved) resets?\b"#
        let future = #"\b(?:will|we'll|tomorrow|tonight|coming|incoming|soon|landing|going to|plan to|on (?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)|in \d+ (?:hours?|minutes?))\b"#
        let isBanked = agent == .codex && clause.matches(banked)
        let hasSchedule = clause.matches(future) || PublicResetTime.containsClock(in: clause, requiresMeridiem: isBanked)
            || clause.matches(#"\btoday\b"#)
        if isBanked {
            if clause.matches(#"\b(?:will|'ll|adding|loading|coming|incoming|giving|going to|landing|issuing|tomorrow)\b"#)
                && !clause.matches(#"\b(?:has been|is now|already) (?:activated|issued|granted|live|online)\b"#) {
                return (.cardAnnouncement, .announced, banked)
            }
            if clause.matches(#"\b(?:online|activated|issued|landed|live|shipped|granted|added)\b|\bwe have\b"#) {
                return (.cardAnnouncement, .rollout, banked)
            }
            return (hasSchedule || clause.matches(#"\blands?\b"#)) ? (.cardAnnouncement, .announced, banked) : nil
        }
        if agent == .claude, let card = claudeCard(in: [clause]) {
            return (.cardAnnouncement, card.stage, #"\b(?:give|given|giving|grant|reset)\b"#)
        }
        guard !clause.matches(#"\b(?:every|each) (?:\d+ |five |few )?(?:hours?|days?|weeks?|months?)\b|\b(?:normally|regularly|automatically|routine)\b"#)
        else { return nil }
        guard !clause.matches(#"\b(?:you can|how to|in settings|to reset your)\b"#) else { return nil }
        let subjectless = #"^(?:will|going to) (?:issue a reset|reset (?:the )?(?:gemini |antigravity )?(?:quotas?|usage|(?:rate )?limits?))\b"#
        let implicitPromise = clause.matches(subjectless) || PublicResetTime.isShortSchedule(clause)
        let official = clause.matches(#"\b(?:we|global|everyone's|for (?:everyone|all))\b"#) || implicitPromise
        guard official else { return nil }
        // Isolate the main assertion before looking for a completion attached to the reset.
        let main = clause.replacingOccurrences(of: #"\b(?:as soon as|when|once|after|until|before)\b[^,;]*"#,
                                               with: " ", options: .regularExpression)
        let resetNoun = #"(?:(?:a|the|our) )?(?:(?:global|full|quota|usage|rate limit) )*reset"#
        let target = #"(?:(?:everyone's|all|the|our|your) )*(?:usage|quotas?|(?:rate )?limits?)"#
        let completion = #"\b(?:completed "# + resetNoun + "|" + resetNoun + #" (?:is )?(?:done|complete|live)|(?:we've|we have|just) (?:just )?reset (?:the )?"# + target + "|" + target + #" (?:has|have) been reset)\b"#
        let assertions = main.replacingOccurrences(of: #"\b(?:and|but|while|because|whereas)\b|[,;]"#,
                                                   with: "\n", options: .regularExpression).components(separatedBy: "\n")
        let quotaAction = #"\b(?:reset(?:ting)? (?:the |everyone's )?(?:usage|quotas?|(?:rate )?limits?)|(?:global|quota|usage|rate limit) reset|(?:usage|quotas?|limits) (?:has|have) been reset)\b"#
        let quotaAssertions = assertions.filter { $0.matches(quotaAction) }
        let relevant = quotaAssertions.isEmpty ? assertions.filter { $0.matches(#"\breset(?:s|ting)?\b"#) } : quotaAssertions
        let completed = relevant.contains { $0.matches(completion) }
        let explicitPromise = #"\b(?:will|we'll|going to|plan to) (?:issue a |do a |perform a )?(?:global |quota )?reset\b"#
        let planned = relevant.contains { $0.matches(explicitPromise) || ($0.matches(future) && !$0.matches(completion)) }
        let quotaStage: PublicResetStage = planned || (hasSchedule && !completed) ? .announced : .rollout
        if agent == .antigravity {
            let action = #"\b(?:(?:will|we'll|going to) (?:issue a |do a )?reset|(?:we(?:'ve| have)? (?:just |also )?|we're (?:also )?)reset(?:ting)?|gone ahead and reset|resetting|reset everyone|rolled out quota resets|global (?:quota )?reset)\b"#
            guard clause.matches(action) || completed, post.matches(#"\b(?:quotas?|rate limits?)\b"#) || implicitPromise,
                  !post.matches(#"\bgemini (?:cli|api)\b"#), clause.matches(#"\b(?:quotas?|rate limits?|(?:issue|do) a reset)\b"#),
                  post.matches(#"\b(?:antigravity|agy|gemini quota)\b"#) || source == .geminiReset || implicitPromise else { return nil }
            return (.quotaReset, quotaStage, action)
        }
        guard !clause.matches(#"\b(?:daily|weekly|monthly)\b"#) else { return nil }
        let strong = #"\b(?:issue a reset|(?:global|full|everyone's|all users'?) (?:usage |quota |rate limit )?reset|reset(?:ting)? (?:everyone's )?(?:usage|limits|rate limits|quotas?)|(?:limits|usage) (?:have been|will be|are being) reset for (?:everyone|all))\b"#
        guard clause.matches(strong) || completed || implicitPromise,
              completed || hasSchedule || main.matches(#"\b(?:for (?:everyone|all)|everyone's|all users|now|resetting|reset (?:usage|limits|rate limits|quotas?)|have been|are being)\b"#)
        else { return nil }
        return (.quotaReset, quotaStage, strong)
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

    private static func audience(clause: String, post: String, plans: [String], agent: Agent) -> String? {
        let card = agent != .antigravity
        let labels: [String] = switch agent {
        case .claude: ["Free", "Pro", "Max", "Ultra", "Team", "Enterprise"]
        case .antigravity: ["Free", "Plus", "Pro", "Ultra"]
        default: ["Free", "Go", "Plus", "Pro", "Business", "Team", "Enterprise", "Edu"]
        }
        if clause.matches(#"\b(?:except|excluding|only if|eligible|select(?:ed)?|some|subset|a small group|a few|certain|beta)\b"#) { return "适用条件见原帖" }
        if card, post.contains("to all the chatgpt business teams") { return "Business 团队" }
        let plan = "(?:" + labels.joined(separator: "|").lowercased() + #")\b"#
        let list = #"\b(?:on|for|to)\s+(?:(?:paid|chatgpt|google ai|antigravity|all|both|the)\s+)*"# + plan
            + #"(?:(?:\s*,\s*(?:and\s+)?|\s+(?:and|or)\s+|\s*/\s*)"# + plan + ")*"
        let planUsers = #"\b"# + plan + #"(?:(?:\s*,\s*|\s+(?:and|or)\s+|\s*/\s*)"# + plan + #")*\s+(?:users|subscribers|accounts|plans)\b"#
        let planRange = clause.range(of: list, options: .regularExpression) ?? clause.range(of: planUsers, options: .regularExpression)
        let named: [String] = planRange.map { range in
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
            if !models.isEmpty { return audience.map { $0 + " · " + models } ?? models }
        }
        return audience
    }
}

private extension String {
    func matches(_ pattern: String) -> Bool { range(of: pattern, options: .regularExpression) != nil }
}

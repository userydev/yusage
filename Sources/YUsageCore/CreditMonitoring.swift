import Foundation

public struct CreditGrant: Codable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let grantedAt: Date
    public let expiresAt: Date?

    public init(id: String, title: String, grantedAt: Date, expiresAt: Date?) {
        self.id = id
        self.title = title
        self.grantedAt = grantedAt
        self.expiresAt = expiresAt
    }
}

public enum CreditValue: Codable, Sendable {
    case inventory(count: Int, grants: [CreditGrant]?)
    case balance(Double, unit: String)
}

public struct ScheduledCredit: Codable, Sendable {
    public let id: String
    public let quantity: Int
    public let startsAt: Date
    public let expiresAt: Date?
}

public struct CreditInventoryExpiration: Codable, Sendable {
    public let quantity: Int
    public let expiresAt: Date

    public init(quantity: Int, expiresAt: Date) {
        self.quantity = quantity
        self.expiresAt = expiresAt
    }
}

public struct CalendarCreditExpiration: Codable, Hashable, Sendable {
    public let agent: Agent
    public let time: Date
    public let quantity: Int?
    public let scheduled: Bool
}

public struct CreditReading: Codable, Sendable {
    public let agent: Agent
    public let source: String
    public let account: String
    public let capturedAt: Date
    public let value: CreditValue
    public let scheduled: [ScheduledCredit]?
    private let inventoryExpiry: Date?
    private let inventoryExpirations: [CreditInventoryExpiration]?

    public init(agent: Agent, source: String, account: String, capturedAt: Date, value: CreditValue,
                scheduled: [ScheduledCredit]? = nil, inventoryExpiry: Date? = nil,
                inventoryExpirations: [CreditInventoryExpiration]? = nil) {
        self.agent = agent
        self.source = source
        self.account = account
        self.capturedAt = capturedAt
        self.value = value
        self.scheduled = scheduled
        self.inventoryExpiry = inventoryExpiry
        self.inventoryExpirations = inventoryExpirations
    }

    public var availableCount: Int? {
        if case let .inventory(count, _) = value { return count }
        return nil
    }

    public var earliestExpiry: Date? {
        guard case let .inventory(_, grants) = value else { return nil }
        return grants?.compactMap(\.expiresAt).min() ?? inventoryExpirations?.map(\.expiresAt).min() ?? inventoryExpiry
    }

    fileprivate var calendarExpirations: [CalendarCreditExpiration] {
        guard case let .inventory(count, grants) = value else { return [] }
        var available: [Date: Int] = [:]
        var seen: Set<String> = []
        if count > 0 {
            for grant in grants ?? [] {
                if let time = grant.expiresAt, seen.insert(grant.id).inserted {
                    available[time, default: 0] += 1
                }
            }
            for batch in inventoryExpirations ?? [] where batch.quantity > 0 {
                available[batch.expiresAt, default: 0] += batch.quantity
            }
        }
        var result = available.map { CalendarCreditExpiration(agent: agent, time: $0.key, quantity: $0.value, scheduled: false) }
        if count > 0, available.isEmpty, let time = inventoryExpiry {
            result.append(CalendarCreditExpiration(agent: agent, time: time, quantity: nil, scheduled: false))
        }

        var pending: [Date: Int] = [:]
        seen.removeAll()
        for batch in scheduled ?? [] where batch.quantity > 0 {
            if let time = batch.expiresAt, time > batch.startsAt, seen.insert(batch.id).inserted {
                pending[time, default: 0] += batch.quantity
            }
        }
        result += pending.map { CalendarCreditExpiration(agent: agent, time: $0.key, quantity: $0.value, scheduled: true) }
        return result
    }
}

public struct CreditAnnouncement: Codable, Identifiable, Sendable {
    public let id: String
    public let agent: Agent
    public let title: String
    public let sourceURL: URL
    public let opensAt: Date
    public let closesAt: Date?
    public let eligibility: String

    public init(id: String, agent: Agent, title: String, sourceURL: URL, opensAt: Date, closesAt: Date?, eligibility: String) {
        self.id = id
        self.agent = agent
        self.title = title
        self.sourceURL = sourceURL
        self.opensAt = opensAt
        self.closesAt = closesAt
        self.eligibility = eligibility
    }

    public var isSupported: Bool {
        let hosts: [String] = switch agent {
        case .codex: ["openai.com", "help.openai.com", "learn.chatgpt.com", "developers.openai.com"]
        case .claude: ["anthropic.com", "www.anthropic.com", "claude.com", "support.claude.com", "code.claude.com"]
        case .antigravity: ["antigravity.google", "support.google.com", "blog.google", "one.google.com"]
        case .cursor: ["cursor.com"]
        case .grok: ["x.ai", "docs.x.ai", "grok.com"]
        case .opencode: ["opencode.ai"]
        case .kimi: ["kimi.com", "moonshot.ai"]
        case .copilot: ["github.com", "github.blog"]
        case .deepseek: ["deepseek.com"]
        }
        return sourceURL.scheme == "https" && hosts.contains(sourceURL.host ?? "")
            && sourceURL.user == nil && sourceURL.password == nil && sourceURL.query == nil && sourceURL.port == nil
            && !id.isEmpty && id.count <= 160 && !title.isEmpty && title.count <= 160
            && !eligibility.isEmpty && eligibility.count <= 360
            && (closesAt.map { $0 >= opensAt } ?? true)
    }

    fileprivate var noticeID: String { "offer-" + opaqueID("\(agent.rawValue):\(id)") }
}

public enum NoticeKind: String, Codable, Sendable {
    case reset, arrival, announcement
}

public enum NoticeDetails: Codable, Sendable {
    case quotaReset([CalendarReset])
    case scheduled(quantity: Int, startsAt: Date)
    case grant(title: String, expiresAt: Date?)
    case inventoryIncrease(quantity: Int)
    case announcement(title: String, opensAt: Date, eligibility: String)
}

public struct UsageNotice: Codable, Identifiable, Sendable {
    public let id: String
    public let agent: Agent
    public let kind: NoticeKind
    public let title: String
    public let body: String
    public let observedAt: Date
    public let sourceURL: URL?
    public let publication: PublicCreditLead?
    public let details: NoticeDetails?

    public init(id: String, agent: Agent, kind: NoticeKind, title: String, body: String, observedAt: Date, sourceURL: URL? = nil,
                publication: PublicCreditLead? = nil, details: NoticeDetails? = nil) {
        self.id = id
        self.agent = agent
        self.kind = kind
        self.title = title
        self.body = body
        self.observedAt = observedAt
        self.sourceURL = sourceURL
        self.publication = publication
        self.details = details
    }
}

public struct CreditLedger: Codable, Sendable {
    public private(set) var readings: [Agent: CreditReading] = [:]
    public private(set) var activity: [UsageNotice] = []
    public private(set) var unread: Set<String> = []
    private var seenGrants: [String: Date] = [:]
    private var seenAnnouncements: [String: Date] = [:]
    private var pastExpirations: Set<CalendarCreditExpiration>?

    public init() {}

    public func calendarExpirations() -> [CalendarCreditExpiration] {
        (pastExpirations ?? []).union(readings.values.flatMap(\.calendarExpirations)).sorted {
            ($0.time, $0.agent.rawValue, $0.scheduled ? 1 : 0, $0.quantity ?? 0) <
            ($1.time, $1.agent.rawValue, $1.scheduled ? 1 : 0, $1.quantity ?? 0)
        }
    }

    private mutating func archiveExpirations(before reading: CreditReading, previous: CreditReading?) {
        guard let previous else { return }
        let cutoff = reading.capturedAt.addingTimeInterval(-366 * 86_400)
        if previous.account == reading.account && previous.source == reading.source {
            let elapsed = previous.calendarExpirations.filter {
                $0.time > previous.capturedAt && $0.time <= reading.capturedAt && $0.time >= cutoff
            }
            if !elapsed.isEmpty {
                pastExpirations = (pastExpirations ?? []).union(elapsed)
            }
            pastExpirations = pastExpirations?.filter { $0.time >= cutoff }
        } else {
            pastExpirations = pastExpirations?.filter { $0.agent != reading.agent && $0.time >= cutoff }
        }
    }

    public mutating func record(_ reading: CreditReading) -> [UsageNotice] {
        let old = readings[reading.agent]
        if old?.source == reading.source, old?.account == reading.account,
           let previousDate = old?.capturedAt, previousDate >= reading.capturedAt { return [] }
        archiveExpirations(before: reading, previous: old)
        readings[reading.agent] = reading
        guard case let .inventory(count, possibleGrants) = reading.value else { return [] }
        let grants = possibleGrants ?? []
        let cutoff = reading.capturedAt.addingTimeInterval(-60 * 86_400)
        seenGrants = seenGrants.filter { $0.value >= cutoff }
        let prefix = [reading.agent.rawValue, reading.source, reading.account].joined(separator: ":")
        let baseline = old.flatMap { $0.account == reading.account && $0.source == reading.source ? $0.capturedAt : nil }
        var notices: [UsageNotice] = []
        for grant in reading.scheduled ?? [] where grant.startsAt > reading.capturedAt {
            let key = "scheduled-" + opaqueID(prefix + ":" + grant.id)
            guard seenAnnouncements[key] == nil else { continue }
            seenAnnouncements[key] = grant.startsAt
            notices.append(UsageNotice(id: key, agent: reading.agent, kind: .announcement,
                title: "\(reading.agent.name) 重置卡待生效",
                body: "账户显示 \(grant.quantity) 张，\(grant.startsAt.formatted(date: .abbreviated, time: .shortened)) 起可用",
                observedAt: reading.capturedAt, details: .scheduled(quantity: grant.quantity, startsAt: grant.startsAt)))
        }
        for grant in grants {
            let key = "grant-" + opaqueID(prefix + ":" + grant.id)
            guard seenGrants[key] == nil else { continue }
            seenGrants[key] = reading.capturedAt
            guard let baseline, grant.grantedAt > baseline,
                  grant.grantedAt <= reading.capturedAt,
                  grant.expiresAt.map({ $0 > reading.capturedAt }) ?? true else { continue }
            let expires = grant.expiresAt.map { "，到期 \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""
            notices.append(UsageNotice(
                id: key, agent: reading.agent, kind: .arrival, title: "\(reading.agent.name) 重置卡到账",
                body: grant.title + expires, observedAt: reading.capturedAt,
                details: .grant(title: grant.title, expiresAt: grant.expiresAt)
            ))
        }
        if !notices.contains(where: { $0.kind == .arrival }), grants.count < count, let baseline,
           let oldCount = old?.availableCount, count > oldCount, !reading.account.hasPrefix("local-") {
            let key = "inventory-" + opaqueID(prefix + ":" + String(Int(baseline.timeIntervalSince1970)) + ":" + String(count))
            notices.append(UsageNotice(id: key, agent: reading.agent, kind: .arrival,
                title: "\(reading.agent.name) 可用重置卡增加",
                body: "比上次多 \(count - oldCount) 张，账户尚未返回完整明细", observedAt: reading.capturedAt,
                details: .inventoryIncrease(quantity: count - oldCount)))
        }
        append(notices)
        return notices
    }

    public mutating func record(_ announcements: [CreditAnnouncement], now: Date) -> [UsageNotice] {
        var notices: [UsageNotice] = []
        for item in announcements where item.isSupported && item.opensAt > now {
            let key = item.noticeID
            guard seenAnnouncements[key] == nil else { continue }
            seenAnnouncements[key] = item.opensAt
            notices.append(UsageNotice(
                id: key, agent: item.agent, kind: .announcement, title: "\(item.agent.name) 发放预告",
                body: "\(item.title) · \(item.opensAt.formatted(date: .abbreviated, time: .shortened)) 起 · \(item.eligibility)",
                observedAt: now, sourceURL: item.sourceURL,
                details: .announcement(title: item.title, opensAt: item.opensAt, eligibility: item.eligibility)
            ))
        }
        seenAnnouncements = seenAnnouncements.filter { $0.value > now.addingTimeInterval(-90 * 86_400) }
        append(notices)
        return notices
    }

    public mutating func markRead(agent: Agent) {
        for item in activity where item.agent == agent { unread.remove(item.id) }
    }

    public mutating func record(_ leads: [PublicCreditLead], now: Date) -> [UsageNotice] {
        var added: Set<String> = []
        for lead in leads where lead.isTimely(at: now) {
            let index = activity.firstIndex { item in
                guard item.agent == lead.agent, item.kind == .announcement else { return false }
                if let post = item.publication { return post.samePost(as: lead) }
                // Earlier versions only stored the UsageBar URL and keyed its original publication date.
                guard item.id.hasPrefix("public-codex-"), let url = item.sourceURL else { return false }
                if url == lead.sourceURL || item.id == lead.oldNoticeID { return true }
                return lead.isOriginalLink && url.host == "bsky.app" && seenAnnouncements[item.id] == lead.publishedAt
            }
            let old = index.map { activity[$0] }
            let retention = max(lead.publishedAt, lead.deliveryAt ?? .distantPast)
            let known = seenAnnouncements[lead.noticeID] != nil
                || lead.oldNoticeID.flatMap { seenAnnouncements[$0] } != nil
                || lead.hasSeenMirror(in: seenAnnouncements)
            seenAnnouncements[lead.noticeID] = retention
            if let alias = lead.mirrorKey { seenAnnouncements[alias] = retention }
            if let legacy = lead.oldNoticeID { seenAnnouncements[legacy] = retention }
            if let index, let old {
                let preferred = lead.merged(with: old.publication)
                if preferred != old.publication {
                    activity[index] = preferred.notice(id: old.id, observedAt: old.observedAt)
                }
            } else if !known {
                let notice = lead.notice(id: lead.noticeID, observedAt: now)
                activity.append(notice)
                added.insert(notice.id)
            }
        }
        let notices = activity.filter { added.contains($0.id) }.sorted {
            ($0.publication?.publishedAt ?? $0.observedAt) > ($1.publication?.publishedAt ?? $1.observedAt)
        }
        activity.removeAll { added.contains($0.id) }
        append(notices)
        seenAnnouncements = seenAnnouncements.filter { $0.value > now.addingTimeInterval(-90 * 86_400) }
        return notices
    }

    public func hasUnread(agent: Agent) -> Bool {
        activity.contains { $0.agent == agent && unread.contains($0.id) }
    }

    private mutating func append(_ notices: [UsageNotice]) {
        guard !notices.isEmpty else { return }
        activity = Array((notices + activity).prefix(80))
        unread.formUnion(notices.map(\.id))
        unread.formIntersection(activity.map(\.id))
    }
}

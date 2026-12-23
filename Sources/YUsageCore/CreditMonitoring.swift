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

    public func availableCount(at now: Date) -> Int? {
        guard case let .inventory(count, grants) = value else { return nil }
        let elapsed = grants?.lazy.filter { $0.expiresAt.map { $0 <= now } ?? false }.count ?? 0
        return max(0, count - elapsed)
    }

    public func nextExpiry(at now: Date) -> Date? {
        calendarExpirations.lazy.filter { !$0.scheduled && $0.time > now }.map(\.time).min()
    }

    public var earliestExpiry: Date? {
        guard case let .inventory(_, grants) = value else { return nil }
        return grants?.lazy.compactMap(\.expiresAt).min() ?? inventoryExpirations?.lazy.map(\.expiresAt).min() ?? inventoryExpiry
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

    static func allows(_ sourceURL: URL, for agent: Agent) -> Bool {
        let hosts: [String] = switch agent {
        case .codex: ["openai.com", "help.openai.com", "learn.chatgpt.com", "developers.openai.com"]
        case .claude: ["anthropic.com", "www.anthropic.com", "claude.com", "support.claude.com", "code.claude.com"]
        case .gemini: []
        case .antigravity: ["antigravity.google", "support.google.com", "blog.google", "one.google.com"]
        case .cursor: ["cursor.com"]
        case .grok: ["x.ai", "docs.x.ai", "grok.com"]
        case .opencode: ["opencode.ai"]
        case .kimi: ["kimi.com", "moonshot.ai"]
        case .copilot: ["github.blog", "docs.github.com"]
        case .deepseek: ["deepseek.com"]
        }
        return sourceURL.scheme == "https" && hosts.contains(sourceURL.host ?? "")
            && sourceURL.user == nil && sourceURL.password == nil && sourceURL.query == nil && sourceURL.port == nil
    }

    public var isSupported: Bool {
        Self.allows(sourceURL, for: agent) && !id.isEmpty && id.count <= 160 && !title.isEmpty && title.count <= 160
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

public enum NoticeCategory: String, Codable, Sendable { case quotaReset, cardAnnouncement, cardArrival }
public enum NoticeChannel: String, Codable, Sendable { case x, blueskyMirror, geminiReset, curated, account, localFile }
public enum NoticeSchedule: Sendable, Equatable { case upcoming, elapsed }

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

public extension UsageNotice {
    var category: NoticeCategory? {
        switch kind {
        case .reset: nil
        case .arrival: .cardArrival
        case .announcement: publication?.category ?? .cardAnnouncement
        }
    }

    var isPreview: Bool {
        if let publication { return publication.isAnnouncement }
        return kind == .announcement && effectiveAt != nil
    }

    var effectiveAt: Date? {
        switch details {
        case let .announcement(_, opensAt, _): opensAt
        case let .scheduled(_, startsAt): startsAt
        default: publication?.deliveryAt
        }
    }

    var isApproximate: Bool { publication?.approximate ?? false }
    var hasDeliveryDeadline: Bool { publication?.deliveryIsDeadline == true }
    var sourceTimeZone: TimeZone? { publication?.timeZone }
    var publishedAt: Date? { publication?.publishedAt }
    var author: String? { publication.flatMap { $0.author.isEmpty ? nil : $0.author } }
    var channel: NoticeChannel? {
        switch publication?.source {
        case .curated: .curated
        case .geminiReset: .geminiReset
        case .tiboMirror: .blueskyMirror
        case .tibo, .varun, .claudeDevs: .x
        case .usageBar: sourceURL?.host == "bsky.app" ? .blueskyMirror : .x
        case nil:
            if case .announcement = details { .localFile }
            else if kind == .arrival || sourceURL == nil && kind == .announcement { .account }
            else { nil }
        }
    }

    var quote: String? { publication?.quote }
    var scope: String? {
        if case let .announcement(_, _, eligibility) = details { return eligibility }
        return publication?.scope
    }
    var note: String? {
        if let publication { return publication.localizedNote?.displayText ?? publication.defaultNote }
        return category == .cardAnnouncement ? "到账以账户库存为准" : nil
    }
    var isCalibrated: Bool { publication?.calibrated ?? false }
    var retraction: String? { publication?.retraction }

    func schedule(at now: Date) -> NoticeSchedule? {
        guard isPreview, let effectiveAt else { return nil }
        return now < effectiveAt ? .upcoming : .elapsed
    }

    func isInAlertWindow(at now: Date) -> Bool {
        guard retraction == nil else { return false }
        if let schedule = schedule(at: now) { return schedule == .upcoming }
        return isRecent(at: now, hours: 72)
    }

    func shouldNotify(at now: Date) -> Bool {
        retraction == nil && (isRecent(at: now, hours: 24) || schedule(at: now) == .upcoming)
    }

    fileprivate func isRecent(at now: Date, hours: Double) -> Bool {
        let age = now.timeIntervalSince(publishedAt ?? observedAt)
        return age >= 0 && age <= hours * 3600
    }
}

public struct PublicRecordResult: Sendable {
    public let added: [UsageNotice]
    public let toNotify: [UsageNotice]
    public let withdrawn: [String]
}

public struct CreditLedger: Codable, Sendable {
    public private(set) var readings: [Agent: CreditReading] = [:]
    public private(set) var activity: [UsageNotice] = []
    public private(set) var unread: Set<String> = []
    public private(set) var publicBaselineAt: Date?
    private var baselineSources: Set<PublicResetSource>?
    private struct CuratedBinding: Codable, Sendable {
        let agent: Agent
        let original: URL
        let aliases: Set<URL>
    }
    private var curatedBindings: [String: CuratedBinding]?
    private var withdrawnURLs: [URL: Date]?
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

    public mutating func clearMissingClaudeInventory() -> Bool {
        readings.removeValue(forKey: .claude) != nil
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
        append(notices, now: reading.capturedAt)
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
        append(notices, now: now)
        return notices
    }

    public mutating func markRead(id: String) { unread.remove(id) }

    public mutating func markRead(agent: Agent) { markAllRead(agent: agent) }

    public mutating func markAllRead(agent: Agent?) {
        guard let agent else { unread.removeAll(); return }
        unread.subtract(activity.lazy.filter { $0.agent.quotaOwner == agent.quotaOwner }.map(\.id))
    }

    public func isUnread(_ id: String) -> Bool { unread.contains(id) }

    private mutating func migrateBindingsIfNeeded() {
        if curatedBindings == nil {
            curatedBindings = [:]
            for case let post? in activity.map(\.publication) {
                if let key = post.curatedID {
                    curatedBindings?[key] = CuratedBinding(agent: post.agent, original: post.sourceURL, aliases: post.urls)
                }
            }
        }
    }

    private mutating func boundLead(_ incoming: PublicCreditLead) -> PublicCreditLead? {
        guard let id = incoming.curatedID else { return incoming }
        migrateBindingsIfNeeded()
        let binding = curatedBindings?[id] ?? CuratedBinding(agent: incoming.agent, original: incoming.sourceURL,
                                                             aliases: Set(incoming.aliases ?? []))
        let mirrors = binding.aliases.filter { CuratedResetFeed.isMirror($0, for: binding.agent) }
        guard binding.agent == incoming.agent, binding.original == incoming.sourceURL ||
                (incoming.retraction != nil && mirrors.contains(incoming.sourceURL)) else { return nil }
        curatedBindings?[id] = binding
        var lead = incoming
        lead.sourceURL = binding.original
        lead.aliases = mirrors.isEmpty ? nil : mirrors.sorted { $0.absoluteString < $1.absoluteString }
        return lead
    }

    private func matchingNotices(for lead: PublicCreditLead, originals: [PublicCreditLead]) -> [UsageNotice] {
        let rows = activity.lazy.filter { $0.agent == lead.agent && $0.kind == .announcement }
        let exact: [UsageNotice] = rows.filter { row in
            if let post = row.publication { return post.samePost(as: lead) }
            guard lead.followUp != true, row.id.hasPrefix("public-codex-"), let url = row.sourceURL else { return false }
            return lead.urls.contains(url) || row.id == lead.oldNoticeID
        }
        if !exact.isEmpty {
            let knownIDs = exact.compactMap(\.publication).reduce(lead.originalIDs) { $0.union($1.originalIDs) }
            return knownIDs.count <= 1 ? exact : exact.filter { $0.sourceURL == lead.sourceURL }
        }
        guard lead.source != .curated else { return [] }
        let possible: [UsageNotice] = rows.filter { row in
            if let post = row.publication {
                guard !lead.conflictsWithOriginal(of: post), lead.resemblesMirror(of: post) else { return false }
                let mirror = lead.isOriginalLink ? post : lead
                return Set(originals.filter { mirror.resemblesMirror(of: $0) }.map(\.sourceURL)).count == 1
            }
            // Legacy UsageBar rows have only their original timestamp and mirror URL.
            guard lead.followUp != true, lead.isOriginalLink, row.id.hasPrefix("public-codex-"), row.sourceURL?.host == "bsky.app",
                  seenAnnouncements[row.id] == lead.publishedAt else { return false }
            return Set(originals.filter { $0.agent == lead.agent && $0.publishedAt == lead.publishedAt }.map(\.sourceURL)).count == 1
        }
        return possible.count == 1 ? possible : []
    }

    public mutating func record(_ leads: [PublicCreditLead], now: Date,
                                successfulSources: Set<PublicResetSource>? = nil) -> PublicRecordResult {
        let previous = baselineSources ?? []
        let successes = successfulSources ?? Set(leads.map(\.source))
        let firstSources = successes.subtracting(previous)
        baselineSources = previous.union(successes)
        if publicBaselineAt == nil && !successes.isEmpty { publicBaselineAt = now }
        let cutoff = now.addingTimeInterval(-90 * 86_400)
        seenAnnouncements = seenAnnouncements.filter { $0.value >= cutoff }
        var added: Set<String> = []
        var withdrawn: [String] = []
        if withdrawnURLs == nil {
            // Carry existing withdrawals into the new index when upgrading a saved ledger.
            withdrawnURLs = [:]
            for row in activity where row.retraction != nil {
                for url in row.publication?.urls ?? [] { withdrawnURLs?[url] = now }
            }
        }
        withdrawnURLs = withdrawnURLs?.filter { $0.value >= cutoff }
        let eligible = leads.filter { $0.publishedAt <= now }
        let automatic = eligible.filter { $0.source != .curated }
        let curated = eligible.filter { $0.source == .curated }.compactMap { boundLead($0) }
        let withdrawals = curated.filter { $0.retraction != nil }
        let followUpWithdrawals = activity.compactMap { row -> PublicCreditLead? in
            guard var preview = row.publication, preview.followUp == true, preview.retraction == nil,
                  let withdrawal = withdrawals.first(where: { preview.sharesPostURL(with: $0) }) else { return nil }
            preview.localizedRetraction = withdrawal.localizedRetraction
            return preview
        }
        let originals = (eligible + activity.compactMap(\.publication)).filter { $0.isOriginalLink && $0.publishedAt <= now }
        for lead in withdrawals + followUpWithdrawals + automatic + curated.filter({ $0.retraction == nil }) {
            if lead.retraction == nil && lead.urls.contains(where: { withdrawnURLs?[$0] != nil }) { continue }
            let matches = matchingNotices(for: lead, originals: originals)
            if lead.retraction != nil {
                for url in lead.urls { withdrawnURLs?[url] = now }
                for row in matches {
                    for url in row.publication?.urls ?? [] { withdrawnURLs?[url] = now }
                }
            }
            let timely = lead.isTimely(at: now)
            guard timely || lead.retraction != nil || lead.source == .curated && !matches.isEmpty else { continue }
            let keys = lead.identityKeys
            let known = keys.contains { seenAnnouncements[$0] != nil }
            let retention = max(lead.deliveryAt ?? lead.publishedAt, lead.publishedAt)
            if retention >= cutoff {
                for key in keys { seenAnnouncements[key] = retention }
            }
            if let old = matches.first {
                var preferred = lead.merged(with: old.publication)
                // A curated alias can join two entries that were previously unrelated.
                for duplicate in matches.dropFirst() {
                    preferred = preferred.merged(with: duplicate.publication)
                    withdrawn.append(duplicate.id)
                    if !isUnread(duplicate.id) { markRead(id: old.id) }
                    activity.removeAll { $0.id == duplicate.id }
                    unread.remove(duplicate.id)
                    added.remove(duplicate.id)
                }
                if preferred.retraction != nil {
                    // A withdrawal and its automatic copy may first arrive in the same poll.
                    if added.remove(old.id) != nil {
                        activity.removeAll { $0.id == old.id }
                    } else if old.retraction == nil {
                        withdrawn.append(old.id)
                    }
                    markRead(id: old.id)
                }
                if preferred != old.publication, let index = activity.firstIndex(where: { $0.id == old.id }) {
                    activity[index] = preferred.notice(id: old.id, observedAt: old.observedAt)
                }
            } else if timely && !known && lead.retraction == nil {
                let notice = lead.notice(id: lead.noticeID, observedAt: now)
                activity.append(notice)
                added.insert(notice.id)
                if !firstSources.contains(lead.source) || notice.isPreview || notice.shouldNotify(at: now) {
                    unread.insert(notice.id)
                }
            }
        }
        trim(at: now)
        let notices = activity.filter { added.contains($0.id) }
        return PublicRecordResult(added: notices, toNotify: notices.filter { isUnread($0.id) && $0.shouldNotify(at: now) },
                                  withdrawn: withdrawn)
    }

    public func messages(at now: Date, unreadOnly: Bool = false, agent: Agent? = nil) -> [UsageNotice] {
        let cutoff = now.addingTimeInterval(-90 * 86_400)
        guard !unreadOnly || !unread.isEmpty else { return [] }
        // Sort small keys instead of moving full posts, translations and delivery details.
        let owner = agent?.quotaOwner
        let rows = activity.indices.compactMap { i -> (index: Int, upcoming: Bool, date: Date)? in
            let item = activity[i]
            guard item.category != nil, !unreadOnly || isUnread(item.id),
                  owner == nil || item.agent.quotaOwner == owner else { return nil }
            let date = item.messageDate(at: now)
            return date >= cutoff ? (i, item.schedule(at: now) == .upcoming, date) : nil
        }
        return rows.sorted { a, b in
            if a.upcoming != b.upcoming { return a.upcoming }
            if a.date == b.date { return activity[a.index].id < activity[b.index].id }
            return a.upcoming ? a.date < b.date : a.date > b.date
        }.prefix(200).map { activity[$0.index] }
    }

    public func alerting(at now: Date) -> [UsageNotice] {
        messages(at: now).filter { isUnread($0.id) && $0.isInAlertWindow(at: now) }
    }

    public func hasUnread(agent: Agent) -> Bool { alerting(at: .now).contains { $0.agent.quotaOwner == agent.quotaOwner } }

    private mutating func append(_ notices: [UsageNotice], now: Date) {
        activity.insert(contentsOf: notices, at: 0)
        unread.formUnion(notices.map(\.id))
        trim(at: now)
    }

    public func hasExpiredUnread(at now: Date) -> Bool {
        let cutoff = now.addingTimeInterval(-90 * 86_400)
        return activity.contains { isUnread($0.id) && $0.messageDate(at: now) < cutoff }
    }

    public mutating func trim(at now: Date) {
        migrateBindingsIfNeeded()
        let cutoff = now.addingTimeInterval(-90 * 86_400)
        let ordered = activity.filter { $0.category != nil }.sorted {
            ($0.publishedAt ?? $0.observedAt) > ($1.publishedAt ?? $1.observedAt)
        }
        unread.subtract(ordered.lazy.filter { $0.messageDate(at: now) < cutoff }.map(\.id))
        let protected = Set(ordered.filter { item in
            if isUnread(item.id) { return true }
            if case let .grant(_, expiresAt) = item.details, let expiresAt, expiresAt > now { return true }
            return item.retraction == nil && item.schedule(at: now) == .upcoming
        }.map(\.id))
        var space = max(0, 500 - protected.count)
        activity = ordered.filter { item in
            if protected.contains(item.id) { return true }
            guard item.messageDate(at: now) >= cutoff, space > 0 else { return false }
            space -= 1
            return true
        }
        unread.formIntersection(activity.map(\.id))
    }
}

private extension UsageNotice {
    func messageDate(at now: Date) -> Date {
        if let effectiveAt, isPreview || effectiveAt <= now { return effectiveAt }
        return publishedAt ?? observedAt
    }
}

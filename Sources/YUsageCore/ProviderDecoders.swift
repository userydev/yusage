import Foundation

struct QuotaAccountID: Decodable {
    let hash: String?

    init(from decoder: Decoder) throws {
        let field = try decoder.singleValueContainer()
        let id = (try? field.decode(String.self))?.trimmingCharacters(in: .whitespacesAndNewlines)
        hash = id.flatMap { $0.isEmpty ? nil : opaqueID($0) }
    }
}

enum ProviderDecoders {
    static func codex(_ data: Data, at date: Date) throws -> ProbeReport {
        let result = try JSONDecoder().decode(CodexReply.self, from: data).result
        guard let result else { throw ProbeIssue.signInRequired }
        let account = result.accountId.map(opaqueID) ?? "local-codex"
        var snapshots = result.rateLimitsByLimitId ?? [:]
        if let main = result.rateLimits {
            let key = main.limitId ?? "codex"
            if snapshots[key] == nil { snapshots[key] = main }
        }
        let keys = snapshots.keys.sorted { a, b in
            if a == "codex" { return b != "codex" }
            if b == "codex" { return false }
            return a < b
        }
        let groups = keys.compactMap { name -> QuotaGroup? in
            guard let snapshot = snapshots[name] else { return nil }
            var windows: [QuotaPeriod: QuotaWindow] = [:]
            for entry in [snapshot.primary, snapshot.secondary].compactMap({ $0 }) {
                guard let period = QuotaPeriod.allCases.first(where: { $0.windowMinutes == entry.windowDurationMins }),
                      let window = QuotaWindow(used: entry.usedPercent, resetAt: epoch(entry.resetsAt)) else { continue }
                windows[period] = window
            }
            return windows.isEmpty ? nil : QuotaGroup(id: name, name: snapshot.limitName ?? name, windows: windows)
        }
        let credits = result.rateLimitResetCredits.map { summary in
            CreditReading(agent: .codex, source: "Codex App Server", account: account, capturedAt: date, value: .inventory(
                count: max(0, summary.availableCount),
                grants: summary.credits.map { rows in
                    rows.compactMap { row in
                        guard row.status == "available", let grantedAt = epoch(row.grantedAt) else { return nil }
                        let expiresAt = epoch(row.expiresAt)
                        guard expiresAt.map({ $0 > date }) ?? true else { return nil }
                        return CreditGrant(id: opaqueID(row.id), title: row.title ?? "可用重置卡", grantedAt: grantedAt, expiresAt: expiresAt)
                    }
                }
            ))
        }
        let balance = result.rateLimitsByLimitId?["codex"]?.credits?.value ?? result.rateLimits?.credits?.value
        let reading = groups.isEmpty && balance == nil ? nil : QuotaReading(
            agent: .codex, account: account, source: .codexAppServer, capturedAt: date,
            groups: groups, codexCreditBalance: balance
        )
        return ProbeReport(reading: reading, issue: groups.isEmpty ? .noWindows : nil, credits: credits)
    }

    static func antigravity(_ data: Data, at date: Date) throws -> ProbeReport {
        let payload: AGYCommand<AGYUsage> = try agyResponse(data, command: "usage")
        let groups = payload.payload.groups.compactMap { group -> QuotaGroup? in
            var windows: [QuotaPeriod: QuotaWindow] = [:]
            for bucket in group.buckets {
                let period: QuotaPeriod
                switch bucket.window {
                case "5h": period = .fiveHours
                case "weekly": period = .week
                default: continue
                }
                guard let fraction = bucket.remainingFraction, (0...1).contains(fraction),
                      let window = QuotaWindow(used: (1 - fraction) * 100, resetAt: isoDate(bucket.resetTime)) else { continue }
                windows[period] = window
            }
            if windows.isEmpty { return nil }
            let key = group.buckets.map { bucket in
                let suffix = "-" + bucket.window
                return bucket.id.hasSuffix(suffix) ? String(bucket.id.dropLast(suffix.count)) : bucket.id
            }.sorted().first ?? group.name
            return QuotaGroup(id: key, name: group.name, windows: windows)
        }
        let account = payload.payload.accountID?.hash ?? "local-agy"
        return report(agent: .antigravity, account: account, source: .antigravityCLI, at: date, groups: groups)
    }

    static func antigravityCredits(_ data: Data, at date: Date) throws -> CreditReading {
        let payload: AGYCommand<AGYCredits> = try agyResponse(data, command: "credits")
        guard let balance = payload.payload.remainingCredits, balance.isFinite, balance >= 0 else {
            throw ProbeIssue.invalidResponse
        }
        return CreditReading(agent: .antigravity, source: "Antigravity CLI", account: "local-agy", capturedAt: date,
                             value: .balance(balance, unit: "Google AI 积分"))
    }

    static func claudeOAuth(_ data: Data, account: String, at date: Date) throws -> ProbeReport {
        let value = try JSONDecoder().decode(ClaudeOAuthUsage.self, from: data)
        let windows = claudeWindows(value.fiveHour?.window, value.sevenDay?.window)
        return report(agent: .claude, account: account, source: .claudeOAuth, at: date,
                      groups: windows.isEmpty ? [] : [QuotaGroup(id: "claude", name: "共用额度", windows: windows)],
                      credits: value.creditReading(account: account, at: date))
    }

    static func claudeStatusLine(_ data: Data, identity: ClaudeCacheIdentity? = nil, at date: Date) throws -> QuotaReading? {
        let payload = try JSONDecoder().decode(ClaudeStatusPayload.self, from: data)
        let limits = payload.rateLimits
        let account = identity?.statusLineKey(durationMS: payload.cost?.totalDurationMS, at: date) ?? "local-claude-statusline"
        let windows = claudeWindows(limits?.fiveHour?.window, limits?.sevenDay?.window)
        guard !windows.isEmpty else { return nil }
        return QuotaReading(agent: .claude, account: account, source: .claudeStatusLine,
                            capturedAt: date, groups: [QuotaGroup(id: "claude", name: "共用额度", windows: windows)])
    }

    static func claudeDesktop(_ data: Data, organization: String? = nil, at date: Date) throws -> [QuotaReading] {
        let value = try JSONDecoder().decode(ClaudeDesktopHistory.self, from: data)
        guard let account = organization ?? value.samples.max(by: { $0.t < $1.t })?.org else { return [] }
        return value.samples.compactMap { sample in
            guard sample.org == account, let timestamp = epoch(sample.t / 1_000),
                  timestamp <= date, date.timeIntervalSince(timestamp) < 8 * 86_400 else { return nil }
            let windows = claudeWindows(sample.u.fh.flatMap { QuotaWindow(used: $0, resetAt: nil) },
                                        sample.u.sd.flatMap { QuotaWindow(used: $0, resetAt: nil) })
            guard !windows.isEmpty else { return nil }
            return QuotaReading(agent: .claude, account: opaqueID(account), source: .claudeDesktop,
                                capturedAt: timestamp, groups: [QuotaGroup(id: "claude", name: "共用额度", windows: windows)])
        }
        .sorted { $0.capturedAt < $1.capturedAt }
    }

    private static func agyResponse<T: Decodable>(_ data: Data, command: String) throws -> AGYCommand<T> {
        let reply = try JSONDecoder().decode(AGYReply<T>.self, from: data)
        guard reply.status == "SUCCESS", reply.numTurns == 0, let output = reply.command, output.name == command else {
            throw ProbeIssue.invalidResponse
        }
        return output
    }

    private static func report(
        agent: Agent, account: String, source: QuotaSource, at date: Date,
        groups: [QuotaGroup], credits: CreditReading? = nil
    ) -> ProbeReport {
        if groups.isEmpty { return ProbeReport(issue: .noWindows, credits: credits) }
        return ProbeReport(reading: QuotaReading(agent: agent, account: account, source: source, capturedAt: date, groups: groups),
                           credits: credits)
    }

    private static func claudeWindows(_ five: QuotaWindow?, _ week: QuotaWindow?) -> [QuotaPeriod: QuotaWindow] {
        var windows: [QuotaPeriod: QuotaWindow] = [:]
        windows[.fiveHours] = five
        windows[.week] = week
        return windows
    }
}

private struct CodexReply: Decodable {
    let result: Result?

    struct Result: Decodable {
        let accountId: String?
        let rateLimits: RateLimits?
        let rateLimitsByLimitId: [String: RateLimits]?
        let rateLimitResetCredits: CreditSummary?

        enum CodingKeys: String, CodingKey {
            case accountId, rateLimits, rateLimitsByLimitId, rateLimitResetCredits
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            accountId = try fields.decodeIfPresent(String.self, forKey: .accountId)
            rateLimits = try fields.decodeIfPresent(RateLimits.self, forKey: .rateLimits)
            rateLimitsByLimitId = try fields.decodeIfPresent([String: RateLimits].self, forKey: .rateLimitsByLimitId)
            rateLimitResetCredits = try? fields.decode(CreditSummary.self, forKey: .rateLimitResetCredits)
        }
    }

    struct RateLimits: Decodable {
        let limitId: String?
        let limitName: String?
        let primary: Window?
        let secondary: Window?
        let credits: CreditSnapshot?

        enum CodingKeys: String, CodingKey {
            case limitId, limitName, primary, secondary, credits
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            limitId = try fields.decodeIfPresent(String.self, forKey: .limitId)
            limitName = try fields.decodeIfPresent(String.self, forKey: .limitName)
            primary = try fields.decodeIfPresent(Window.self, forKey: .primary)
            secondary = try fields.decodeIfPresent(Window.self, forKey: .secondary)
            credits = try? fields.decode(CreditSnapshot.self, forKey: .credits)
        }
    }

    struct Window: Decodable {
        let usedPercent: Double
        let windowDurationMins: Int?
        let resetsAt: Double?
    }

    struct CreditSnapshot: Decodable {
        let balance: String?
        let unlimited: Bool

        var value: CodexCreditBalance? {
            if unlimited { return .unlimited }
            guard let balance, let amount = Double(balance), amount.isFinite, amount >= 0 else { return nil }
            return .amount(amount)
        }
    }

    struct CreditSummary: Decodable {
        let availableCount: Int
        let credits: [Grant]?
    }

    struct Grant: Decodable {
        let id: String
        let title: String?
        let status: String
        let grantedAt: Double
        let expiresAt: Double?
    }
}

private struct AGYReply<T: Decodable>: Decodable {
    let status: String
    let numTurns: Int
    let command: AGYCommand<T>?

    enum CodingKeys: String, CodingKey {
        case status, command
        case numTurns = "num_turns"
    }
}

private struct AGYCommand<T: Decodable>: Decodable {
    let name: String
    let payload: T

    enum CodingKeys: String, CodingKey {
        case name
        case payload = "data"
    }
}

private struct AGYUsage: Decodable {
    let accountID: QuotaAccountID?
    enum CodingKeys: String, CodingKey {
        case accountID = "account_id"
        case groups
    }

    let groups: [Group]

    struct Group: Decodable {
        let name: String
        let buckets: [Bucket]
    }

    struct Bucket: Decodable {
        let id: String
        let window: String
        let remainingFraction: Double?
        let resetTime: String?

        enum CodingKeys: String, CodingKey {
            case id, window
            case remainingFraction = "remaining_fraction"
            case resetTime = "reset_time"
        }
    }
}

private struct AGYCredits: Decodable {
    let remainingCredits: Double?

    enum CodingKeys: String, CodingKey {
        case remainingCredits = "remaining_credits"
    }
}

private struct ClaudeOAuthUsage: Decodable {
    let fiveHour: Window?
    let sevenDay: Window?
    let resets: ResetInventory?

    enum CodingKeys: String, CodingKey {
        case fiveHour = "five_hour"
        case sevenDay = "seven_day"
        case resets = "cedar_ember"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        fiveHour = try? container.decode(Window.self, forKey: .fiveHour)
        sevenDay = try? container.decode(Window.self, forKey: .sevenDay)
        resets = try? container.decode(ResetInventory.self, forKey: .resets)
    }

    struct Window: Decodable {
        let utilization: Double?
        let resetsAt: String?
        var window: QuotaWindow? { utilization.flatMap { QuotaWindow(used: $0, resetAt: isoDate(resetsAt)) } }

        enum CodingKeys: String, CodingKey {
            case utilization
            case resetsAt = "resets_at"
        }
    }

    func creditReading(account: String, at date: Date) -> CreditReading? {
        guard let resets, resets.eligible, resets.grants.count <= 200 else { return nil }
        var count = 0
        var expirations: [CreditInventoryExpiration] = []
        var pending: [ScheduledCredit] = []
        for grant in resets.grants {
            guard !grant.paused, (1...50).contains(grant.resetsLeft),
                  grant.resetsTotal.map({ $0 >= grant.resetsLeft }) ?? true else { continue }
            let start = isoDate(grant.startsAt)
            let end = isoDate(grant.endsAt)
            guard grant.startsAt == nil || start != nil, grant.endsAt == nil || end != nil,
                  end.map({ $0 > date }) ?? true else { continue }
            if let start, start > date {
                guard end.map({ $0 > start }) ?? true else { continue }
                let id = [grant.startsAt ?? "", grant.endsAt ?? "", String(grant.resetsLeft)].joined(separator: "|")
                pending.append(ScheduledCredit(id: opaqueID(id), quantity: grant.resetsLeft, startsAt: start, expiresAt: end))
            } else {
                count += grant.resetsLeft
                if let end { expirations.append(CreditInventoryExpiration(quantity: grant.resetsLeft, expiresAt: end)) }
            }
        }
        guard count <= 50 else { return nil }
        return CreditReading(agent: .claude, source: "Claude Code 用量", account: account, capturedAt: date,
                             value: .inventory(count: count, grants: nil), scheduled: pending,
                             inventoryExpirations: expirations)
    }

    struct ResetInventory: Decodable {
        let eligible: Bool
        let grants: [Grant]
    }

    struct Grant: Decodable {
        let resetsLeft: Int
        let resetsTotal: Int?
        let startsAt: String?
        let endsAt: String?
        let paused: Bool

        enum CodingKeys: String, CodingKey {
            case resetsLeft = "resets_left"
            case resetsTotal = "resets_total"
            case startsAt = "starts_at"
            case endsAt = "ends_at"
            case paused
        }
    }
}

private struct ClaudeStatusPayload: Decodable {
    let cost: Cost?
    let rateLimits: RateLimits?

    struct Cost: Decodable {
        let totalDurationMS: Double?
        enum CodingKeys: String, CodingKey { case totalDurationMS = "total_duration_ms" }
    }

    enum CodingKeys: String, CodingKey {
        case cost
        case rateLimits = "rate_limits"
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        rateLimits = try fields.decodeIfPresent(RateLimits.self, forKey: .rateLimits)
        cost = try? fields.decode(Cost.self, forKey: .cost)
    }

    struct RateLimits: Decodable {
        let fiveHour: Window?
        let sevenDay: Window?

        enum CodingKeys: String, CodingKey {
            case fiveHour = "five_hour"
            case sevenDay = "seven_day"
        }
    }

    struct Window: Decodable {
        let usedPercentage: Double?
        let resetsAt: Double?
        var window: QuotaWindow? { usedPercentage.flatMap { QuotaWindow(used: $0, resetAt: epoch(resetsAt)) } }

        enum CodingKeys: String, CodingKey {
            case usedPercentage = "used_percentage"
            case resetsAt = "resets_at"
        }
    }
}

private struct ClaudeDesktopHistory: Decodable {
    let samples: [Sample]

    struct Sample: Decodable {
        let t: Double
        let org: String
        let u: Usage
    }

    struct Usage: Decodable {
        let fh: Double?
        let sd: Double?
    }
}

import Foundation

/// Upstream optional details may change type independently. Keep required quota fields strict.
@propertyWrapper
struct OptionalDetail<Value: Decodable>: Decodable {
    var wrappedValue: Value?
}

extension KeyedDecodingContainer {
    func decode<T>(_ type: OptionalDetail<T>.Type, forKey key: Key) -> OptionalDetail<T> {
        OptionalDetail(wrappedValue: try? decodeIfPresent(T.self, forKey: key))
    }
}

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
        let keys = snapshots.keys.sorted { ($0 == "codex" ? 0 : 1, $0) < ($1 == "codex" ? 0 : 1, $1) }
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
        let main = result.rateLimitsByLimitId?["codex"] ?? result.rateLimits
        var reading = groups.isEmpty && balance == nil ? nil : QuotaReading(
            agent: .codex, account: account, source: .codexAppServer, capturedAt: date,
            groups: groups, codexCreditBalance: balance
        )
        let plan = quotaLabel(main?.planType ?? result.rateLimits?.planType)
        let reason = quotaLabel(main?.rateLimitReachedType)
        if plan != nil || result.ordinaryUsageAllowed != nil || main?.spendControlReached != nil || reason != nil {
            reading?.codexDetails = CodexDetails(plan: plan, ordinaryUsageAllowed: result.ordinaryUsageAllowed,
                                                 spendControlReached: main?.spendControlReached, limitReason: reason)
        }
        return ProbeReport(reading: reading, issue: groups.isEmpty ? .noWindows : nil, credits: credits)
    }

    static func antigravity(_ data: Data, at date: Date) throws -> ProbeReport {
        let payload: AGYUsage = try agyResponse(data, command: "usage")
        let groups = payload.groups.compactMap { group -> QuotaGroup? in
            var windows: [QuotaPeriod: QuotaWindow] = [:]
            for bucket in group.buckets {
                let period: QuotaPeriod
                switch bucket.window {
                case "5h": period = .fiveHours
                case "weekly": period = .week
                default: continue
                }
                guard let fraction = bucket.remaining_fraction, (0...1).contains(fraction),
                      let window = QuotaWindow(used: (1 - fraction) * 100, resetAt: isoDate(bucket.reset_time)) else { continue }
                windows[period] = window
            }
            if windows.isEmpty { return nil }
            let key = group.buckets.map { bucket in
                let suffix = "-" + bucket.window
                return bucket.id.hasSuffix(suffix) ? String(bucket.id.dropLast(suffix.count)) : bucket.id
            }.min() ?? group.name
            return QuotaGroup(id: key, name: group.name, windows: windows)
        }
        guard !groups.isEmpty else { return ProbeReport(issue: .noWindows) }
        return ProbeReport(reading: QuotaReading(agent: .antigravity, account: payload.account_id?.hash ?? "local-agy",
                                                source: .antigravityCLI, capturedAt: date, groups: groups))
    }

    static func antigravityCredits(_ data: Data, at date: Date) throws -> CreditReading {
        let payload: AGYCredits = try agyResponse(data, command: "credits")
        guard let balance = payload.remaining_credits, balance.isFinite, balance >= 0 else {
            throw ProbeIssue.invalidResponse
        }
        return CreditReading(agent: .antigravity, source: "Antigravity CLI", account: "local-agy", capturedAt: date,
                             value: .balance(balance, unit: "Google AI 积分"))
    }

    static func claudeStatusLine(_ data: Data, identity: ClaudeCacheIdentity? = nil, at date: Date) throws -> QuotaReading? {
        let payload = try JSONDecoder().decode(ClaudeStatusPayload.self, from: data)
        let limits = payload.rate_limits
        let account = identity?.statusLineKey(durationMS: payload.cost?.total_duration_ms, at: date) ?? "local-claude-statusline"
        let windows = claudeWindows(limits?.five_hour?.window, limits?.seven_day?.window)
        guard !windows.isEmpty else { return nil }
        return QuotaReading(agent: .claude, account: account, source: .claudeStatusLine,
                            capturedAt: date, groups: [QuotaGroup(id: "claude", name: "共用额度", windows: windows)])
    }

    static func claudeDesktop(_ data: Data, organization: String? = nil, at date: Date) throws -> [QuotaReading] {
        let value = try JSONDecoder().decode(ClaudeDesktopHistory.self, from: data)
        guard let account = organization ?? value.samples.max(by: { $0.t < $1.t })?.org else { return [] }
        let accountKey = opaqueID(account)
        return value.samples.compactMap { sample in
            guard sample.org == account, let timestamp = epoch(sample.t / 1_000),
                  timestamp <= date, date.timeIntervalSince(timestamp) < 8 * 86_400 else { return nil }
            let windows = claudeWindows(sample.u.fh.flatMap { QuotaWindow(used: $0, resetAt: nil) },
                                        sample.u.sd.flatMap { QuotaWindow(used: $0, resetAt: nil) })
            guard !windows.isEmpty else { return nil }
            return QuotaReading(agent: .claude, account: accountKey, source: .claudeDesktop,
                                capturedAt: timestamp, groups: [QuotaGroup(id: "claude", name: "共用额度", windows: windows)])
        }
        .sorted { $0.capturedAt < $1.capturedAt }
    }

    private static func agyResponse<T: Decodable>(_ data: Data, command: String) throws -> T {
        let reply = try JSONDecoder().decode(AGYReply<T>.self, from: data)
        guard reply.status == "SUCCESS", reply.num_turns == 0, let output = reply.command, output.name == command else {
            throw ProbeIssue.invalidResponse
        }
        return output.data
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
        @OptionalDetail var rateLimitResetCredits: CreditSummary?
        @OptionalDetail var ordinaryUsageAllowed: Bool?
    }

    struct RateLimits: Decodable {
        let limitId: String?
        let limitName: String?
        let primary: Window?
        let secondary: Window?
        @OptionalDetail var credits: CreditSnapshot?
        @OptionalDetail var planType: String?
        @OptionalDetail var rateLimitReachedType: String?
        @OptionalDetail var spendControlReached: Bool?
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
    let num_turns: Int
    let command: Command?

    struct Command: Decodable {
        let name: String
        let data: T
    }
}

private struct AGYUsage: Decodable {
    let account_id: QuotaAccountID?
    let groups: [Group]

    struct Group: Decodable {
        let name: String
        let buckets: [Bucket]
    }

    struct Bucket: Decodable {
        let id, window: String
        let remaining_fraction: Double?
        let reset_time: String?
    }
}

private struct AGYCredits: Decodable {
    let remaining_credits: Double?
}

private struct ClaudeStatusPayload: Decodable {
    @OptionalDetail var cost: Cost?
    let rate_limits: RateLimits?

    struct Cost: Decodable { let total_duration_ms: Double? }
    struct RateLimits: Decodable { let five_hour, seven_day: Window? }
    struct Window: Decodable {
        let used_percentage, resets_at: Double?
        var window: QuotaWindow? { used_percentage.flatMap { QuotaWindow(used: $0, resetAt: epoch(resets_at)) } }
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

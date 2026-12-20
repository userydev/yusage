import Foundation

enum CopilotQuota {
    static func read(_ data: Data, at date: Date) throws -> ProbeReport {
        let replies = try JSONDecoder().decode(Replies.self, from: data)
        guard replies.auth.isAuthenticated else { return ProbeReport(issue: .signInRequired) }
        guard let snapshots = replies.usage.result?.quotaSnapshots else {
            let issue: ProbeIssue = replies.usage.error?.code == -32601 ? .unsupportedClient : .unavailable
            return ProbeReport(issue: issue, login: .authenticated)
        }

        let categories = [("ai_credits", "AI 积分"), ("premium_interactions", "高级请求"),
                          ("chat", "聊天额度"), ("completions", "补全额度")]
        let groups = categories.compactMap { key, name -> QuotaGroup? in
            guard let snapshot = snapshots[key] ?? nil, snapshot.hasQuota != false,
                  snapshot.isUnlimitedEntitlement != true, let limit = snapshot.entitlementRequests, limit > 0,
                  let remaining = snapshot.remainingPercentage, (0...100).contains(remaining),
                  let window = QuotaWindow(used: 100 - remaining,
                                           resetAt: isoDate(snapshot.resetDate)) else { return nil }
            return QuotaGroup(id: key, name: name, windows: [.month: window])
        }
        guard !groups.isEmpty else { return ProbeReport(issue: .noWindows, login: .authenticated) }
        let account = replies.auth.login.map { opaqueID((replies.auth.host ?? "github.com") + ":" + $0.lowercased()) }
            ?? "local-copilot"
        var reading = QuotaReading(agent: .copilot, account: account, source: .copilotCLI, capturedAt: date, groups: groups)
        reading.confirmedSubscriptionPeriod = .month
        return ProbeReport(reading: reading, login: .authenticated)
    }

    private struct Reply<Value: Decodable>: Decodable {
        let result: Value?
        let error: RPCError?
    }

    private struct RPCError: Decodable { let code: Int }

    private struct Auth: Decodable {
        let isAuthenticated: Bool
        let login: String?
        let host: String?
    }

    private struct Usage: Decodable {
        let quotaSnapshots: [String: Snapshot?]
    }

    private struct Snapshot: Decodable {
        let hasQuota: Bool?
        let isUnlimitedEntitlement: Bool?
        let entitlementRequests: Double?
        let remainingPercentage: Double?
        let resetDate: String?
    }

    private struct Replies: Decodable {
        let auth: Auth
        let usage: Reply<Usage>

        init(from decoder: Decoder) throws {
            var replies = try decoder.unkeyedContainer()
            let authReply = try replies.decode(Reply<Auth>.self)
            guard let auth = authReply.result else { throw ProbeIssue.invalidResponse }
            self.auth = auth
            usage = try replies.decode(Reply<Usage>.self)
        }
    }
}

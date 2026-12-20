import Foundation

enum SubscriptionProvider {
    static func unifiedGrok(_ data: Data, account: String, at date: Date) throws -> ProbeReport {
        let usage = try JSONDecoder().decode(UnifiedGrokUsage.self, from: data)
        let period: QuotaPeriod?
        switch usage.period {
        case "five_hours", "5h": period = .fiveHours
        case "weekly": period = .week
        case "monthly": period = .month
        default: period = nil
        }
        guard usage.status == "ok", let period, let end = usage.resetsAt?.date, date < end,
              let used = usage.usedPercent, let window = QuotaWindow(used: used, resetAt: end) else {
            return ProbeReport(issue: .noWindows, login: .authenticated)
        }
        let group = QuotaGroup(id: "subscription", name: "订阅额度", windows: [period: window])
        var reading = QuotaReading(agent: .grok, account: account, source: .grokCLI, capturedAt: date, groups: [group])
        if let pay = usage.payAsYouGo {
            let mode = quotaLabel(pay.mode)
            let cents = pay.usedCents.flatMap { $0 >= 0 ? $0 : nil }
            if mode != nil || cents != nil { reading.grokDetails = GrokDetails(mode: mode, usedCents: cents) }
        }
        reading.confirmedSubscriptionPeriod = period
        return ProbeReport(reading: reading, login: .authenticated)
    }

    private struct UnifiedGrokUsage: Decodable {
        let status: String
        let period: String?
        let usedPercent: Double?
        let resetsAt: WireDate?
        let payAsYouGo: Payment?

        struct Payment: Decodable {
            let mode: String?
            let usedCents: Int?
            enum CodingKeys: String, CodingKey { case mode, usedCents }
            init(from decoder: Decoder) throws {
                let fields = try? decoder.container(keyedBy: CodingKeys.self)
                mode = try? fields?.decode(String.self, forKey: .mode)
                usedCents = try? fields?.decode(Int.self, forKey: .usedCents)
            }
        }
    }

    private struct WireDate: Decodable {
        let date: Date?
        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            let text = try? value.decode(String.self)
            let number = (try? value.decode(Double.self)) ?? text.flatMap(Double.init)
            if let number {
                date = unixSeconds(number).map(Date.init(timeIntervalSince1970:))
            } else {
                date = isoDate(text)
            }
        }
    }
}

struct GrokCLIAccount: Decodable, Sendable {
    let isAuthenticated: Bool
    let userInfo: UserInfo?

    struct UserInfo: Decodable, Sendable {
        let userId: QuotaAccountID?
    }

    var account: String { userInfo?.userId?.hash ?? "local-grok" }
}

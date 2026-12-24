import Foundation

enum KimiCodeQuota {
    struct Credentials: Decodable {
        let accessToken: String
        let expiresAt: TimeInterval

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case expiresAt = "expires_at"
        }

        func isCurrent(at date: Date) -> Bool {
            !accessToken.isEmpty && !accessToken.contains(where: \.isWhitespace) && expiresAt > date.timeIntervalSince1970
        }

        var account: String { opaqueID(accessToken) }
    }

    static func read(_ data: Data, account: String, at date: Date) throws -> ProbeReport {
        let usage = try JSONDecoder().decode(Usage.self, from: data)
        var windows: [QuotaPeriod: QuotaWindow] = [:]
        // The top-level usage counter has no period. It cannot identify a weekly
        // window or the separate monthly membership credit pool.
        for limit in usage.limits ?? [] {
            guard let period = limit.window?.period, windows[period] == nil else { continue }
            windows[period] = limit.detail?.window(at: date)
        }
        guard !windows.isEmpty else { return ProbeReport(issue: .noWindows, login: .authenticated) }
        let group = QuotaGroup(id: "kimi-code", name: "订阅额度", windows: windows)
        var reading = QuotaReading(agent: .kimi, account: account, source: .kimiCode, capturedAt: date, groups: [group])
        if windows[.week] != nil { reading.confirmedSubscriptionPeriod = .week }
        return ProbeReport(reading: reading, login: .authenticated)
    }

    private struct Usage: Decodable {
        let limits: [Limit]?
    }

    private struct Limit: Decodable {
        let window: Interval?
        let detail: Counter?
    }

    private struct Interval: Decodable {
        let duration: Number?
        let timeUnit: String?
        let time_unit: String?

        var period: QuotaPeriod? {
            guard let duration = duration?.value, let rawUnit = timeUnit ?? time_unit else { return nil }
            let unit = rawUnit.uppercased()
            let prefix = "TIME_UNIT_"
            let name = unit.hasPrefix(prefix) ? String(unit.dropFirst(prefix.count)) : unit
            let seconds: Double
            switch name {
            case "SECOND", "SECONDS": seconds = duration
            case "MINUTE", "MINUTES": seconds = duration * 60
            case "HOUR", "HOURS": seconds = duration * 3_600
            case "DAY", "DAYS": seconds = duration * 86_400
            case "WEEK", "WEEKS": seconds = duration * 604_800
            default: return nil
            }
            switch seconds {
            case 18_000: return .fiveHours
            case 604_800: return .week
            default: return nil
            }
        }
    }

    private struct Counter: Decodable {
        let limit: Number?
        let used: Number?
        let remaining: Number?
        let resetAt: String?
        let resetTime: String?
        let reset_at: String?
        let reset_time: String?
        let resetIn: Number?
        let reset_in: Number?
        let ttl: Number?

        func window(at date: Date) -> QuotaWindow? {
            guard let ceiling = limit?.value, ceiling > 0,
                  let consumed = used?.value ?? remaining?.value.map({ ceiling - $0 }) else { return nil }
            let absolute = [resetAt, resetTime, reset_at, reset_time].lazy.compactMap(isoDate).first
            let delay = resetIn?.value ?? reset_in?.value ?? ttl?.value
            let relative = delay.flatMap { $0 > 0 ? date.addingTimeInterval($0) : nil }
            return QuotaWindow(used: consumed / ceiling * 100, resetAt: absolute ?? relative)
        }
    }

    private struct Number: Decodable {
        let value: Double?

        init(from decoder: Decoder) throws {
            let input = try decoder.singleValueContainer()
            let parsed = (try? input.decode(Double.self)) ?? (try? input.decode(String.self)).flatMap(Double.init)
            value = parsed.flatMap { $0.isFinite ? $0 : nil }
        }
    }
}

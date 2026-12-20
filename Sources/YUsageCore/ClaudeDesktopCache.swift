import CryptoKit
import Foundation
import UsageLogReader
import zlib

/// Chromium Simple Cache v5. Derive just the usage filenames, never enumerate the
/// browser cache or load cookies. An unknown layout is a cache miss.
enum ClaudeDesktopCache {
    static let queries = ["?cedar_ember=1&skip_spend=1", "?via=plan&pace=1", ""]
    static func key(organization: String, query: String) -> Data {
        Data("1/0/https://claude.ai/api/organizations/\(organization)/usage\(query)".utf8)
    }

    static func filename(_ key: Data) -> String {
        // Chromium uses the first eight SHA-1 bytes in little-endian order as its disk index.
        Insecure.SHA1.hash(data: key).prefix(8).reversed().map { String(format: "%02x", $0) }.joined() + "_0"
    }

    static func read(directory: URL, organization: String, account: String, now: Date) -> ProbeReport {
        var report = ProbeReport()
        var detailed: QuotaReading?
        for query in queries {
            let key = key(organization: organization, query: query)
            let file = directory.appending(path: filename(key))
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
                  attributes[.type] as? FileAttributeType == .typeRegular,
                  let entry = boundedData(file, maximum: 512 * 1024),
                  let (body, date) = unpack(entry, key: key, now: now),
                  let payload = try? JSONDecoder().decode(DesktopUsage.self, from: body) else { continue }
            // Desktop refreshes plan usage and card inventory independently.
            if let reading = payload.reading(account: account, at: date) {
                if date > (report.reading?.capturedAt ?? .distantPast) { report.reading = reading }
                if query == "?via=plan&pace=1", reading.claudeDetails != nil { detailed = reading }
            }
            if date > (report.credits?.capturedAt ?? .distantPast),
               let cards = payload.cedar_ember?.reading(account: account, at: date) { report.credits = cards }
        }
        // Card refreshes can omit spending settings and pace. Keep the complete
        // plan response as a dated detail only if the weekly cycle still matches.
        if let detailed, let latest = report.reading, latest.capturedAt > detailed.capturedAt,
           let week = latest.groups.first?.windows[.week], let end = week.resetAt, end > now,
           let prior = detailed.groups.first?.windows[.week], prior.resetAt == end, week.used >= prior.used {
            report.reading?.claudeDetails = detailed.claudeDetails
        }
        return report
    }

    static func unpack(_ bytes: Data, key: Data, now: Date) -> (Data, Date)? {
        let start = 24 + key.count
        let footer = bytes.count - 24
        guard footer > start + 24 + 32 else { return nil }
        func word(_ offset: Int) -> UInt32 {
            bytes.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
        }
        func magic(_ offset: Int) -> UInt64 {
            bytes.withUnsafeBytes { UInt64(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt64.self)) }
        }
        func crc(_ range: Range<Int>) -> UInt32 {
            bytes[range].withUnsafeBytes { UInt32(crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, UInt32($0.count))) }
        }
        guard magic(0) == 0xfcfb6d1ba7725c30, word(8) == 5, word(12) == key.count,
              bytes[24..<start].elementsEqual(key), magic(footer) == 0xf4fa6f45970d41d8, word(footer + 8) == 3,
              bytes[(footer - 32)..<footer].elementsEqual(SHA256.hash(data: key)) else { return nil }
        let metadata = (footer - 32 - Int(word(footer + 16)))..<(footer - 32)
        let end = metadata.lowerBound - 24
        guard end > start, magic(end) == 0xf4fa6f45970d41d8, word(end + 8) == 1,
              crc(start..<end) == word(end + 12), crc(metadata) == word(footer + 12) else { return nil }

        // Only decode the HTTP date and encoding. Cache mtime can change on a local read.
        let parts = bytes[metadata].split(separator: 0)
        guard let status = parts.firstIndex(where: { $0.starts(with: "HTTP/".utf8) }),
              parts[status].split(separator: 32).dropFirst().first?.elementsEqual("200".utf8) == true else { return nil }
        func header(_ name: String) -> String? {
            guard let part = parts.dropFirst(status + 1).first(where: { $0.starts(with: name.utf8) }) else { return nil }
            return String(decoding: part.dropFirst(name.utf8.count), as: UTF8.self).trimmingCharacters(in: .whitespaces)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        guard header("content-type:")?.hasPrefix("application/json") == true,
              let text = header("date:"), let date = formatter.date(from: text),
              date <= now.addingTimeInterval(120), now.timeIntervalSince(date) < 8 * 86_400 else { return nil }
        switch header("content-encoding:") {
        case "zstd":
            var output = Data(count: 256 * 1024)
            let size = output.withUnsafeMutableBytes { dst in
                bytes[start..<end].withUnsafeBytes { src in
                    yu_decode_zstd(src.bindMemory(to: UInt8.self).baseAddress, src.count,
                                   dst.bindMemory(to: UInt8.self).baseAddress, dst.count)
                }
            }
            guard size > 0 else { return nil }
            output.count = size
            return (output, date)
        case nil, "identity": return (bytes.subdata(in: start..<end), date)
        default: return nil
        }
    }
}

private struct DesktopUsage: Decodable {
    struct Window: Decodable {
        let utilization: Double?
        let utilization_precise: Double?
        let resets_at: String?
        enum CodingKeys: CodingKey { case utilization, utilization_precise, resets_at }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            utilization = try? c.decode(Double.self, forKey: .utilization)
            utilization_precise = try? c.decode(Double.self, forKey: .utilization_precise)
            resets_at = try? c.decode(String.self, forKey: .resets_at)
        }
        func window(at date: Date, start: Date? = nil) -> QuotaWindow? {
            guard let used = percent(utilization_precise) ?? utilization, (0...100).contains(used) else { return nil }
            let end = isoDate(resets_at).flatMap { $0 > date ? $0 : nil }
            return QuotaWindow(used: used, resetAt: end, startAt: start.flatMap { $0 <= date ? $0 : nil })
        }
    }
    struct Breakdown: Decodable {
        struct Row: Decodable { let key: String; let percent: Double }
        let window_started_at: String?
        let rows: [Row]?
        enum CodingKeys: CodingKey { case window_started_at, rows }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            window_started_at = try? c.decode(String.self, forKey: .window_started_at)
            rows = try? c.decode([Row].self, forKey: .rows)
        }
    }
    struct Limit: Decodable {
        struct Scope: Decodable {
            struct Model: Decodable { let display_name: String? }
            let model: Model?
        }
        let kind: String?
        let scope: Scope?
        let percent_precise: Double?
        let percent: Double?
        let resets_at: String?
    }
    struct Share: Decodable { let limit_index: Int; let allowance_percent_of_weekly: Double }
    struct Pace: Decodable { let state: String?; let runs_out_at: String? }
    struct Extra: Decodable {
        let is_enabled: Bool?
        let used_credits: Double?
        let monthly_limit: Double?
        let currency: String?
        let decimal_places: Int?
        let spend_limit_reached: Bool?
    }
    let limits: [Limit]?
    let weekly_scoped_shares: [Share]?
    let pace: Pace?
    let extra_usage: Extra?
    let five_hour: Window?
    let seven_day: Window?
    let seven_day_breakdown: Breakdown?
    let cedar_ember: Inventory?

    // A card schema change must not discard the independently useful quota windows.
    enum CodingKeys: CodingKey { case five_hour, seven_day, seven_day_breakdown, cedar_ember, limits, weekly_scoped_shares, pace, extra_usage }
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        five_hour = try? fields.decode(Window.self, forKey: .five_hour)
        seven_day = try? fields.decode(Window.self, forKey: .seven_day)
        seven_day_breakdown = try? fields.decode(Breakdown.self, forKey: .seven_day_breakdown)
        limits = try? fields.decode([Limit].self, forKey: .limits)
        weekly_scoped_shares = try? fields.decode([Share].self, forKey: .weekly_scoped_shares)
        extra_usage = try? fields.decode(Extra.self, forKey: .extra_usage)
        pace = try? fields.decode(Pace.self, forKey: .pace)
        cedar_ember = try? fields.decode(Inventory.self, forKey: .cedar_ember)
    }

    func reading(account: String, at date: Date) -> QuotaReading? {
        var windows: [QuotaPeriod: QuotaWindow] = [:]
        windows[.fiveHours] = five_hour?.window(at: date)
        windows[.week] = seven_day?.window(at: date, start: isoDate(seven_day_breakdown?.window_started_at))
        guard !windows.isEmpty else { return nil }
        var result = QuotaReading(agent: .claude, account: account, source: .claudeDesktopCache, capturedAt: date,
                            groups: [.init(id: "claude", name: "共用额度", windows: windows)])
        result.claudeDetails = details(at: date)
        return result
    }

    private func details(at date: Date) -> ClaudeDetails? {
        var models: [ClaudeDetails.Model] = []
        for (index, limit) in (limits ?? []).prefix(64).enumerated() where limit.kind == "weekly_scoped" {
            guard let name = quotaLabel(limit.scope?.model?.display_name),
                  let used = percent(limit.percent_precise) ?? percent(limit.percent),
                  !models.contains(where: { $0.name == name }) else { continue }
            let share = weekly_scoped_shares?.first { $0.limit_index == index }
            models.append(.init(name: name, used: used, weeklyShare: percent(share?.allowance_percent_of_weekly),
                                resetAt: isoDate(limit.resets_at).flatMap { $0 > date ? $0 : nil }))
        }
        var distribution: [String: Double] = [:]
        for row in seven_day_breakdown?.rows ?? [] where ["claude_code", "chat", "cowork", "other"].contains(row.key) {
            distribution[row.key] = percent(row.percent)
        }
        let extra = extra_usage
        let state = quotaLabel(pace?.state)
        guard !models.isEmpty || !distribution.isEmpty || extra?.is_enabled != nil || state != nil else { return nil }
        let currency = extra?.currency.flatMap { $0.utf8.count == 3 && $0.utf8.allSatisfy { (65...90).contains($0) } ? $0 : nil }
        func amount(_ minor: Double?) -> Double? {
            guard extra?.is_enabled == true, currency != nil, let minor, minor >= 0, minor.isFinite,
                  let places = extra?.decimal_places, (0...6).contains(places) else { return nil }
            return minor / pow(10, Double(places))
        }
        return ClaudeDetails(capturedAt: date, models: models, distribution: distribution, pace: state,
                             runsOutAt: isoDate(pace?.runs_out_at), extraEnabled: extra?.is_enabled,
                             extraUsed: amount(extra?.used_credits), extraLimit: amount(extra?.monthly_limit),
                             currency: currency, limitReached: extra?.spend_limit_reached)
    }

    struct Inventory: Decodable {
        struct Grant: Decodable {
            let id: String?
            let resets_left, resets_total: Int
            let starts_at, ends_at: String?
            let paused: Bool
            let usable_now: Bool?
        }
        let eligible: Bool
        let grants: [Grant]

        func reading(account: String, at date: Date) -> CreditReading? {
            guard grants.count <= 200 else { return nil }
            var cards: [CreditGrant] = []
            var scheduled: [ScheduledCredit] = []
            var seen = Set<String>()
            for grant in grants where eligible && !grant.paused && grant.resets_left > 0 {
                guard (1...50).contains(grant.resets_left), grant.resets_left <= grant.resets_total,
                      let start = isoDate(grant.starts_at) else { continue }
                let end = isoDate(grant.ends_at)
                guard grant.ends_at == nil || end.map({ $0 > max(date, start) }) == true else { continue }
                let id = opaqueID(grant.id ?? "\(start.timeIntervalSince1970)|\(grant.ends_at ?? "")")
                guard seen.insert(id).inserted else { continue }
                if start > date {
                    scheduled.append(.init(id: id, quantity: grant.resets_left, startsAt: start, expiresAt: end))
                } else if grant.usable_now != false {
                    for index in 0..<grant.resets_left {
                        cards.append(.init(id: "\(id)-\(index)", title: "可用重置卡", grantedAt: start, expiresAt: end))
                    }
                }
            }
            return CreditReading(agent: .claude, source: QuotaSource.claudeDesktopCache.rawValue, account: account,
                                 capturedAt: date, value: .inventory(count: cards.count, grants: cards), scheduled: scheduled)
        }
    }
}

private func percent(_ value: Double?) -> Double? {
    value.flatMap { (0...100).contains($0) ? $0 : nil }
}

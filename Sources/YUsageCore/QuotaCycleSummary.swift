import Foundation

/// One finished (or current) quota cycle, recorded from quota readings while YUsage runs.
public struct QuotaCycleRecord: Hashable, Codable, Sendable {
    public var agent: Agent
    public var period: QuotaPeriod = .week
    public var start: Date?
    /// Absent in older ledgers, which stored inferred and provider starts in the same field.
    var hasProviderStart: Bool?
    /// Reset time.
    public var end = Date(timeIntervalSince1970: 0)
    public var group: String?
    public var peakUsedPercent: Double = 0
    /// First reading at or above 99.5 %.
    public var reachedLimitAt: Date?
    public var current = false
}

extension QuotaCycleRecord {
    public init() { self.init(agent: .codex) }
}

/// One agent's displayed quota, from a single independently resetting group.
public struct QuotaCycleSummary: Equatable, Sendable {
    public let agent: Agent
    public let period: QuotaPeriod
    public let completed: [QuotaCycleRecord]
    public let ongoing: QuotaCycleRecord?
    public let shortHits: Int

    public var recent: ArraySlice<QuotaCycleRecord> { completed.suffix(4) }
    public var hits: [QuotaCycleRecord] { recent.filter(Self.hit) }
    public var start: Date? {
        if let first = completed.first { return first.start }
        // A legacy start may precede a gap of several missed resets.
        guard let ongoing, let start = ongoing.start, start < ongoing.end,
              ongoing.end.timeIntervalSince(start) <= Self.lengths(period).upperBound else { return nil }
        return start
    }
    public var shown: ArraySlice<QuotaCycleRecord> { (completed + [ongoing].compactMap { $0 }).suffix(8) }
    public var averageWait: TimeInterval? {
        let waits = hits.compactMap { cycle in cycle.reachedLimitAt.map { cycle.end.timeIntervalSince($0) } }
        return waits.isEmpty ? nil : waits.reduce(0, +) / Double(waits.count)
    }

    public func usesCalendarUnit(at now: Date) -> Bool {
        guard period != .fiveHours, let last = recent.last, let start = last.start else { return false }
        guard now.timeIntervalSince(last.end) <= last.end.timeIntervalSince(start) + 3720 else { return false }
        return zip(recent, recent.dropFirst()).allSatisfy { a, b in
            b.start.map { abs($0.timeIntervalSince(a.end)) <= 120 } ?? false
        }
    }

    private static func hit(_ c: QuotaCycleRecord) -> Bool { c.reachedLimitAt != nil || c.peakUsedPercent >= 99.5 }

    // Allow reset timestamp rounding and DST. Calendar months can be 28–31 days.
    private static func lengths(_ period: QuotaPeriod) -> ClosedRange<TimeInterval> {
        switch period {
        case .fiveHours: return (5 * 3600 - 120)...(5 * 3600 + 120)
        case .week: return (7 * 86400 - 3720)...(7 * 86400 + 3720)
        case .month: return (28 * 86400 - 3720)...(31 * 86400 + 3720)
        }
    }

    private static func merged(_ entries: [QuotaCycleRecord]) -> [QuotaCycleRecord] {
        // Old ledgers appended a new entry when a provider revised a reset by a few seconds.
        // Its start and highest reading can therefore be in different entries for the same reset.
        var windows: [QuotaCycleRecord] = []
        for c in entries.sorted(by: { $0.end < $1.end }) {
            if var last = windows.last, c.end.timeIntervalSince(last.end) <= 120,
               !(last.hasProviderStart == true && c.hasProviderStart == true && last.start != c.start) {
                last.end = c.end
                if c.hasProviderStart == true { last.start = c.start; last.hasProviderStart = true }
                else if last.hasProviderStart != true { last.start = [last.start, c.start].compactMap { $0 }.min() }
                last.reachedLimitAt = [last.reachedLimitAt, c.reachedLimitAt].compactMap { $0 }.min()
                last.peakUsedPercent = max(last.peakUsedPercent, c.peakUsedPercent)
                last.current = last.current || c.current
                windows[windows.count - 1] = last
            } else { windows.append(c) }
        }
        return windows
    }

    private static func summarize(_ entries: [QuotaCycleRecord], now: Date) -> Self {
        let windows = merged(entries)
        let period = entries[0].period
        var completed: [QuotaCycleRecord] = []
        for var c in windows where c.end <= now {
            guard let start = c.start, lengths(period).contains(c.end.timeIntervalSince(start)) else { continue }
            if let previous = completed.last, start < previous.end.addingTimeInterval(-120) { continue }
            c.current = false
            completed.append(c)
        }
        return Self(agent: entries[0].agent, period: period, completed: completed,
                    ongoing: windows.last { $0.current && $0.end > now }, shortHits: 0)
    }

    private var priority: (Int, Int, Int, Double) {
        (completed.count >= 2 ? 1 : 0, hits.count, recent.count, recent.map(\.peakUsedPercent).max() ?? 0)
    }
    private struct Key: Hashable { let group: String?; let period: QuotaPeriod }

    public static func make(_ records: [QuotaCycleRecord], now: Date) -> [Self] {
        let agents = Dictionary(grouping: records, by: \.agent)
        return Agent.displayedAgents.compactMap { agent in
            // Prefer the Grok Build series and use Cursor records for older ledgers.
            let records = agents[agent] ?? (agent == .grok ? agents[.cursor] : nil) ?? []
            let groups = Dictionary(grouping: records) { Key(group: $0.group, period: $0.period) }
            let series = groups.mapValues { summarize($0, now: now) }
            // Keep one row per agent. Among weekly and monthly quotas prefer the group with the strongest
            // evidence of pressure. Never add together parallel model groups or different cadences.
            let long = series.keys.filter { $0.period != .fiveHours }
            let keys = (long.isEmpty ? Array(series.keys) : long).sorted {
                ($0.period.rawValue, $0.group ?? "") < ($1.period.rawValue, $1.group ?? "")
            }
            guard let key = keys.max(by: { series[$0]!.priority < series[$1]!.priority }),
                  let picked = series[key] else { return nil }
            let short = merged(groups[Key(group: key.group, period: .fiveHours)] ?? [])
            let hits = key.period == .fiveHours ? 0 : short.filter { c in
                hit(c) && picked.recent.contains { week in
                    guard let start = week.start else { return false }
                    if let hit = c.reachedLimitAt { return hit >= start && hit < week.end }
                    guard let s = c.start else { return false }
                    return s >= start && c.end <= week.end
                }
            }.count
            return Self(agent: agent, period: picked.period, completed: picked.completed, ongoing: picked.ongoing, shortHits: hits)
        }
    }
}

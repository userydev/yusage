import Foundation

public enum UsageInsights {
    public static func make(report: UsageAnalysisReport, metric: UsageMetric, cycles: [QuotaCycleRecord], now: Date) -> [UsageInsight] {
        let total = report.totals.amount.value(metric)
        var cards: [UsageInsight] = []
        if total > 0 {
            let long = report.causes[.longContext] ?? UsageAmount()
            let share = long.value(metric) / total
            if share >= 0.15 {
                let sessions = report.sessions.filter { ($0.byCause[.longContext]?.tokens ?? 0) > 0 }
                cards.append(.init(kind: .longContext(share: share, amount: long, sessions: sessions.count), weight: long.value(metric)))
            } else {
                cards.append(.init(kind: .contextUnderControl(share: share), weight: 0))
            }
            let sub = report.causes[.subagent] ?? UsageAmount()
            let children = report.sessions.filter { $0.kind == .subagent }
            if sub.value(metric) / total >= 0.05, !children.isEmpty {
                let opening = children.compactMap { $0.openingContext ?? $0.contextSketch.first }.sorted()
                let median = opening.isEmpty ? 0 : opening[(opening.count - 1) / 2] + (opening[opening.count / 2] - opening[(opening.count - 1) / 2]) / 2
                cards.append(.init(kind: .subagents(share: sub.value(metric) / total, amount: sub, count: children.count,
                                                   medianOpeningContext: median, shortCount: children.filter { $0.requests < 15 }.count),
                                   weight: sub.value(metric) * 0.5))
            }
            let rebuilds = report.sessions.reduce(0) { $0 + $1.cacheRebuilds }
            if rebuilds >= 3 {
                let amount = report.causes[.cacheRebuild] ?? UsageAmount()
                cards.append(.init(kind: .cacheRebuilds(count: rebuilds, share: amount.value(metric) / total, amount: amount,
                                                       sessions: report.sessions.filter { $0.cacheRebuilds > 0 }.count),
                                   weight: amount.value(metric)))
            }
            if let longest = report.sessions.filter({ $0.kind == .main }).max(by: {
                $0.end.timeIntervalSince($0.start) < $1.end.timeIntervalSince($1.start)
            }), longest.end.timeIntervalSince(longest.start) >= 20 * 3600 {
                cards.append(.init(kind: .longestSession(longest), weight: longest.amount.value(metric) * 0.6))
            }
        }
        cards.sort { $0.weight > $1.weight }
        if report.query.model == nil, report.query.project == nil, let quota = quotaCard(cycles, agent: report.query.agent, now: now) {
            return Array(cards.prefix(3)) + [quota]
        }
        return Array(cards.prefix(4))
    }

    private static func quotaCard(_ cycles: [QuotaCycleRecord], agent: Agent?, now: Date) -> UsageInsight? {
        let weeks = Dictionary(grouping: cycles.filter { $0.period == .week && !$0.current && $0.end <= now }, by: \.agent)
        var best: (Agent, [QuotaCycleRecord], [QuotaCycleRecord])?
        for candidate in Agent.allCases where agent == nil || candidate == agent {
            // Independently resetting groups are parallel limits. Four group resets can occur in one week.
            let groups = Dictionary(grouping: weeks[candidate] ?? [], by: { $0.group ?? "" })
            for key in groups.keys.sorted() {
                let recent = Array((groups[key] ?? []).sorted { $0.end > $1.end }.prefix(4))
                let hits = recent.filter { $0.peakUsedPercent >= 99.5 }
                if hits.count >= 2, hits.count > (best?.2.count ?? 0) { best = (candidate, recent, hits) }
            }
        }
        guard let (tight, recent, hits) = best, let first = recent.last, let last = recent.first else { return nil }
        let start = first.start ?? first.end.addingTimeInterval(-7 * 86400)
        var spare: (Agent, Double)?
        for candidate in Agent.allCases where candidate != tight {
            let sameWeeks = (weeks[candidate] ?? []).filter { $0.end > start && $0.end <= last.end }
            if let peak = sameWeeks.map(\.peakUsedPercent).max(), peak < 80, peak < (spare?.1 ?? 80) { spare = (candidate, peak) }
        }
        let waits = hits.compactMap { cycle in cycle.reachedLimitAt.map { cycle.end.timeIntervalSince($0) } }
        return .init(kind: .quotaTight(agent: tight, period: .week, cycles: recent.count, limitHits: hits.count,
                                      averageWait: waits.isEmpty ? nil : waits.reduce(0,+) / Double(waits.count),
                                      spareAgent: spare?.0, sparePeak: spare?.1), weight: 0)
    }
}

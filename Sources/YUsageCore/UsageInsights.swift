import Foundation

package extension Dictionary where Key == UsageCause, Value == UsageAmount {
    func classifiedTotal(for metric: UsageMetric) -> Double {
        UsageCause.allCases.reduce(0) { $0 + (self[$1]?.value(metric) ?? 0) }
    }
}

public enum UsageInsights {
    public static func make(report: UsageAnalysisReport, metric: UsageMetric, cycles: [QuotaCycleRecord], now: Date) -> [UsageInsight] {
        let total = report.causes.classifiedTotal(for: metric)
        var cards: [UsageInsight] = []
        if total > 0 {
            let long = report.causes[.longContext] ?? UsageAmount()
            let share = long.value(metric) / total
            if share >= 0.15 {
                let sessions = report.sessions.filter { ($0.byCause[.longContext]?.value(metric) ?? 0) > 0 }
                cards.append(.init(kind: .longContext(share: share, amount: long, sessions: sessions.count), weight: long.value(metric)))
            } else if report.totals.contextRequests > 0 {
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
        }
        if report.totals.amount.value(metric) > 0, let longest = report.sessions.filter({ $0.kind == .main }).max(by: {
            $0.activeDuration < $1.activeDuration
        }), longest.activeDuration >= 8 * 3600 {
            cards.append(.init(kind: .longestSession(longest), weight: longest.amount.value(metric) * 0.6))
        }
        cards.sort { $0.weight > $1.weight }
        if report.query.model == nil, report.query.project == nil, let quota = quotaCard(cycles, agent: report.query.agent, now: now) {
            return Array(cards.prefix(3)) + [quota]
        }
        return Array(cards.prefix(4))
    }

    private static func quotaCard(_ cycles: [QuotaCycleRecord], agent: Agent?, now: Date) -> UsageInsight? {
        let summaries = QuotaCycleSummary.make(cycles, now: now)
        let candidates = summaries.filter { (agent == nil || $0.agent == agent?.quotaOwner) && $0.hits.count >= 2 }
        guard let tight = candidates.max(by: { $0.hits.count < $1.hits.count }),
              let start = tight.recent.first?.start, let end = tight.recent.last?.end else { return nil }
        var spare: (Agent, Double)?
        for other in summaries where other.agent != tight.agent && other.period == tight.period {
            let samePeriod = other.completed.filter { $0.end > start && $0.end <= end }
            if samePeriod.count >= 2, let peak = samePeriod.map(\.peakUsedPercent).max(), peak < (spare?.1 ?? 80) {
                spare = (other.agent, peak)
            }
        }
        return .init(kind: .quotaTight(agent: tight.agent, period: tight.period, cycles: tight.recent.count, limitHits: tight.hits.count,
                                      averageWait: tight.averageWait, spareAgent: spare?.0, sparePeak: spare?.1), weight: 0)
    }
}

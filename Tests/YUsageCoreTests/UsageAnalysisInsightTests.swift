import Foundation
import XCTest
@testable import YUsageCore

final class UsageAnalysisInsightTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_730_000_000)

    private func amount(_ n: Int64, cost: Double? = nil) -> UsageAmount {
        var amount = UsageAmount()
        amount.tokens = n
        amount.cost = cost ?? Double(n)
        return amount
    }

    private func cycle(_ agent: Agent, _ week: Int, _ peak: Double, current: Bool = false) -> QuotaCycleRecord {
        var c = QuotaCycleRecord()
        c.agent = agent
        c.end = now.addingTimeInterval(-Double(week) * 7 * 86400)
        c.start = c.end.addingTimeInterval(-7 * 86400)
        c.current = current
        c.peakUsedPercent = peak
        if peak >= 99.5 { c.reachedLimitAt = c.end.addingTimeInterval(-3600) }
        return c
    }

    func testInsightCutoffsRankingAndQuotaReservation() {
        var report = UsageAnalysisReport()
        var main = UsageSessionSummary()
        main.start = now.addingTimeInterval(-20 * 3600)
        main.end = now
        main.activeDuration = 8 * 3600
        main.amount = amount(100)
        main.byCause[.longContext] = amount(15)
        main.cacheRebuilds = 3
        var first = UsageSessionSummary()
        first.kind = .subagent
        first.contextSketch = [10,30]
        first.requests = 14
        var second = first
        second.contextSketch = [20]
        second.requests = 15
        report.totals.amount = amount(100)
        report.totals.contextRequests = 20
        report.totals.overThreshold = amount(15, cost: 14)
        report.causes = [.longContext: amount(7, cost: 6), .cacheRebuild: amount(10), .subagent: amount(5, cost: 4.9)]
        report.sessions = [main,first,second]
        let normal = UsageInsights.make(report: report, metric: .tokens, cycles: [], now: now)
        XCTAssertEqual(normal.map(\.weight), [60,15,10,2.5])
        XCTAssertEqual(normal[0].kind, .longestSession(main))
        XCTAssertEqual(normal[1].kind, .longContext(share: 0.15, amount: amount(15, cost: 14), sessions: 1))
        XCTAssertEqual(normal[2].kind, .cacheRebuilds(count: 3, share: 0.1, amount: amount(10), sessions: 1))
        XCTAssertEqual(normal[3].kind, .subagents(share: 0.05, amount: amount(5, cost: 4.9), count: 2,
                                                 medianOpeningContext: 15, shortCount: 1))
        let costs = UsageInsights.make(report: report, metric: .cost, cycles: [], now: now)
        XCTAssertEqual(costs.last?.kind, .contextUnderControl(share: 0.14))
        XCTAssertEqual(costs.count, 3)
        var cycles = (0..<5).map { cycle(.codex, $0, $0 == 2 || $0 == 3 ? 90 : 99.5) }
        cycles.append(cycle(.codex, -1, 100, current: true))
        cycles += (0..<4).flatMap { [cycle(.claude, $0, 70),cycle(.grok, $0, 60),cycle(.cursor, $0, 80)] }
        let cards = UsageInsights.make(report: report, metric: .tokens, cycles: cycles, now: now)
        XCTAssertEqual(cards.count, 4)
        XCTAssertEqual(cards.last?.kind, .quotaTight(agent: .codex, period: .week, cycles: 4, limitHits: 2,
                                                     averageWait: 3600, spareAgent: .grok, sparePeak: 60))
        report.query.model = "m"
        XCTAssertEqual(UsageInsights.make(report: report, metric: .tokens, cycles: cycles, now: now), normal)
        report.query.model = nil
        report.query.project = ""
        XCTAssertEqual(UsageInsights.make(report: report, metric: .tokens, cycles: cycles, now: now), normal)
        report.query.project = nil
        report.sessions = []
        report.causes = [:]
        report.totals.overThreshold = UsageAmount()
        XCTAssertEqual(UsageInsights.make(report: report, metric: .tokens, cycles: [], now: now).map(\.kind), [.contextUnderControl(share: 0)])
    }

    func testLongestSessionUsesEightActiveHoursAndMainSessionsOnly() {
        var report = UsageAnalysisReport()
        report.totals.amount = amount(100)
        var resumed = UsageSessionSummary()
        resumed.start = now.addingTimeInterval(-60 * 86400)
        resumed.end = now
        resumed.activeDuration = 8 * 3600 - 1
        var child = resumed
        child.kind = .subagent
        child.activeDuration = 36 * 3600
        var script = child
        script.kind = .script
        report.sessions = [resumed, child, script]
        func longest(_ report: UsageAnalysisReport) -> [UsageSessionSummary] {
            UsageInsights.make(report: report, metric: .tokens, cycles: [], now: now).compactMap {
                if case .longestSession(let session) = $0.kind { return session }
                return nil
            }
        }
        XCTAssertTrue(longest(report).isEmpty)
        var eligible = resumed
        eligible.start = now.addingTimeInterval(-9 * 3600)
        eligible.activeDuration = 8 * 3600
        report.sessions.append(eligible)
        XCTAssertEqual(longest(report), [eligible])
    }

    func testQuotaCyclesSurviveReloadSwitchAccountAndRetainFirstHit() throws {
        var ledger = QuotaLedger()
        func reading(_ time: Int, _ used: Double, due: Int = 100, account: String = "a", group: String = "main") -> QuotaReading {
            let group = QuotaGroup(id: group, name: group, windows: [.week: QuotaWindow(used: used, resetAt: now.addingTimeInterval(Double(due)))!])
            return QuotaReading(agent: .codex, account: account, source: .codexAppServer, capturedAt: now.addingTimeInterval(Double(time)), groups: [group])
        }
        ledger.seed([reading(1,80), reading(2,99.5)], now: now)
        for r in [reading(3,100), reading(4,93),reading(101,10,due:200),reading(102,20,due:200,group:"other")] {
            _ = ledger.record(r, now: r.capturedAt)
        }
        ledger = try JSONDecoder().decode(QuotaLedger.self, from: JSONEncoder().encode(ledger))
        let old = try XCTUnwrap(ledger.quotaCycles().first { !$0.current })
        XCTAssertEqual(old.peakUsedPercent, 100)
        XCTAssertEqual(old.reachedLimitAt, now.addingTimeInterval(2))
        XCTAssertEqual(ledger.quotaCycles().filter(\.current).count, 2)
        _ = ledger.record(reading(103,50,due:210,account:"b"), now: now)
        XCTAssertEqual(ledger.quotaCycles().map(\.peakUsedPercent), [50])
        _ = ledger.record(reading(104,51,due:200), now: now)
        XCTAssertEqual(ledger.quotaCycles().count, 3)
        let distant = 27*7*86400
        _ = ledger.record(reading(distant,1,due:distant+100), now: now.addingTimeInterval(Double(distant)))
        XCTAssertEqual(ledger.quotaCycles().count, 1)
    }
}

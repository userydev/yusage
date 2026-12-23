import Foundation
import XCTest
@testable import YUsageCore

final class QuotaCycleTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_730_000_000)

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

    func testCompleteQuotaGroupsKeepParallelWeeksAndFiveHourWindowsSeparate() throws {
        var weeks = [cycle(.codex, 0, 100), cycle(.codex, 1, 100)]
        for i in weeks.indices { weeks[i].group = "main" }
        var parallel = weeks[0]
        parallel.group = "parallel"
        var short = weeks[0]
        short.period = .fiveHours
        short.start = short.end.addingTimeInterval(-5 * 3600)
        var duplicate = weeks[0]
        duplicate.end.addTimeInterval(1)
        duplicate.start = nil
        weeks[0].peakUsedPercent = 60
        weeks[0].reachedLimitAt = nil
        var earlier = short
        earlier.end = weeks[1].start!
        earlier.start = earlier.end.addingTimeInterval(-5 * 3600)
        earlier.reachedLimitAt = earlier.end.addingTimeInterval(-60)
        var crossing = short
        crossing.start = weeks[0].end.addingTimeInterval(-3600)
        crossing.end = crossing.start!.addingTimeInterval(5 * 3600)
        crossing.reachedLimitAt = weeks[0].end.addingTimeInterval(-1)
        crossing.current = true
        let records = weeks + [short, earlier, crossing, crossing, parallel, duplicate]
        let group = try XCTUnwrap(QuotaCycleSummary.make(records, now: now.addingTimeInterval(3)).first)
        XCTAssertEqual(group.completed.count, 2)
        XCTAssertEqual(group.hits.count, 2)
        XCTAssertEqual(group.shortHits, 2)
        XCTAssertEqual(group.start, weeks[1].start)
    }

    func testNewLedgerAndRevisedResetEstimatesDoNotCountAsWeeks() throws {
        var partial = cycle(.codex, 0, 100)
        partial.start = nil
        let future = cycle(.codex, -1, 100) // Superseded estimate still marked finished in an older ledger.
        var running = future
        running.current = true
        var gap = cycle(.codex, 1, 80)
        gap.start = gap.end.addingTimeInterval(-21 * 86400)
        let records = [partial, future, running, gap]
        let group = try XCTUnwrap(QuotaCycleSummary.make(records, now: now).first)
        XCTAssertTrue(group.completed.isEmpty)
        XCTAssertEqual(group.start, running.start)

        var ledger = QuotaLedger()
        func read(_ time: Date, reset: Date, used: Double) {
            let group = QuotaGroup(id: "main", name: "main", windows: [.week: QuotaWindow(used: used, resetAt: reset)!])
            let r = QuotaReading(agent: .codex, account: "a", source: .codexAppServer, capturedAt: time, groups: [group])
            _ = ledger.record(r, now: time)
        }
        let next = now.addingTimeInterval(7 * 86400)
        read(now.addingTimeInterval(-3600), reset: now, used: 30)
        read(now.addingTimeInterval(30), reset: next, used: 70)
        read(now.addingTimeInterval(90), reset: next.addingTimeInterval(1), used: 60)
        XCTAssertEqual(ledger.quotaCycles().count, 2)
        let ended = try XCTUnwrap(QuotaCycleSummary.make(ledger.quotaCycles(), now: next.addingTimeInterval(2)).first)
        XCTAssertEqual(ended.completed.map(\.peakUsedPercent), [70])
        XCTAssertEqual(ended.start, now)
    }

    func testMonthlyBackfillCountsCalendarMonthsAndRetainsFirstResetBoundary() throws {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        func date(_ month: Int) -> Date { c.date(from: DateComponents(year: 2024, month: month, day: 1))! }
        let months = (1...3).map { month in
            var record = QuotaCycleRecord()
            record.agent = .cursor
            record.period = .month
            record.start = date(month)
            record.end = date(month + 1)
            record.current = month == 3
            return record
        }
        let group = try XCTUnwrap(QuotaCycleSummary.make(months.reversed(), now: date(3)).first)
        XCTAssertEqual(group.start, date(1))
        XCTAssertEqual(group.completed.map(\.end), [date(2), date(3)])
        XCTAssertTrue(group.usesCalendarUnit(at: date(3)))
        let april = try XCTUnwrap(QuotaCycleSummary.make(months, now: date(4)).first)
        XCTAssertEqual(april.completed.count, 3)
        XCTAssertFalse(april.usesCalendarUnit(at: date(7)))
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

    func testConfirmedResetAndUpcomingResetsRemainDistinctAcrossAgents() throws {
        var ledger = QuotaLedger()
        let midnight = Date(timeIntervalSince1970: 1_715_299_200)
        let due = midnight.addingTimeInterval(-60), next = midnight.addingTimeInterval(5 * 3600)
        func reading(_ agent: Agent, at time: Date, used: Double, reset: Date?) -> QuotaReading {
            let group = QuotaGroup(id: "g", name: "General", windows: [.fiveHours: QuotaWindow(used: used, resetAt: reset)!])
            return QuotaReading(agent: agent, account: "local", source: agent == .codex ? .codexAppServer : .antigravityCLI,
                                capturedAt: time, groups: [group])
        }
        let before = due.addingTimeInterval(-60)
        _ = ledger.record(reading(.codex, at: before, used: 90, reset: due), now: before)
        _ = ledger.record(reading(.antigravity, at: before, used: 20, reset: next), now: before)
        XCTAssertEqual(ledger.calendarResets(now: midnight).first?.status, .awaiting)
        _ = ledger.record(reading(.codex, at: midnight, used: 2, reset: next), now: midnight)
        let restored = try JSONDecoder().decode(QuotaLedger.self, from: JSONEncoder().encode(ledger))
        let events = restored.calendarResets(now: midnight)
        XCTAssertEqual(events.filter { $0.status == .confirmed }.map(\.time), [due])
        XCTAssertEqual(Set(events.filter { $0.time == next }.map(\.agent)), [.codex, .antigravity])
        _ = ledger.record(reading(.antigravity, at: midnight, used: 20, reset: nil), now: midnight)
        XCTAssertFalse(ledger.calendarResets(now: midnight).contains { $0.agent == .antigravity })
    }

    func testOldLedgerPreservesConfirmedResetsAfterNotificationDedupExpires() throws {
        let when: TimeInterval = 1_715_515_200
        let legacy = #"{"readings":[],"buckets":{},"deliveredResets":{"codex:codexAppServer:local:g:week:1715515200":0},"seededThrough":{}}"#
        var ledger = try JSONDecoder().decode(QuotaLedger.self, from: Data(legacy.utf8))
        ledger.seed([], now: Date(timeIntervalSince1970: when + 40 * 86_400))
        XCTAssertEqual(ledger.calendarResets(now: .now).map(\.time), [Date(timeIntervalSince1970: when)])
    }
}

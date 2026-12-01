import XCTest
import YUsageCore
@testable import YUsage

@MainActor
final class UsageAnalysisTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_796_065_440)
    private func store() -> UsageAnalysisStore {
        let now = now
        return UsageAnalysisStore(provider: UsageAnalysisFixtureProvider(now: now), insights: UsageInsights.make(report:metric:cycles:now:), clock: { now })
    }
    func testPagingAndDrillingRetainYearPage() async throws {
        let s = store(), end = s.period.display.end
        XCTAssertFalse(s.canAdvance)
        s.page(-1)
        XCTAssertEqual(s.offset, 0)
        s.page(1)
        XCTAssertLessThan(s.period.display.end, end)
        s.page(-1)
        XCTAssertEqual(s.period.display.end, end)
        s.changeRange(.year)
        s.page(1)
        let year = s.period.display
        s.enterWeek(year.start)
        XCTAssertFalse(s.period.weekly)
        XCTAssertEqual(s.period.display.start, year.start)
        XCTAssertTrue(s.canAdvance)
        s.page(-1)
        XCTAssertGreaterThan(s.period.display.start, year.start)
        s.returnToYear()
        XCTAssertEqual(s.period.display, year)
        s.changeRange(.seven)
        s.refresh(debounce: false)
        await s.waitForReport()
        XCTAssertEqual(s.report?.buckets.count, 7)
    }
    func testFiltersAndUnpricedFallback() async throws {
        let s = store()
        s.agent = .claude
        s.agent = .cursor
        s.refresh(debounce: false)
        await s.waitForReport()
        XCTAssertEqual(s.report?.agents.map(\.agent), [.cursor])
        XCTAssertEqual(s.metric, .cost)
        XCTAssertEqual(s.effective, .tokens)
        s.project = "web-app"
        s.model = "cursor-auto"
        await s.waitForReport()
        XCTAssertEqual(s.report?.totals.amount.tokens, 0)
        s.clearFilters()
        await s.waitForReport()
        XCTAssertEqual(s.effective, .cost)
        s.metric = .tokens
        XCTAssertEqual(s.effective, .tokens)
    }
    func testCauseSelectionOrderAndExpandedSession() async throws {
        let s = store()
        s.refresh(debounce: false)
        await s.waitForReport()
        let report = try XCTUnwrap(s.report)
        s.selectCause(.longContext)
        s.selectCause(.longContext)
        XCTAssertEqual(s.cause, .longContext)
        let ranked = s.ranked(report.sessions)
        XCTAssertEqual(s.sessionCount(for: .longContext), ranked.count)
        XCTAssertEqual(ranked.map(s.value), ranked.map(s.value).sorted(by: >))
        s.toggleCause(.longContext)
        XCTAssertNil(s.cause)
        s.order = .duration
        let rows = s.ranked(report.sessions)
        let first = try XCTUnwrap(rows.first)
        s.openSession(first.id)
        await s.waitForDetail()
        XCTAssertEqual(s.detail?.summary.id, first.id)
        XCTAssertEqual(s.detail?.points.count, first.requests)
        s.closeSession()
        XCTAssertNil(s.expanded)
        XCTAssertNil(s.detail)
    }
    func testFixtureCauseMixAndDetailEvents() async throws {
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 11, minute: 4))!
        let s = UsageAnalysisStore(provider: UsageAnalysisFixtureProvider(now: date),
                                   insights: UsageInsights.make(report:metric:cycles:now:), clock: { date })
        s.refresh(debounce: false)
        await s.waitForReport()
        let r = try XCTUnwrap(s.report)
        for (cause, expected) in [(UsageCause.longContext, 53.0), (.subagent, 10), (.cacheRebuild, 10), (.normal, 27)] {
            let share = try XCTUnwrap(r.causes[cause]).cost * 100 / r.totals.amount.cost
            XCTAssertEqual(share, expected, accuracy: 2, cause.rawValue)
        }
        XCTAssertTrue(r.sessions.contains { $0.kind == .script })
        XCTAssertTrue(r.sessions.contains { $0.kind == .subagent })
        let first = try XCTUnwrap(s.ranked(r.sessions).first)
        s.openSession(first.id)
        await s.waitForDetail()
        let detail = try XCTUnwrap(s.detail)
        XCTAssertTrue(detail.points.contains { $0.compaction })
        XCTAssertTrue(detail.points.contains { $0.cacheRebuild })
        XCTAssertEqual(detail.points.filter(\.compaction).count, first.compactions)
        XCTAssertEqual(detail.points.filter(\.cacheRebuild).count, first.cacheRebuilds)
        XCTAssertFalse(detail.points.contains { $0.compaction && $0.cacheRebuild })
    }

    func testActiveTimeSortingAndElapsedDayAnnotation() {
        var intermittent = UsageSessionSummary()
        intermittent.id = "intermittent"
        intermittent.start = now
        intermittent.end = now.addingTimeInterval(86_401)
        intermittent.activeDuration = 9 * 60
        intermittent.amount.cost = 1
        var continuous = intermittent
        continuous.id = "continuous"
        continuous.end = now.addingTimeInterval(3_600)
        continuous.activeDuration = 3_600
        let s = store()
        s.order = .duration
        XCTAssertEqual(s.ranked([intermittent, continuous]).map(\.id), ["continuous", "intermittent"])
        XCTAssertEqual(AnalysisFormat.sessionDuration(intermittent, locale: .simplifiedChinese), "9 分钟（跨 2 天）")
        XCTAssertEqual(AnalysisFormat.sessionDuration(intermittent, locale: .english), "9 min (spanning 2 days)")
        intermittent.end = now.addingTimeInterval(86_400)
        intermittent.activeDuration = 0
        XCTAssertEqual(AnalysisFormat.sessionDuration(intermittent, locale: .simplifiedChinese), "0 分钟")
    }

    func testTokenHintIncludesOnlyReportedMissingBreakdowns() {
        XCTAssertEqual(AnalysisFormat.tokenHelp("缓存读取占 72%", missingDetails: 0, locale: .simplifiedChinese), "缓存读取占 72%")
        XCTAssertEqual(AnalysisFormat.tokenHelp("缓存读取占 72%", missingDetails: 3, locale: .simplifiedChinese),
                       "缓存读取占 72%\n3 次请求没有分项明细，按未缓存输入算")
    }

    func testComparisonStates() {
        var r = UsageAnalysisReport()
        r.query.interval = DateInterval(start: now,end: now.addingTimeInterval(100))
        r.query.previous = DateInterval(start: now.addingTimeInterval(-100),end: now)
        func comparison(_ value: Double = 12, _ prior: Double? = 10, cost: Bool = false) -> String {
            AnalysisFormat.comparison(r,current: value,prior: prior,cost: cost,label: "前 7 天",locale: .simplifiedChinese)
        }
        r.indexing = [.claude]
        XCTAssertEqual(comparison(), "读完后显示对比")
        r.indexing = []; r.earliestRecord = [.claude: now.addingTimeInterval(1)]
        XCTAssertEqual(comparison(), "数据不足，暂不对比")
        r.earliestRecord = [:]
        XCTAssertEqual(comparison(), "上期数据不全，暂不对比")
        r.previousComplete = true
        XCTAssertEqual(comparison(12, nil), "上期没有用量")
        XCTAssertEqual(comparison(), "比前 7 天 ↑ 20%")
        XCTAssertEqual(comparison(8), "比前 7 天 ↓ 20%")
        XCTAssertEqual(comparison(10), "与前 7 天持平")
        r.totals.amount.tokens = 100; r.totals.amount.pricedTokens = 100
        r.previousTotals = r.totals; r.previousTotals?.amount.pricedTokens = 89
        XCTAssertEqual(comparison(cost: true), "两段计价比例不同，不对比")
        r.previousTotals?.amount.pricedTokens = 90
        XCTAssertEqual(comparison(cost: true), "比前 7 天 ↑ 20%")
        r.query.previous = nil
        XCTAssertEqual(comparison(), "")
    }
    func testExclusivePercentagesAndReadableChartScales() {
        XCTAssertEqual(AnalysisFormat.shareLabels([46.5, 12, 5.75, 35.75]), ["46%", "12%", "6%", "36%"])
        XCTAssertEqual(AnalysisFormat.shareLabels([1, 1, 1]), ["34%", "33%", "33%"])
        XCTAssertEqual(AnalysisFormat.shareLabels([0, 0]), ["0%", "0%"])
        XCTAssertEqual(AnalysisFormat.shareLabels([99.01, 0.5, 0.49, 0]), ["99%", "1%", "<1%", "0%"])
        XCTAssertEqual(AnalysisFormat.shareLabels([50, 49.2, 0.4, 0.4]), ["50%", "50%", "<1%", "<1%"])
        XCTAssertEqual(AnalysisFormat.shareLabels([99.5, 0.5]), ["100%", "<1%"])
        XCTAssertEqual(UsageTokenFormat.compact(1_057_680_000, locale: .english, rounding: .toNearestOrAwayFromZero), "1.06B")
        for peak in [1, 200_000, 970_000, 2_000_000] {
            let ticks = ContextCurve.ticks(peak: peak, height: 189)
            XCTAssertLessThanOrEqual(ticks.count, 5)
            XCTAssertEqual(ticks.first, 0)
            XCTAssertGreaterThanOrEqual(ticks.last ?? 0, peak)
        }
        XCTAssertEqual(UsageTokenFormat.compact(875_000_000, locale: .simplifiedChinese, fractionDigits: 1, rounding: .toNearestOrAwayFromZero), "8.8亿")
        XCTAssertEqual(UsageTokenFormat.compact(1_996_000_000, locale: .simplifiedChinese, fractionDigits: 1, rounding: .toNearestOrAwayFromZero), "20亿")
    }

    func testNumberDurationAndLegacyThreshold() throws {
        XCTAssertEqual(AnalysisFormat.percent(1, 4_000), "<1%")
        XCTAssertEqual(AnalysisFormat.percent(0, 4_000), "0%")
        XCTAssertEqual(AnalysisFormat.amount(0.071,metric: .cost,locale: .english), "$0.07")
        XCTAssertEqual(AnalysisFormat.amount(1234.6,metric: .cost,locale: .english), "$1,235")
        XCTAssertEqual(AnalysisFormat.amount(200000,metric: .tokens,locale: .simplifiedChinese), "20万")
        XCTAssertEqual(AnalysisFormat.amount(200000,metric: .tokens,locale: .english), "200K")
        XCTAssertEqual(AnalysisFormat.duration(89,locale: .simplifiedChinese), "1 分钟")
        XCTAssertEqual(AnalysisFormat.duration(5400,locale: .simplifiedChinese), "1.5 小时")
        XCTAssertEqual(AnalysisFormat.duration(86_400, locale: .english), "1 day")
        XCTAssertEqual(AnalysisFormat.duration(172800,locale: .english), "2 days")
        var settings = try JSONDecoder().decode(UsageSettings.self, from: Data(#"{"shape":"bead","mode":"rotate","pinned":["codex"],"group":[],"resets":[],"credits":[]}"#.utf8))
        XCTAssertEqual(settings.longContextThreshold, 200_000)
        XCTAssertEqual(settings.shape, .bead)
        settings.longContextThreshold = 400_000
        XCTAssertEqual(try JSONDecoder().decode(UsageSettings.self,from: JSONEncoder().encode(settings)).longContextThreshold,400_000)
    }
}

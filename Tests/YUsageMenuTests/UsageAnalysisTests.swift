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
    func testMetricSparklinesDistinguishMissingBucketsFromMeasuredZero() {
        var r = UsageAnalysisReport()
        var price = UsageAmount()
        price.tokens = 20
        price.pricedTokens = 20
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        r.earliestRecord[.codex] = day.addingTimeInterval(86400)
        r.buckets = (0..<4).map { i in
            var b = UsageBucket()
            b.start = day.addingTimeInterval(Double(i) * 86400)
            if i != 2 { b.byAgent[.codex] = price }
            if i == 3 { b.byAgent[.codex]?.pricedTokens = 0 }
            return b
        }
        let series = UsageDashboard.metricTrends(r)
        XCTAssertEqual(series[0], [nil, 0, nil, nil])
        XCTAssertEqual(series[1], [nil, 20, nil, 20])
        XCTAssertEqual(series[2], [nil, 0, nil, 0])
        XCTAssertEqual(series[3], [nil, nil, nil, nil])
    }

    func testClaudeRebuildTipRequiresMoreThanHalfOfAllEvents() {
        var claude = UsageSessionSummary(), codex = UsageSessionSummary()
        claude.agent = .claude
        codex.agent = .codex
        XCTAssertFalse(claudeRebuildMajority(in: []))
        claude.cacheRebuilds = 2
        codex.cacheRebuilds = 2
        XCTAssertFalse(claudeRebuildMajority(in: [claude, codex]))
        claude.cacheRebuilds += 1
        XCTAssertTrue(claudeRebuildMajority(in: [claude, codex]))
        XCTAssertFalse(claudeRebuildMajority(in: [codex]))
    }

    func testDayStaysSelectedAcrossMidnight() async {
        var time = now
        let s = UsageAnalysisStore(provider: UsageAnalysisFixtureProvider(now: now), insights: UsageInsights.make, clock: { time })
        s.showDay(now)
        await s.waitForReport()
        let start = s.period.display.start
        XCTAssertFalse(s.canAdvance)
        time = s.calendar.date(byAdding: .day, value: 1, to: time)!
        s.indexUpdated(DailyTokenSnapshot())
        await s.waitForReport()
        XCTAssertEqual(s.report?.query.interval.start, start)
        XCTAssertTrue(s.canAdvance)
    }

    func testSelectedDayUsesLocalBoundariesAndResetsSelectionOnProjectFilter() async throws {
        let s = store()
        let target = s.calendar.date(byAdding: .day, value: -8, to: now)!
        s.showDay(target)
        await s.waitForReport()
        let start = s.calendar.startOfDay(for: target)
        XCTAssertEqual(s.range, .day)
        XCTAssertEqual(s.period.current.start, start)
        XCTAssertEqual(s.period.current.end, s.calendar.date(byAdding: .day, value: 1, to: start))
        XCTAssertEqual(s.report?.buckets.count, 1)
        let missing = try XCTUnwrap(s.dashboard.projects.first { $0.projectKey == nil })
        s.project = ProjectFilter(missing)
        await s.waitForReport()
        await s.waitForDetail()
        XCTAssertFalse(s.sessionRows.isEmpty)
        XCTAssertTrue(s.sessionRows.allSatisfy { $0.projectKey == nil })
        XCTAssertEqual(s.detail?.summary.id, s.pageRows.first?.id)
        s.page(-1)
        await s.waitForReport()
        XCTAssertEqual(s.period.current.start, s.calendar.date(byAdding: .day, value: 1, to: start))
        let before = s.period
        s.showDay(now.addingTimeInterval(86400))
        XCTAssertEqual(s.period, before)
    }

    func testSessionPagesAndSelectionFollowOrderingAndIncludeUnpricedRecentActivity() async throws {
        let s = store()
        s.refresh(debounce: false)
        await s.waitForReport()
        await s.waitForDetail()
        XCTAssertEqual(s.order, .recent)
        XCTAssertEqual(s.sessionRows.count, s.report?.sessions.count)
        XCTAssertEqual(s.sessionRows.map(\.end), s.sessionRows.map(\.end).sorted(by: >))
        XCTAssertEqual(s.detail?.summary.id, s.sessionRows.first?.id)
        XCTAssertEqual(s.pageRows.count, s.pageSize)
        let earlier = try XCTUnwrap(s.sessionRows.last)
        s.openSession(earlier.id)
        await s.waitForDetail()
        XCTAssertEqual(s.detail?.summary.id, earlier.id)
        XCTAssertEqual(s.pageRows.last?.id, earlier.id)
        let old = s.sessionPage
        s.changeSessionPage(1)
        XCTAssertEqual(s.sessionPage, old)
        s.changeSessionPage(-1)
        await s.waitForDetail()
        XCTAssertEqual(s.detail?.summary.id, s.pageRows.first?.id)
        s.sortSessions(.context)
        await s.waitForDetail()
        XCTAssertEqual(s.sessionPage, 0)
        XCTAssertEqual(s.detail?.summary.id, s.pageRows.first?.id)
        XCTAssertTrue(s.sessionRows.allSatisfy { $0.amount.cost > 0 })
    }

    func testLatestRequestInIntervalTakesPrecedenceOverSessionEnd() {
        var a = UsageSessionSummary()
        a.id = "cross-day"
        a.end = now
        a.latestRequest = now.addingTimeInterval(-10)
        var b = a
        b.id = "recent"
        b.end = now.addingTimeInterval(-2)
        b.latestRequest = b.end
        XCTAssertEqual(store().ranked([a, b]).map(\.id), ["recent", "cross-day"])
    }

    func testFilteredAgentAndModelRingsHaveTheSameDenominator() async throws {
        let s = store()
        s.agent = .codex
        await s.waitForReport()
        var r = try XCTUnwrap(s.report)
        let codex = AgentRingBreakdown(r.agents, agent: .codex, model: nil, metric: .cost)
        XCTAssertEqual(codex.visible.map(\.agent), [.codex])
        XCTAssertTrue(codex.alternatives.contains { $0.agent == .claude })
        let group = try XCTUnwrap(codex.visible.first)
        XCTAssertEqual(group.amount.cost, r.totals.amount.cost, accuracy: 0.00001)
        let model = try XCTUnwrap(group.models.first?.model)
        s.agent = nil
        s.model = model
        await s.waitForReport()
        r = try XCTUnwrap(s.report)
        let filtered = AgentRingBreakdown(r.agents, agent: nil, model: model, metric: .cost)
        XCTAssertTrue(filtered.alternatives.contains { $0.agent == .claude })
        XCTAssertEqual(Set(filtered.visible.flatMap(\.models).map(\.model)), [model])
        XCTAssertEqual(filtered.visible.reduce(0) { $0 + $1.amount.cost }, r.totals.amount.cost, accuracy: 0.00001)
    }

    func testStaleReportCannotDrillIntoPreviousSelection() async throws {
        let s = store()
        s.changeRange(.year)
        await s.waitForReport()
        let week = try XCTUnwrap(s.report?.buckets.first?.start)
        s.changeRange(.thirty)
        XCTAssertTrue(s.reportIsStale)
        s.enterWeek(week)
        XCTAssertNil(s.drill)
        s.changeRange(.year)
        XCTAssertFalse(s.reportIsStale)
        s.agent = .claude
        s.enterWeek(week)
        XCTAssertTrue(s.reportIsStale)
        XCTAssertNil(s.drill)
        await s.waitForReport()
        XCTAssertFalse(s.reportIsStale)
        s.enterWeek(week)
        XCTAssertEqual(s.drill, week)
    }

    func testScanCompletionAdvancesComparisonAndIdleSnapshotsStayDeduplicated() async throws {
        var time = now
        let provider = QueryRecorder()
        let s = UsageAnalysisStore(provider: provider, insights: UsageInsights.make, clock: { time })
        let snapshot = DailyTokenSnapshot()
        s.indexUpdated(snapshot)
        await s.waitForReport()
        time.addTimeInterval(180)
        s.indexUpdated(snapshot, scanFinished: true)
        await s.waitForReport()
        var queries = await provider.queries
        XCTAssertEqual(queries.count, 2)
        XCTAssertEqual(queries.last?.previous?.end.timeIntervalSince(try XCTUnwrap(queries.first?.previous?.end)), 180)
        s.page(1)
        await s.waitForReport()
        time.addTimeInterval(180)
        s.indexUpdated(snapshot)
        await s.waitForReport()
        queries = await provider.queries
        XCTAssertEqual(queries.count, 3)
        s.indexUpdated(snapshot, scanFinished: true)
        await s.waitForReport()
        queries = await provider.queries
        XCTAssertEqual(queries.count, 4)
    }

    func testFailedIndexPreservesPartialReportAndRecovers() async throws {
        let s = store()
        let snapshot = DailyTokenSnapshot()
        s.indexUpdated(snapshot)
        await s.waitForReport()
        let amount = s.dashboard.amount
        s.indexUpdated(snapshot, scanFinished: true, failed: true)
        XCTAssertEqual(s.indexIssue, .failed)
        XCTAssertEqual(s.dashboard.amount, amount)
        await s.waitForReport()
        XCTAssertGreaterThan(s.dashboard.amount.tokens, 0)
        s.indexUpdated(snapshot, scanFinished: true)
        await s.waitForReport()
        XCTAssertNil(s.indexIssue)
    }

    func testUnreadableLogsUseOnlyTheFinalCountAndRecover() async {
        let s = store()
        var snapshot = DailyTokenSnapshot()
        snapshot.fileCount = 5
        snapshot.days = ["2026-11-30": [.codex: 100]]
        snapshot.unreadable = 2
        s.indexProgress(snapshot)
        await s.waitForReport()
        XCTAssertNil(s.indexIssue)
        let amount = s.dashboard.amount
        snapshot.indexed = 5
        s.indexUpdated(snapshot, scanFinished: true)
        await s.waitForReport()
        XCTAssertEqual(s.indexIssue, .unreadable(2))
        XCTAssertEqual(s.dashboard.amount, amount)
        XCTAssertGreaterThan(amount.tokens, 0)
        snapshot.unreadable = 0
        s.indexUpdated(snapshot, scanFinished: true)
        await s.waitForReport()
        XCTAssertNil(s.indexIssue)
    }

    func testImportProgressCoalescesWithoutCancellingSlowQueryAndAlwaysFinishes() async throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let logs = home.appending(path: ".claude/projects/sample")
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let index = DailyTokenIndex(directory: home.appending(path: "index"), home: home, environment: [:])
        func progress(_ file: Int) async throws -> DailyTokenSnapshot {
            let event = #"{"type":"assistant","timestamp":"2026-11-30T10:00:00Z","message":{"id":"r-\#(file)","usage":{"input_tokens":5,"output_tokens":1}}}"#
            try event.write(to: logs.appending(path: "\(file).jsonl"), atomically: true, encoding: .utf8)
            var snapshot = try await index.refresh { _ in }
            snapshot.fileCount = 40 // More files are still being scanned.
            return snapshot
        }
        var time = now
        let started = expectation(description: "First analysis started")
        let provider = QueryRecorder(holdFirst: started)
        let s = UsageAnalysisStore(provider: provider, insights: UsageInsights.make, clock: { time })
        s.page(1) // Even a historical selection needs the final import result.
        await fulfillment(of: [started], timeout: 3)
        var snapshot = DailyTokenSnapshot()
        snapshot.fileCount = 40
        s.indexProgress(snapshot)
        for file in 1...8 {
            snapshot = try await progress(file)
            time.addTimeInterval(2.5)
            s.indexProgress(snapshot)
        }
        await provider.releaseFirst()
        await s.waitForReport()
        let firstCancelled = await provider.firstCancelled
        XCTAssertFalse(firstCancelled)
        var queries = await provider.queries
        XCTAssertEqual(queries.count, 2)
        for file in 9...13 {
            snapshot = try await progress(file)
            time.addTimeInterval(2.5)
            s.indexProgress(snapshot)
            await s.waitForReport()
        }
        queries = await provider.queries
        XCTAssertEqual(queries.count, 2)
        time.addTimeInterval(2.5)
        s.indexProgress(snapshot)
        await s.waitForReport()
        queries = await provider.queries
        XCTAssertEqual(queries.count, 3)
        s.indexUpdated(snapshot, scanFinished: true)
        await s.waitForReport()
        queries = await provider.queries
        XCTAssertEqual(queries.count, 4)
    }

    func testDisplayedCauseSharesKeepSmallCategoriesInTheDenominator() {
        var causes: [UsageCause: UsageAmount] = [:]
        causes[.longContext, default: UsageAmount()].tokens = 492
        causes[.normal, default: UsageAmount()].tokens = 500
        causes[.cacheRebuild, default: UsageAmount()].tokens = 4
        causes[.subagent, default: UsageAmount()].tokens = 4
        let labels = UsageDashboard.causeShares(causes, metric: .tokens)
        XCTAssertEqual(labels[.longContext], "49%")
        XCTAssertEqual(labels[.normal], "50%")
        XCTAssertEqual(labels[.cacheRebuild], "<1%")
    }

    func testCauseTrendIncludesUsageWithoutDetailsInTheStack() {
        var bucket = UsageBucket()
        var full = UsageAmount()
        full.tokens = 1_000_000
        full.cost = 10
        bucket.byAgent = [.codex: full]
        var detailed = UsageAmount()
        detailed.tokens = 100_000
        detailed.cost = 4
        bucket.byCause = [.longContext: detailed]
        for metric in [UsageMetric.cost, .tokens] {
            let total = full.value(metric)
            let stack = UsageDashboard.causeStack(bucket, total: total, metric: metric)
            XCTAssertEqual(stack.last, total - detailed.value(metric))
            XCTAssertEqual(stack.reduce(0, +), total)
        }
        bucket.byCause = [:]
        XCTAssertEqual(UsageDashboard.causeStack(bucket, total: 1_000_000, metric: .tokens).last, 1_000_000)
    }

    private func sameNamedRepositoryStore() async throws -> UsageAnalysisStore {
        let tmp = ProcessInfo.processInfo.environment["TMPDIR"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory
        let home = tmp.appending(path: UUID().uuidString)
        addTeardownBlock { try FileManager.default.removeItem(at: home) }
        let logs = home.appending(path: ".claude/projects/sample")
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        for (owner, date) in [("recent", "2026-11-29"), ("older", "2026-11-10")] {
            let repo = home.appending(path: "\(owner)/api")
            let git = repo.appending(path: ".git")
            try FileManager.default.createDirectory(at: git, withIntermediateDirectories: true)
            let config = "[remote \"origin\"]\nurl = https://example.test/\(owner)/api.git\n"
            try config.write(to: git.appending(path: "config"), atomically: true, encoding: .utf8)
            let event = #"{"type":"assistant","timestamp":"\#(date)T12:00:00Z","cwd":"\#(repo.path)","message":{"id":"r-\#(owner)","usage":{"input_tokens":5,"output_tokens":0}}}"#
            try event.write(to: logs.appending(path: "\(owner).jsonl"), atomically: true, encoding: .utf8)
        }
        let index = DailyTokenIndex(directory: home.appending(path: "index"), home: home, environment: [:])
        _ = try await index.refresh { _ in }
        let now = now
        let store = UsageAnalysisStore(provider: UsageAnalysisService(index: index, files: UsageFiles(directory: home)),
                                       insights: UsageInsights.make, clock: { now })
        store.refresh(debounce: false)
        await store.waitForReport()
        XCTAssertNil(store.error)
        XCTAssertEqual(Set(store.dashboard.projects.compactMap(\.projectKey)), ["example.test/recent/api", "example.test/older/api"])
        return store
    }

    func testSameNamedProjectMenuItemsFilterTheirOwnRemote() async throws {
        let store = try await sameNamedRepositoryStore()
        for owner in ["older", "recent"] {
            let key = "example.test/\(owner)/api"
            let item = try XCTUnwrap(store.dashboard.projects.first { $0.projectKey == key })
            store.project = ProjectFilter(item)
            await store.waitForReport()
            XCTAssertEqual(store.report?.query.project, key)
            XCTAssertEqual(store.project?.name, "\(owner)/api")
            XCTAssertEqual(store.report?.sessions.map { URL(fileURLWithPath: $0.id).lastPathComponent }, ["\(owner).jsonl"])
        }
    }

    func testProjectFilterSurvivesRangeDependentDisplayName() async throws {
        let store = try await sameNamedRepositoryStore()
        let key = "example.test/recent/api"
        let share = try XCTUnwrap(store.dashboard.projects.first { $0.projectKey == key })
        store.toggleProject(ProjectFilter(share))
        await store.waitForReport()
        for (range, name) in [(AnalysisRange.seven, "api"), (.thirty, "recent/api")] {
            store.changeRange(range)
            await store.waitForReport()
            XCTAssertEqual(store.project?.name, name)
            XCTAssertEqual(store.report?.query.project, key)
            XCTAssertEqual(store.report?.sessions.compactMap(\.projectKey), [key])
        }
        store.toggleProject(ProjectFilter(share))
        await store.waitForReport()
        XCTAssertNil(store.project)
        XCTAssertEqual(store.report?.sessions.count, 2)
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
        s.refresh(debounce: false)
        await s.waitForReport()
        let webApp = try XCTUnwrap(s.dashboard.projects.first { $0.projectKey == "example.test/sample/web-app" })
        s.agent = .claude
        s.agent = .cursor
        s.refresh(debounce: false)
        await s.waitForReport()
        XCTAssertEqual(s.report?.agents.filter { !$0.models.isEmpty }.map(\.agent), [.cursor])
        XCTAssertEqual(s.metric, .cost)
        XCTAssertEqual(s.effective, .tokens)
        s.toggleProject(ProjectFilter(webApp))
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
        s.sortSessions(.duration)
        let rows = s.ranked(report.sessions)
        let first = try XCTUnwrap(rows.first)
        s.openSession(first.id)
        await s.waitForDetail()
        XCTAssertEqual(s.detail?.summary.id, first.id)
        XCTAssertEqual(s.detail?.points.count, first.requests)
        let loaded = s.detail
        s.openSession(first.id)
        XCTAssertEqual(s.detail, loaded)
        await s.waitForDetail()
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
        s.sortSessions(.value)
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
        s.sortSessions(.duration)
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
        XCTAssertEqual(AnalysisFormat.shareLabels([0, 0]), ["—", "—"])
        XCTAssertEqual(AnalysisFormat.shareLabels([99.01, 0.5, 0.49, 0]), ["99%", "1%", "<1%", "0%"])
        XCTAssertEqual(AnalysisFormat.shareLabels([50, 49.2, 0.4, 0.4]), ["50%", "50%", "<1%", "<1%"])
        XCTAssertEqual(AnalysisFormat.shareLabels([99.5, 0.5]), ["100%", "<1%"])
        XCTAssertEqual(UsageTokenFormat.compact(1_057_680_000, locale: .english), "1.06B")
        for peak in [1, 200_000, 970_000, 2_000_000] {
            let ticks = ContextCurve.ticks(peak: peak, height: 189)
            XCTAssertLessThanOrEqual(ticks.count, 5)
            XCTAssertEqual(ticks.first, 0)
            XCTAssertGreaterThanOrEqual(ticks.last ?? 0, peak)
        }
        XCTAssertEqual(UsageTokenFormat.compact(875_000_000, locale: .simplifiedChinese, fractionDigits: 1), "8.8亿")
        XCTAssertEqual(UsageTokenFormat.compact(1_996_000_000, locale: .simplifiedChinese, fractionDigits: 1), "20亿")
    }

    func testNumberDurationAndLegacyThreshold() throws {
        XCTAssertEqual(AnalysisFormat.percent(1, 4_000), "<1%")
        XCTAssertEqual(AnalysisFormat.percent(0, 4_000), "0%")
        XCTAssertEqual(AnalysisFormat.percent(0, 0), "—")
        XCTAssertEqual(AnalysisFormat.precisePercent(0, 0, locale: .english), "—")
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

private actor QueryRecorder: UsageAnalysisProviding {
    private(set) var queries: [UsageAnalysisQuery] = []
    private(set) var firstCancelled = false
    private let holdFirst: XCTestExpectation?
    private var continuation: CheckedContinuation<Void, Never>?

    init(holdFirst: XCTestExpectation? = nil) { self.holdFirst = holdFirst }
    func releaseFirst() { continuation?.resume(); continuation = nil }
    func analysis(_ query: UsageAnalysisQuery) async throws -> UsageAnalysisReport {
        queries.append(query)
        if queries.count == 1, let holdFirst {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
                holdFirst.fulfill()
            }
            firstCancelled = Task.isCancelled
        }
        var r = UsageAnalysisReport()
        r.query = query
        return r
    }
    func sessionDetail(id: String, threshold: Int) async throws -> UsageSessionDetail? { nil }
    func quotaCycles() async throws -> [QuotaCycleRecord] { [] }
}

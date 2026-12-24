import AppKit
import XCTest
@testable import YUsage
@testable import YUsageCore

final class UsageGuideTests: XCTestCase {
    func testDisplayedAgentsHaveUniqueBilingualEntriesAndOfficialDestinations() throws {
        let official = [
            "openai.com", "chatgpt.com", "anthropic.com", "claude.com", "claude.ai",
            "google.com", "google.dev", "antigravity.google", "labs.google", "youtube.com", "flowmusic.app",
            "grok.com", "x.ai", "cursor.com", "kimi.com", "kimi.ai", "github.com", "opencode.ai"
        ]
        let expected: [Agent: [UsageTopic.Source]] = [
            .codex: [.windows, .inventory, .codexCredits], .claude: [.windows, .inventory, .claudeExtra],
            .gemini: [.windows, .google(.ai), .google(.flow), .google(.colab)], .antigravity: [.windows, .balance],
            .grok: [.windows, .grokSpend], .kimi: [.windows], .copilot: [.windows], .opencode: []
        ]
        for agent in Agent.displayedAgents {
            let sections = UsageGuide.sections(for: agent)
            let topics = sections.flatMap(\.topics)
            XCTAssertFalse(sections.isEmpty, agent.name)
            XCTAssertEqual(Set(sections.map(\.id)).count, sections.count, agent.name)
            XCTAssertEqual(Set(topics.map(\.id)).count, topics.count, agent.name)
            XCTAssertEqual(topics.map(\.source).filter(\.isLocal), expected[agent], agent.name)
            XCTAssertTrue(topics.contains { $0.source == .web }, agent.name)
            XCTAssertTrue(topics.contains { $0.source == .plan }, agent.name)
            for pair in sections.map(\.title) + topics.flatMap({ [$0.title, $0.action, $0.detail] }) {
                XCTAssertFalse(pair(.simplifiedChinese).isEmpty)
                XCTAssertFalse(pair(.english).isEmpty)
                XCTAssertNil(pair(.english).range(of: "[一-鿿]", options: .regularExpression), pair.en)
            }
            for topic in topics {
                let urls = [topic.url] + topic.references
                XCTAssertEqual(Set(urls).count, urls.count, topic.id)
                for url in urls {
                    let host = try XCTUnwrap(url.host())
                    XCTAssertTrue(official.contains { host == $0 || host.hasSuffix("." + $0) }, host)
                    XCTAssertEqual(url.scheme, "https")
                    XCTAssertNil(url.user())
                    XCTAssertNil(url.password())
                }
            }
        }
        XCTAssertEqual(UsageGuide.sections(for: .cursor).map(\.id), UsageGuide.sections(for: .grok).map(\.id))
        XCTAssertTrue(UsageGuide.sections(for: .deepseek).isEmpty)
    }

    func testSearchUsesBothLanguagesAndOfficialProductNames() throws {
        for term in ["  NOTEBOOKLM ", "Flow", "Colab", "Google Cloud", "家庭", "Developer Program", "AI Studio"] {
            XCTAssertFalse(UsageGuide.sections(for: .gemini, matching: term).isEmpty, term)
        }
        XCTAssertTrue(UsageGuide.sections(for: .kimi, matching: "x-no-match-x").isEmpty)
        for name in ["Grok", "Cursor"] {
            XCTAssertFalse(UsageGuide.sections(for: .cursor, matching: name).isEmpty)
        }
        let category = try XCTUnwrap(GuideCategory.categories(for: .gemini).first)
        let selection = UsageGuideResults(agent: .gemini, category: category, query: "COLAB")
        XCTAssertTrue(selection.searching)
        XCTAssertEqual(selection.sections.map(\.id), UsageGuide.sections(for: .gemini, matching: "Colab").map(\.id))
        XCTAssertTrue(UsageGuideResults(agent: .gemini, category: category, query: "x-no-match-x").sections.isEmpty)
        let steps = Agent.kimi.quotaSteps(paths: ClaudeQuotaPaths(files: NewsFixture.files()))
        XCTAssertTrue(AppLocale.english.text(steps[0].explanation).contains("monthly membership credits"))
    }

    @MainActor
    func testGuideCategoriesPreserveTheirSymbolsAndStartWithAvailableReadings() throws {
        for agent in Agent.displayedAgents {
            let sections = UsageGuide.sections(for: agent)
            let topics = sections.flatMap(\.topics)
            if agent.monitorsQuota {
                XCTAssertEqual(topics.first?.source, .windows)
                XCTAssertEqual(topics.prefix(while: { $0.source.isLocal }).count,
                               topics.filter { $0.source.isLocal }.count)
            }
            for section in sections {
                XCTAssertNotNil(NSImage(systemSymbolName: section.symbol, accessibilityDescription: nil), section.symbol)
                let first = try XCTUnwrap(section.topics.first)
                XCTAssertEqual(section.matching(first.title.en)?.symbol, section.symbol)
            }
        }
    }

    func testSummaryAndDirectoryPartitionTheGuideUntilFiltered() throws {
        for agent in Agent.displayedAgents {
            let groups = UsageGuide.sections(for: agent)
            let results = UsageGuideResults(agent: agent, category: nil, query: " ")
            let local = results.overview?.topics ?? []
            let rest = results.sections.flatMap(\.topics)
            XCTAssertEqual((local + rest).map(\.id), groups.flatMap(\.topics).map(\.id))
            XCTAssertTrue(local.allSatisfy { $0.source.isLocal })
            XCTAssertFalse(rest.contains { $0.source.isLocal })
            for group in GuideCategory.categories(for: agent) {
                let filtered = UsageGuideResults(agent: agent, category: group, query: "  ")
                XCTAssertFalse(filtered.searching)
                XCTAssertNil(filtered.overview)
                XCTAssertEqual(filtered.sections.flatMap(\.topics).map(\.id), group.sections.flatMap(\.topics).map(\.id))
            }
            for topic in local {
                let search = UsageGuideResults(agent: agent, category: nil, query: topic.title.en)
                XCTAssertNil(search.overview)
                XCTAssertTrue(search.sections.flatMap(\.topics).contains { $0.id == topic.id })
            }
        }
    }

    @MainActor
    func testSummaryTracksSelectedGroupWithoutBorrowingAnotherGroupsQuota() throws {
        let files = NewsFixture.files()
        defer { try? FileManager.default.removeItem(at: files.directory) }
        let now = NewsFixture.now
        let short = try XCTUnwrap(QuotaWindow(used: 15, resetAt: nil))
        let week = try XCTUnwrap(QuotaWindow(used: 60, resetAt: nil))
        let groups = [
            QuotaGroup(id: "a", name: "Alpha", windows: [.fiveHours: short, .week: week]),
            QuotaGroup(id: "b", name: "Beta", windows: [.week: week])
        ]
        var quota = QuotaLedger()
        _ = quota.record(.init(agent: .antigravity, account: "test", source: .antigravityCLI,
                               capturedAt: now, groups: groups), now: now)
        try files.write(quota, to: "quota.json")
        let store = UsageStore(files: files, offline: true)
        func reading() throws -> UsageGuideReading {
            try XCTUnwrap(UsageGuideReading.make(.windows, for: .antigravity, store: store, now: now))
        }
        XCTAssertEqual(try reading().summaryWindows.map(\.remaining), [85, 40])
        store.setGroup("b", for: .antigravity)
        let selected = try reading()
        XCTAssertEqual(selected.summaryWindows.map(\.remaining), [40])
        XCTAssertEqual(selected.summaryWindows.first?.groupID, store.group(for: .antigravity)?.id)
        XCTAssertEqual(selected.windows.map(\.groupID), ["b", "a", "a"])
        store.setGroup("removed", for: .antigravity)
        XCTAssertEqual(try reading().summaryWindows.map(\.remaining), [85, 40])
        let button = QuotaRefreshButton(agent: .antigravity, store: store, now: now, compact: true)
        XCTAssertEqual(button.feedback, store.locale.text("本次启动仅显示缓存，已暂停联网查询。"))
    }

    @MainActor
    func testFailedRefreshMarksRecentQuotaAndItsCreditsAsCached() async throws {
        let files = NewsFixture.files()
        defer { try? FileManager.default.removeItem(at: files.directory) }
        let now = Date.now
        let captured = now.addingTimeInterval(-60)
        let window = try XCTUnwrap(QuotaWindow(used: 25, resetAt: nil))
        var quota = QuotaLedger()
        _ = quota.record(.init(agent: .codex, account: "test", source: .codexAppServer, capturedAt: captured,
                               groups: [.init(id: "g", name: "Group", windows: [.week: window])],
                               codexCreditBalance: .amount(45)), now: now)
        try files.write(quota, to: "quota.json")
        let store = UsageStore(files: files) { _ in ProbeReport(issue: .signInRequired) }
        let sources: [UsageTopic.Source] = [.windows, .codexCredits]
        for source in sources {
            XCTAssertEqual(UsageGuideReading.make(source, for: .codex, store: store, now: now)?.stale, false)
        }
        await store.refreshManually(.codex)
        for source in sources {
            let reading = try XCTUnwrap(UsageGuideReading.make(source, for: .codex, store: store, now: now))
            XCTAssertTrue(reading.stale)
            XCTAssertEqual(reading.capturedAt, captured)
        }
    }

    @MainActor
    func testOfflineBalancesUseTheirOwnSourcesAndTimestamps() throws {
        let files = NewsFixture.files()
        defer { try? FileManager.default.removeItem(at: files.directory) }
        let now = NewsFixture.now
        let earlier = now.addingTimeInterval(-3600)
        var quota = QuotaLedger()
        quota.googleBalances = [
            .ai: .init(value: 0, capturedAt: earlier, resetAt: nil, imported: false),
            .flow: .init(value: 120, capturedAt: now, resetAt: now, imported: true)
        ]
        var credit = CreditLedger()
        _ = credit.record(CreditReading(agent: .antigravity, source: "agy", account: "test", capturedAt: now,
                                       value: .balance(43, unit: "Google AI 积分")))
        try files.write(quota, to: "quota.json")
        try files.write(credit, to: "credits.json")
        var settings = UsageSettings()
        settings.language = .english
        try files.write(settings, to: "settings.json")
        let store = UsageStore(files: files, offline: true)
        let ai = try XCTUnwrap(UsageGuideReading.make(.google(.ai), for: .gemini, store: store, now: now))
        XCTAssertEqual(ai.capturedAt, earlier)
        XCTAssertEqual(ai.values, ["0 credits"])
        XCTAssertTrue(ai.stale)
        XCTAssertEqual(ai.summary, "0")
        let flow = try XCTUnwrap(UsageGuideReading.make(.google(.flow), for: .gemini, store: store, now: now))
        XCTAssertEqual(flow.source, "Manual import")
        XCTAssertEqual(flow.summary, "120")
        XCTAssertTrue(flow.values[0].contains("120 credits"))
        XCTAssertTrue(flow.values[0].contains("pending"))
        XCTAssertEqual(flow.capturedAt, now)
        XCTAssertFalse(flow.stale)
        let agy = try XCTUnwrap(UsageGuideReading.make(.balance, for: .antigravity, store: store, now: now))
        XCTAssertEqual(agy.values, ["43 Google AI credits"])
        XCTAssertEqual(agy.summary, "43")
        XCTAssertNil(UsageGuideReading.make(.google(.colab), for: .gemini, store: store, now: now))
        XCTAssertNil(UsageGuideReading.make(.web, for: .gemini, store: store, now: now))
        XCTAssertNil(UsageGuideReading.make(.plan, for: .antigravity, store: store, now: now))
    }

    @MainActor
    func testSpendUsesOriginalCurrencyAndMonthlyCategoriesKeepTheirNames() throws {
        let files = NewsFixture.files()
        defer { try? FileManager.default.removeItem(at: files.directory) }
        let now = NewsFixture.now
        var quota = QuotaLedger()
        let group = QuotaGroup(id: "ai_credits", name: "AI 积分",
                               windows: [.month: try XCTUnwrap(QuotaWindow(used: 20, resetAt: nil))])
        _ = quota.record(.init(agent: .copilot, account: "fixture", source: .copilotCLI,
                               capturedAt: now, groups: [group]), now: now)
        var grok = QuotaReading(agent: .grok, account: "fixture", source: .grokCLI,
                               capturedAt: now, groups: [group])
        grok.grokDetails = .init(mode: "enabled", usedCents: 125)
        _ = quota.record(grok, now: now)
        var claude = QuotaReading(agent: .claude, account: "fixture", source: .claudeDesktopCache,
                                  capturedAt: now, groups: [])
        let extraAt = now.addingTimeInterval(-120)
        claude.claudeDetails = .init(capturedAt: extraAt, models: [], distribution: [:], pace: nil,
                                     runsOutAt: nil, extraEnabled: true, extraUsed: 3, extraLimit: 10,
                                     currency: "EUR", limitReached: false)
        _ = quota.record(claude, now: now)
        try files.write(quota, to: "quota.json")
        var settings = UsageSettings()
        settings.language = .english
        try files.write(settings, to: "settings.json")
        let store = UsageStore(files: files, offline: true)
        let monthly = try XCTUnwrap(UsageGuideReading.make(.windows, for: .copilot, store: store, now: now))
        XCTAssertTrue(monthly.values[0].contains("AI credits"))
        XCTAssertTrue(monthly.values[0].contains("80%"))
        XCTAssertEqual(monthly.windows.map(\.remaining), [80])
        XCTAssertNil(monthly.windows.first?.reset)
        let pay = try XCTUnwrap(UsageGuideReading.make(.grokSpend, for: .cursor, store: store, now: now))
        XCTAssertEqual(pay.values, ["Enabled", "$1.25 used"])
        XCTAssertEqual(pay.summary, "Enabled · $1.25 used")
        let extra = try XCTUnwrap(UsageGuideReading.make(.claudeExtra, for: .claude, store: store, now: now))
        XCTAssertEqual(extra.capturedAt, extraAt)
        XCTAssertEqual(extra.summary, "Enabled · €3.00 used")
        XCTAssertEqual(extra.values, ["Enabled", "€3.00 used", "Monthly cap €10.00"])
    }

    @MainActor
    func testCreditsCardsAndLimitsAreIndependent() throws {
        let files = NewsFixture.files()
        defer { try? FileManager.default.removeItem(at: files.directory) }
        let now = NewsFixture.now
        let old = now.addingTimeInterval(-600)
        let window = try XCTUnwrap(QuotaWindow(used: 45, resetAt: now))
        let group = QuotaGroup(id: "q", name: "shared", windows: [.week: window, .fiveHours: window])
        var quota = QuotaLedger()
        _ = quota.record(.init(agent: .codex, account: "fixture", source: .codexAppServer,
                               capturedAt: now, groups: [group], codexCreditBalance: .amount(90)), now: now)
        _ = quota.record(.init(agent: .kimi, account: "fixture", source: .kimiCode,
                               capturedAt: now, groups: [group]), now: now)
        var credit = CreditLedger()
        let expired = CreditGrant(id: "old", title: "reset", grantedAt: old, expiresAt: now)
        _ = credit.record(.init(agent: .codex, source: "fixture", account: "fixture", capturedAt: old,
                                value: .inventory(count: 2, grants: [expired])))
        try files.write(quota, to: "quota.json")
        try files.write(credit, to: "credits.json")
        let store = UsageStore(files: files, offline: true)
        let windows = try XCTUnwrap(UsageGuideReading.make(.windows, for: .codex, store: store, now: now))
        XCTAssertEqual(windows.values.count, 2)
        XCTAssertTrue(windows.values.allSatisfy { $0.contains("55%") })
        XCTAssertEqual(windows.windows.map(\.remaining), [55, 55])
        XCTAssertTrue(windows.windows.allSatisfy { $0.reset == store.locale.text("到点待确认") })
        let cards = try XCTUnwrap(UsageGuideReading.make(.inventory, for: .codex, store: store, now: now))
        XCTAssertTrue(cards.windows.isEmpty)
        XCTAssertEqual(cards.values, [store.locale.cardCount(1)])
        XCTAssertEqual(cards.capturedAt, old)
        let balance = try XCTUnwrap(UsageGuideReading.make(.codexCredits, for: .codex, store: store, now: now))
        XCTAssertEqual(balance.capturedAt, now)
        XCTAssertTrue(balance.values[0].contains("90"))
        XCTAssertEqual(balance.summary, "90")
        let kimi = try XCTUnwrap(UsageGuideReading.make(.windows, for: .kimi, store: store, now: now))
        XCTAssertEqual(kimi.values.count, 1)
        XCTAssertNil(UsageGuideReading.make(.windows, for: .opencode, store: store, now: now))
    }
}

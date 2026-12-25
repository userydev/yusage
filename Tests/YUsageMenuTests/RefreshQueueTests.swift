import Foundation
import XCTest
@testable import YUsage
import YUsageCore

final class RefreshQueueTests: XCTestCase {
    @MainActor
    func testClaudeSwitchIgnoresLateDesktopResult() async {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let started = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        let store = UsageStore(files: UsageFiles(directory: root), offline: true) { agent in
            XCTAssertEqual(agent, .claude)
            started.continuation.finish()
            for await _ in release.stream {}
            return ProbeReport(reading: .init(agent: agent, account: "fixture", source: .claudeDesktopCache,
                                               capturedAt: .now, groups: []),
                               credits: .init(agent: agent, source: "desktop", account: "fixture",
                                              capturedAt: .now, value: .inventory(count: 1, grants: nil)))
        }
        store.setMonitoring(false, for: .claude)
        let manual = Task { await store.refreshManually(.claude) }
        for await _ in started.stream {}
        store.setClaudeMode(.statusLine)
        release.continuation.finish()
        await manual.value
        XCTAssertNil(store.menuReading(for: .claude))
        XCTAssertNil(store.credit.readings[.claude])
        XCTAssertNil(store.manualChecks[.claude])
    }

    @MainActor
    func testClaudeModeMigrationAndSwitchWhilePaused() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = UsageFiles(directory: root)
        let old = Data(#"{"paused":["claude"],"language":"en","pinned":["codex"],"mutedArrivals":["claude"]}"#.utf8)
        let settings = try JSONDecoder().decode(UsageSettings.self, from: old)
        XCTAssertEqual(settings.claudeMode, .automatic)
        try files.write(settings, to: "settings.json")
        var credit = CreditLedger()
        _ = credit.record(CreditReading(agent: .claude, source: "desktop", account: "fixture", capturedAt: .now,
                                        value: .inventory(count: 2, grants: nil)))
        try files.write(credit, to: "credits.json")
        var quota = QuotaLedger()
        _ = quota.record(.init(agent: .claude, account: "test", source: .claudeDesktopCache,
                                capturedAt: .now, groups: []), now: .now)
        try files.write(quota, to: "quota.json")
        let store = UsageStore(files: files, offline: true) { _ in
            XCTFail("Selecting a source must respect paused monitoring")
            return ProbeReport()
        }
        store.setClaudeMode(.statusLine)
        XCTAssertNil(store.credit.readings[.claude])
        XCTAssertNil(store.menuReading(for: .claude))
        let restored = UsageStore(files: files, offline: true)
        XCTAssertNil(restored.credit.readings[.claude])
        XCTAssertNil(restored.menuReading(for: .claude))
        XCTAssertEqual(restored.settings.claudeMode, .statusLine)
        XCTAssertEqual(restored.settings.selectedLanguage, .english)
        XCTAssertEqual(restored.settings.pinned, [.codex])
        XCTAssertEqual(restored.settings.mutedArrivals, [.claude])
        XCTAssertFalse(restored.isMonitoring(.claude))
    }

    @MainActor
    func testBatchedRefreshPersistsAllChangesAndSkipsDuplicateSamples() async throws {
        let files = UsageFiles(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: files.directory) }
        let now = Date.now
        var settings = UsageSettings()
        settings.publicFeeds = false
        let agents: [Agent] = [.codex, .claude, .grok]
        settings.paused = Set(Agent.allCases).subtracting(agents)
        var initial = QuotaLedger()
        for agent in agents {
            _ = initial.record(QuotaReading(agent: agent, account: "fixture", source: .codexAppServer,
                                            capturedAt: now.addingTimeInterval(-1), groups: []), now: now)
        }
        try files.write(settings, to: "settings.json")
        try files.write(initial, to: "quota.json")
        let store = UsageStore(files: files) { agent in
            let source: QuotaSource = agent == .claude ? .claudeDesktopCache : agent == .grok ? .grokCLI : .codexAppServer
            return ProbeReport(reading: QuotaReading(agent: agent, account: "fixture", source: source, capturedAt: now, groups: []))
        }
        await store.refresh(forceCredits: true)
        let saved = try XCTUnwrap(files.read(QuotaLedger.self, from: "quota.json"))
        for agent in agents { XCTAssertEqual(saved.readings[agent]?.capturedAt, now) }

        let file = files.directory.appending(path: "quota.json")
        let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: file.path)
        await store.refresh(forceCredits: true)
        store.stop()
        XCTAssertEqual(try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, oldDate)
    }

    @MainActor
    func testGrokBuildHasOneWorkspaceEntryAndMonitoringSetting() throws {
        XCTAssertFalse(Agent.displayedAgents.contains(.cursor))
        XCTAssertEqual(Agent.displayedAgents.filter { $0 == .grok }, [.grok])
        let navigation = WorkspaceNavigation()
        navigation.select(.account(.cursor))
        XCTAssertEqual(navigation.selection, .account(.grok))
        navigation.select(.messages(.cursor))
        XCTAssertEqual(navigation.selection, .messages(.grok))

        var settings = try JSONDecoder().decode(UsageSettings.self, from: Data(#"{"paused":["cursor"]}"#.utf8))
        settings.resets = [.cursor]
        XCTAssertTrue(settings.isMonitoring(.grok))
        XCTAssertTrue(settings.isMonitoring(.cursor))
        XCTAssertTrue(settings.resetNotificationsEnabled(.grok))
        settings.setMonitoring(false, for: .grok)
        XCTAssertFalse(settings.isMonitoring(.grok))
        XCTAssertFalse(settings.isMonitoring(.cursor))
        settings = try JSONDecoder().decode(UsageSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertFalse(settings.isMonitoring(.grok))
        settings.setMonitoring(true, for: .grok)
        XCTAssertTrue(settings.isMonitoring(.grok))
        XCTAssertTrue(settings.isMonitoring(.cursor))
    }

    @MainActor
    func testRefreshingCursorUpdatesBothAccountsFromTheGrokProbe() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date.now
        let window = try XCTUnwrap(QuotaWindow(used: 20, resetAt: now.addingTimeInterval(86_400)))
        let reading = QuotaReading(agent: .grok, account: "fixture", source: .grokCLI, capturedAt: now,
                                   groups: [.init(id: "subscription", name: "订阅额度", windows: [.week: window])])
        let store = UsageStore(files: UsageFiles(directory: root)) { agent in
            XCTAssertEqual(agent, .grok)
            return ProbeReport(reading: reading, login: .authenticated)
        }

        await store.refresh(agent: .cursor)

        XCTAssertEqual(store.login[.grok], .authenticated)
        XCTAssertEqual(store.accountStatus(for: .cursor, at: now), store.accountStatus(for: .grok, at: now))
        for agent in [Agent.cursor, .grok] {
            let current = try XCTUnwrap(store.menuReading(for: agent))
            XCTAssertEqual(current.account, reading.account)
            XCTAssertEqual(current.source, reading.source)
            XCTAssertEqual(current.groups, reading.groups)
        }
        XCTAssertNil(store.quota.readings[.cursor])
    }

    @MainActor
    func testQueuedMonitoringProbeSkipsAgentPausedBeforeDequeue() async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = UsageFiles(directory: root)
        let started = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        let store = UsageStore(files: files) { agent in
            if agent == .codex {
                started.continuation.finish()
                for await _ in release.stream {}
                return ProbeReport()
            }
            XCTFail("Unexpected probe for paused agent: \(agent)")
            return ProbeReport(reading: QuotaReading(agent: agent, account: "test", source: .claudeCLI,
                                                     capturedAt: .now, groups: []))
        }
        store.setMonitoring(false, for: .claude)
        let current = Task { await store.refresh(agent: .codex) }
        for await _ in started.stream {}
        store.setMonitoring(true, for: .claude)
        await store.refresh(agent: .claude, monitoringOnly: true)
        store.setMonitoring(false, for: .claude)
        release.continuation.finish()
        await current.value

        XCTAssertNil(store.quota.readings[.claude])
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("quota.json").path))
    }

    func testManualRefreshAfterSkippedProbeGetsItsOwnTurn() throws {
        var queue = RefreshQueue()
        XCTAssertTrue(queue.begin(agents: [.codex], forceCredits: false))
        XCTAssertFalse(queue.startProbe(.codex, monitoring: false))
        // The task group has not yet collected the skipped result.
        XCTAssertFalse(queue.begin(agents: [.codex], forceCredits: false, manual: true))
        queue.finishProbe(.codex)
        queue.advance()
        XCTAssertTrue(queue.startProbe(.codex, monitoring: false))
        XCTAssertEqual(queue.active?.manualAgents, [.codex])
        queue.finishProbe(.codex)
        queue.advance()
        XCTAssertNil(queue.active)
    }

    func testManualRecheckSurvivesMergingWithMonitoringRequest() throws {
        var queue = RefreshQueue()
        XCTAssertTrue(queue.begin(agents: [.codex], forceCredits: false))
        XCTAssertFalse(queue.begin(agents: [.claude, .grok], forceCredits: false))
        XCTAssertFalse(queue.begin(agents: [.claude], forceCredits: false, manual: true))
        queue.finishProbe(.codex)
        queue.advance()

        let request = try XCTUnwrap(queue.active)
        XCTAssertTrue(request.shouldProbe(.claude, monitoring: false))
        XCTAssertFalse(request.shouldProbe(.grok, monitoring: false))
    }

    func testMessageRetryWaitsForTheCurrentPollAndUsesCurrentSubscriptions() throws {
        var queue = RefreshQueue()
        XCTAssertTrue(queue.begin(agents: [.codex, .claude], forceCredits: false))
        XCTAssertFalse(queue.begin(agents: [.codex, .claude], forceCredits: false, retryFailures: true))
        queue.advance(currentSubscriptions: [.codex])
        let retry = try XCTUnwrap(queue.active)
        XCTAssertTrue(retry.retryFailures)
        XCTAssertEqual(retry.agents, [.codex])
        queue.advance(currentSubscriptions: [.codex])
        XCTAssertNil(queue.active)
    }

    func testWakeRequeuesOnlyFinishedAgentAndPreservesForcedCredits() throws {
        var queue = RefreshQueue()
        XCTAssertTrue(queue.begin(agents: [.codex, .claude], forceCredits: false))
        queue.finishProbe(.codex)
        XCTAssertFalse(queue.begin(agents: [.codex, .claude], forceCredits: true))
        XCTAssertFalse(queue.begin(agents: [.codex, .claude], forceCredits: false))
        queue.finishProbe(.claude)
        queue.advance()

        let request = try XCTUnwrap(queue.active)
        XCTAssertEqual(request.agents, [.codex])
        XCTAssertTrue(request.forceCredits)
        queue.finishProbe(.codex)
        queue.advance()
        XCTAssertNil(queue.active)
    }
}

extension RefreshQueueTests {
    func testCacheActivityResetAndThrottlePolicy() throws {
        let start = Date.now
        let active = QuotaActivity(active: [.kimi])
        let idle = QuotaActivity(running: [.kimi])
        let closed = QuotaActivity()
        let window = try XCTUnwrap(QuotaWindow(used: 60, resetAt: start.addingTimeInterval(2_000)))
        let cache = QuotaReading(agent: .kimi, account: "test", source: .kimiCode, capturedAt: start,
                                 groups: [.init(id: "test", name: "test", windows: [.fiveHours: window])])
        var policy = QuotaRefreshPolicy()
        func due(_ activity: QuotaActivity, _ seconds: Double, manual: Bool = false) -> Bool {
            policy.shouldRead(.kimi, reading: cache, activity: activity, manual: manual,
                              now: start.addingTimeInterval(seconds))
        }
        XCTAssertEqual(QuotaRefreshPolicy.pollInterval, 600)
        XCTAssertFalse(due(active, 180))
        XCTAssertFalse(due(active, 599))
        XCTAssertTrue(due(active, 600))
        XCTAssertTrue(due(active, 180, manual: true))
        policy.record(.kimi, issue: nil, now: start.addingTimeInterval(600))
        XCTAssertFalse(due(active, 1_199))
        XCTAssertTrue(due(active, 1_200))
        policy = QuotaRefreshPolicy()
        XCTAssertFalse(due(idle, 899))
        XCTAssertTrue(due(idle, 900))
        XCTAssertFalse(due(closed, 1_900))
        XCTAssertTrue(due(closed, 2_000))
        policy.record(.kimi, issue: nil, now: start.addingTimeInterval(2_000))
        XCTAssertFalse(due(closed, 2_001))
        XCTAssertTrue(due(closed, 2_001, manual: true))
        policy.record(.kimi, issue: .throttled, now: start.addingTimeInterval(2_001))
        XCTAssertFalse(due(active, 2_900, manual: true))
        XCTAssertTrue(due(active, 2_901))
        policy.record(.kimi, issue: .throttled, now: start.addingTimeInterval(2_901))
        XCTAssertFalse(due(active, 4_700, manual: true))
        XCTAssertTrue(due(active, 4_701))
        XCTAssertTrue(policy.shouldRead(.claude, reading: nil, activity: closed, manual: false, now: start))
    }

    @MainActor
    func testClaudeRecheckClearsUnmatchedLegacyReadingWithoutOtherAgents() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = UsageFiles(directory: root)
        var ledger = QuotaLedger()
        _ = ledger.record(QuotaReading(agent: .claude, account: "other", source: .claudeOAuth,
                                       capturedAt: .now, groups: []), now: .now)
        try files.write(ledger, to: "quota.json")
        let store = UsageStore(files: files) { agent in
            XCTAssertEqual(agent, .claude)
            return ProbeReport(issue: .noLocalSnapshot)
        }
        await store.refresh(agent: .claude)
        XCTAssertNil(store.menuReading(for: .claude))
        XCTAssertEqual(store.issues[.claude], .noLocalSnapshot)
        XCTAssertNil(files.read(QuotaLedger.self, from: "quota.json")?.readings[.claude])
        XCTAssertTrue(store.sourceStatuses.isEmpty)
    }
}

extension RefreshQueueTests {
    @MainActor
    func testOfflineLaunchSuppressesRemoteChecksAndStillUpdatesCardsForUnchangedQuota() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = UsageFiles(directory: root)
        let now = Date.now
        let snapshot = QuotaReading(agent: .claude, account: "a", source: .claudeDesktopCache, capturedAt: now, groups: [])
        var ledger = QuotaLedger()
        _ = ledger.record(snapshot, now: now)
        try files.write(ledger, to: "quota.json")
        let store = UsageStore(files: files, offline: true) { agent in
            if agent == .opencode { return ProbeReport() }
            XCTAssertEqual(agent, .claude)
            return ProbeReport(reading: snapshot, credits: CreditReading(agent: .claude, source: "local", account: "a",
                               capturedAt: now, value: .inventory(count: 1, grants: nil)))
        }
        await store.refresh(agent: .kimi)
        await store.refresh(forceCredits: true)
        await store.refreshAfterWake()
        XCTAssertEqual(store.credit.readings[.claude]?.availableCount, 1)
        XCTAssertTrue(store.sourceStatuses.isEmpty)
        for agent in Agent.supportedAgents {
            XCTAssertFalse(agent.quotaMethod.isEmpty)
            let steps = agent.quotaSteps(paths: store.claudeQuotaPaths)
            XCTAssertFalse(steps.isEmpty)
            XCTAssertEqual(Set(steps.map(\.id)).count, steps.count)
            for step in steps {
                XCTAssertNotEqual(AppLocale.english.text(step.title), step.title)
                XCTAssertFalse(step.explanation.isEmpty)
                XCTAssertNotEqual(AppLocale.english.text(step.explanation), step.explanation)
                XCTAssertTrue(agent.refreshHelp(paths: store.claudeQuotaPaths, locale: .english).contains(step.value))
            }
        }
    }
}

extension RefreshQueueTests {
    @MainActor
    func testManualCheckQueuesOnceAndLeavesMonitoringPaused() async {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let started = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        let checked = expectation(description: "One shared Grok quota check")
        checked.assertForOverFulfill = true
        let store = UsageStore(files: UsageFiles(directory: root)) { agent in
            if agent == .codex {
                started.continuation.finish()
                for await _ in release.stream {}
                return ProbeReport()
            }
            XCTAssertEqual(agent, .grok)
            checked.fulfill()
            return ProbeReport(reading: QuotaReading(agent: agent, account: "test", source: .grokCLI,
                                                     capturedAt: .now, groups: []))
        }
        store.setMonitoring(false, for: .grok)
        let busy = Task { await store.refresh(agent: .codex) }
        for await _ in started.stream {}
        await store.refreshManually(.cursor)
        await store.refreshManually(.grok)
        if case .checking = store.manualChecks[.grok] {} else { XCTFail("Lost queued check") }
        release.continuation.finish()
        await busy.value
        await fulfillment(of: [checked], timeout: 1)
        XCTAssertFalse(store.isMonitoring(.grok))
        XCTAssertNotNil(store.menuReading(for: .cursor))
        guard case .finished(_, true, nil) = store.manualChecks[.grok] else { return XCTFail("Missing result") }
    }

    @MainActor
    func testManualLocalCheckPreservesSnapshotTimeAndBlocksNetworkOffline() async {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let snapshot = QuotaReading(agent: .claude, account: "test", source: .claudeStatusLine,
                                    capturedAt: .now.addingTimeInterval(-3600), groups: [])
        let store = UsageStore(files: UsageFiles(directory: root), offline: true) { agent in
            XCTAssertEqual(agent, .claude)
            return ProbeReport(reading: snapshot)
        }
        await store.refreshManually(.kimi)
        XCTAssertNil(store.manualChecks[.kimi])
        await store.refreshManually(.claude)
        await store.refreshManually(.claude)
        XCTAssertEqual(store.menuReading(for: .claude)?.capturedAt, snapshot.capturedAt)
        guard case .finished(let checkedAt, false, nil) = store.manualChecks[.claude] else {
            return XCTFail("An unchanged snapshot should not be marked as new")
        }
        XCTAssertGreaterThan(checkedAt, snapshot.capturedAt)
        for locale in [AppLocale.simplifiedChinese, .english] {
            XCTAssertTrue(locale.text(Agent.claude.quotaMethod).contains("Status Line"))
            XCTAssertTrue(Agent.claude.refreshHelp(paths: store.claudeQuotaPaths, locale: locale).contains("Claude Code Status Line"))
        }
        for agent in Agent.supportedAgents where agent.monitorsQuota {
            XCTAssertNotEqual(AppLocale.english.text(agent.quotaAccess), agent.quotaAccess)
        }
    }

    @MainActor
    func testManualCheckRespectsThrottle() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = UsageStore(files: UsageFiles(directory: root)) { agent in
            XCTAssertEqual(agent, .kimi)
            return ProbeReport(issue: .throttled)
        }
        await store.refreshManually(.kimi)
        let retry = try XCTUnwrap(store.retryAt(.kimi, now: .now))
        await store.refreshManually(.kimi)
        XCTAssertEqual(store.retryAt(.kimi, now: .now), retry)
        XCTAssertNil(store.retryAt(.kimi, now: retry))
        guard case .finished(_, false, .throttled) = store.manualChecks[.kimi] else {
            return XCTFail("Missing rate limit feedback")
        }
    }
}

extension RefreshQueueTests {
    func testRefreshPreviewUsesLocalPathsOrExplicitCommands() {
        let home = URL(fileURLWithPath: "/test/user", isDirectory: true)
        let files = UsageFiles(directory: home.appending(path: "custom data"))
        let paths = ClaudeQuotaPaths(files: files, home: home)
        func steps(_ agent: Agent) -> [String] {
            agent.quotaSteps(paths: paths).map { $0.value }
        }
        XCTAssertEqual(steps(.claude), [
            "/test/user/Library/Application Support/Claude/Cache.noindex/Cache_Data",
            "/test/user/custom data/claude-statusline.json",
            "/test/user/Library/Application Support/Claude/plan-usage-history.json",
            "/Applications/YUsage.app/Contents/MacOS/YUsage --capture-claude-statusline"
        ])
        let help = Agent.claude.refreshHelp(paths: paths, locale: .simplifiedChinese)
        let claude = Agent.claude.quotaSteps(paths: paths)
        XCTAssertEqual(claude.map(\.title), ["Claude Desktop 缓存", "Claude Code Status Line（状态栏）",
                                            "Claude Desktop 用量历史", "可选接入 · 状态栏命令"])
        XCTAssertTrue(claude[1].explanation.contains("Claude Code CLI"))
        XCTAssertTrue(claude[1].explanation.contains("快照"))
        for agent in [Agent.codex, .claude] {
            XCTAssertTrue(agent.quotaSteps(paths: paths).contains { $0.explanation.contains("重置卡") })
        }
        XCTAssertTrue(help.contains("不执行命令，不联网"))
        XCTAssertFalse(help.contains("https://"))
        XCTAssertEqual(steps(.codex), ["codex app-server --listen stdio://", "account/rateLimits/read"])
        XCTAssertEqual(steps(.antigravity), ["agy --version", "agy -p /quota --output-format json --print-timeout 12s",
                                             "agy -p /credits --output-format json --print-timeout 12s"])
        XCTAssertEqual(steps(.grok), ["grok --help", "grok whoami --format json", "grok usage --json"])
        XCTAssertEqual(steps(.cursor), steps(.grok))
        XCTAssertEqual(steps(.kimi), ["GET https://api.kimi.com/coding/v1/usages"])
        XCTAssertTrue(steps(.copilot).first?.hasPrefix("copilot --headless --stdio ") == true)
        XCTAssertEqual(Array(steps(.copilot).suffix(2)), ["auth.getStatus", "account.getQuota"])
        XCTAssertTrue(steps(.opencode).first?.hasSuffix("/opencode/auth.json") == true)
    }
}

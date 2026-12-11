import Foundation
import XCTest
@testable import YUsage
import YUsageCore

final class RefreshQueueTests: XCTestCase {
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

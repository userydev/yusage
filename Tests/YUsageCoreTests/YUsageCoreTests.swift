import Foundation
import XCTest
@testable import YUsageCore

final class YUsageCoreTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_796_000_000)

    func testCodexDurationInsteadOfPrimarySecondaryMeaning() throws {
        let fixture = Data(#"""
            {"id":2,"result":{"accountId":"fixture-account",
                "rateLimits":{"limitId":"codex","primary":{"usedPercent":47,"windowDurationMins":10080,"resetsAt":1796500000}},
                "rateLimitResetCredits":{"availableCount":2,"credits":[
                    {"id":"fixture-available","status":"available","grantedAt":1795999900,"expiresAt":1796500000},
                    {"id":"fixture-redeemed","status":"redeemed","grantedAt":1795999900}
                ]}}}
            """#.utf8)
        let result = try ProviderDecoders.codex(fixture, at: start)
        let reading = try XCTUnwrap(result.reading)
        XCTAssertNotEqual(reading.account, "fixture-account")
        XCTAssertNil(reading.groups.first?.windows[.fiveHours])
        XCTAssertEqual(reading.groups.first?.windows[.week]?.remaining, 53)
        let credits = try XCTUnwrap(result.credits)
        XCTAssertEqual(credits.availableCount, 2)
        guard case let .inventory(_, grants?) = credits.value else { return XCTFail("Expected grant details") }
        XCTAssertEqual(grants.count, 1)
        XCTAssertNotEqual(grants[0].id, "fixture-available")
    }

    func testAntigravityKeepsBucketsSeparateAndRejectsEpochSentinel() throws {
        let data = Data(#"""
            {"status":"SUCCESS","num_turns":0,"command":{"name":"usage","data":{"groups":[
                {"name":"Gemini Models","buckets":[
                    {"id":"gemini-weekly","window":"weekly","remaining_fraction":0.875,"reset_time":"2026-12-03T09:42:16Z"},
                    {"id":"gemini-5h","window":"5h","remaining_fraction":1,"reset_time":"2026-11-29T00:13:59.21Z"}]},
                {"name":"Claude and GPT models","buckets":[
                    {"id":"3p-weekly","window":"weekly","remaining_fraction":1,"reset_time":"1970-01-01T00:00:00Z"}]}
            ]}}}
            """#.utf8)
        let result = try ProviderDecoders.antigravity(data, at: start)
        let groups = try XCTUnwrap(result.reading?.groups)
        XCTAssertEqual(groups.map(\.name), ["Gemini Models", "Claude and GPT models"])
        XCTAssertEqual(groups[0].windows[.week]?.remaining, 87.5)
        XCTAssertNotNil(groups[0].windows[.fiveHours]?.resetAt)
        XCTAssertNil(groups[1].windows[.week]?.resetAt)
        XCTAssertNil(groups[1].windows[.fiveHours])
    }

    func testClaudeStatusLineAndDesktopCacheHaveDifferentFidelity() throws {
        let live = Data(#"{"rate_limits":{"five_hour":{"used_percentage":12,"resets_at":1796000200}}}"#.utf8)
        let reading = try XCTUnwrap(ProviderDecoders.claudeStatusLine(live, at: start))
        XCTAssertEqual(reading.groups.first?.windows[.fiveHours]?.remaining, 88)
        XCTAssertTrue(reading.source.canConfirmReset)
        let cached = Data(#"{"samples":[{"t":1795990000000,"org":"one","u":{"fh":10}},{"t":1795999900000,"org":"two","u":{"sd":32}}]}"#.utf8)
        let history = try ProviderDecoders.claudeDesktop(cached, at: start)
        XCTAssertEqual(history.count, 1)
        XCTAssertEqual(history.first?.groups.first?.windows[.week]?.remaining, 68)
        XCTAssertNil(history.first?.groups.first?.windows[.week]?.resetAt)
        XCTAssertFalse(try XCTUnwrap(history.first).source.canConfirmReset)
    }

    func testClaudeGrantActivationSupportsAdvanceAndConfirmedCount() throws {
        let scheduled = start.addingTimeInterval(90)
        let fixture = Data("""
          {"seven_day":{"utilization":51,"resets_at":"2026-12-08T18:30:00Z"},
           "cedar_ember":{"eligible":true,"grants":[
             {"resets_left":2,"resets_total":2,"starts_at":"\(scheduled.formatted(.iso8601))","ends_at":"2026-12-10T00:00:00Z","paused":false},
             {"resets_left":1,"starts_at":"unknown","paused":false},
             {"resets_left":1,"paused":true}
           ]}}
          """.utf8)
        var ledger = CreditLedger()
        let before = try ProviderDecoders.claudeOAuth(fixture, account: "fixture-account", at: start)
        let prior = try XCTUnwrap(before.credits)
        XCTAssertEqual(prior.availableCount, 0)
        XCTAssertEqual(prior.scheduled?.first?.quantity, 2)
        XCTAssertEqual(ledger.record(prior).map(\.kind), [.announcement])
        let after = try ProviderDecoders.claudeOAuth(fixture, account: "fixture-account", at: scheduled.addingTimeInterval(5))
        let active = try XCTUnwrap(after.credits)
        XCTAssertEqual(active.availableCount, 2)
        XCTAssertNotNil(active.earliestExpiry)
        XCTAssertEqual(ledger.record(active).map(\.kind), [.arrival])
        XCTAssertTrue(ledger.record(active).isEmpty)
    }

    func testObservedHeatmapAndResetConfirmation() throws {
        var ledger = QuotaLedger()
        let due = start.addingTimeInterval(300)
        let a = quota(used: 55, reset: due, time: start)
        let b = quota(used: 58, reset: due, time: start.addingTimeInterval(60))
        XCTAssertTrue(ledger.record(a, now: a.capturedAt).isEmpty)
        XCTAssertTrue(ledger.record(b, now: b.capturedAt).isEmpty)
        let tiles = ledger.heatmap(for: b, group: "core", period: .fiveHours, now: b.capturedAt)
        XCTAssertEqual(tiles.count, 60)
        XCTAssertEqual(tiles.last?.usedPoints, 3)
        XCTAssertEqual(tiles.last?.intensity, 3)
        XCTAssertNil(tiles.first?.usedPoints)
        let late = quota(used: 58, reset: due, time: due.addingTimeInterval(60))
        XCTAssertTrue(ledger.record(late, now: late.capturedAt).isEmpty)
        let refill = quota(used: 0, reset: due.addingTimeInterval(18_000), time: due.addingTimeInterval(72))
        XCTAssertEqual(ledger.record(refill, now: refill.capturedAt).map(\.kind), [.reset])
        XCTAssertTrue(ledger.record(refill, now: refill.capturedAt).isEmpty)
        let persisted = try JSONEncoder().encode(ledger)
        var restored = try JSONDecoder().decode(QuotaLedger.self, from: persisted)
        XCTAssertTrue(restored.record(refill, now: refill.capturedAt).isEmpty)
    }

    func testCreditNotificationOnceForNewGrantAndNoBalanceInference() throws {
        var ledger = CreditLedger()
        let old = CreditGrant(id: "one", title: "已持有", grantedAt: start.addingTimeInterval(-300), expiresAt: nil)
        let new = CreditGrant(id: "two", title: "新重置卡", grantedAt: start.addingTimeInterval(30), expiresAt: start.addingTimeInterval(1_800))
        XCTAssertTrue(ledger.record(credits([old], at: start)).isEmpty)
        let later = credits([old, new], at: start.addingTimeInterval(60))
        let events = ledger.record(later)
        XCTAssertEqual(events.map(\.kind), [.arrival])
        XCTAssertTrue(ledger.hasUnread(agent: .codex))
        ledger.markRead(agent: .codex)
        XCTAssertFalse(ledger.hasUnread(agent: .codex))
        XCTAssertTrue(ledger.record(later).isEmpty)
        let persisted = try JSONEncoder().encode(ledger)
        var restored = try JSONDecoder().decode(CreditLedger.self, from: persisted)
        XCTAssertTrue(restored.record(credits([old, new], at: start.addingTimeInterval(90))).isEmpty)
        for amount in [10.0, 25.0] {
            XCTAssertTrue(restored.record(CreditReading(
                agent: .antigravity, source: "balance", account: "account",
                capturedAt: start.addingTimeInterval(amount), value: .balance(amount, unit: "credits")
            )).isEmpty)
        }
    }

    func testAnnouncementSeparatesOfficialAndPublicEvidence() throws {
        var ledger = CreditLedger()
        let good = CreditAnnouncement(id: "p1", agent: .claude, title: "发放预告",
            sourceURL: URL(string: "https://support.claude.com/en/articles/100")!, opensAt: start.addingTimeInterval(1_200),
            closesAt: nil, eligibility: "指定账户")
        let forged = CreditAnnouncement(id: "p2", agent: .claude, title: "发放预告",
            sourceURL: URL(string: "https://support.claude.com.example.test/notice")!, opensAt: start.addingTimeInterval(1_200),
            closesAt: nil, eligibility: "指定账户")
        XCTAssertEqual(ledger.record([good, forged], now: start).map(\.kind), [.announcement])
        XCTAssertTrue(ledger.record([good], now: start).isEmpty)

        let recent = start.formatted(.iso8601)
        let feed = Data("""
          {"events":[
            {"id":"tibo-one","source":"tibo","announcedAt":"\(recent)","text":"A banked reset is coming",
              "sourceUrl":"https://bsky.app/profile/thsottiaux-bot.eurosky.social/post/a","plansAffected":["Business"]},
            {"id":"tibo-two","source":"tibo","announcedAt":"\(recent)","text":"Automatic reset for everyone",
              "sourceUrl":"https://x.com/thsottiaux/status/2222"},
            {"id":"tibo-three","source":"tibo","announcedAt":"\(recent)","text":"A banked reset",
              "sourceUrl":"https://bsky.app/profile/someone-else/post/b"}
          ]}
          """.utf8)
        let leads = try CodexPublicCreditFeed.decode(feed, now: start)
        XCTAssertEqual(leads.count, 1)
        XCTAssertEqual(ledger.record(leads, now: start).map(\.kind), [.announcement])
        XCTAssertTrue(ledger.record(leads, now: start).isEmpty)
        XCTAssertTrue(try CodexPublicCreditFeed.decode(feed, now: start.addingTimeInterval(86_400)).isEmpty)
    }

    func testFrontmostDesktopAgentTakesPrecedenceOverEveryMenuMode() {
        var selection = MenuSelection()
        let supported: [(String, Agent)] = [
            ("com.openai.codex", .codex),
            ("com.anthropic.claudefordesktop", .claude),
            ("com.google.antigravity", .antigravity)
        ]
        for (bundle, agent) in supported {
            XCTAssertTrue(selection.setFrontmost(bundleIdentifier: bundle, now: start))
            for mode in MenuMode.allCases {
                XCTAssertEqual(selection.agents(mode: mode, pinned: [.claude, .codex], pendingEvent: .codex), [agent])
            }
        }
        XCTAssertTrue(selection.setFrontmost(bundleIdentifier: "com.google.antigravity.helper", now: start))
        XCTAssertEqual(selection.agents(mode: .pinned, pinned: [.claude, .codex], pendingEvent: .codex), [.claude, .codex])
        XCTAssertEqual(selection.agents(mode: .events, pinned: [.claude, .codex], pendingEvent: .antigravity), [.antigravity])
    }

    func testRotationUsesTwelveSecondsAndResumesAfterFrontmostOverride() {
        var selection = MenuSelection()
        func advance(_ seconds: Double, panelOpen: Bool = false) -> Bool {
            selection.advance(mode: .rotate, panelOpen: panelOpen, now: start.addingTimeInterval(seconds))
        }
        XCTAssertFalse(advance(0))
        XCTAssertFalse(advance(11))
        XCTAssertTrue(advance(12))
        XCTAssertEqual(selection.agents(mode: .rotate, pinned: [], pendingEvent: nil), [.claude])
        selection.setFrontmost(bundleIdentifier: "com.google.antigravity", now: start.addingTimeInterval(13))
        XCTAssertFalse(advance(36))
        XCTAssertEqual(selection.agents(mode: .rotate, pinned: [], pendingEvent: nil), [.antigravity])
        selection.setFrontmost(bundleIdentifier: "com.apple.finder", now: start.addingTimeInterval(37))
        XCTAssertFalse(advance(48))
        XCTAssertTrue(advance(49))
        XCTAssertFalse(advance(62, panelOpen: true))
        XCTAssertFalse(advance(63))
        XCTAssertTrue(advance(75))
    }

    private func quota(used: Double, reset: Date?, time: Date) -> QuotaReading {
        QuotaReading(agent: .codex, account: "account", source: .codexAppServer, capturedAt: time,
                     groups: [QuotaGroup(id: "core", name: "Codex", windows: [.fiveHours: QuotaWindow(used: used, resetAt: reset)!])])
    }

    private func credits(_ grants: [CreditGrant], at date: Date) -> CreditReading {
        CreditReading(agent: .codex, source: "app-server", account: "account", capturedAt: date,
                      value: .inventory(count: grants.count, grants: grants))
    }
}

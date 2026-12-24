import Foundation
import XCTest
@testable import YUsageCore

final class YUsageCoreTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_796_000_000)

    func testCodexDurationInsteadOfPrimarySecondaryMeaning() throws {
        let fixture = Data(#"""
            {"id":2,"result":{"accountId":"fixture-account",
                "rateLimits":{"limitId":"codex","primary":{"usedPercent":47,"windowDurationMins":10080,"resetsAt":1796500000},
                    "credits":{"balance":"1234.5678","hasCredits":true,"unlimited":false}},
                "rateLimitsByLimitId":{"codex":{"limitId":"codex","primary":{"usedPercent":47,"windowDurationMins":10080,"resetsAt":1796500000}}},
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
        XCTAssertEqual(reading.codexCreditBalance, .amount(1_234.5678))
        let restored = try JSONDecoder().decode(QuotaReading.self, from: JSONEncoder().encode(reading))
        XCTAssertEqual(restored.codexCreditBalance, reading.codexCreditBalance)
        let credits = try XCTUnwrap(result.credits)
        XCTAssertEqual(credits.availableCount, 2)
        guard case let .inventory(_, grants?) = credits.value else { return XCTFail("Expected grant details") }
        XCTAssertEqual(grants.count, 1)
        XCTAssertNotEqual(grants[0].id, "fixture-available")
    }

    func testCodexShowsCanonicalBalanceWithoutQuotaWindows() throws {
        let fixture = Data(#"""
            {"result":{
                "rateLimits":{"limitId":"codex","credits":{"unlimited":false,"balance":"354"}},
                "rateLimitsByLimitId":{"codex":{"limitId":"codex","credits":{"unlimited":true,"balance":null}}}
            }}
            """#.utf8)
        let result = try ProviderDecoders.codex(fixture, at: start)
        let reading = try XCTUnwrap(result.reading)
        XCTAssertEqual(result.issue, .noWindows)
        XCTAssertTrue(reading.groups.isEmpty)
        XCTAssertEqual(reading.codexCreditBalance, .unlimited)
    }

    func testCodexKeepsQuotasAndCardsWhenBalanceIsMissingOrInvalid() throws {
        let cases: [(String, CodexCreditBalance?)] = [
            (#"{"unlimited":false,"balance":"0"}"#, .amount(0)),
            (#"{"unlimited":false,"balance":"NaN"}"#, nil),
            (#"{"unlimited":false,"balance":{}}"#, nil),
            ("null", nil)
        ]
        for (snapshot, balance) in cases {
            let fixture = Data("""
                {"result":{
                    "rateLimits":{"primary":{"usedPercent":13,"windowDurationMins":10080},"credits":\(snapshot)},
                    "rateLimitResetCredits":{"availableCount":2}
                }}
                """.utf8)
            let report = try ProviderDecoders.codex(fixture, at: start)
            let reading = try XCTUnwrap(report.reading)
            XCTAssertEqual(reading.codexCreditBalance, balance)
            XCTAssertEqual(reading.groups.first?.windows[.week]?.remaining, 87)
            XCTAssertEqual(report.credits?.availableCount, 2)
        }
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

    func testUnifiedGrokUsesReportedPeriodAndReset() throws {
        let end = start.addingTimeInterval(3 * 86_400)
        let fixture = Data("""
            {"status":"ok","plan":"Example","period":"weekly","usedPercent":2.25,"resetsAt":\(end.timeIntervalSince1970)}
            """.utf8)
        let report = try SubscriptionProvider.unifiedGrok(fixture, account: "fixture", at: start)
        XCTAssertEqual(report.login, .authenticated)
        let reading = try XCTUnwrap(report.reading)
        let window = try XCTUnwrap(reading.groups.first?.windows[.week])
        XCTAssertEqual(reading.confirmedSubscriptionPeriod, .week)
        XCTAssertEqual(window.remaining, 97.75)
        XCTAssertEqual(window.resetAt, end)
        XCTAssertNil(window.startAt)
        let expired = try SubscriptionProvider.unifiedGrok(fixture, account: "fixture", at: end)
        XCTAssertNil(expired.reading)
        XCTAssertEqual(expired.login, .authenticated)
        XCTAssertEqual(expired.issue, .noWindows)
    }

    func testQuotaComparisonsRequireSameIdentifiedAntigravityOrGrokAccount() throws {
        let due = start.addingTimeInterval(10)
        for agent in [Agent.antigravity, .grok] {
            func reading(_ id: String?, time: Date, end: Date, used: Int) throws -> QuotaReading {
                if agent == .antigravity {
                    let identity = id.map { "\"account_id\":\"\($0)\"," } ?? ""
                    let data = Data("""
                        {"status":"SUCCESS","num_turns":0,"command":{"name":"usage","data":{\(identity)"groups":[
                          {"name":"Gemini","buckets":[{"id":"g-5h","window":"5h",
                           "remaining_fraction":\(1 - Double(used) / 100),"reset_time":"\(end.formatted(.iso8601))"}]}]}}}
                        """.utf8)
                    return try XCTUnwrap(ProviderDecoders.antigravity(data, at: time).reading)
                }
                let identity = id.map { #"{"userId":"\#($0)"}"# } ?? "null"
                let login = Data(#"{"isAuthenticated":true,"userInfo":\#(identity)}"#.utf8)
                let account = try JSONDecoder().decode(GrokCLIAccount.self, from: login).account
                let data = Data("""
                    {"status":"ok","period":"five_hours","usedPercent":\(used),"resetsAt":\(end.timeIntervalSince1970)}
                    """.utf8)
                return try XCTUnwrap(SubscriptionProvider.unifiedGrok(data, account: account, at: time).reading)
            }
            for (before, after, confirms) in [(nil, nil, false), ("one", "two", false), ("one", "one", true)]
                as [(String?, String?, Bool)] {
                var ledger = QuotaLedger()
                let old = try reading(before, time: start, end: due, used: 80)
                let new = try reading(after, time: due, end: due.addingTimeInterval(18_000), used: 0)
                if let before { XCTAssertEqual(old.account, opaqueID(before)) }
                _ = ledger.record(old, now: start)
                XCTAssertEqual(ledger.record(new, now: due).map(\.kind), confirms ? [.reset] : [])
            }
            var ledger = QuotaLedger()
            let identified = try reading("one", time: start, end: due, used: 80)
            let anonymous = try reading(nil, time: start.addingTimeInterval(1), end: due, used: 82)
            let another = try reading(nil, time: start.addingTimeInterval(2), end: due, used: 84)
            let returned = try reading("one", time: due, end: due.addingTimeInterval(18_000), used: 0)
            for r in [identified, anonymous, another, returned] {
                XCTAssertTrue(ledger.record(r, now: r.capturedAt).isEmpty)
            }
            let group = try XCTUnwrap(another.groups.first)
            XCTAssertTrue(ledger.heatmap(for: another, group: group.id, period: .fiveHours, now: due).allSatisfy { $0.usedPoints == nil })
        }
    }

    func testConnectedAccountWithoutRecognizedPeriodDoesNotInventQuota() throws {
        let data = Data(#"{"status":"ok","usedPercent":23}"#.utf8)
        let report = try SubscriptionProvider.unifiedGrok(data, account: "fixture-account", at: start)
        XCTAssertEqual(report.login, .authenticated)
        XCTAssertEqual(report.issue, .noWindows)
        XCTAssertNil(report.reading)
        XCTAssertTrue(Agent.cursor.periods(in: nil).isEmpty)
        XCTAssertFalse(Agent.opencode.monitorsQuota)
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

    func testClaudeLocalReadRequiresMatchingIdentityAndKeepsOriginalTime() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let files = UsageFiles(directory: home)
        let env = ["CLAUDE_CODE_ACCOUNT_UUID": "alice", "CLAUDE_CODE_ORGANIZATION_UUID": "org"]
        func read(_ environment: [String: String], _ now: Date) -> ProbeReport {
            ClaudeLocalQuota.read(files: files, home: home, at: now, environment: environment)
        }
        XCTAssertEqual(read(env, start).issue, .noLocalSnapshot)
        let identity = ClaudeCacheIdentity.current(home: home, environment: env)
        let data = Data(#"{"private":"ignored","rate_limits":{"five_hour":{"used_percentage":23,"resets_at":1796000200},"seven_day":{"used_percentage":34}}}"#.utf8)
        try LocalProviders.captureClaudeStatusLine(data, into: files, identity: identity, at: start)
        let reading = try XCTUnwrap(read(env, start.addingTimeInterval(20)).reading)
        XCTAssertEqual(reading.source, .claudeStatusLine)
        XCTAssertEqual(reading.capturedAt, start)
        XCTAssertEqual(reading.groups.first?.windows[.fiveHours]?.used, 23)
        XCTAssertEqual(reading.groups.first?.windows[.week]?.used, 34)
        XCTAssertEqual(reading.groups.first?.windows[.fiveHours]?.resetAt, start.addingTimeInterval(200))
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(reading), as: UTF8.self).contains("ignored"))
        XCTAssertNil(read([:], start).reading)
        XCTAssertNil(read(["CLAUDE_CODE_ACCOUNT_UUID": "bob", "CLAUDE_CODE_ORGANIZATION_UUID": "org"], start).reading)
        XCTAssertNil(read(env, start.addingTimeInterval(-1)).reading)
        let stale = try XCTUnwrap(read(env, start.addingTimeInterval(1_801)).reading)
        XCTAssertTrue(stale.isStale(at: start.addingTimeInterval(1_801)))
        XCTAssertEqual(stale.capturedAt, start)

        let desktop = home.appending(path: "Library/Application Support/Claude/plan-usage-history.json")
        try FileManager.default.createDirectory(at: desktop.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"samples":[{"org":"org","t":1796000100000,"u":{"fh":26}},{"org":"other","t":1796000200000,"u":{"fh":99}}]}"#.utf8).write(to: desktop)
        XCTAssertEqual(read(env, start.addingTimeInterval(300)).reading?.source, .claudeStatusLine)
        let history = read(env, start.addingTimeInterval(1_801))
        XCTAssertEqual(history.reading?.source, .claudeDesktop)
        XCTAssertEqual(history.reading?.capturedAt, start.addingTimeInterval(100))
        XCTAssertEqual(history.historicalReadings.count, 1)
        XCTAssertNil(read([:], start.addingTimeInterval(1_801)).reading)
        try Data("bad".utf8).write(to: desktop)
        try Data("bad".utf8).write(to: home.appending(path: "claude-statusline.json"))
        XCTAssertEqual(read(env, start).issue, .noLocalSnapshot)
    }

    func testClaudePreSwitchSessionCannotOverwriteNewProfileSnapshot() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let files = UsageFiles(directory: home)
        try Data(#"{"oauthAccount":{"accountUuid":"a","organizationUuid":"org","profileFetchedAt":1795999970000}}"#.utf8)
            .write(to: home.appending(path: ".claude.json"))
        let profile = try XCTUnwrap(ClaudeCacheIdentity.current(home: home, environment: [:]))
        let first = Data(#"{"cost":{"total_duration_ms":2000},"rate_limits":{"five_hour":{"used_percentage":23}}}"#.utf8)
        let old = Data(#"{"cost":{"total_duration_ms":60000},"rate_limits":{"five_hour":{"used_percentage":90}}}"#.utf8)
        try LocalProviders.captureClaudeStatusLine(first, into: files, identity: profile, at: start)
        try LocalProviders.captureClaudeStatusLine(old, into: files, identity: profile, at: start)
        let read = ClaudeLocalQuota.read(files: files, home: home, at: start, environment: [:])
        XCTAssertEqual(read.reading?.groups.first?.windows[.fiveHours]?.used, 23)
        var ledger = QuotaLedger()
        _ = ledger.record(.init(agent: .claude, account: "legacy", source: .claudeCLI,
                                capturedAt: start.addingTimeInterval(10), groups: []), now: start)
        XCTAssertTrue(ledger.reconcileClaudeSnapshot(read.reading))
        _ = ledger.record(try XCTUnwrap(read.reading), now: start)
        XCTAssertEqual(ledger.readings[.claude]?.source, .claudeStatusLine)
        XCTAssertFalse(ledger.reconcileClaudeSnapshot(read.reading))
        XCTAssertTrue(ledger.reconcileClaudeSnapshot(nil))
        XCTAssertNil(ledger.readings[.claude])
    }

    func testClaudeGrantActivationSupportsAdvanceAndConfirmedCount() throws {
        let scheduled = start.addingTimeInterval(90)
        let expiry = scheduled.addingTimeInterval(3600)
        var ledger = CreditLedger()
        let prior = CreditReading(agent: .claude, source: "legacy", account: "fixture-account", capturedAt: start,
                                  value: .inventory(count: 0, grants: nil),
                                  scheduled: [.init(id: "grant", quantity: 2, startsAt: scheduled, expiresAt: expiry)])
        XCTAssertEqual(prior.availableCount, 0)
        XCTAssertEqual(prior.scheduled?.first?.quantity, 2)
        XCTAssertEqual(ledger.record(prior).map(\.kind), [.announcement])
        let active = CreditReading(agent: .claude, source: "legacy", account: "fixture-account",
                                   capturedAt: scheduled.addingTimeInterval(5), value: .inventory(count: 2, grants: nil),
                                   inventoryExpirations: [.init(quantity: 2, expiresAt: expiry)])
        XCTAssertEqual(active.availableCount, 2)
        XCTAssertNotNil(active.earliestExpiry)
        XCTAssertEqual(ledger.record(active).map(\.kind), [.arrival])
        XCTAssertTrue(ledger.record(active).isEmpty)
    }

    func testCreditCalendarShowsAllDatedBatchesAndScheduledCards() throws {
        let near = start.addingTimeInterval(600)
        let later = start.addingTimeInterval(1_200)
        let pendingStart = start.addingTimeInterval(90)
        let pendingEnd = start.addingTimeInterval(1_800)
        var ledger = CreditLedger()
        let reading = CreditReading(agent: .claude, source: "legacy", account: "fixture", capturedAt: start,
                                    value: .inventory(count: 4, grants: nil),
                                    scheduled: [.init(id: "grant", quantity: 3, startsAt: pendingStart, expiresAt: pendingEnd)],
                                    inventoryExpirations: [.init(quantity: 2, expiresAt: near), .init(quantity: 1, expiresAt: later)])
        XCTAssertEqual(reading.availableCount, 4)
        _ = ledger.record(reading)
        let dates = ledger.calendarExpirations()
        XCTAssertEqual(dates.map(\.time), [near, later, pendingEnd])
        XCTAssertEqual(dates.map(\.quantity), [2, 1, 3])
        XCTAssertEqual(dates.map(\.scheduled), [false, false, true])
    }

    func testCreditCalendarRetainsObservedDatesAndDropsUnlistedFutureCards() throws {
        let first = start.addingTimeInterval(60)
        let later = start.addingTimeInterval(180)
        func card(_ id: String, _ time: Date?) -> CreditGrant {
            CreditGrant(id: id, title: "重置卡", grantedAt: start, expiresAt: time)
        }
        let a = card("a", first), b = card("b", first)
        var ledger = CreditLedger()
        _ = ledger.record(CreditReading(agent: .codex, source: "Codex", account: "one", capturedAt: start,
                                        value: .inventory(count: 4, grants: [a, a, b, card("c", later), card("unknown", nil)])))
        XCTAssertEqual(ledger.calendarExpirations().map(\.quantity), [2, 1])
        _ = ledger.record(CreditReading(agent: .codex, source: "Codex", account: "one", capturedAt: first,
                                        value: .inventory(count: 0, grants: [])))
        let saved = try JSONEncoder().encode(ledger)
        var restored = try JSONDecoder().decode(CreditLedger.self, from: saved)
        XCTAssertEqual(restored.calendarExpirations().map(\.time), [first])
        _ = restored.record(CreditReading(agent: .codex, source: "Codex", account: "two", capturedAt: later,
                                          value: .inventory(count: 0, grants: [])))
        XCTAssertTrue(restored.calendarExpirations().isEmpty)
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
        XCTAssertEqual(restored.lastResets?[.codex]?.observedAt, refill.capturedAt)
        XCTAssertTrue(restored.record(refill, now: refill.capturedAt).isEmpty)
    }

    func testResetSurvivesMissingResetTimeAndLedgerReload() throws {
        var ledger = QuotaLedger()
        let due = start.addingTimeInterval(120)
        let first = quota(used: 80, reset: due, time: start)
        let missing = quota(used: 80, reset: nil, time: start.addingTimeInterval(60))
        let refill = quota(used: 0, reset: due.addingTimeInterval(18_000), time: due)
        for reading in [first, missing] {
            XCTAssertTrue(ledger.record(reading, now: reading.capturedAt).isEmpty)
        }
        XCTAssertNil(ledger.readings[.codex]?.groups.first?.windows[.fiveHours]?.resetAt)
        var restored = try JSONDecoder().decode(QuotaLedger.self, from: JSONEncoder().encode(ledger))
        XCTAssertEqual(restored.record(refill, now: due).map(\.kind), [.reset])
        XCTAssertTrue(restored.record(refill, now: due).isEmpty)
    }

    func testResetBaselineExpiresAfterMultipleWindowsWithoutResetTime() throws {
        var ledger = QuotaLedger()
        let length = TimeInterval(QuotaPeriod.fiveHours.windowMinutes * 60)
        let due = start.addingTimeInterval(120)
        let first = quota(used: 80, reset: due, time: start)
        XCTAssertTrue(ledger.record(first, now: start).isEmpty)
        for elapsed in [60, length, length * 2] {
            let missing = quota(used: 80, reset: nil, time: start.addingTimeInterval(elapsed))
            XCTAssertTrue(ledger.record(missing, now: missing.capturedAt).isEmpty)
        }
        let time = start.addingTimeInterval(length * 2 + 60)
        let nextDue = time.addingTimeInterval(180)
        var restored = try JSONDecoder().decode(QuotaLedger.self, from: JSONEncoder().encode(ledger))
        let resumed = quota(used: 1, reset: nextDue, time: time)
        XCTAssertTrue(restored.record(resumed, now: time).isEmpty)
        let next = quota(used: 0, reset: nextDue.addingTimeInterval(length), time: nextDue)
        XCTAssertEqual(restored.record(next, now: nextDue).map(\.kind), [.reset])
    }

    func testCreditNotificationOnceForNewGrantAndNoBalanceInference() throws {
        var ledger = CreditLedger()
        let old = CreditGrant(id: "one", title: "已持有", grantedAt: start.addingTimeInterval(-300), expiresAt: nil)
        let new = CreditGrant(id: "two", title: "新重置卡", grantedAt: start.addingTimeInterval(30), expiresAt: start.addingTimeInterval(1_800))
        XCTAssertTrue(ledger.record(credits([old], at: start)).isEmpty)
        let later = credits([old, new], at: start.addingTimeInterval(60))
        let events = ledger.record(later)
        XCTAssertEqual(events.map(\.kind), [.arrival])
        XCTAssertEqual(ledger.alerting(at: later.capturedAt).map(\.id), events.map(\.id))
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
        let leads = try PublicResetSource.usageBar.decode(feed).filter { $0.isTimely(at: start) }
        XCTAssertEqual(leads.count, 1)
        XCTAssertEqual(ledger.record(leads, now: start).added.map(\.kind), [.announcement])
        XCTAssertTrue(ledger.record(leads, now: start).added.isEmpty)
        XCTAssertTrue(try PublicResetSource.usageBar.decode(feed).filter { $0.isTimely(at: start.addingTimeInterval(72 * 3600 + 1)) }.isEmpty)
    }

    func testFrontmostDesktopAgentTakesPrecedenceInCombinedMenuModes() {
        var selection = MenuSelection()
        let supported: [(String, Agent)] = [
            ("com.openai.codex", .codex),
            ("com.anthropic.claudefordesktop", .claude),
            ("com.google.antigravity", .antigravity),
            ("com.anysphere.sand", .grok)
        ]
        for (bundle, agent) in supported {
            XCTAssertTrue(selection.setFrontmost(bundleIdentifier: bundle, now: start))
            for mode in [MenuMode.pinned, .rotate, .events] {
                XCTAssertEqual(selection.agents(mode: mode, pinned: [.claude, .codex], pendingEvent: .codex), [agent])
            }
        }
        XCTAssertTrue(selection.setFrontmost(bundleIdentifier: "com.google.antigravity.helper", now: start))
        XCTAssertEqual(selection.agents(mode: .pinned, pinned: [.claude, .codex], pendingEvent: .codex), [.claude, .codex])
        XCTAssertEqual(selection.agents(mode: .events, pinned: [.claude, .codex], pendingEvent: .antigravity), [.antigravity])
    }

    func testFollowAppsShowsOnlyRunningMonitoredDesktopAgents() throws {
        var selection = MenuSelection()
        selection.setFrontmost(bundleIdentifier: Agent.codex.desktopBundleIdentifier, now: start)
        let codex = try XCTUnwrap(Agent.codex.desktopBundleIdentifier)
        let claude = try XCTUnwrap(Agent.claude.desktopBundleIdentifier)
        let cursor = try XCTUnwrap(Agent.cursor.desktopBundleIdentifier)
        let eligible: [Agent] = [.codex, .claude, .antigravity]
        func visible(_ running: Set<String>) -> [Agent] {
            selection.agents(mode: .followApps, pinned: [.antigravity], pendingEvent: .grok,
                             eligible: eligible, runningBundleIdentifiers: running)
        }
        XCTAssertEqual(visible([codex, claude, cursor]), [.codex, .claude])
        XCTAssertEqual(visible([claude, cursor]), [.claude])
        XCTAssertEqual(visible([cursor]), [])
    }

    func testGrokBotAndCursorShareOneQuotaInAllMenuModes() throws {
        let cursor = try XCTUnwrap(Agent.cursor.desktopBundleIdentifier)
        let bot = try XCTUnwrap(Agent.grok.desktopBundleIdentifier)
        let eligible: [Agent] = [.codex, .grok]
        var selection = MenuSelection()
        for (index, bundle) in [cursor, bot].enumerated() {
            XCTAssertEqual(selection.setFrontmost(bundleIdentifier: bundle, now: start), index == 0)
            for mode in [MenuMode.pinned, .rotate, .events] {
                XCTAssertEqual(selection.agents(mode: mode, pinned: [.codex], pendingEvent: nil, eligible: eligible), [.grok])
            }
            XCTAssertFalse(selection.advance(mode: .rotate, panelOpen: false, now: start.addingTimeInterval(20),
                                             eligible: eligible))
        }
        for running: Set<String> in [[bot], [cursor], [bot, cursor]] {
            XCTAssertEqual(selection.agents(mode: .followApps, pinned: [], pendingEvent: nil, eligible: eligible,
                                            runningBundleIdentifiers: running), [.grok])
        }
        XCTAssertEqual(selection.agents(mode: .followApps, pinned: [], pendingEvent: nil, eligible: [.cursor],
                                        runningBundleIdentifiers: [cursor]), [.grok])
        selection.setFrontmost(bundleIdentifier: "com.apple.finder", now: start)
        XCTAssertEqual(selection.agents(mode: .pinned, pinned: [.cursor, .grok, .codex], pendingEvent: nil,
                                        eligible: eligible), [.grok, .codex])
    }

    func testDisabledAgentIsExcludedFromForegroundAndFallbacks() {
        var selection = MenuSelection()
        selection.setFrontmost(bundleIdentifier: "com.todesktop.230313mzl4w4u92", now: start)
        for mode in [MenuMode.pinned, .rotate, .events] {
            XCTAssertEqual(selection.agents(mode: mode, pinned: [.cursor], pendingEvent: .cursor, eligible: [.claude]), [.claude])
            XCTAssertTrue(selection.agents(mode: mode, pinned: [.cursor], pendingEvent: .cursor, eligible: []).isEmpty)
        }
    }

    func testAgentManagersShowPinnedQuotasAndRestoreTheSelectedMode() throws {
        let codex = try XCTUnwrap(Agent.codex.desktopBundleIdentifier)
        let grok = try XCTUnwrap(Agent.grok.desktopBundleIdentifier)
        let eligible: [Agent] = [.codex, .claude, .grok, .kimi, .copilot]
        let pinned: [Agent] = [.claude, .cursor, .kimi, .copilot]
        let shown: [Agent] = [.claude, .grok, .kimi, .copilot]
        for manager in ["com.stablyai.orca", "com.t3tools.t3code", "com.cmuxterm.app", "local.ydouble"] {
            var selection = MenuSelection()
            selection.setFrontmost(bundleIdentifier: codex, now: start)
            XCTAssertTrue(selection.setFrontmost(bundleIdentifier: manager, now: start))
            for mode in MenuMode.allCases {
                XCTAssertEqual(selection.effectiveMode(mode), .pinned, manager)
                XCTAssertEqual(selection.agents(mode: mode, pinned: pinned, pendingEvent: .codex,
                                                eligible: eligible, runningBundleIdentifiers: [codex, grok]), shown, manager)
            }
            XCTAssertFalse(selection.advance(mode: .rotate, panelOpen: false,
                                             now: start.addingTimeInterval(60), eligible: eligible))

            XCTAssertTrue(selection.setFrontmost(bundleIdentifier: "com.apple.finder", now: start))
            XCTAssertEqual(selection.effectiveMode(.followApps), .followApps)
            XCTAssertEqual(selection.agents(mode: .followApps, pinned: pinned, pendingEvent: .codex,
                                            eligible: eligible, runningBundleIdentifiers: [grok]), [.grok])
            XCTAssertEqual(selection.agents(mode: .events, pinned: pinned, pendingEvent: .codex, eligible: eligible), [.codex])
        }
    }

    func testKimiUnlabelledUsageIsNotAWeeklyWindowOrMonthlyCredits() throws {
        let fixture = Data(#"""
            {"usage":{"limit":"100","used":30,"resetTime":"2026-12-15T12:00:00Z"},
             "limits":[{"window":{"duration":5,"timeUnit":"HOUR"},"detail":{"limit":50,"remaining":"35"}},
                       {"window":{"duration":604800,"timeUnit":"UNKNOWN"},"detail":{"limit":5,"used":1}}]}
            """#.utf8)
        let report = try KimiCodeQuota.read(fixture, account: "fixture", at: start)
        let group = try XCTUnwrap(report.reading?.groups.first)
        XCTAssertEqual(Set(group.windows.keys), [.fiveHours])
        XCTAssertEqual(Agent.kimi.periods(in: group), [.fiveHours])
        let unknown = try KimiCodeQuota.read(Data(#"{"usage":{"limit":10,"used":1}}"#.utf8),
                                            account: "fixture", at: start)
        XCTAssertNil(unknown.reading)
        XCTAssertEqual(unknown.issue, .noWindows)
    }

    func testKimiRecognizesExplicitWindowUnitsWithoutGuessing() throws {
        let fixture = Data(#"""
            {"limits":[{"window":{"duration":604800},"detail":{"limit":20,"used":19}},
                       {"window":{"duration":7,"timeUnit":"WORKDAY"},"detail":{"limit":20,"used":18}},
                       {"window":{"duration":300,"time_unit":"TIME_UNIT_MINUTE"},"detail":{"limit":20,"used":2}},
                       {"window":{"duration":1,"time_unit":"TIME_UNIT_WEEK"},"detail":{"limit":20,"used":5}}]}
            """#.utf8)
        let report = try KimiCodeQuota.read(fixture, account: "fixture", at: start)
        let windows = try XCTUnwrap(report.reading?.groups.first?.windows)
        XCTAssertEqual(windows[.fiveHours]?.remaining, 90)
        XCTAssertEqual(windows[.week]?.remaining, 75)
    }

    func testKimiUsageReadsBothExplicitPeriodsAndTheirResetTimes() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-11T22:00:00Z"))
        let fixture = Data(#"""
            {"usage":{"limit":"100","used":30,"resetTime":"2026-12-15T12:00:00Z"},
             "limits":[{"window":{"duration":"300","timeUnit":"TIME_UNIT_MINUTE"},
                        "detail":{"limit":50,"remaining":"35","resetIn":1200}},
                       {"window":{"duration":7,"timeUnit":"DAY"},
                        "detail":{"limit":"100","used":30,"resetTime":"2026-12-15T12:00:00Z"}},
                       {"window":{"duration":2,"timeUnit":"HOUR"},"detail":{"limit":1,"used":1}}]}
            """#.utf8)
        let report = try KimiCodeQuota.read(fixture, account: "fixture", at: now)
        let reading = try XCTUnwrap(report.reading)
        let windows = try XCTUnwrap(reading.groups.first?.windows)
        XCTAssertEqual(report.login, .authenticated)
        XCTAssertEqual(reading.source, .kimiCode)
        XCTAssertEqual(Set(windows.keys), [.fiveHours, .week])
        XCTAssertEqual(windows[.fiveHours]?.remaining, 70)
        XCTAssertEqual(windows[.fiveHours]?.resetAt, now.addingTimeInterval(1_200))
        XCTAssertEqual(windows[.week]?.remaining, 70)
        XCTAssertEqual(windows[.week]?.resetAt, ISO8601DateFormatter().date(from: "2026-12-15T12:00:00Z"))
        var ledger = QuotaLedger()
        _ = ledger.record(reading, now: now)
        var reloaded = try JSONDecoder().decode(QuotaLedger.self, from: JSONEncoder().encode(ledger))
        reloaded.discardUnverifiedKimiWeek()
        XCTAssertEqual(reloaded.readings[.kimi]?.groups.first?.windows, windows)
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

extension YUsageCoreTests {
    func testExplicitCycleStartSeparatesPeaksAcrossEarlyRenewalAndReload() throws {
        let day: TimeInterval = 86400
        func reading(start: Date?, end: Date, at date: Date, used: Double) -> QuotaReading {
            let window = QuotaWindow(used: used, resetAt: end, startAt: start)!
            return QuotaReading(agent: .cursor, account: "a", source: .cursorDesktop, capturedAt: date,
                                groups: [.init(id: "subscription", name: "subscription", windows: [.week: window])])
        }
        let originalEnd = start.addingTimeInterval(7 * day), revisedEnd = originalEnd.addingTimeInterval(4 * day)
        let first = reading(start: start, end: originalEnd, at: start, used: 100)
        var ledger = QuotaLedger()
        _ = ledger.record(first, now: first.capturedAt)
        // Simulate a ledger written before cycle start provenance was stored.
        let json = String(decoding: try JSONEncoder().encode(ledger), as: UTF8.self)
        let legacy = json.replacingOccurrences(of: #""hasProviderStart":true,"#, with: "")
            .replacingOccurrences(of: #","hasProviderStart":true"#, with: "")
        ledger = try JSONDecoder().decode(QuotaLedger.self, from: Data(legacy.utf8))
        let partial = reading(start: nil, end: originalEnd, at: start.addingTimeInterval(5), used: 95)
        _ = ledger.record(partial, now: partial.capturedAt)
        let revision = reading(start: start, end: revisedEnd, at: start.addingTimeInterval(10), used: 90)
        _ = ledger.record(revision, now: revision.capturedAt)
        XCTAssertEqual(ledger.quotaCycles().count, 1)
        XCTAssertEqual(ledger.quotaCycles().first?.peakUsedPercent, 100)
        ledger = try JSONDecoder().decode(QuotaLedger.self, from: JSONEncoder().encode(ledger))
        let earlyStart = revisedEnd.addingTimeInterval(-7 * day)
        let fresh = reading(start: earlyStart, end: revisedEnd, at: earlyStart, used: 3)
        _ = ledger.record(fresh, now: fresh.capturedAt)
        let cycles = ledger.quotaCycles()
        XCTAssertEqual(cycles.count, 2)
        let old = try XCTUnwrap(cycles.first { !$0.current }), new = try XCTUnwrap(cycles.first { $0.current })
        XCTAssertEqual(old.reachedLimitAt, start)
        XCTAssertEqual(old.peakUsedPercent, 100)
        XCTAssertEqual(old.end, earlyStart)
        XCTAssertEqual(new.start, earlyStart)
        XCTAssertEqual(new.peakUsedPercent, 3)
        XCTAssertNil(new.reachedLimitAt)
        XCTAssertEqual(QuotaCycleSummary.make(cycles, now: earlyStart).first?.ongoing, new)
    }
}

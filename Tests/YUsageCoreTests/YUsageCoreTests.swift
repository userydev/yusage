import Foundation
import Security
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

    func testCursorUsesPlanPercentageAndActualCycleDates() throws {
        let end = start.addingTimeInterval(7 * 86_400)
        let fixture = Data("""
            {"billingCycleStart":"\(Int(start.timeIntervalSince1970 * 1000))",
             "billingCycleEnd":\(Int(end.timeIntervalSince1970 * 1000)),
             "planUsage":{"totalPercentUsed":27.5,"percentUsed":6}}
            """.utf8)
        let report = try SubscriptionProvider.cursor(fixture, account: "fixture-account", at: start)
        let group = try XCTUnwrap(report.reading?.groups.first)
        XCTAssertEqual(report.login, .authenticated)
        XCTAssertEqual(Agent.cursor.periods(in: group), [.week])
        XCTAssertEqual(group.windows[.week]?.remaining, 72.5)
        XCTAssertEqual(group.windows[.week]?.resetAt, end)
        var ledger = QuotaLedger()
        _ = ledger.record(try XCTUnwrap(report.reading), now: start)
        let saved = try JSONDecoder().decode(QuotaLedger.self, from: JSONEncoder().encode(ledger))
        XCTAssertEqual(saved.quotaCycles().first?.start, start)
        XCTAssertEqual(saved.readings[.cursor]?.groups.first?.windows[.week]?.startAt, start)
        let nextEnd = end.addingTimeInterval(7 * 86_400)
        let endOnly = Data(#"{"billingCycleEnd":\#(nextEnd.timeIntervalSince1970),"planUsage":{"percentUsed":2}}"#.utf8)
        let next = try SubscriptionProvider.cursor(endOnly, account: "fixture-account", at: end, previous: report.reading)
        _ = ledger.record(try XCTUnwrap(next.reading), now: end)
        XCTAssertEqual(ledger.quotaCycles().last?.start, end)
        let other = try SubscriptionProvider.cursor(endOnly, account: "another-account", at: end, previous: report.reading)
        XCTAssertNil(other.reading)
    }

    func testGrokBillingRetainsWeeklyAndMonthlyPeriods() throws {
        let fixture = Data(#"""
            {"jsonrpc":"2.0","id":2,"result":{"config":{"creditUsagePercent":21,
                "currentPeriod":{"start":"2026-11-24T05:43:24.472+00:00","end":"2026-12-01T05:43:24.472+00:00"}}}}
            """#.utf8)
        let report = try SubscriptionProvider.grok(fixture, at: start)
        let group = try XCTUnwrap(report.reading?.groups.first)
        XCTAssertEqual(report.login, .authenticated)
        XCTAssertEqual(Agent.grok.periods(in: group), [.week])
        XCTAssertEqual(group.windows[.week]?.remaining, 79)
        XCTAssertNotNil(group.windows[.week]?.resetAt)

        let monthly = Data(#"""
            {"result":{"config":{"creditUsagePercent":11,
                "billingPeriodStart":"2026-10-24T05:43:24Z","billingPeriodEnd":"2026-11-24T05:43:24Z"}}}
            """#.utf8)
        let monthEnd = try XCTUnwrap(isoDate("2026-11-24T05:43:24Z"))
        let monthGroup = try XCTUnwrap(SubscriptionProvider.grok(monthly, at: monthEnd.addingTimeInterval(-1)).reading?.groups.first)
        for date in [monthEnd, start] {
            let expired = try SubscriptionProvider.grok(monthly, at: date)
            XCTAssertNil(expired.reading)
            XCTAssertEqual(expired.issue, .noWindows)
            XCTAssertEqual(expired.login, .authenticated)
        }
        XCTAssertEqual(Agent.grok.periods(in: monthGroup), [.month])
        XCTAssertEqual(monthGroup.windows[.month]?.remaining, 89)
        var ledger = QuotaLedger()
        let old = try XCTUnwrap(SubscriptionProvider.grok(monthly, at: monthEnd.addingTimeInterval(-1)).reading)
        _ = ledger.record(old, now: old.capturedAt)
        let current = try XCTUnwrap(report.reading)
        _ = ledger.record(current, now: current.capturedAt)
        XCTAssertEqual(ledger.quotaCycles().first { $0.period == .week }?.start, isoDate("2026-11-24T05:43:24.472Z"))
    }

    func testCursorCycleIncludesStartAndExcludesEnd() throws {
        let end = start.addingTimeInterval(18_000)
        let data = Data("""
            {"billingCycleStart":\(start.timeIntervalSince1970),"billingCycleEnd":\(end.timeIntervalSince1970),
             "planUsage":{"percentUsed":40}}
            """.utf8)
        for (date, valid) in [(start.addingTimeInterval(-1), false), (start, true),
                              (end.addingTimeInterval(-1), true), (end, false)] {
            let report = try SubscriptionProvider.cursor(data, account: "a", at: date)
            XCTAssertEqual(report.reading != nil, valid)
            XCTAssertEqual(report.login, .authenticated)
        }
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

    func testCursorAssociationRequiresMigratedProfileAndAuthenticatedMatchingAccount() throws {
        let profile = CursorCredential(token: "fixture", account: "fixture-account",
                                       unifiedEmailID: GrokCLIAccount.emailID(" agent@EXAMPLE.test "))
        let oldProfile = CursorCredential(token: "fixture", account: "fixture-account", unifiedEmailID: nil)
        func account(email: String, authenticated: Bool) throws -> GrokCLIAccount {
            let data = Data("""
                {"isAuthenticated":\(authenticated),"userInfo":{"userId":"fixture","email":"\(email)"}}
                """.utf8)
            return try JSONDecoder().decode(GrokCLIAccount.self, from: data)
        }
        XCTAssertTrue(try account(email: "agent@example.test", authenticated: true).matchesCursor(profile))
        XCTAssertFalse(try account(email: "agent@example.test", authenticated: true).matchesCursor(oldProfile))
        XCTAssertFalse(try account(email: "other@example.test", authenticated: true).matchesCursor(profile))
        XCTAssertFalse(try account(email: "agent@example.test", authenticated: false).matchesCursor(profile))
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
                let identity = id.map { "\"accountId\":\"\($0)\"," } ?? ""
                let data = Data("""
                    {"result":{"config":{\(identity)"creditUsagePercent":\(used),
                     "currentPeriod":{"start":\(end.timeIntervalSince1970 - 18_000),"end":\(end.timeIntervalSince1970)}}}}
                    """.utf8)
                return try XCTUnwrap(SubscriptionProvider.grok(data, at: time).reading)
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
        let data = Data(#"{"planUsage":{"totalPercentUsed":23}}"#.utf8)
        let report = try SubscriptionProvider.cursor(data, account: "fixture-account", at: start)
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

    func testClaudeFallbackRejectsSignedOutAndMismatchedSnapshots() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = UsageFiles(directory: directory)
        let data = Data(#"{"rate_limits":{"five_hour":{"used_percentage":90}}}"#.utf8)
        let bridge = try XCTUnwrap(ProviderDecoders.claudeStatusLine(data, at: start))
        try files.write(bridge, to: "claude-statusline.json")
        let desktop = directory.appending(path: "history.json")
        try Data(#"{"samples":[{"org":"one","t":1795999900000,"u":{"fh":1}},{"org":"two","t":1796000000000,"u":{"fh":2}}]}"#.utf8)
            .write(to: desktop)
        func fallback(_ issue: ProbeIssue, account: String?, org: String?) -> ProbeReport {
            LocalProviders.claudeFallback(ProbeReport(issue: issue), account: account, organization: org,
                                          files: files, desktop: desktop, at: start)
        }
        let signedOut = fallback(.signInRequired, account: nil, org: nil)
        XCTAssertNil(signedOut.reading)
        XCTAssertTrue(signedOut.historicalReadings.isEmpty)
        XCTAssertEqual(signedOut.issue, .signInRequired)
        XCTAssertEqual(fallback(.throttled, account: nil, org: nil).reading?.source, .claudeStatusLine)
        for org in [nil, "other"] as [String?] {
            let mismatch = fallback(.throttled, account: "active", org: org)
            XCTAssertNil(mismatch.reading)
            XCTAssertTrue(mismatch.historicalReadings.isEmpty)
        }
        let matched = fallback(.throttled, account: "active", org: "one")
        XCTAssertEqual(matched.reading?.account, opaqueID("one"))
        XCTAssertEqual(matched.historicalReadings.map(\.account), [opaqueID("one")])
    }

    func testClaudeStatusLineCaptureMatchesCurrentAccountAndRejectsSwitchedLogin() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = UsageFiles(directory: directory)
        let profileURL = directory.appending(path: ".claude.json")
        func profile(_ id: String, email: String) throws -> ClaudeCacheIdentity {
            let config = Data("""
                {"oauthAccount":{"accountUuid":"\(id)","organizationUuid":"org","emailAddress":"\(email)","profileFetchedAt":\(start.addingTimeInterval(-30).timeIntervalSince1970 * 1000)}}
                """.utf8)
            try config.write(to: profileURL)
            return try XCTUnwrap(ClaudeCacheIdentity.current(home: directory, environment: [:]))
        }
        func login(_ email: String) -> ClaudeCodeUsage.Login {
            ClaudeCodeUsage.Login(loggedIn: true, apiProvider: "firstParty", authMethod: "oauth",
                                  email: email, orgId: "org")
        }
        func cached(_ account: String?, org: String?) -> QuotaReading? {
            LocalProviders.claudeFallback(ProbeReport(issue: .throttled), account: account, organization: org,
                                          files: files, desktop: directory.appending(path: "absent"), at: start).reading
        }
        let data = Data(#"{"cost":{"total_duration_ms":2000},"rate_limits":{"five_hour":{"used_percentage":23}}}"#.utf8)
        let first = try profile("a", email: "a@example.test")
        try LocalProviders.captureClaudeStatusLine(data, into: files, identity: first, at: start)
        let oauthKey = opaqueID("a:org")
        XCTAssertEqual(ClaudeCacheIdentity.account(for: login("A@example.test"), profile: first), oauthKey)
        XCTAssertEqual(cached(oauthKey, org: "org")?.groups.first?.windows[.fiveHours]?.used, 23)
        let second = try profile("b", email: "b@example.test")
        XCTAssertNil(cached(ClaudeCacheIdentity.account(for: login("b@example.test"), profile: second), org: "org"))
        XCTAssertNil(cached(ClaudeCacheIdentity.account(for: login("b@example.test"), profile: first), org: "org"))
        XCTAssertNil(cached(nil, org: "org"))
        XCTAssertNil(cached(nil, org: nil))

        let olderSession = Data(#"{"cost":{"total_duration_ms":60000},"rate_limits":{"five_hour":{"used_percentage":90}}}"#.utf8)
        try LocalProviders.captureClaudeStatusLine(olderSession, into: files, identity: second, at: start)
        XCTAssertNil(cached(second.accountKey, org: "org"))

        let orgOnly = ClaudeCacheIdentity.current(home: directory, environment: ["CLAUDE_CODE_ORGANIZATION_UUID": "org"])
        try LocalProviders.captureClaudeStatusLine(data, into: files, identity: orgOnly, at: start)
        XCTAssertEqual(cached(nil, org: "org")?.source, .claudeStatusLine)
        XCTAssertNil(cached(nil, org: "other"))
        XCTAssertNil(cached(second.accountKey, org: "org"))
    }

    func testKeychainProbeRestoresInteractionAfterSuccessAndFailure() throws {
        func interactionAllowed() throws -> Bool {
            var state = DarwinBoolean(false)
            guard SecKeychainGetUserInteractionAllowed(&state) == errSecSuccess else { throw ProbeIssue.unavailable }
            return state.boolValue
        }
        let initial = try interactionAllowed()
        defer { SecKeychainSetUserInteractionAllowed(initial) }
        for allowed in [true, false] {
            XCTAssertEqual(SecKeychainSetUserInteractionAllowed(allowed), errSecSuccess)
            XCTAssertFalse(try LocalProviders.withNoninteractiveKeychain { try interactionAllowed() })
            XCTAssertEqual(try interactionAllowed(), allowed)
            XCTAssertThrowsError(try LocalProviders.withNoninteractiveKeychain { () throws -> Void in
                XCTAssertFalse(try interactionAllowed())
                throw ProbeIssue.credentialsUnavailable
            })
            XCTAssertEqual(try interactionAllowed(), allowed)
        }
    }

    func testClaudeCodeUsageReadsBothWindowsAndTheirResetTimes() throws {
        let iso = ISO8601DateFormatter()
        let now = try XCTUnwrap(iso.date(from: "2026-11-28T22:00:00Z"))
        let response = """
          Current session
          27% used
          Resets 4:30pm (America/Los_Angeles)
          Current week (all models)
          67% remaining
          Resets Dec 1, 3am (UTC)
          Current week (Sonnet only)
          99% used
          Resets Dec 2, 2am (UTC)
        """
        let reading = try XCTUnwrap(ClaudeCodeUsage.reading(from: response, account: "fixture", at: now))
        let windows = try XCTUnwrap(reading.groups.first?.windows)
        XCTAssertEqual(reading.source, .claudeCLI)
        XCTAssertEqual(windows[.fiveHours]?.remaining, 73)
        XCTAssertEqual(windows[.fiveHours]?.resetAt, iso.date(from: "2026-11-29T00:30:00Z"))
        XCTAssertEqual(windows[.week]?.remaining, 67)
        XCTAssertEqual(windows[.week]?.resetAt, iso.date(from: "2026-12-01T03:00:00Z"))
    }

    func testClaudeCodeUsageReadsResetsWithWindowProgress() throws {
        let iso = ISO8601DateFormatter()
        let now = try XCTUnwrap(iso.date(from: "2026-12-11T21:42:00Z"))
        let response = """
          Current session
          16% used
          Resets 4:40pm (America/Los_Angeles) · 2h 58m of 5h
          Current week (all models)
          49% used
          Resets Dec 15 at 12pm (America/Los_Angeles) · day 4 of 7
          Current week (Fable)
          34% used
          Resets Dec 16 at 12pm (America/Los_Angeles)
        """
        let reading = try XCTUnwrap(ClaudeCodeUsage.reading(from: response, account: "fixture", at: now))
        let windows = try XCTUnwrap(reading.groups.first?.windows)
        XCTAssertEqual(windows[.fiveHours]?.resetAt, iso.date(from: "2026-12-12T00:40:00Z"))
        XCTAssertEqual(windows[.week]?.resetAt, iso.date(from: "2026-12-15T20:00:00Z"))
    }

    func testClaudeCodeUsageDoesNotTreatModelOnlyQuotaAsSharedQuota() {
        let scoped = "Current week (Sonnet only)\n20% used\nResets Dec 1, 3am (UTC)"
        XCTAssertNil(ClaudeCodeUsage.reading(from: scoped, account: "fixture", at: start))
    }

    func testClaudeCodeUsageRecognizesScreenReaderTrustAndCommandPrompts() {
        let trust = """
            Quick safety check: Is this a project you created or one you trust?
            y. Yes, I trust this folder
            n. No, exit
            Enter y/n:
            Enter to confirm · Esc to cancel
            """
        XCTAssertEqual(ClaudeCodeUsage.probeFolderTrustReply(in: trust), "y\r")
        XCTAssertEqual(ClaudeCodeUsage.probeFolderTrustReply(in: "Workspace trust\nYes, proceed"), "\r")
        XCTAssertNil(ClaudeCodeUsage.probeFolderTrustReply(in: "Enter y/n:\ny. Yes, continue"))
        XCTAssertFalse(ClaudeCodeUsage.commandPromptIsReady(in: trust))
        XCTAssertFalse(ClaudeCodeUsage.commandPromptIsReady(in: "An unrelated shell\n$"))
        XCTAssertTrue(ClaudeCodeUsage.commandPromptIsReady(in: "Claude Code v2.1.314\nClaude Max\n$"))
        XCTAssertTrue(ClaudeCodeUsage.commandPromptIsReady(in: "❯ "))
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

    func testCreditCalendarShowsAllDatedBatchesAndScheduledCards() throws {
        let near = start.addingTimeInterval(600)
        let later = start.addingTimeInterval(1_200)
        let pendingStart = start.addingTimeInterval(90)
        let pendingEnd = start.addingTimeInterval(1_800)
        let fixture = Data("""
          {"seven_day":{"utilization":51},"cedar_ember":{"eligible":true,"grants":[
            {"paused":false,"resets_left":2,"ends_at":"\(near.formatted(.iso8601))"},
            {"paused":false,"resets_left":1,"ends_at":"\(later.formatted(.iso8601))"},
            {"paused":false,"resets_left":1},
            {"paused":false,"resets_left":3,"starts_at":"\(pendingStart.formatted(.iso8601))","ends_at":"\(pendingEnd.formatted(.iso8601))"}
          ]}}
          """.utf8)
        var ledger = CreditLedger()
        let reading = try XCTUnwrap(ProviderDecoders.claudeOAuth(fixture, account: "fixture", at: start).credits)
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
            ("com.todesktop.230313mzl4w4u92", .cursor),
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
        let eligible: [Agent] = [.codex, .claude, .antigravity, .grok]
        func visible(_ running: Set<String>) -> [Agent] {
            selection.agents(mode: .followApps, pinned: [.antigravity], pendingEvent: .grok,
                             eligible: eligible, runningBundleIdentifiers: running)
        }
        XCTAssertEqual(visible([codex, claude, cursor]), [.codex, .claude])
        XCTAssertEqual(visible([claude, cursor]), [.claude])
        XCTAssertEqual(visible([cursor]), [])
    }

    func testGrokBotAndLinkedCursorShareOneQuotaInAllMenuModes() throws {
        let cursor = try XCTUnwrap(Agent.cursor.desktopBundleIdentifier)
        let bot = try XCTUnwrap(Agent.grok.desktopBundleIdentifier)
        let eligible: [Agent] = [.codex, .cursor, .grok]
        var selection = MenuSelection()
        for bundle in [cursor, bot] {
            selection.setFrontmost(bundleIdentifier: bundle, now: start)
            for mode in [MenuMode.pinned, .rotate, .events] {
                XCTAssertEqual(selection.agents(mode: mode, pinned: [.codex], pendingEvent: nil, eligible: eligible,
                                                cursorUsesGrokQuota: true), [.grok])
            }
            XCTAssertFalse(selection.advance(mode: .rotate, panelOpen: false, now: start.addingTimeInterval(20),
                                             eligible: eligible, cursorUsesGrokQuota: true))
        }
        for running: Set<String> in [[bot], [cursor], [bot, cursor]] {
            XCTAssertEqual(selection.agents(mode: .followApps, pinned: [], pendingEvent: nil, eligible: eligible,
                                            runningBundleIdentifiers: running, cursorUsesGrokQuota: true), [.grok])
        }
        XCTAssertEqual(selection.agents(mode: .followApps, pinned: [], pendingEvent: nil, eligible: eligible,
                                        runningBundleIdentifiers: [bot, cursor]), [.cursor, .grok])
        selection.setFrontmost(bundleIdentifier: "com.apple.finder", now: start)
        XCTAssertEqual(selection.agents(mode: .pinned, pinned: [.cursor, .grok, .codex], pendingEvent: nil,
                                        eligible: eligible, cursorUsesGrokQuota: true), [.grok, .codex])
    }

    func testDisabledAgentIsExcludedFromForegroundAndFallbacks() {
        var selection = MenuSelection()
        selection.setFrontmost(bundleIdentifier: "com.todesktop.230313mzl4w4u92", now: start)
        for mode in [MenuMode.pinned, .rotate, .events] {
            XCTAssertEqual(selection.agents(mode: mode, pinned: [.cursor], pendingEvent: .cursor, eligible: [.grok]), [.grok])
            XCTAssertTrue(selection.agents(mode: mode, pinned: [.cursor], pendingEvent: .cursor, eligible: []).isEmpty)
        }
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
    func testSubscriptionCadenceSurvivesFourMissedWeeksUntilExplicitChange() throws {
        let day: TimeInterval = 86400
        for agent in [Agent.cursor, .grok] {
            func read(account: String, from: Date?, to: Date, at date: Date, prior: QuotaReading? = nil) throws -> QuotaReading? {
                var fields: [String: Any] = ["billingCycleEnd": to.timeIntervalSince1970, "planUsage": ["percentUsed": 2]]
                if let from { fields["billingCycleStart"] = from.timeIntervalSince1970 }
                if agent == .cursor {
                    return try SubscriptionProvider.cursor(JSONSerialization.data(withJSONObject: fields), account: account,
                                                           at: date, previous: prior).reading
                }
                var config: [String: Any] = ["accountId": account, "creditUsagePercent": 2, "billingPeriodEnd": to.timeIntervalSince1970]
                if let from { config["billingPeriodStart"] = from.timeIntervalSince1970 }
                return try SubscriptionProvider.grok(JSONSerialization.data(withJSONObject: ["result": ["config": config]]),
                                                     at: date, previous: prior).reading
            }
            let oldEnd = start.addingTimeInterval(7 * day), newEnd = oldEnd.addingTimeInterval(28 * day)
            let at = newEnd.addingTimeInterval(-day)
            let weekly = try XCTUnwrap(read(account: "a", from: start, to: oldEnd, at: start))
            let resumed = try XCTUnwrap(read(account: "a", from: nil, to: newEnd, at: at, prior: weekly))
            XCTAssertEqual(Set(try XCTUnwrap(resumed.groups.first).windows.keys), [.week])
            XCTAssertNil(resumed.groups.first?.windows[.week]?.startAt)
            let saved = try JSONDecoder().decode(QuotaReading.self, from: JSONEncoder().encode(resumed))
            let repeated = try XCTUnwrap(read(account: "a", from: nil, to: newEnd, at: at, prior: saved))
            XCTAssertNotNil(repeated.groups.first?.windows[.week])
            var legacyGuess = saved
            legacyGuess.confirmedSubscriptionPeriod = nil
            XCTAssertNil(try read(account: "a", from: nil, to: newEnd, at: at, prior: legacyGuess))
            XCTAssertNil(try read(account: "b", from: nil, to: newEnd, at: at, prior: weekly))
            XCTAssertNil(try read(account: "a", from: nil, to: newEnd, at: at))
            let monthly = try XCTUnwrap(read(account: "a", from: oldEnd, to: newEnd, at: at, prior: resumed))
            XCTAssertEqual(Set(try XCTUnwrap(monthly.groups.first).windows.keys), [.month])
        }
    }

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

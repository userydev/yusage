import Foundation
import XCTest
@testable import YUsageCore

final class PublicResetTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    private func time(_ iso: String) throws -> Date { try XCTUnwrap(isoDate(iso)) }

    func testClaudeDevsNovember10ReplaysOnePublicCardAnnouncement() async throws {
        let data = try fixture("claudedevs.json")
        let now = try time("2026-11-10T22:01:00Z")
        let transport = MockPublicFeeds([.claudeDevs: [.http(200, fixture: data)]])
        let polling = PublicResetPolling { request in try await transport.fetch(request) }
        let first = await polling.poll(agents: [.claude], now: now)
        XCTAssertTrue(first.failed.isEmpty)
        let post = try XCTUnwrap(first.latestPost(for: .claude))
        XCTAssertEqual(post.publishedAt, try time("2026-11-10T21:59:58Z"))
        XCTAssertEqual(post.scope, "Pro、Max、Ultra、Team")
        XCTAssertEqual(post.stage, .rollout)
        XCTAssertNil(post.deliveryAt)
        XCTAssertEqual(post.timing, "使用截止 December 10 at 2:00PM PT")
        XCTAssertEqual(post.sourceURL.absoluteString, "https://x.com/ClaudeDevs/status/2120275296637321476")

        var ledger = CreditLedger()
        let notices = ledger.record(first.leads, now: now).added
        XCTAssertEqual(notices.map(\.kind), [.announcement])
        XCTAssertEqual(notices.map(\.title), ["Claude Code 重置卡发放公告"])
        XCTAssertEqual(ledger.alerting(at: now).map(\.id), notices.map(\.id))
        XCTAssertNil(ledger.readings[.claude])
        ledger.markRead(agent: .claude)
        ledger = try JSONDecoder().decode(CreditLedger.self, from: JSONEncoder().encode(ledger))

        let between = now.addingTimeInterval(1_799)
        _ = await polling.poll(agents: [.claude], now: between)
        let requests = await transport.requests
        let request = try XCTUnwrap(requests[.claudeDevs]?.first)
        XCTAssertEqual(Set(requests.keys), [.claudeDevs, .curated])
        XCTAssertEqual(requests[.claudeDevs]?.count, 1)
        XCTAssertEqual(request.url?.path, "/2/profile/ClaudeDevs/statuses")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        let again = now.addingTimeInterval(1_800)
        let second = await polling.poll(agents: [.claude], now: again)
        XCTAssertTrue(ledger.record(second.leads, now: again).added.isEmpty)
        XCTAssertEqual(ledger.activity.map(\.id), notices.map(\.id))
        XCTAssertFalse(ledger.hasUnread(agent: .claude))

        let today = try time("2026-11-28T20:00:00Z")
        let history = await polling.poll(agents: [.claude], now: today)
        XCTAssertTrue(history.leads.isEmpty)
        XCTAssertEqual(history.latestPost(for: .claude)?.sourceURL, post.sourceURL)
    }

    func testClaudeDevsRequiresACardOfferFromThePinnedAuthor() throws {
        let data = try fixture("claudedevs.json")
        let lead = try XCTUnwrap(PublicResetSource.claudeDevs.decode(data).first)
        let text = String(decoding: data, as: UTF8.self)
        for (from, to) in [
            ("2024518793679294464", "1"),
            ("x.com/ClaudeDevs", "x.com/other"),
            ("1794347998", "1794348998")
        ] {
            XCTAssertTrue(try PublicResetSource.claudeDevs.decode(Data(text.replacingOccurrences(of: from, with: to).utf8)).isEmpty)
        }
        for unrelated in [
            "We've just reset everyone's Claude Code weekly limits.",
            "Your usage limit will reset every five hours.",
            "Can we give Pro users a free reset?",
            "We won't give users a free full reset."
        ] {
            XCTAssertNil(ResetPostParser.parse(source: .claudeDevs, url: lead.sourceURL, text: unrelated, published: lead.publishedAt))
        }
        let promise = try XCTUnwrap(ResetPostParser.parse(source: .claudeDevs, url: lead.sourceURL,
            text: "We'll give all Pro users one free reset in 2 hours.", published: lead.publishedAt))
        XCTAssertEqual(promise.stage, .announced)
        XCTAssertEqual(promise.scope, "Pro")
        XCTAssertEqual(promise.deliveryAt, lead.publishedAt.addingTimeInterval(7_200))
    }

    func testTiboAnnouncesBeforeRolloutAndNarrowsTheBusinessOffer() throws {
        let posts = try PublicResetSource.tibo.decode(fixture("tibo.json"))
        XCTAssertEqual(posts.count, 3) // The tentative November 11 reply is also in the fixture.
        let now = try time("2026-11-26T03:00:00Z")
        let early = try XCTUnwrap(posts.first { $0.isTimely(at: now) })
        XCTAssertEqual(early.publishedAt, try time("2026-11-26T02:50:10Z"))
        XCTAssertEqual(early.scope, "Go、Plus、Pro、Business")
        XCTAssertEqual(early.stage, .announced)
        XCTAssertNil(early.deliveryAt)

        let online = try XCTUnwrap(posts.first { $0.sourceURL.lastPathComponent == "2125853628250599730" })
        XCTAssertEqual(online.publishedAt.timeIntervalSince(early.publishedAt), 4 * 3_600 + 36 * 60 + 6)
        XCTAssertEqual(online.stage, .rollout)
        XCTAssertNil(online.scope)
        let business = try XCTUnwrap(posts.first { $0.sourceURL.lastPathComponent == "2125299248782778588" })
        XCTAssertEqual(business.scope, "Business 团队")
        XCTAssertNil(business.deliveryAt)
        XCTAssertNil(business.timing) // December 31 belongs to Fast Mode.
    }

    func testOriginalReplacesMirrorsWithoutRepeatingOrMarkingReadAgain() throws {
        let original = try PublicResetSource.tibo.decode(fixture("tibo.json"))
        let mirror = try PublicResetSource.tiboMirror.decode(fixture("tibo-mirror.json"))
        let tracker = try PublicResetSource.usageBar.decode(fixture("usagebar.json"))
        XCTAssertTrue(tracker.contains { $0.sourceURL.lastPathComponent == "3mwucixfmoo2h" }) // October's scheduled global quota reset.
        let now = try time("2026-11-26T07:30:00Z")
        for (first, next) in [(mirror, original), (original, mirror)] {
            var ledger = CreditLedger()
            XCTAssertEqual(ledger.record(first, now: now).added.count, 3)
            let firstIDs = ledger.activity.map(\.id)
            ledger.markRead(agent: .codex)
            ledger = try JSONDecoder().decode(CreditLedger.self, from: JSONEncoder().encode(ledger))
            XCTAssertTrue(ledger.record(tracker + next, now: now).added.isEmpty)
            XCTAssertEqual(ledger.activity.map(\.id), firstIDs)
            XCTAssertEqual(ledger.activity.map(\.sourceURL?.host), ["x.com", "x.com", "x.com"])
            XCTAssertEqual(ledger.activity.map(\.publication?.stage), [.rollout, .announced, .rollout])
            XCTAssertEqual(ledger.activity.first(where: { $0.isPreview })?.publishedAt, try time("2026-11-26T02:50:10Z"))
            XCTAssertTrue(ledger.unread.isEmpty)
            XCTAssertNil(ledger.readings[.codex])
        }
    }

    func testExistingUsageBarHistoryGainsOriginalLinkOnUpgrade() throws {
        let lead = try XCTUnwrap(PublicResetSource.usageBar.decode(fixture("usagebar.json")).first)
        let now = lead.publishedAt.addingTimeInterval(60)
        let id = try XCTUnwrap(lead.oldNoticeID)
        let previous = UsageNotice(id: id, agent: .codex, kind: .announcement, title: "Codex 重置卡发放线索",
                                   body: "UsageBar", observedAt: now, sourceURL: lead.sourceURL)
        let encoder = JSONEncoder()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(CreditLedger())) as? [String: Any])
        json["activity"] = try JSONSerialization.jsonObject(with: encoder.encode([previous]))
        json["seenAnnouncements"] = [id: lead.publishedAt.timeIntervalSinceReferenceDate]
        var ledger = try JSONDecoder().decode(CreditLedger.self, from: JSONSerialization.data(withJSONObject: json))

        let original = try XCTUnwrap(PublicResetSource.tibo.decode(fixture("tibo.json")).first { $0.stage == .rollout && $0.scope == nil })
        XCTAssertTrue(ledger.record([original, lead], now: now).added.isEmpty)
        XCTAssertEqual(ledger.activity.map(\.id), [id])
        XCTAssertEqual(ledger.activity.first?.sourceURL, original.sourceURL)
        XCTAssertTrue(ledger.unread.isEmpty)
    }

    func testDistinctOriginalIDsSurviveAMatchingMirrorAtTheSameTime() throws {
        let post = try XCTUnwrap(PublicResetSource.tibo.decode(fixture("tibo.json")).first)
        let copy = try XCTUnwrap(PublicResetSource.tiboMirror.decode(fixture("tibo-mirror.json")).first)
        let otherURL = URL(string: "https://x.com/thsottiaux/status/2125853628250599731")!
        let other = try XCTUnwrap(ResetPostParser.parse(source: .tibo, url: otherURL, text: "Banked reset is online", published: post.publishedAt))
        var ledger = CreditLedger()
        _ = ledger.record([post, other], now: post.publishedAt)
        ledger.markRead(id: post.noticeID)
        XCTAssertTrue(ledger.record([copy], now: post.publishedAt).withdrawn.isEmpty)
        XCTAssertEqual(Set(ledger.activity.compactMap(\.sourceURL)), [post.sourceURL, otherURL, copy.sourceURL])
        XCTAssertFalse(ledger.isUnread(post.noticeID))
        XCTAssertTrue(ledger.isUnread(other.noticeID))
        var batch = CreditLedger()
        XCTAssertEqual(batch.record([copy, post, other], now: post.publishedAt).added.count, 3)
    }

    func testAntigravityPromiseAndRolloutDeferToSeparateAccountReadings() throws {
        let rss = try PublicResetSource.geminiReset.decode(fixture("geminireset.xml"))
        let posts = try PublicResetSource.varun.decode(fixture("varun.json"))
        XCTAssertEqual(posts.count, 4)
        XCTAssertEqual(rss.count, 4)
        XCTAssertTrue(rss.contains { $0.author == "_anshulr" && $0.stage == .rollout })
        let upgrade = try XCTUnwrap(posts.first { $0.sourceURL.lastPathComponent == "2124960419429458207" })
        XCTAssertEqual(upgrade.scope, "全部用户 · Gemini") // Pro only qualifies Carbon access.
        let promise = try XCTUnwrap(posts.first { $0.stage == .announced })
        let rssPromise = try XCTUnwrap(rss.first { $0.sourceURL == promise.sourceURL })
        XCTAssertEqual(rssPromise.stage, .announced)
        XCTAssertEqual(promise.quote, "Will issue a reset after it’s done since it burned quota faster!")
        XCTAssertEqual(rssPromise.quote, promise.quote)
        XCTAssertEqual(promise.timing, "更新完成后，时刻未公布")
        XCTAssertNil(promise.scope)
        XCTAssertNil(promise.deliveryAt)
        var ledger = CreditLedger()
        XCTAssertEqual(ledger.record(rss + posts, now: promise.publishedAt).added.map(\.kind), [.announcement])
        let rollout = try XCTUnwrap(posts.first { $0.sourceURL.lastPathComponent == "2124070033534161407" })
        XCTAssertEqual(rollout.publishedAt.timeIntervalSince(promise.publishedAt), 14 * 3_600 + 40 * 60 + 13)
        let next = ledger.record(posts + rss, now: rollout.publishedAt).added
        XCTAssertEqual(next.map(\.agent), [.antigravity])
        XCTAssertEqual(next.first?.publication?.scope, "全部用户 · Gemini")
        XCTAssertEqual(next.first?.kind, .announcement)
        XCTAssertNil(ledger.readings[.antigravity])

        for (index, amount) in [0, 150].enumerated() {
            let data = Data(#"{"status":"SUCCESS","num_turns":0,"command":{"name":"credits","data":{"remaining_credits":\#(amount)}}}"#.utf8)
            let reading = try ProviderDecoders.antigravityCredits(data, at: rollout.publishedAt.addingTimeInterval(Double(index)))
            XCTAssertNil(reading.availableCount)
            XCTAssertTrue(ledger.record(reading).isEmpty)
            guard case .balance(Double(amount), _) = ledger.readings[.antigravity]?.value else { return XCTFail("missing balance") }
        }
        XCTAssertEqual(ledger.activity.count, 2)
        let thanksgiving = try XCTUnwrap(posts.first { $0.sourceURL.lastPathComponent == "2125851902009311306" })
        XCTAssertEqual(thanksgiving.scope, "全部用户 · Gemini")
        XCTAssertEqual(ledger.record(posts + rss, now: thanksgiving.publishedAt).added.map(\.kind), [.announcement, .announcement])
    }

    func testPublicCardNewsAndAnAccountGrantProduceSeparateRecords() throws {
        let post = try XCTUnwrap(PublicResetSource.tibo.decode(fixture("tibo.json")).first { $0.stage == .announced })
        let start = post.publishedAt.addingTimeInterval(-60)
        func inventory(_ grants: [CreditGrant], _ date: Date) -> CreditReading {
            CreditReading(agent: .codex, source: "Codex App Server", account: "sample", capturedAt: date,
                          value: .inventory(count: grants.count, grants: grants))
        }
        var ledger = CreditLedger()
        XCTAssertTrue(ledger.record(inventory([], start)).isEmpty)
        XCTAssertEqual(ledger.record([post], now: post.publishedAt).added.map(\.kind), [.announcement])
        XCTAssertEqual(ledger.readings[.codex]?.availableCount, 0)
        let grant = CreditGrant(id: "sample-new-grant", title: "可用重置卡", grantedAt: post.publishedAt.addingTimeInterval(60), expiresAt: nil)
        let reading = inventory([grant], grant.grantedAt)
        XCTAssertEqual(ledger.record(reading).map(\.kind), [.arrival])
        XCTAssertEqual(ledger.activity.map(\.kind), [.arrival, .announcement])
        XCTAssertTrue(ledger.record(reading).isEmpty)
    }

    func testFilteringRequiresTheRightOriginActionAndTime() throws {
        let raw = try fixture("tibo.json")
        let text = String(decoding: raw, as: UTF8.self)
        let mixed = text.replacingOccurrences(of: #""results": ["#, with: #""results": [null, "#)
        XCTAssertEqual(try PublicResetSource.tibo.decode(Data(mixed.utf8)).count, 3)
        XCTAssertThrowsError(try PublicResetSource.tibo.decode(Data(#"{"code":200,"results":[null,5]}"#.utf8)))
        for (from, to) in [
            ("1953337039510003712", "123"), ("x.com/thsottiaux", "x.com/_mohansolo"),
            ("https://x.com/", "https://user@x.com/"), ("1795677976", "1895677976")
        ] {
            let changed = Data(text.replacingOccurrences(of: from, with: to).utf8)
            XCTAssertFalse(try PublicResetSource.tibo.decode(changed).contains { $0.sourceURL.lastPathComponent == "2125853628250599730" })
        }
        let url = URL(string: "https://bsky.app/profile/thsottiaux-bot.eurosky.social/post/sample")!
        let published = try time("2026-11-26T02:50:10Z")
        let delivery = published.addingTimeInterval(2 * 86_400)
        for text in ["Will a banked reset be coming?", "No banked reset is coming.", "Usage resets every five hours.",
                     "Perhaps a good time for a banked reset.", "How do I use a banked reset?"] {
            XCTAssertNil(ResetPostParser.parse(source: .usageBar, url: url, text: text, published: published))
        }
        let event = try XCTUnwrap(ResetPostParser.parse(source: .usageBar, url: url,
            text: "A banked reset is coming for Pro tomorrow.", published: published, delivery: delivery))
        XCTAssertEqual(event.scope, "Pro")
        XCTAssertEqual(event.deliveryAt, delivery)
        XCTAssertFalse(event.isTimely(at: published.addingTimeInterval(-1)))
        XCTAssertTrue(event.isTimely(at: published.addingTimeInterval(86_400)))
        XCTAssertTrue(event.isTimely(at: delivery))
        XCTAssertFalse(event.isTimely(at: delivery.addingTimeInterval(86_401)))
        let elapsed = try XCTUnwrap(ResetPostParser.parse(source: .usageBar, url: url,
            text: "A banked reset will land in 2 hours.", published: published))
        XCTAssertTrue(elapsed.isTimely(at: published.addingTimeInterval(7_201)))
        let older = try XCTUnwrap(ResetPostParser.parse(source: .usageBar, url: url,
            text: "A banked reset is coming.", published: published))
        XCTAssertFalse(older.isTimely(at: published.addingTimeInterval(72 * 3_600 + 1)))
        let relative = try XCTUnwrap(ResetPostParser.parse(source: .usageBar, url: url,
            text: "A banked reset will go live in 24 hours for Plus.", published: published))
        XCTAssertEqual(relative.stage, .announced)
        XCTAssertEqual(relative.deliveryAt, published.addingTimeInterval(86_400))
        let google = URL(string: "https://x.com/_mohansolo/status/2125851902009311306")!
        let thanksgiving = try time("2026-11-26T07:19:24Z")
        XCTAssertNil(ResetPostParser.parse(source: .varun, url: google, text: "Antigravity quota will reset every five hours.", published: thanksgiving))
        XCTAssertNil(ResetPostParser.parse(source: .varun, url: google, text: "Resetting Gemini API quota for everyone.", published: thanksgiving))
        let limited = ResetPostParser.parse(source: .varun, url: google, text: "Resetting Gemini quota for everyone on Ultra.", published: thanksgiving)
        XCTAssertEqual(limited?.scope, "Ultra · Gemini")
        XCTAssertThrowsError(try PublicResetSource.geminiReset.decode(Data("<html>OK</html>".utf8)))
        let mismatched = String(decoding: try fixture("geminireset.xml"), as: UTF8.self)
            .replacingOccurrences(of: "— @_mohansolo ", with: "— @antigravity ")
        XCTAssertFalse(try PublicResetSource.geminiReset.decode(Data(mismatched.utf8)).contains { $0.author == "_mohansolo" })
    }

    func testPollingHonorsSubscriptionsValidatorsAndIndependentRetryAfter() async throws {
        let now = try time("2026-11-26T08:00:00Z")
        let transport = MockPublicFeeds([
            .tibo: [.http(429, headers: ["Retry-After": "1200"]), .http(200, fixture: try fixture("tibo.json"))],
            .tiboMirror: [.http(200, fixture: try fixture("tibo-mirror.json"), headers: ["ETag": "mirror-1"]), .http(304)],
            .curated: [.http(200, fixture: MockPublicFeeds.emptyFeed)]
        ])
        let polling = PublicResetPolling { request in try await transport.fetch(request) }
        let empty = await polling.poll(agents: [], now: now)
        XCTAssertTrue(empty.leads.isEmpty)
        let first = await polling.poll(agents: [.codex], now: now)
        XCTAssertEqual(first.failed, [.tibo])
        XCTAssertEqual(first.issues[.tibo], "HTTP 429")
        XCTAssertFalse(first.leads.isEmpty) // The healthy mirror still picks up the early promise.
        _ = await polling.poll(agents: [.codex], now: now.addingTimeInterval(299))
        _ = await polling.poll(agents: [.codex], now: now.addingTimeInterval(900))
        let requests = await transport.requests
        XCTAssertEqual(requests[.tibo]?.count, 1)
        XCTAssertNil(requests[.usageBar])
        XCTAssertEqual(requests[.tiboMirror]?.count, 1)
        XCTAssertNil(requests[.varun])
        let after = await polling.poll(agents: [.codex], now: now.addingTimeInterval(1_200))
        XCTAssertTrue(after.failed.isEmpty)
        XCTAssertNotNil(after.latest[.tibo])
        XCTAssertEqual(after.latestPost(for: .codex)?.sourceURL.host, "x.com")
        var ledger = CreditLedger()
        XCTAssertEqual(ledger.record(first.leads, now: now).added.count, 3)
        XCTAssertTrue(ledger.record(after.leads, now: now.addingTimeInterval(1_200)).added.isEmpty)
        XCTAssertTrue(ledger.activity.allSatisfy { $0.sourceURL?.host == "x.com" })
        _ = await polling.poll(agents: [.codex], now: now.addingTimeInterval(3_600))
        let scheduled = await transport.requests
        XCTAssertEqual(scheduled[.tiboMirror]?.last?.value(forHTTPHeaderField: "If-None-Match"), "mirror-1")
    }

    func testFxTwitterRecoversFromNotFoundWithOneRetry() async throws {
        let now = try time("2026-12-03T08:00:00Z")
        let transport = MockPublicFeeds([
            .tibo: [.http(404), .http(200, fixture: try fixture("tibo-2026-12-03.json"), headers: ["ETag": "fresh"]), .http(304)],
            .tiboMirror: [.http(200, fixture: try fixture("tibo-mirror-2026-12-03.json"))]
        ])
        let polling = PublicResetPolling { request in try await transport.fetch(request) }
        let first = await polling.poll(agents: [.codex], now: now)
        XCTAssertTrue(first.failed.isEmpty)
        XCTAssertEqual(first.latestPost(for: .codex)?.sourceURL.host, "x.com")
        let next = await polling.poll(agents: [.codex], now: now.addingTimeInterval(1_800))
        XCTAssertTrue(next.failed.isEmpty)
        let requests = await transport.requests
        XCTAssertEqual(requests[.tibo]?.map(\.cachePolicy), [.reloadIgnoringLocalCacheData, .useProtocolCachePolicy, .reloadIgnoringLocalCacheData])
        XCTAssertEqual(requests[.tibo]?.last?.value(forHTTPHeaderField: "If-None-Match"), "fresh")
        XCTAssertEqual(requests[.tiboMirror]?.count, 1)
    }

    func testTiboLandingDeadlineIsRecordedWhenOnlyTheMirrorReadsTheAnnouncement() async throws {
        let now = try time("2026-12-12T01:00:00Z")
        let deadline = try time("2026-12-12T04:00:00Z")
        let transport = MockPublicFeeds([
            .tibo: [.http(404)],
            .tiboMirror: [.http(200, fixture: try fixture("tibo-mirror-2026-12-11.json"))]
        ])
        let polling = PublicResetPolling { request in try await transport.fetch(request) }
        let report = await polling.poll(agents: [.codex], now: now)
        XCTAssertEqual(report.failed, [.tibo])
        let latest = try XCTUnwrap(report.latestPost(for: .codex))
        XCTAssertEqual(latest.quote, "Reset lands by 8pm PST.")
        XCTAssertEqual(latest.stage, .announced)
        XCTAssertEqual(latest.deliveryAt, deadline)
        XCTAssertEqual(latest.scope, "适用范围未公布")

        var ledger = CreditLedger()
        let notice = try XCTUnwrap(ledger.record(report.leads, now: now).toNotify.first)
        XCTAssertEqual(notice.title, "Codex 计划重置额度")
        XCTAssertEqual(notice.schedule(at: now), .upcoming)
        XCTAssertTrue(notice.hasDeliveryDeadline)
        ledger = try JSONDecoder().decode(CreditLedger.self, from: JSONEncoder().encode(ledger))
        let original = try PublicResetSource.tibo.decode(fixture("tibo-2026-12-11.json"))
        XCTAssertTrue(ledger.record(original + report.leads, now: now).added.isEmpty)
        XCTAssertEqual(ledger.activity.count, 1)
        XCTAssertEqual(ledger.activity.first?.sourceURL, original.first?.sourceURL)
        XCTAssertEqual(ledger.activity.first?.hasDeliveryDeadline, true)
        XCTAssertEqual(ledger.activity.first?.schedule(at: deadline), .elapsed)
    }

    func testManualRetrySkipsHealthySourcesAndHonorsServerDelay() async throws {
        let now = try time("2026-12-03T08:00:00Z")
        let transport = MockPublicFeeds([
            .tibo: [.http(404), .http(404), .http(200, fixture: try fixture("tibo-2026-12-03.json"))],
            .claudeDevs: [.http(429, headers: ["Retry-After": "1200"]), .http(200, fixture: try fixture("claudedevs.json"))],
            .tiboMirror: [.http(200, fixture: try fixture("tibo-mirror-2026-12-03.json"))]
        ])
        let polling = PublicResetPolling { request in try await transport.fetch(request) }
        let first = await polling.poll(agents: [.codex, .claude], now: now)
        XCTAssertEqual(first.failed, [.tibo, .claudeDevs])
        let early = now.addingTimeInterval(10)
        XCTAssertEqual(first.statuses.filter { $0.canRetry(at: early) }.map(\.source), [.tibo])
        let retry = await polling.poll(agents: [.codex, .claude], now: early, retryFailures: true)
        XCTAssertEqual(retry.successfulSources, [.tibo])
        XCTAssertEqual(retry.failed, [.claudeDevs])
        let late = await polling.poll(agents: [.codex, .claude], now: now.addingTimeInterval(1200), retryFailures: true)
        XCTAssertEqual(late.successfulSources, [.claudeDevs])
        let requests = await transport.requests
        XCTAssertEqual(requests[.tibo]?.count, 3)
        XCTAssertEqual(requests[.tiboMirror]?.count, 1)
        XCTAssertEqual(requests[.curated]?.count, 1)
    }

    func testPollingEnforcesInclusiveBodyLimitAcrossChunksWithoutContentLength() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ChunkedPublicFeed.self]
        let polling = PublicResetPolling(configuration: configuration)
        XCTAssertEqual(configuration.timeoutIntervalForResource, 12)

        let completed = expectation(description: "Oversized feed is rejected before EOF")
        let task = Task {
            let report = await polling.poll(agents: [.antigravity], now: Date())
            XCTAssertEqual(report.issues, [.geminiReset: "响应超过 1 MB"])
            completed.fulfill()
        }
        defer { task.cancel() }
        await fulfillment(of: [completed], timeout: 15)
    }

    func testRetryAfterSecondsAndHTTPDatesAreCappedAtOneHour() async throws {
        let now = try time("2026-11-26T08:00:00Z")
        for (status, header) in [(429, "31536000"), (429, String(repeating: "9", count: 32)),
                                 (503, "Fri, 26 Nov 2027 08:00:00 GMT")] {
            let transport = MockPublicFeeds([.claudeDevs: [
                .http(status, headers: ["Retry-After": header]), .http(200, fixture: try fixture("claudedevs.json"))
            ]])
            let polling = PublicResetPolling { request in try await transport.fetch(request) }
            _ = await polling.poll(agents: [.claude], now: now)
            let early = await polling.poll(agents: [.claude], now: now.addingTimeInterval(3_599))
            XCTAssertEqual(early.issues[.claudeDevs], "HTTP \(status)", header)
            let due = await polling.poll(agents: [.claude], now: now.addingTimeInterval(3_600))
            XCTAssertTrue(due.failed.isEmpty, header)
        }
    }

    func testMalformedAndUnavailableSourcesBackOffWithoutReplayingOldCache() async throws {
        let now = try time("2026-11-26T08:00:00Z")
        let transport = MockPublicFeeds([
            .curated: [.http(200, fixture: Data("{}".utf8)), .http(503), .http(200, fixture: MockPublicFeeds.emptyFeed)],
            .geminiReset: [.http(200, fixture: try fixture("geminireset.xml"), headers: ["Last-Modified": "Thu, 26 Nov 2026 07:19:24 GMT"]), .http(304)]
        ])
        let polling = PublicResetPolling { request in try await transport.fetch(request) }
        for seconds in [0, 299, 300, 899] {
            let partial = await polling.poll(agents: [.antigravity], now: now.addingTimeInterval(Double(seconds)))
            XCTAssertEqual(partial.failed, [.curated])
            XCTAssertEqual(partial.leads.map(\.agent), [.antigravity])
        }
        let recovered = await polling.poll(agents: [.antigravity], now: now.addingTimeInterval(900))
        XCTAssertTrue(recovered.failed.isEmpty)
        let requests = await transport.requests
        XCTAssertEqual(requests[.curated]?.count, 3)
        XCTAssertEqual(requests[.geminiReset]?.count, 1)
        _ = await polling.poll(agents: [.antigravity], now: now.addingTimeInterval(1_800))
        let scheduled = await transport.requests
        XCTAssertEqual(scheduled[.geminiReset]?.last?.value(forHTTPHeaderField: "If-Modified-Since"), "Thu, 26 Nov 2026 07:19:24 GMT")
        let later = await polling.poll(agents: [.antigravity], now: now.addingTimeInterval(72 * 3600 + 1))
        XCTAssertTrue(later.leads.isEmpty)
    }
}

private final class ChunkedPublicFeed: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if url == PublicResetSource.curated.feedURL {
            client?.urlProtocol(self, didLoad: MockPublicFeeds.emptyFeed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        let prefix = Data(#"{"code":200,"results":[]}"#.utf8)
        client?.urlProtocol(self, didLoad: prefix)
        client?.urlProtocol(self, didLoad: Data(repeating: 32, count: 1_000_000 - prefix.count))
        if url == PublicResetSource.geminiReset.feedURL {
            client?.urlProtocol(self, didLoad: Data([32]))
            return // Leave the response open until the consumer cancels.
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

actor MockPublicFeeds {
    static let emptyFeed = Data(#"{"schemaVersion":1,"updatedAt":"2026-12-01T00:00:00Z","items":[]}"#.utf8)
    enum Reply {
        case http(Int, fixture: Data = Data(), headers: [String: String] = [:])
    }
    private let replies: [PublicResetSource: [Reply]]
    private(set) var requests: [PublicResetSource: [URLRequest]] = [:]

    init(_ replies: [PublicResetSource: [Reply]]) { self.replies = replies }

    func fetch(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        let source = try XCTUnwrap(PublicResetSource.allCases.first { $0.feedURL == request.url })
        let sequence = try XCTUnwrap(replies[source] ?? (source == .curated ? [.http(200, fixture: Self.emptyFeed)] : nil))
        let index = min(requests[source]?.count ?? 0, sequence.count - 1)
        requests[source, default: []].append(request)
        switch sequence[index] {
        case let .http(status, fixture, headers):
            return (fixture, try XCTUnwrap(HTTPURLResponse(url: source.feedURL, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)))
        }
    }
}

import Foundation
import XCTest
@testable import YUsageCore

final class ResetNewsTests: XCTestCase {
    private let publication = isoDate("2026-12-01T06:13:50Z")!
    private let effective = isoDate("2026-12-02T00:00:00Z")!
    private let original = "https://x.com/thsottiaux/status/2127647342405054646"

    private func fixture(_ filename: String) throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle.module.url(forResource: filename, withExtension: nil, subdirectory: "Fixtures")))
    }

    private func feed(_ items: [Any], version: Int = 1) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["schemaVersion": version, "updatedAt": "2026-12-01T15:00:00Z", "items": items])
    }

    private func item(_ fields: [String: Any] = [:]) -> [String: Any] {
        let required = ["id": "codex-reset", "agent": "codex", "category": "quotaReset", "stage": "announced",
                        "publishedAt": "2026-12-01T06:13:50Z", "sourceURL": original]
        return (required as [String: Any]).merging(fields) { _, new in new }
    }

    private func curated(_ fields: [String: Any] = [:]) throws -> PublicCreditLead {
        try XCTUnwrap(CuratedResetFeed.validate(feed([item(fields)])).leads.first)
    }

    func testDecemberFixturesIdentifyOriginalSentenceAndPreferX() throws {
        let x = try PublicResetSource.tibo.decode(fixture("tibo-2026-12-01.json"))
        let bsky = try PublicResetSource.tiboMirror.decode(fixture("tibo-mirror-2026-12-01.json"))
        let post = try XCTUnwrap(x.first { $0.sourceURL.absoluteString == original })
        let mirror = try XCTUnwrap(bsky.first { $0.quote == post.quote })
        XCTAssertEqual(x.filter { $0.quote?.contains("40% faster") == true || $0.quote?.contains("rebrand") == true }.count, 0)
        XCTAssertFalse(x.contains { $0.sourceURL.lastPathComponent == "2125784147889393806" })
        XCTAssertFalse(x.contains { $0.sourceURL.lastPathComponent == "2127632122823549130" })
        XCTAssertFalse(bsky.contains { $0.quote?.contains("apologize for the mistake") == true })
        XCTAssertEqual(post.category, .quotaReset)
        XCTAssertEqual(post.quote, "Global reset tomorrow around 4pm PST.")
        XCTAssertEqual(post.stage, .announced)
        XCTAssertNil(post.scope)
        for batch in [[post, mirror], [mirror, post]] {
            var ledger = CreditLedger()
            let result = ledger.record(batch, now: publication.addingTimeInterval(300))
            let n = try XCTUnwrap(result.added.first)
            XCTAssertEqual(result.toNotify.map(\.id), [n.id])
            XCTAssertEqual(ledger.activity.count, 1)
            XCTAssertEqual(n.sourceURL?.absoluteString, original)
            XCTAssertEqual(n.sourceTimeZone?.identifier, "America/Los_Angeles")
            XCTAssertEqual(n.effectiveAt, effective)
            XCTAssertTrue(n.isPreview && n.isApproximate)
            XCTAssertEqual(n.channel, .x)
            XCTAssertEqual(n.author, "thsottiaux")
            XCTAssertEqual(n.publishedAt, publication)
            XCTAssertEqual(n.schedule(at: effective), .elapsed)
        }
        let rss = try PublicResetSource.geminiReset.decode(fixture("geminireset-2026-12-01.xml"))
        let varun = try XCTUnwrap(rss.first)
        XCTAssertEqual(varun.sourceURL.absoluteString, "https://x.com/_mohansolo/status/2127648858826223888")
        let timeline = try PublicResetSource.varun.decode(fixture("varun-2026-12-01.json"))
        XCTAssertTrue(timeline.contains { $0.sourceURL == varun.sourceURL && $0.publishedAt == varun.publishedAt })
        XCTAssertEqual(varun.agent, .antigravity)
        XCTAssertEqual(varun.category, .quotaReset)
        XCTAssertEqual(varun.stage, .rollout)
        XCTAssertEqual(varun.quote, "Resetting Gemini quota on AGY for all users 🚀")
        XCTAssertFalse(rss.contains { $0.sourceURL.lastPathComponent == "2125641696377712968" })
    }

    func testKeywordMatchAcrossDifferentSourcesStopsAfterTwoHours() throws {
        let first = try XCTUnwrap(ResetPostParser.parse(source: .tibo, url: URL(string: original)!,
            text: "Global reset tomorrow around 4pm PST.", published: publication))
        let relay = URL(string: "https://bsky.app/profile/\(ResetPostParser.relay)/post/sample")!
        for (delay, expected) in [(7200.0, 1), (7201.0, 2)] {
            let time = publication.addingTimeInterval(delay)
            let copy = try XCTUnwrap(ResetPostParser.parse(source: .tiboMirror, url: relay,
                text: "Global reset around 4pm PST tomorrow.", published: time))
            var ledger = CreditLedger()
            _ = ledger.record([first, copy], now: time)
            XCTAssertEqual(ledger.activity.count, expected)
            if expected == 1 { XCTAssertEqual(ledger.activity.first?.sourceURL, first.sourceURL) }
        }
    }

    func testStrongActionsRequireAStatementAndExcludeRoutineResets() throws {
        let claude = try XCTUnwrap(PublicResetSource.claudeDevs.decode(fixture("claudedevs.json")).first)
        for (source, url, date) in [(.tibo, URL(string: original)!, publication), (claude.source, claude.sourceURL, claude.publishedAt)] {
            for text in ["Full reset for all.", "Resetting everyone's rate limits.", "Limits have been reset for everyone.",
                         "Usage will be reset for all users.", "Global reset now.", "Reset usage.", "Global reset tomorrow."] {
                XCTAssertEqual(ResetPostParser.parse(source: source, url: url, text: text, published: date)?.category, .quotaReset, text)
            }
            for text in ["Global reset tomorrow?", "Perhaps a global reset tomorrow.", "No global reset tomorrow.",
                         "If we did a global reset tomorrow.", "Global reset every five hours.", "You will reach your limits 40% faster.",
                         "Should we rebrand Codex to Cursor?"] {
                XCTAssertNil(ResetPostParser.parse(source: source, url: url, text: text, published: date), text)
            }
        }
    }

    func testZonedClocksUseTheCalendarAtPublication() {
        let summer = "2026-06-01T06:13:50Z", winter = "2026-12-01T06:13:50Z"
        for (stamp, phrase, expected, approximate) in [
            (winter, "tomorrow around 4pm pst", "2026-12-02T00:00:00Z", true),
            (summer, "tomorrow at 4pm pst", "2026-06-02T00:00:00Z", false),
            (winter, "tomorrow at 4pm pdt", "2026-12-01T23:00:00Z", false),
            (winter, "today 4pm pt", "2026-12-01T00:00:00Z", false),
            (summer, "tomorrow at 4pm pt", "2026-06-01T23:00:00Z", false),
            (winter, "tonight ~9:30pm et", "2026-12-02T02:30:00Z", true),
            (summer, "today at 12am et", "2026-06-01T04:00:00Z", false),
            (summer, "today at 12am est", "2026-06-01T05:00:00Z", false),
            (winter, "9pm-ish edt", "2026-12-02T01:00:00Z", true),
            (winter, "on thursday 4pm utc", "2026-12-03T16:00:00Z", false),
            (winter, "dec 3 at 9am pt", "2026-12-03T17:00:00Z", false),
            (winter, "12pm gmt", "2026-12-01T12:00:00Z", false),
        ] {
            let parsed = PublicResetTime.parse(phrase, published: isoDate(stamp)!)
            XCTAssertEqual(parsed?.date, isoDate(expected), phrase)
            XCTAssertEqual(parsed?.approximate, approximate, phrase)
            XCTAssertNotNil(parsed?.zone, phrase)
        }
        for text in ["tomorrow at 5pm cst", "by 5pm pt", "before 5pm pst", "until tomorrow at 5pm pt", "feb 30 at 4pm pt"] {
            XCTAssertNil(PublicResetTime.parse(text, published: publication, reported: effective), text)
        }
        XCTAssertEqual(PublicResetTime.parse("in 15 minutes", published: publication)?.date, publication.addingTimeInterval(900))
    }

    func testCuratedValidationSeparatesDocumentAndItemErrors() throws {
        let valid = item(["sourceURL": original.replacingOccurrences(of: "x.com", with: "twitter.com")])
        let rows: [Any] = [valid, NSNull(),
            item(["sourceURL": original.replacingOccurrences(of: "thsottiaux", with: "unknown")]),
            item(["publishedAt": "2026-12-01T06:13:53Z"]), item(["agent": "cursor"]),
            item(["id": "grok", "agent": "grok", "sourceURL": "https://docs.x.ai/news"]),
            item(["sourceURL": "https://openai.com.fake.invalid/post"]), item(["quote": String(repeating: "文", count: 201)]),
            item(["scope": ["en": String(repeating: "x", count: 81)]]), item(["stage": "later"]),
            item(["effectiveAt": "bad"]), item(["timeZone": "bad/zone"]),
            item(["aliases": ["https://untrusted.example/post"]])]
        let result = try CuratedResetFeed.validate(feed(rows))
        XCTAssertFalse(result.isValid)
        XCTAssertEqual(result.leads.map(\.agent), [.codex, .grok])
        XCTAssertEqual(result.leads.first?.sourceURL.absoluteString, original)
        XCTAssertEqual(result.diagnostics.count, rows.count)
        XCTAssertThrowsError(try CuratedResetFeed.validate(feed([], version: 2)))
        let small = try feed([])
        let exactLimit = small + Data(repeating: 32, count: CuratedResetFeed.maxBytes - small.count)
        XCTAssertTrue(try CuratedResetFeed.validate(exactLimit).isValid)
        XCTAssertThrowsError(try CuratedResetFeed.validate(exactLimit + Data([32])))
    }

    func testCuratedAliasesCalibrateWithoutRepeatingAndRetractionSurvivesReload() throws {
        let bsky = try PublicResetSource.tiboMirror.decode(fixture("tibo-mirror-2026-12-01.json"))
        let mirror = try XCTUnwrap(bsky.first { $0.category == .quotaReset })
        let now = mirror.publishedAt.addingTimeInterval(1)
        let fields: [String: Any] = ["aliases": [mirror.sourceURL.absoluteString],
            "effectiveAt": "2026-12-02T01:00:00Z", "approximate": true, "timeZone": "America/Los_Angeles",
            "scope": ["zh-Hans": "全部用户", "en": "All users"], "note": ["zh-Hans": "时间已更新"]]
        let correction = try curated(fields)
        let retraction = try curated(fields.merging(["retracted": ["zh-Hans": "原帖已撤回"]]) { _, new in new })
        for first in [[mirror], [correction]] {
            var ledger = CreditLedger()
            let id = try XCTUnwrap(ledger.record(first, now: now).toNotify.first?.id)
            let changes = ledger.record([mirror, correction], now: now)
            XCTAssertTrue(changes.added.isEmpty && changes.toNotify.isEmpty)
            let n = try XCTUnwrap(ledger.messages(at: now).first)
            XCTAssertEqual(n.id, id)
            XCTAssertEqual(n.channel, .curated)
            XCTAssertEqual(n.scope, "全部用户")
            XCTAssertEqual(n.note, "时间已更新")
            XCTAssertEqual(n.effectiveAt, effective.addingTimeInterval(3600))
            XCTAssertTrue(n.isCalibrated)
            let result = ledger.record([retraction], now: now.addingTimeInterval(10 * 86_400))
            XCTAssertEqual(result.withdrawn, [id])
            ledger = try JSONDecoder().decode(CreditLedger.self, from: JSONEncoder().encode(ledger))
            XCTAssertTrue(ledger.record([mirror, retraction], now: now).withdrawn.isEmpty)
            XCTAssertEqual(ledger.activity.map(\.retraction), ["原帖已撤回"])
            XCTAssertFalse(ledger.isUnread(id))
            XCTAssertFalse(ledger.activity[0].shouldNotify(at: now))
            XCTAssertTrue(ledger.alerting(at: now).isEmpty)
        }
        var samePoll = CreditLedger()
        XCTAssertTrue(samePoll.record([retraction, mirror], now: now).added.isEmpty)
        XCTAssertTrue(samePoll.activity.isEmpty)
        var empty = CreditLedger()
        XCTAssertTrue(empty.record([retraction], now: now).withdrawn.isEmpty)
        XCTAssertTrue(empty.record([mirror], now: now).added.isEmpty)
    }

    func testDevEncodedLedgerKeepsReadingsHistoryAndUnreadIDs() throws {
        let ledger = try JSONDecoder().decode(CreditLedger.self, from: fixture("credits-dev-1dafa4e.json"))
        XCTAssertNil(ledger.publicBaselineAt)
        XCTAssertEqual(ledger.readings[.codex]?.availableCount, 1)
        XCTAssertEqual(ledger.unread, Set(ledger.activity.map(\.id)))
        XCTAssertEqual(ledger.activity.map(\.category), [.cardArrival, .cardAnnouncement, .quotaReset, .cardAnnouncement])
        XCTAssertEqual(ledger.activity.map(\.channel), [.account, .localFile, .x, .blueskyMirror])
        XCTAssertNil(ledger.activity[0].publishedAt)
        XCTAssertEqual(ledger.activity[1].effectiveAt, isoDate("2026-11-26T09:00:00Z"))
        let restored = try JSONDecoder().decode(CreditLedger.self, from: JSONEncoder().encode(ledger))
        XCTAssertEqual(restored.activity.map(\.id), ledger.activity.map(\.id))
        XCTAssertEqual(restored.unread, ledger.unread)
    }

    func testBaselineReadActionsAndNotificationWindows() throws {
        let now = publication.addingTimeInterval(25 * 3600)
        let past = try curated(["stage": "rollout"])
        let preview = try curated(["id": "other", "agent": "cursor", "sourceURL": "https://cursor.com/news",
                                   "effectiveAt": "2026-12-10T00:00:00Z"])
        var ledger = CreditLedger()
        let baseline = ledger.record([past, preview], now: now)
        XCTAssertEqual(ledger.publicBaselineAt, now)
        XCTAssertEqual(baseline.added.count, 2)
        XCTAssertEqual(baseline.toNotify.map(\.agent), [.cursor])
        XCTAssertFalse(ledger.isUnread(past.noticeID))
        XCTAssertTrue(ledger.isUnread(preview.noticeID))
        let later = try curated(["id": "after", "agent": "grok", "stage": "rollout", "sourceURL": "https://x.ai/news"])
        XCTAssertTrue(ledger.record([later], now: now).toNotify.isEmpty)
        XCTAssertTrue(ledger.isUnread(later.noticeID))
        let at72h = publication.addingTimeInterval(72 * 3600)
        XCTAssertEqual(ledger.alerting(at: at72h).map(\.agent), [.cursor, .grok])
        XCTAssertEqual(ledger.alerting(at: at72h.addingTimeInterval(1)).map(\.agent), [.cursor])
        let n = try XCTUnwrap(baseline.added.first { $0.agent == .codex })
        XCTAssertTrue(n.shouldNotify(at: publication.addingTimeInterval(86_400)))
        XCTAssertFalse(n.shouldNotify(at: now))
        ledger.markRead(id: later.noticeID)
        XCTAssertFalse(ledger.isUnread(later.noticeID))
        ledger.markAllRead(agent: .grok)
        XCTAssertTrue(ledger.isUnread(preview.noticeID))
        ledger.markAllRead(agent: nil)
        XCTAssertTrue(ledger.unread.isEmpty)
    }

    func testMessageOrderingRetentionAndPreviewWindowBoundaries() throws {
        let now = publication
        func lead(_ id: Int, _ offset: Double?, _ stage: String = "announced") throws -> PublicCreditLead {
            var fields: [String: Any] = ["id": "event-\(id)", "sourceURL": "https://openai.com/news/\(id)", "stage": stage]
            if let offset { fields["effectiveAt"] = now.addingTimeInterval(offset).formatted(.iso8601) }
            return try curated(fields)
        }
        let soon = try lead(1, 120), next = try lead(2, 3600), elapsed = try lead(3, -60), done = try lead(4, nil, "rollout")
        var ledger = CreditLedger()
        _ = ledger.record([done, elapsed, next, soon], now: now)
        XCTAssertEqual(ledger.messages(at: now).map(\.id), [soon, next, done, elapsed].map(\.noticeID))
        XCTAssertEqual(ledger.messages(at: now.addingTimeInterval(3600)).map(\.id), [next, soon, done, elapsed].map(\.noticeID))
        XCTAssertTrue(try lead(5, 14 * 86_400).isTimely(at: now))
        XCTAssertFalse(try lead(5, 14 * 86_400 + 1).isTimely(at: now))
        XCTAssertTrue(try lead(5, -86_400).isTimely(at: now))
        XCTAssertFalse(try lead(5, -86_401).isTimely(at: now))
        for i in 5...205 { _ = ledger.record([try lead(i, nil, "rollout")], now: now) }
        XCTAssertEqual(ledger.messages(at: now).count, 200)
        XCTAssertEqual(ledger.unread.count, 200)
        XCTAssertTrue(ledger.messages(at: now.addingTimeInterval(91 * 86_400)).isEmpty)
        _ = ledger.record([PublicCreditLead](), now: now.addingTimeInterval(91 * 86_400))
        XCTAssertTrue(ledger.activity.isEmpty && ledger.unread.isEmpty)
    }

    func testSubsequentUpdatesPreserveReadStateAndCuratedClassification() throws {
        let auto = try XCTUnwrap(PublicResetSource.tibo.decode(fixture("tibo-2026-12-01.json")).first { $0.sourceURL.absoluteString == original })
        let changed = try curated(["category": "cardAnnouncement", "stage": "rollout", "scope": ["en": "Paid users"]])
        var ledger = CreditLedger()
        let id = try XCTUnwrap(ledger.record([auto], now: publication).added.first?.id)
        ledger.markRead(id: id)
        XCTAssertTrue(ledger.record([changed], now: publication).toNotify.isEmpty)
        _ = ledger.record([auto], now: publication)
        let n = try XCTUnwrap(ledger.activity.first)
        XCTAssertEqual(n.id, id)
        XCTAssertEqual(n.category, .cardAnnouncement)
        XCTAssertFalse(n.isPreview)
        XCTAssertNil(n.effectiveAt)
        XCTAssertNil(n.sourceTimeZone)
        XCTAssertFalse(n.isApproximate)
        XCTAssertTrue(n.isCalibrated)
        XCTAssertEqual(n.scope, "Paid users")
        XCTAssertFalse(ledger.isUnread(id))
    }

    func testHasUnreadUsesTheCurrentAlertWindowAndExcludesRoutineResets() throws {
        let now = Date()
        func notice(_ id: String, kind: NoticeKind, age: Double) -> UsageNotice {
            UsageNotice(id: id, agent: .codex, kind: kind, title: id, body: "", observedAt: now.addingTimeInterval(-age))
        }
        let notices = [notice("new", kind: .arrival, age: 60), notice("old", kind: .arrival, age: 73 * 3600),
                       notice("routine", kind: .reset, age: 5)]
        let encoder = JSONEncoder()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(CreditLedger())) as? [String: Any])
        json["activity"] = try JSONSerialization.jsonObject(with: encoder.encode(notices))
        json["unread"] = notices.map(\.id)
        var ledger = try JSONDecoder().decode(CreditLedger.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(ledger.messages(at: now).map(\.id), ["new", "old"])
        XCTAssertTrue(ledger.hasUnread(agent: .codex))
        ledger.markRead(id: "new")
        XCTAssertTrue(ledger.isUnread("old"))
        XCTAssertFalse(ledger.hasUnread(agent: .codex))
    }

    func testPollReportsCuratedConditionalRequestsAndFailures() async throws {
        XCTAssertEqual(PublicResetSource.polled, [.tibo, .tiboMirror, .claudeDevs, .geminiReset, .curated])
        let cursor = item(["id": "cursor", "agent": "cursor", "sourceURL": "https://cursor.com/news"])
        let mock = MockPublicFeeds([.curated: [.http(503), .http(200, fixture: try feed([item(), cursor]), headers: ["ETag": "v1"]),
                                               .http(304), .http(503)]])
        let poller = PublicResetPolling { try await mock.fetch($0) }
        let fail = await poller.poll(agents: [.cursor], now: publication)
        XCTAssertTrue(fail.allFailed)
        XCTAssertEqual(fail.statuses.map(\.source), [.curated])
        XCTAssertEqual(fail.statuses.first?.lastFailure, publication)
        XCTAssertEqual(fail.statuses.first?.isFailing, true)
        let good = await poller.poll(agents: [.cursor], now: publication.addingTimeInterval(300))
        XCTAssertFalse(good.allFailed)
        XCTAssertEqual(good.leads.map(\.agent), [.cursor])
        XCTAssertEqual(good.statuses.first?.lastFailure, publication)
        _ = await poller.poll(agents: [.cursor], now: publication.addingTimeInterval(1199))
        let unchanged = await poller.poll(agents: [.cursor], now: publication.addingTimeInterval(1200))
        XCTAssertEqual(unchanged.leads, good.leads)
        XCTAssertEqual(unchanged.statuses.first?.lastSuccess, publication.addingTimeInterval(1200))
        XCTAssertEqual(unchanged.statuses.first?.isFailing, false)
        let requests = await mock.requests
        XCTAssertEqual(requests[.curated]?.count, 3)
        XCTAssertEqual(requests[.curated]?.last?.value(forHTTPHeaderField: "If-None-Match"), "v1")
        let again = await poller.poll(agents: [.cursor], now: publication.addingTimeInterval(2100))
        XCTAssertTrue(again.allFailed)
        XCTAssertEqual(again.statuses.first?.lastSuccess, unchanged.statuses.first?.lastSuccess)
        let empty = await poller.poll(agents: [], now: publication)
        XCTAssertFalse(empty.allFailed)
        XCTAssertTrue(empty.statuses.isEmpty)
    }
}

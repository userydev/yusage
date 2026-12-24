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

    func testTiboFixturesKeepBaselineIDsAndStages() throws {
        for (file, source, expected) in [
            ("tibo.json", PublicResetSource.tibo,
             ["2125853628250599730:rollout", "2125784147889393806:announced", "2125299248782778588:rollout"]),
            ("tibo-2026-12-01.json", .tibo,
             ["2127647342405054646:announced", "2125853628250599730:rollout", "2125299248782778588:rollout"]),
            ("tibo-mirror.json", .tiboMirror,
             ["3n375r2gkfo2j:rollout", "3n36o6izq3n2w:announced", "3n33ciukbim2i:rollout"]),
            ("tibo-mirror-2026-12-01.json", .tiboMirror,
             ["3n3lltmonqx2b:announced", "3n375r2gkfo2j:rollout", "3n33ciukbim2i:rollout", "3n25htoboge2d:rollout"])
        ] {
            let posts = try source.decode(fixture(file))
            XCTAssertEqual(posts.map { $0.sourceURL.lastPathComponent + ":" + $0.stage.rawValue }, expected, file)
        }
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

    func testTiboConfirmationsAndNextPreviewFromEitherSource() throws {
        let originals = try PublicResetSource.tibo.decode(fixture("tibo-2026-12-03.json"))
        let mirrors = try PublicResetSource.tiboMirror.decode(fixture("tibo-mirror-2026-12-03.json"))
        let now = isoDate("2026-12-03T08:00:00Z")!
        for leads in [originals, mirrors] {
            XCTAssertEqual(leads.map(\.stage), [.rollout, .rollout, .announced, .announced])
            XCTAssertTrue(leads.allSatisfy { $0.category == .quotaReset })
            let latest = try XCTUnwrap(leads.first)
            XCTAssertEqual(latest.publishedAt, isoDate("2026-12-03T07:47:17Z"))
            let samePost = leads.filter { $0.publishedAt == isoDate("2026-12-02T04:44:12Z") }
            XCTAssertEqual(Set(samePost.map(\.noticeID)).count, 2)
            let next = try XCTUnwrap(samePost.first(where: \.isAnnouncement))
            XCTAssertTrue(try XCTUnwrap(next.quote).contains("EOD"))
            XCTAssertNil(next.deliveryAt)
        }

        var ledger = CreditLedger()
        let previousPreview = try XCTUnwrap(mirrors.last)
        _ = ledger.record([previousPreview], now: publication, successfulSources: [.tibo, .tiboMirror])
        let first = ledger.record(mirrors, now: now)
        let latest = try XCTUnwrap(first.toNotify.first(where: { $0.publishedAt == originals.first?.publishedAt }))
        ledger.markRead(id: latest.id)
        ledger = try JSONDecoder().decode(CreditLedger.self, from: JSONEncoder().encode(ledger))
        let replay = ledger.record(originals + mirrors, now: now)
        XCTAssertTrue(replay.added.isEmpty)
        XCTAssertEqual(ledger.messages(at: now, agent: .codex).count, 4)
        XCTAssertEqual(ledger.activity.filter { !$0.isPreview }.count, 2)
        let recent = ledger.activity.filter { $0.publishedAt != previousPreview.publishedAt }
        XCTAssertTrue(recent.allSatisfy { $0.channel == .x })
        XCTAssertEqual(ledger.activity.first(where: { $0.id == latest.id })?.sourceURL, originals.first?.sourceURL)
        XCTAssertFalse(ledger.isUnread(latest.id))
    }

    func testShortTiboConfirmationRequiresVerifiedResetContext() throws {
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: fixture("tibo-2026-12-03.json")) as? [String: Any])
        let rows = try XCTUnwrap(payload["results"] as? [[String: Any]])
        var reply = rows[1]
        reply["text"] = "All propagated."
        func decode(_ posts: [[String: Any]]) throws -> [PublicCreditLead] {
            let data = try JSONSerialization.data(withJSONObject: ["code": 200, "results": posts])
            return try PublicResetSource.tibo.decode(data)
        }
        XCTAssertEqual(try decode([reply]).map(\.stage), [.rollout])
        var quote = try XCTUnwrap(reply.removeValue(forKey: "quote") as? [String: Any])
        XCTAssertTrue(try decode([reply]).isEmpty)
        reply["replying_to"] = ["status": rows[2]["id"]!]
        XCTAssertEqual(try decode([reply, rows[2]]).map(\.stage), [.rollout, .announced])
        quote["author"] = ["id": "1", "screen_name": "thsottiaux"]
        reply["replying_to"] = nil
        reply["quote"] = quote
        XCTAssertTrue(try decode([reply]).isEmpty)
        for text in ["The server reset is done.", "The reset is done in settings.", "The reset is done when the test finishes.",
                     "The reset is done every five hours.", "My dot just confirmed that the reset is not done.",
                     "Took a while to propagate, but all done. Tomorrow, we reset again at 4pm if the test passes."] {
            XCTAssertNil(resetPost(text), text)
        }
    }

    func testWithdrawalCoversBothMessagesInTheSamePost() throws {
        let leads = try PublicResetSource.tibo.decode(fixture("tibo-2026-12-03.json"))
            .filter { $0.sourceURL.lastPathComponent == "2127987172976529572" }
        let now = isoDate("2026-12-03T08:00:00Z")!
        let original = try XCTUnwrap(leads.first)
        let withdrawal = try curated(["publishedAt": "2026-12-02T04:44:12Z", "sourceURL": original.sourceURL.absoluteString,
                                      "stage": "rollout", "retracted": ["en": "Withdrawn"]])
        var ledger = CreditLedger()
        _ = ledger.record(leads, now: now)
        let result = ledger.record([withdrawal] + leads, now: now)
        XCTAssertEqual(Set(result.withdrawn), Set(leads.map(\.noticeID)))
        XCTAssertEqual(ledger.activity.compactMap(\.retraction).count, 2)
        XCTAssertTrue(ledger.alerting(at: now).isEmpty)
        XCTAssertTrue(ledger.record(leads, now: now).added.isEmpty)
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
                         "Usage will be reset for all users.", "Global reset now.", "We reset usage.", "Global reset tomorrow."] {
                XCTAssertEqual(ResetPostParser.parse(source: source, url: url, text: text, published: date)?.category, .quotaReset, text)
            }
            for text in ["Global reset tomorrow?", "Perhaps a global reset tomorrow.", "No global reset tomorrow.",
                         "If we did a global reset tomorrow.", "Global reset every five hours.", "You will reach your limits 40% faster.",
                         "Reset usage.", "You can reset usage in settings.", "How to perform a global reset today.",
                         "We added a way to reset your global quota in settings.", "Should we rebrand Codex to Cursor?"] {
                XCTAssertNil(ResetPostParser.parse(source: source, url: url, text: text, published: date), text)
            }
        }
    }

    private func resetPost(_ text: String) -> PublicCreditLead? {
        ResetPostParser.parse(source: .tibo, url: URL(string: original)!, text: text, published: publication)
    }

    func testTiboLandingStatementsDistinguishDeadlineFromScheduledTime() throws {
        let exact = try XCTUnwrap(resetPost("Codex reset lands at 8pm PST for Pro users."))
        XCTAssertEqual(exact.stage, .announced)
        XCTAssertNil(exact.deliveryIsDeadline)
        XCTAssertEqual(exact.scope, "Pro")
        XCTAssertEqual(exact.deliveryAt, isoDate("2026-12-02T04:00:00Z"))
        let nextDay = try XCTUnwrap(resetPost("The reset will land before 8pm PST tomorrow."))
        XCTAssertEqual(nextDay.stage, .announced)
        XCTAssertEqual(nextDay.deliveryIsDeadline, true)
        XCTAssertEqual(nextDay.deliveryAt, isoDate("2026-12-02T04:00:00Z"))
        for text in ["Reset lands by 8pm PST?", "Reset lands by 8pm PST if testing succeeds.",
                     "The app reset lands by 8pm PST.", "Reset lands by 8pm PST in settings.",
                     "Reset lands by 8pm CST.", "Reset lands by 25:00 PT."] {
            XCTAssertNil(resetPost(text), text)
        }
    }

    func testClockWithoutDateUsesNextOccurrence() throws {
        for (phrase, expected, inferred) in [
            ("at 9am", "2026-12-01T17:00:00Z", true),
            ("at 9am PT", "2026-12-01T17:00:00Z", false),
            ("at 11pm PT", "2026-12-01T07:00:00Z", false),
            ("today at 9am PT", "2026-11-30T17:00:00Z", false)
        ] {
            let lead = try XCTUnwrap(resetPost("Global reset " + phrase))
            XCTAssertEqual(lead.deliveryAt, isoDate(expected), phrase)
            XCTAssertEqual(lead.approximate, inferred, phrase)
            XCTAssertEqual(lead.timeZoneInferred, inferred ? true : nil, phrase)
        }
        let beforeDST = try XCTUnwrap(isoDate("2026-03-08T07:00:00Z"))
        XCTAssertEqual(PublicResetTime.parse("at 9am PT", published: beforeDST)?.date, isoDate("2026-03-08T16:00:00Z"))
    }

    func testExplicitOffsetsAndCommaSeparatedZones() throws {
        for (zone, expected) in [
            (" UTC+2", "2026-12-02T07:00:00Z"), (" GMT-5", "2026-12-02T14:00:00Z"),
            (", ET", "2026-12-02T14:00:00Z"), (", PT", "2026-12-01T17:00:00Z")
        ] {
            let lead = try XCTUnwrap(resetPost("Global reset tomorrow at 9am" + zone))
            XCTAssertEqual(lead.deliveryAt, isoDate(expected), zone)
            XCTAssertEqual(lead.approximate, false, zone)
            XCTAssertNil(lead.timeZoneInferred, zone)
        }
        for (zone, expected) in [("UTC+5:30", "03:30"), ("UTC + 5:30", "03:30"),
                                 ("GMT+8", "01:00"), ("UTC-5", "14:00")] {
            XCTAssertEqual(resetPost("Global reset Dec 3 at 9am " + zone)?.deliveryAt,
                           isoDate("2026-12-03T" + expected + ":00Z"), zone)
        }
    }

    func testUnknownOrMalformedZoneKeepsAnnouncementWithoutTime() throws {
        for zone in [" CET", " BST", " JST", " IST", " AEST", ", CET", " UTC+", " UTC+25", " GMT-2:60", " UTC+2x", " UTC+2.5"] {
            let lead = try XCTUnwrap(resetPost("Global reset tomorrow at 9am" + zone))
            XCTAssertTrue(lead.isAnnouncement, zone)
            XCTAssertNil(lead.deliveryAt, zone)
            XCTAssertNil(lead.timeZoneInferred, zone)
        }
    }

    func testFirstClockKeepsItsDateAndZone() throws {
        for phrase in ["tomorrow at 4pm, maintenance ends at 6pm UTC", "at 4pm tomorrow, maintenance ends at 6pm UTC",
                       "tomorrow at 4pm, then we finish at 6pm UTC"] {
            let lead = try XCTUnwrap(resetPost("Global reset " + phrase))
            XCTAssertEqual(lead.deliveryAt, effective, phrase)
            XCTAssertEqual(lead.timeZoneInferred, true, phrase)
        }
        let tibo = try XCTUnwrap(resetPost("Global reset tomorrow around 4pm PST"))
        XCTAssertEqual(tibo.deliveryAt, effective)
        XCTAssertEqual(tibo.approximate, true)
        XCTAssertNil(tibo.timeZoneInferred)
    }

    func testShortResetSchedulesAndCardBoundaries() throws {
        for (text, expected, inferred) in [
            ("Global reset at 16:00", effective, true), ("Reset tomorrow at 4pm", effective, true),
            ("Reset at 4pm tomorrow.", effective, true), ("Reset at 4pm", effective, true),
            ("Reset today at 16:00", isoDate("2026-12-01T00:00:00Z")!, true),
            ("Reset at 16:00 PT", effective, false)
        ] {
            let lead = try XCTUnwrap(resetPost(text), text)
            XCTAssertEqual(lead.category, .quotaReset, text)
            XCTAssertTrue(lead.isAnnouncement, text)
            XCTAssertEqual(lead.deliveryAt, expected, text)
            XCTAssertEqual(lead.timeZoneInferred, inferred ? true : nil, text)
        }
        for text in ["I'll reset my router at 4pm", "Reset at 4pm if you want", "You can reset at 4pm in settings",
                     "Reset at 4pm for my router"] {
            XCTAssertNil(resetPost(text), text)
        }
        let card = try XCTUnwrap(resetPost("We'll add banked resets tomorrow at 9am"))
        XCTAssertEqual(card.category, .cardAnnouncement)
        XCTAssertTrue(card.isAnnouncement)
        XCTAssertNil(card.deliveryAt)
        XCTAssertNil(card.timeZoneInferred)
        XCTAssertNil(PublicResetTime.parse("tomorrow at 16:00 PT", published: publication, inferPacific: false))
        XCTAssertEqual(PublicResetTime.parse("at 4pm, then at 6pm UTC", published: publication, inferPacific: false)?.date,
                       isoDate("2026-12-01T18:00:00Z"))
    }

    func testMissingSpringClockSearchesOnlyWhenDayIsUnspecified() throws {
        let url = URL(string: "https://bsky.app/profile/thsottiaux-bot.eurosky.social/post/dst")!
        func post(_ text: String, at stamp: String) throws -> PublicCreditLead {
            try XCTUnwrap(ResetPostParser.parse(source: .tiboMirror, url: url, text: text,
                                                published: XCTUnwrap(isoDate(stamp))))
        }
        for stamp in ["2027-03-14T10:15:00Z", "2027-03-14T07:15:00Z"] {
            let lead = try post("Global reset at 2:30am", at: stamp)
            XCTAssertEqual(lead.deliveryAt, isoDate("2027-03-15T09:30:00Z"), stamp)
            XCTAssertEqual(lead.timeZoneInferred, true)
        }
        let dated = try post("Global reset today at 2:30am PT", at: "2027-03-14T10:15:00Z")
        XCTAssertTrue(dated.isAnnouncement)
        XCTAssertNil(dated.deliveryAt)
    }

    func testUnicodeNegativeOffsetsAndCommaContinuations() throws {
        for suffix in ["UTC−2", "UTC–2"] {
            let lead = try XCTUnwrap(resetPost("Global reset tomorrow at 9am " + suffix))
            XCTAssertEqual(lead.deliveryAt, isoDate("2026-12-02T11:00:00Z"))
            XCTAssertNil(lead.timeZoneInferred)
        }
        for continuation in ["I'll confirm", "I’ll confirm", "then we'll see", "WE will confirm"] {
            let lead = try XCTUnwrap(resetPost("Global reset tomorrow at 9am, " + continuation))
            XCTAssertEqual(lead.deliveryAt, isoDate("2026-12-01T17:00:00Z"))
            XCTAssertEqual(lead.timeZoneInferred, true)
        }
        for zone in "CET CEST BST JST IST KST HKT SGT AEST AEDT AWST NZST NZDT MSK EET EEST WET WEST CST CDT MST MDT AKST AKDT HST BRT ART WIB".split(separator: " ") {
            let lead = try XCTUnwrap(resetPost("Global reset tomorrow at 9am, " + zone.lowercased()))
            XCTAssertTrue(lead.isAnnouncement, String(zone))
            XCTAssertNil(lead.deliveryAt, String(zone))
            XCTAssertNil(lead.timeZoneInferred, String(zone))
        }
    }

    func testFirstTimeAfterResetTakesPriorityOverEarlierContext() throws {
        for (text, expected, inferred) in [
            ("Maintenance ends at 6pm UTC, then global reset tomorrow at 4pm", effective, true),
            ("Global reset tomorrow at 4pm, maintenance ends in 2 hours", effective, true),
            ("At 4pm tomorrow we'll do a global reset in 2 hours", publication.addingTimeInterval(7200), false),
            ("Global reset in 2 hours, maintenance ends at 6pm UTC", publication.addingTimeInterval(7200), false),
            ("In 2 hours we'll do a global reset", publication.addingTimeInterval(7200), false),
            ("At 4pm PT tomorrow we'll do a global reset", effective, false)
        ] {
            let lead = try XCTUnwrap(resetPost(text), text)
            XCTAssertEqual(lead.deliveryAt, expected, text)
            XCTAssertEqual(lead.timeZoneInferred, inferred ? true : nil, text)
        }
    }

    func test24HourClockMustDirectlyQualifyReset() throws {
        XCTAssertNil(resetPost("We reviewed the global reset logs at 16:00"))
        for text in ["Global reset at 16:00", "Global reset around 16:00", "Global reset ~16:00",
                     "Reset 16:00", "Reset around 16:00", "Reset tomorrow ~16:00"] {
            let lead = try XCTUnwrap(resetPost(text), text)
            XCTAssertTrue(lead.isAnnouncement)
            XCTAssertEqual(lead.deliveryAt, effective)
            XCTAssertEqual(lead.timeZoneInferred, true)
        }
    }

    func testZonedClocksUseTheCalendarAtPublication() {
        let summer = "2026-06-01T06:13:50Z", winter = "2026-12-01T06:13:50Z"
        for (stamp, phrase, expected, approximate) in [
            ("2026-03-08T07:30:00Z", "tomorrow at around 4pm pt", "2026-03-08T23:00:00Z", true),
            ("2026-11-01T06:30:00Z", "tomorrow at around 4pm pt", "2026-11-02T00:00:00Z", true),
            ("2026-11-01T06:30:00Z", "today ~9am et", "2026-11-01T14:00:00Z", true),
            (winter, "tomorrow, around 4pm PST", "2026-12-02T00:00:00Z", true),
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
    }

    func testWithdrawalBlocksOriginalAndMirrorInEitherOrderAndAfterReload() throws {
        let mirror = try XCTUnwrap(PublicResetSource.tiboMirror.decode(fixture("tibo-mirror-2026-12-01.json")).first { $0.category == .quotaReset })
        let post = try XCTUnwrap(PublicResetSource.tibo.decode(fixture("tibo-2026-12-01.json")).first { $0.sourceURL.absoluteString == original })
        let withdrawal = try curated(["aliases": [mirror.sourceURL.absoluteString], "retracted": ["en": "Withdrawn"]])
        let now = mirror.publishedAt.addingTimeInterval(1)
        for batches in [[[withdrawal, mirror, post]], [[mirror, post, withdrawal]], [[withdrawal], [mirror, post]]] {
            var ledger = CreditLedger()
            for batch in batches {
                let result = ledger.record(batch, now: now)
                XCTAssertTrue(result.added.isEmpty)
                XCTAssertTrue(result.toNotify.isEmpty)
                XCTAssertTrue(ledger.activity.isEmpty)
                XCTAssertTrue(ledger.unread.isEmpty)
                ledger = try JSONDecoder().decode(CreditLedger.self, from: JSONEncoder().encode(ledger))
            }
        }
        var ledger = CreditLedger()
        _ = ledger.record([withdrawal], now: now)
        // Use a fresh relay timestamp so the ordinary 72-hour cutoff cannot mask the tombstone.
        for (days, expected) in [(90, 0), (91, 1)] {
            let later = now.addingTimeInterval(Double(days) * 86400)
            let replay = try XCTUnwrap(ResetPostParser.parse(source: .tiboMirror, url: mirror.sourceURL,
                                                              text: "Global reset tomorrow.", published: later))
            XCTAssertEqual(ledger.record([replay], now: later).toNotify.count, expected)
        }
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
        XCTAssertEqual(Set(ledger.messages(at: now, agent: .grok).map(\.agent)), [.cursor, .grok])
        ledger.markAllRead(agent: .grok)
        XCTAssertFalse(ledger.isUnread(preview.noticeID))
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
        XCTAssertEqual(ledger.unread.count, 205)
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

    func testCopilotAcceptsOnlyOfficialBlogAndDocs() throws {
        let blog = "https://github.blog/changelog/reset"
        for (url, allowed) in [(blog, true), ("https://docs.github.com/en/copilot", true),
            ("https://github.com/github/roadmap/issues/42", false), ("https://github.com/some-user/news", false),
            ("https://docs.github.com.example.org/copilot", false), ("https://user@github.blog/news", false)] {
            let source = item(["agent": "copilot", "sourceURL": url])
            XCTAssertEqual(try CuratedResetFeed.validate(feed([source])).isValid, allowed, url)
            let alias = item(["agent": "copilot", "sourceURL": blog, "aliases": [url]])
            XCTAssertFalse(try CuratedResetFeed.validate(feed([alias])).isValid, url)
        }
    }

    func testOnlyRegisteredAgentMirrorsAreAliases() throws {
        let mirror = "https://bsky.app/profile/\(ResetPostParser.relay)/post/fixture"
        let gemini = "https://geminireset.com/resets/2026-11-26/"
        for (agent, source, url, allowed) in [
            ("codex", original, mirror, true), ("codex", original, original, false),
            ("codex", original, "https://openai.com/news", false),
            ("codex", original, mirror.replacingOccurrences(of: ResetPostParser.relay, with: "other"), false),
            ("codex", original, gemini, false), ("antigravity", "https://blog.google/news", gemini, true),
            ("antigravity", "https://blog.google/news", "https://geminireset.com/history/#e-2026-12-01", true),
            ("antigravity", "https://blog.google/news", "https://geminireset.com.example.org/resets/abc/", false),
            ("antigravity", "https://blog.google/news", mirror, false)
        ] {
            let input = item(["agent": agent, "sourceURL": source, "aliases": [url]])
            XCTAssertEqual(try CuratedResetFeed.validate(feed([input])).isValid, allowed, url)
        }
        let rss = try PublicResetSource.geminiReset.decode(fixture("geminireset.xml"))
        let post = try XCTUnwrap(rss.first { $0.sourceURL.lastPathComponent == "2125851902009311306" })
        XCTAssertTrue(post.urls.contains(try XCTUnwrap(URL(string: gemini))))
        let withdrawal = try curated(["agent": "antigravity", "sourceURL": "https://blog.google/news", "aliases": [gemini],
                                      "publishedAt": post.publishedAt.formatted(.iso8601), "retracted": ["en": "Withdrawn"]])
        var control = CreditLedger()
        XCTAssertEqual(control.record([post], now: post.publishedAt).toNotify.map(\.id), [post.noticeID])
        var ledger = CreditLedger()
        let result = ledger.record([withdrawal, post], now: post.publishedAt)
        XCTAssertTrue(result.added.isEmpty)
        XCTAssertTrue(ledger.unread.isEmpty)
    }

    func testCuratedAuthorAndQuoteAreSingleLine() throws {
        let post = try curated(["sourceURL": "https://openai.com/news", "author": "A\n\u{0001}" + String(repeating: "B", count: 60),
                                "quote": "line\n\u{0000}two\u{2028}three"])
        XCTAssertEqual(post.author, "A " + String(repeating: "B", count: 38))
        XCTAssertEqual(post.quote, "line two three")
        var stored = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(post)) as? [String: Any])
        stored["author"] = String(repeating: "A", count: 41) + "\n"
        stored["quote"] = "old\nquote"
        let restored = try JSONDecoder().decode(PublicCreditLead.self, from: JSONSerialization.data(withJSONObject: stored))
        XCTAssertEqual(restored.author, String(repeating: "A", count: 40))
        XCTAssertEqual(restored.quote, "old quote")
    }

    func testSubjectlessPromisesStillExcludeInstructions() throws {
        func stage(_ text: String) -> PublicResetStage? {
            ResetPostParser.parse(source: .tibo, url: URL(string: original)!, text: text, published: publication)?.stage
        }
        let varun = try XCTUnwrap(PublicResetSource.varun.decode(fixture("varun.json")).first)
        for text in ["Will issue a reset after it's done.", "Will reset quotas tomorrow.", "Going to reset quotas at 4pm."] {
            XCTAssertEqual(stage(text), .announced, text)
            XCTAssertEqual(ResetPostParser.parse(source: .varun, url: varun.sourceURL, text: text,
                                                 published: varun.publishedAt)?.stage, .announced, text)
        }
        for text in ["You can reset usage in settings.", "How to reset quotas tomorrow.", "Will reset quotas in settings.",
                     "Going to reset quotas?", "You can use this to reset your global quota."] {
            XCTAssertNil(stage(text), text)
        }
    }

    func testCompletionMustDescribeTheQuotaReset() throws {
        func check(_ text: String, _ expected: PublicResetStage, line: UInt = #line) {
            let lead = ResetPostParser.parse(source: .tibo, url: URL(string: original)!, text: text, published: publication)
            XCTAssertEqual(lead?.stage, expected, text, line: line)
        }
        for conjunction in ["when", "once", "after", "until", "as soon as", "before"] {
            check("We will reset quotas for everyone \(conjunction) maintenance is completed.", .announced)
            check("We plan to do a global reset \(conjunction) the maintenance reset is done.", .announced)
            check("\(conjunction) maintenance is completed, we will reset quotas for everyone.", .announced)
        }
        check("We will reset quotas for everyone, and the maintenance reset is complete.", .announced)
        check("The server reset is done, but we plan a global reset tomorrow.", .announced)
        check("We just completed a global reset today.", .rollout)
        check("We've reset quotas today.", .rollout)
        check("We just reset quotas today.", .rollout)
        check("We completed the reset today.", .rollout)
        check("We completed the reset and maintenance will start tomorrow.", .rollout)
        check("Quotas have been reset for everyone today.", .rollout)
        for word in ["done", "complete", "live"] { check("The global reset is \(word) today.", .rollout) }
    }

    func testRestrictedAudienceUsesPartialTitles() throws {
        let post = try XCTUnwrap(PublicResetSource.varun.decode(fixture("varun.json")).first)
        for audience in ["a small group of", "some users among", "a subset of", "select", "selected", "a few", "certain", "beta", "eligible"] {
            for (verb, title) in [("We're resetting", "部分用户额度已重置"), ("We will reset", "计划重置部分用户额度")] {
                let text = "\(verb) quotas for \(audience) AGY users"
                let lead = try XCTUnwrap(ResetPostParser.parse(source: .varun, url: post.sourceURL, text: text, published: post.publishedAt))
                XCTAssertEqual(lead.scope, "适用条件见原帖", text)
                XCTAssertEqual(lead.quotaTitle, title, text)
            }
        }
    }

    func testQuotaCompletionAndAudience() throws {
        for (text, stage, limited) in [
            ("We just completed a global reset today.", PublicResetStage.rollout, false),
            ("Global quota reset is live today.", .rollout, false),
            ("We have reset quotas for Pro users today.", .rollout, true),
            ("We've reset quotas for Pro today.", .rollout, true),
            ("We just reset quotas for some users today.", .rollout, true),
            ("Global reset done today for Plus.", .rollout, true),
            ("We'll reset quotas for Pro users.", .announced, true),
            ("We're resetting everyone's quota tomorrow.", .announced, false)
        ] {
            let parsed = try XCTUnwrap(ResetPostParser.parse(source: .tibo, url: URL(string: original)!, text: text, published: publication), text)
            XCTAssertEqual(parsed.stage, stage, text)
            XCTAssertEqual(parsed.hasLimitedAudience, limited, text)
        }
        let varun = try XCTUnwrap(PublicResetSource.varun.decode(fixture("varun.json")).first)
        for (text, limited) in [("Resetting Gemini quota for everyone on Ultra.", true),
                                ("We are resetting Gemini quota for selected Antigravity users.", true),
                                ("Resetting Gemini quota on AGY for all users.", false)] {
            let lead = try XCTUnwrap(ResetPostParser.parse(source: .varun, url: varun.sourceURL, text: text, published: varun.publishedAt))
            XCTAssertEqual(lead.hasLimitedAudience, limited, text)
        }
    }

    func testIDBindingSurvivesPruningAndRejectsUnrelatedWithdrawals() throws {
        let a = try curated()
        let b = try curated(["id": "other", "sourceURL": "https://openai.com/news/b"])
        var ledger = CreditLedger()
        _ = ledger.record([a, b], now: publication)
        let switched = try curated(["sourceURL": b.sourceURL.absoluteString, "retracted": ["en": "Withdrawn"]])
        let invalidUpdate = try curated(["sourceURL": b.sourceURL.absoluteString, "stage": "rollout"])
        XCTAssertTrue(ledger.record([switched, invalidUpdate], now: publication).withdrawn.isEmpty)
        XCTAssertTrue(ledger.activity.allSatisfy { $0.retraction == nil && $0.isPreview })
        let withdrawal = try curated(["retracted": ["en": "Withdrawn"]])
        XCTAssertEqual(ledger.record([withdrawal], now: publication).withdrawn, [a.noticeID])
        XCTAssertTrue(ledger.isUnread(b.noticeID))
        ledger.markAllRead(agent: nil)
        let later = publication.addingTimeInterval(100 * 86400)
        _ = ledger.record([], now: later, successfulSources: [])
        ledger = try JSONDecoder().decode(CreditLedger.self, from: JSONEncoder().encode(ledger))
        XCTAssertTrue(ledger.activity.isEmpty)
        let reused = try curated(["sourceURL": b.sourceURL.absoluteString, "publishedAt": later.formatted(.iso8601)])
        XCTAssertTrue(ledger.record([reused], now: later).added.isEmpty)
    }

    func testAliasMergeWithdrawsLosingNotification() throws {
        let mirror = try XCTUnwrap(PublicResetSource.tiboMirror.decode(fixture("tibo-mirror-2026-12-01.json")).first { $0.category == .quotaReset })
        let canonical = try XCTUnwrap(ResetPostParser.parse(source: .tibo, url: URL(string: original)!,
            text: "We will reset quotas for everyone tomorrow.", published: publication))
        var ledger = CreditLedger()
        let now = mirror.publishedAt.addingTimeInterval(1)
        let posted = ledger.record([mirror, canonical], now: now).toNotify
        XCTAssertEqual(posted.count, 2)
        let correction = try curated(["aliases": [mirror.sourceURL.absoluteString]])
        let merged = ledger.record([correction], now: now)
        XCTAssertTrue(merged.toNotify.isEmpty)
        XCTAssertEqual(ledger.activity.count, 1)
        XCTAssertEqual(ledger.activity.first?.sourceURL, canonical.sourceURL)
        XCTAssertEqual(Set(merged.withdrawn), Set(posted.map(\.id)).subtracting(ledger.activity.map(\.id)))
        ledger = try JSONDecoder().decode(CreditLedger.self, from: JSONEncoder().encode(ledger))
        let withdrawal = try curated(["sourceURL": mirror.sourceURL.absoluteString, "retracted": ["en": "Withdrawn"]])
        let result = ledger.record([withdrawal], now: now)
        XCTAssertEqual(result.withdrawn, ledger.activity.map(\.id))
        XCTAssertEqual(ledger.activity.first?.sourceURL, canonical.sourceURL)
    }

    func testLaterAliasCannotMergeOrWithdrawAnUnrelatedMirror() throws {
        let mirror = try XCTUnwrap(PublicResetSource.tiboMirror.decode(fixture("tibo-mirror-2026-12-01.json")).first { $0.category == .quotaReset })
        let first = try curated()
        let alias = [mirror.sourceURL.absoluteString]
        var ledger = CreditLedger()
        let now = mirror.publishedAt.addingTimeInterval(1)
        XCTAssertEqual(ledger.record([first, mirror], now: now).toNotify.count, 2)
        let update = try curated(["aliases": alias, "scope": ["en": "Pro"]])
        XCTAssertTrue(ledger.record([update], now: now).withdrawn.isEmpty)
        XCTAssertEqual(ledger.activity.count, 2)
        XCTAssertEqual(ledger.activity.first { $0.id == first.noticeID }?.scope, "Pro")
        ledger = try JSONDecoder().decode(CreditLedger.self, from: JSONEncoder().encode(ledger))
        let withdrawal = try curated(["aliases": alias, "retracted": ["en": "Withdrawn"]])
        XCTAssertEqual(ledger.record([withdrawal], now: now).withdrawn, [first.noticeID])
        XCTAssertEqual(ledger.unread, [mirror.noticeID])
        XCTAssertNil(ledger.activity.first { $0.id == mirror.noticeID }?.retraction)
    }

    func testIndependentBaselinesAfterEmptySuccessAndMigration() throws {
        let old = try curated(["stage": "rollout"])
        let now = publication.addingTimeInterval(36 * 3600)
        var ledger = CreditLedger()
        _ = ledger.record([], now: now, successfulSources: [.tibo])
        ledger = try JSONDecoder().decode(CreditLedger.self, from: JSONEncoder().encode(ledger))
        XCTAssertEqual(ledger.record([old], now: now, successfulSources: [.curated]).added.count, 1)
        XCTAssertFalse(ledger.isUnread(old.noticeID))
        var empty = CreditLedger()
        _ = empty.record([], now: now, successfulSources: [.curated])
        _ = empty.record([old], now: now)
        XCTAssertTrue(empty.isUnread(old.noticeID))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(CreditLedger())) as? [String: Any])
        json["publicBaselineAt"] = publication.timeIntervalSinceReferenceDate
        var legacy = try JSONDecoder().decode(CreditLedger.self, from: JSONSerialization.data(withJSONObject: json))
        _ = legacy.record([], now: now, successfulSources: [.tibo])
        legacy = try JSONDecoder().decode(CreditLedger.self, from: JSONEncoder().encode(legacy))
        let recovered = legacy.record([old], now: now, successfulSources: [.curated])
        XCTAssertEqual(recovered.added.map(\.id), [old.noticeID])
        XCTAssertTrue(recovered.toNotify.isEmpty)
        XCTAssertFalse(legacy.isUnread(old.noticeID))
    }

    func testElapsedPreviewStopsAlertingAndStaysUnread() throws {
        let item = try curated(["effectiveAt": effective.formatted(.iso8601)])
        var ledger = CreditLedger()
        _ = ledger.record([item], now: publication)
        XCTAssertEqual(ledger.alerting(at: effective.addingTimeInterval(-1)).map(\.id), [item.noticeID])
        XCTAssertTrue(ledger.alerting(at: effective).isEmpty)
        XCTAssertTrue(ledger.isUnread(item.noticeID))
        XCTAssertEqual(ledger.messages(at: effective).map(\.id), [item.noticeID])
    }

    func testOldUnreadExpiresWhileFuturePreviewsAndValidDetailsSurvive() throws {
        let old = publication.addingTimeInterval(-91 * 86400)
        func row(_ id: String, kind: NoticeKind = .arrival, time: Date, details: NoticeDetails? = nil) -> UsageNotice {
            UsageNotice(id: id, agent: .codex, kind: kind, title: id, body: "", observedAt: time, details: details)
        }
        var rows = (0..<510).map { row("read-\($0)", time: publication) }
        rows += [row("unread", time: old), row("valid", time: old, details: .grant(title: "ticket", expiresAt: effective)),
                 row("expired", time: old, details: .grant(title: "ticket", expiresAt: publication)),
                 row("preview", kind: .announcement, time: old, details: .scheduled(quantity: 1, startsAt: effective))]
        let encoder = JSONEncoder()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(CreditLedger())) as? [String: Any])
        object["activity"] = try JSONSerialization.jsonObject(with: encoder.encode(rows))
        object["unread"] = ["unread", "valid", "preview"]
        var ledger = try JSONDecoder().decode(CreditLedger.self, from: JSONSerialization.data(withJSONObject: object))
        _ = ledger.record([], now: publication, successfulSources: [])
        XCTAssertEqual(ledger.activity.count, 500)
        XCTAssertTrue(Set(["valid", "preview"]).isSubset(of: Set(ledger.activity.map(\.id))))
        XCTAssertFalse(ledger.activity.contains { $0.id == "expired" })
        XCTAssertFalse(ledger.activity.contains { $0.id == "unread" })
        XCTAssertEqual(ledger.unread, ["preview"])
        XCTAssertEqual(ledger.messages(at: publication).count, 200)
    }

    func testUnreadFilterCanReachAndReadItemsBeyondDisplayLimit() throws {
        var ledger = CreditLedger()
        let leads = try (0..<202).map { try curated(["id": "row-\($0)", "sourceURL": "https://openai.com/post/\($0)", "stage": "rollout"]) }
        _ = ledger.record(leads, now: publication)
        let visible = ledger.messages(at: publication)
        XCTAssertEqual(visible.count, 200)
        for item in visible { ledger.markRead(id: item.id) }
        let remaining = ledger.messages(at: publication, unreadOnly: true, agent: .codex)
        XCTAssertEqual(remaining.count, 2)
        XCTAssertEqual(Set(remaining.map(\.id)), ledger.unread)
        XCTAssertTrue(ledger.messages(at: publication, unreadOnly: true, agent: .claude).isEmpty)
        let boundary = publication.addingTimeInterval(90 * 86400)
        ledger.trim(at: boundary)
        XCTAssertEqual(ledger.unread, Set(remaining.map(\.id)))
        ledger.markRead(id: remaining[0].id)
        ledger.trim(at: boundary.addingTimeInterval(1))
        XCTAssertTrue(ledger.unread.isEmpty)
        XCTAssertTrue(ledger.activity.isEmpty)
    }

    func testWakePreservesSuccessIntervalAndRetryAfter() async throws {
        let mock = MockPublicFeeds([.curated: [.http(200, fixture: try feed([])), .http(304)],
                                    .claudeDevs: [.http(429, headers: ["Retry-After": "1200"])]])
        let poller = PublicResetPolling { try await mock.fetch($0) }
        let first = await poller.poll(agents: [.claude], now: publication)
        XCTAssertEqual(first.successfulSources, [.curated])
        let idle = await poller.poll(agents: [.claude], now: publication.addingTimeInterval(1))
        XCTAssertTrue(idle.successfulSources.isEmpty)
        let wake = await poller.poll(agents: [.claude], now: publication.addingTimeInterval(2), onWake: true)
        XCTAssertTrue(wake.successfulSources.isEmpty)
        let requests = await mock.requests
        XCTAssertEqual(requests[.claudeDevs]?.count, 1)
        XCTAssertEqual(requests[.curated]?.count, 1)
    }

    func testCuratedFeedAndSourceLinkUseMain() {
        let source = PublicResetSource.curated
        XCTAssertEqual(source.feedURL.absoluteString, "https://raw.githubusercontent.com/userydev/yusage/main/resets.json")
        XCTAssertEqual(source.pageURL.absoluteString, "https://github.com/userydev/yusage/blob/main/resets.json")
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
        _ = await poller.poll(agents: [.cursor], now: publication.addingTimeInterval(3_899))
        let unchanged = await poller.poll(agents: [.cursor], now: publication.addingTimeInterval(3_900))
        XCTAssertEqual(unchanged.leads, good.leads)
        XCTAssertEqual(unchanged.statuses.first?.lastSuccess, publication.addingTimeInterval(3_900))
        XCTAssertEqual(unchanged.statuses.first?.isFailing, false)
        let requests = await mock.requests
        XCTAssertEqual(requests[.curated]?.count, 3)
        XCTAssertEqual(requests[.curated]?.last?.value(forHTTPHeaderField: "If-None-Match"), "v1")
        let again = await poller.poll(agents: [.cursor], now: publication.addingTimeInterval(7_500))
        XCTAssertTrue(again.allFailed)
        XCTAssertEqual(again.statuses.first?.lastSuccess, unchanged.statuses.first?.lastSuccess)
        let empty = await poller.poll(agents: [], now: publication)
        XCTAssertFalse(empty.allFailed)
        XCTAssertTrue(empty.statuses.isEmpty)
    }
}

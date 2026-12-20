import Foundation
import XCTest
@testable import YUsage
@testable import YUsageCore

final class ResetTimeDisplayTests: XCTestCase {
    private let shanghai = TimeZone(identifier: "Asia/Shanghai")!
    private let now = ISO8601DateFormatter().date(from: "2026-12-01T15:00:00Z")!

    private func notice(_ source: PublicResetSource, fixture: String, id: String) throws -> UsageNotice {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("YUsageCoreTests/Fixtures/" + fixture)
        let lead = try XCTUnwrap(source.decode(Data(contentsOf: url)).first { $0.sourceURL.lastPathComponent == id })
        return lead.notice(id: id, observedAt: now)
    }

    func testFullAndCompactCopyAcrossFourSystemZones() {
        let date = ISO8601DateFormatter().date(from: "2026-12-02T00:00:00Z")!
        for (id, zh, en) in [
            ("Asia/Shanghai", "约明天 08:00", "about tomorrow 8:00 AM"),
            ("America/Los_Angeles", "约今天 16:00", "about today 4:00 PM"),
            ("Europe/London", "约明天 00:00", "about tomorrow 12:00 AM"),
            ("America/New_York", "约今天 19:00", "about today 7:00 PM")
        ] {
            let zone = TimeZone(identifier: id)!
            let same = id == "America/Los_Angeles"
            for (style, zhSuffix, enSuffix): (ResetStampStyle, String, String) in [
                (.full, "（太平洋时间 12月1日 16:00）", " (Pacific Time Dec 1, 4:00 PM)"),
                (.compact, " · 太平洋 12/1 16:00", " · PT Dec 1, 4:00 PM")
            ] {
                XCTAssertEqual(AppLocale.simplifiedChinese.resetStamp(date, now: now, style: style, approximate: true, systemZone: zone).text,
                               zh + (same ? "" : zhSuffix), id)
                XCTAssertEqual(AppLocale.english.resetStamp(date, now: now, style: style, approximate: true, systemZone: zone).text,
                               en + (same ? "" : enSuffix), id)
            }
        }
    }

    func testPacificDSTTransitionsAndEqualOffsetsAtEventTime() {
        let fixed = TimeZone(secondsFromGMT: -8 * 3600)!
        for (iso, pacificDay, pacific, fixedClock, shanghaiClock, london, eastern, sameOffset) in [
            ("2026-03-08T09:59:00Z", "3/8", "01:59", "01:59", "17:59", "09:59", "05:59", true),
            ("2026-03-08T10:00:00Z", "3/8", "03:00", "02:00", "18:00", "10:00", "06:00", false),
            ("2026-11-01T08:59:00Z", "11/1", "01:59", "00:59", "16:59", "08:59", "03:59", false),
            ("2026-11-01T09:00:00Z", "11/1", "01:00", "01:00", "17:00", "09:00", "04:00", true)
        ] {
            let date = ISO8601DateFormatter().date(from: iso)!
            for (zone, local, omitPacific) in [
                (fixed, fixedClock, sameOffset), (shanghai, shanghaiClock, false),
                (TimeZone(identifier: "Europe/London")!, london, false),
                (TimeZone(identifier: "America/New_York")!, eastern, false),
                (TimeZone(identifier: "America/Los_Angeles")!, pacific, true)
            ] {
                let suffix = omitPacific ? "" : " · 太平洋 " + pacificDay + " " + pacific
                XCTAssertEqual(AppLocale.simplifiedChinese.resetStamp(date, now: date, style: .compact, systemZone: zone).text,
                               "今天 " + local + suffix, iso + " " + zone.identifier)
            }
        }
    }

    func testTiboFixtureFullStampAndCompactCountdown() throws {
        let item = try notice(.tibo, fixture: "tibo-2026-12-01.json", id: "2127647342405054646")
        XCTAssertEqual(item.effectiveResetStamp(.simplifiedChinese, at: now, style: .full, systemZone: shanghai)?.text,
                       "约明天 08:00（太平洋时间 12月1日 16:00）")
        XCTAssertEqual(item.summary(in: .simplifiedChinese, at: now, style: .compact, systemZone: shanghai),
                       "约明天 08:00 · 太平洋 12/1 16:00 · 还有 9 小时")
        XCTAssertEqual(item.summary(in: .english, at: now, style: .compact, systemZone: shanghai),
                       "about tomorrow 8:00 AM · PT Dec 1, 4:00 PM · 9 hr left")
    }

    func testGeminiResetFixtureCompactAndFullTime() throws {
        let item = try notice(.geminiReset, fixture: "geminireset-2026-12-01.xml", id: "2127648858826223888")
        XCTAssertTrue(item.summary(in: .simplifiedChinese, at: now, style: .compact, systemZone: shanghai).contains("太平洋 11/30 22:19"))
        XCTAssertTrue(item.metadata(.english, at: now, upcoming: false, systemZone: shanghai).contains("Pacific Time Nov 30, 10:19 PM"))
    }

    func testTiboLandingDeadlineIsShownAsAnUpperBound() throws {
        let item = try notice(.tiboMirror, fixture: "tibo-mirror-2026-12-11.json", id: "3n4gc2pesjp2s")
        let now = try XCTUnwrap(isoDate("2026-12-12T01:00:00Z"))
        let pacific = TimeZone(identifier: "America/Los_Angeles")!
        XCTAssertEqual(item.localizedTitle(in: .simplifiedChinese), "Codex 计划重置额度")
        XCTAssertEqual(item.effectiveResetStamp(.simplifiedChinese, at: now, style: .full, systemZone: shanghai)?.text,
                       "预计 今天 12:00 前（太平洋时间 12月11日 20:00）")
        XCTAssertEqual(item.summary(in: .english, at: now, systemZone: pacific), "Expected by today 8:00 PM · Eligibility not announced")
        XCTAssertNil(item.countdown(.simplifiedChinese, at: now))
    }

    func testNotificationsUseFullResetTimeAndKeepCardTimesLocal() {
        let oldZone = NSTimeZone.default
        NSTimeZone.default = shanghai
        defer { NSTimeZone.default = oldZone }
        for (item, suffix) in [(NewsFixture.items[0], "(Pacific Time Dec 1, 4:00 PM)"),
                               (NewsFixture.items[1], "(Pacific Time Nov 30, 10:19 PM)")] {
            XCTAssertTrue(NewsNotification.content(item, locale: .english, now: now).body.contains(suffix))
        }
        for item in [NewsFixture.items[3], NewsFixture.items[4]] {
            XCTAssertFalse(NewsNotification.content(item, locale: .english, now: now).body.contains("Pacific"))
        }
    }

    private func parse(_ text: String) throws -> PublicCreditLead {
        try XCTUnwrap(ResetPostParser.parse(source: .tibo, url: URL(string: "https://x.com/thsottiaux/status/2127647342405054646")!,
                        text: text, published: ISO8601DateFormatter().date(from: "2026-12-01T06:13:50Z")!))
    }

    func testUnzonedClockUsesPacificPublicationDayAndPersistsInference() throws {
        let lead = try parse("Global reset tomorrow at 4pm")
        let saved = try JSONDecoder().decode(PublicCreditLead.self, from: JSONEncoder().encode(lead))
        XCTAssertEqual(saved.deliveryAt, ISO8601DateFormatter().date(from: "2026-12-02T00:00:00Z"))
        XCTAssertEqual(try parse("Global reset tomorrow at 16:00").deliveryAt, saved.deliveryAt)
        XCTAssertEqual(try parse("Global reset at 9am").deliveryAt, ISO8601DateFormatter().date(from: "2026-12-01T17:00:00Z"))
        XCTAssertEqual(saved.approximate, true)
        XCTAssertEqual(saved.timeZoneInferred, true)
        let item = saved.notice(id: "test", observedAt: now)
        XCTAssertTrue(item.summary(in: .english, at: now, style: .full, systemZone: shanghai).contains("Assumed Pacific Time"))
        XCTAssertTrue(item.metadata(.simplifiedChinese, at: now, upcoming: true, systemZone: shanghai).contains("按太平洋时间推测"))
    }

    func testExplicitEasternClockConvertsToPacific() throws {
        let lead = try parse("Reset at 9am ET tomorrow")
        XCTAssertEqual(lead.deliveryAt, ISO8601DateFormatter().date(from: "2026-12-02T14:00:00Z"))
        let legacy = try JSONDecoder().decode(PublicCreditLead.self, from: JSONEncoder().encode(lead))
        XCTAssertNil(legacy.timeZoneInferred)
        XCTAssertEqual(legacy.deliveryAt, lead.deliveryAt)
        let item = lead.notice(id: "test", observedAt: now)
        XCTAssertEqual(item.effectiveResetStamp(.english, at: now, style: .full, systemZone: shanghai)?.text,
                       "tomorrow 10:00 PM (Pacific Time Dec 2, 6:00 AM)")
    }

    func testDateWithoutClockLeavesEffectiveTimeUnknown() throws {
        let lead = try parse("Global reset tomorrow")
        XCTAssertNil(lead.deliveryAt)
        XCTAssertNil(lead.timeZoneInferred)
    }
}

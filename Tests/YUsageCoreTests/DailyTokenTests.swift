import Foundation
import SQLite3
import XCTest
@testable import YUsageCore

final class DailyTokenTests: XCTestCase {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "YUsageTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }

    @discardableResult
    private func write(_ text: String, in home: URL, at path: String) throws -> URL {
        let url = home.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func append(_ text: String, to file: URL) throws {
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    private let local = UsageCalendarMonth(containing: .now)

    private func stamp(_ day: Int) -> String {
        let date = local.calendar.date(from: DateComponents(year: 2024, month: 5, day: day, hour: 12))!
        return ISO8601DateFormatter().string(from: date)
    }

    private func response(_ id: String, day: Int, tokens: Int) -> String {
        #"{"timestamp":"\#(stamp(day))","type":"token_usage_record","payload":{"response_id":"\#(id)","usage":{"total_tokens":\#(tokens)}}}"# + "\n"
    }

    private func status(day: Int, last: Int, total: Int) -> String {
        #"{"timestamp":"\#(stamp(day))","type":"event_msg","payload":{"type":"token_count","info":{"last_token_usage":{"total_tokens":\#(last)},"total_token_usage":{"total_tokens":\#(total)}}}}"# + "\n"
    }

    func testCodexCountsResponsesOnceAcrossForksAndAppendsEvenWhenStatusTotalsLag() async throws {
        let home = try folder(), directory = home.appending(path: "index")
        let legacy = status(day: 10, last: 6, total: 40) + status(day: 10, last: 6, total: 40)
        let first = legacy + response("one", day: 11, tokens: 14) + status(day: 11, last: 6, total: 40)
        let active = try write(first, in: home, at: ".codex/sessions/rollout-active.jsonl")
        try write(first, in: home, at: ".codex/archived_sessions/rollout-fork.jsonl")
        let initial = try await DailyTokenIndex(directory: directory, home: home, environment: [:]).refresh { _ in }
        XCTAssertEqual(initial.days, ["2024-05-10": [.codex: 6], "2024-05-11": [.codex: 14]])
        // Start a second index instance to exercise the persisted append checkpoint.
        let index = DailyTokenIndex(directory: directory, home: home, environment: [:])
        try append(status(day: 12, last: 14, total: 54) + response("two", day: 12, tokens: 9), to: active)
        let partial = response("three", day: 12, tokens: 5)
        try append(String(partial.prefix(35)), to: active)
        let next = try await index.refresh { _ in }
        XCTAssertEqual(next.days["2024-05-12"], [.codex: 9])
        try append(String(partial.dropFirst(35)), to: active)
        let complete = try await index.refresh { _ in }
        XCTAssertEqual(complete.days["2024-05-12"], [.codex: 14])
        let unchanged = try await index.refresh { _ in }
        XCTAssertEqual(complete.days, unchanged.days)
    }

    func testLegacyCodexDeltaAndRewrittenSource() async throws {
        let home = try folder()
        let index = DailyTokenIndex(directory: home.appending(path: "db"), home: home, environment: [:])
        let url = try write(status(day: 10, last: 5, total: 35), in: home, at: ".codex/sessions/rollout-old.jsonl")
        _ = try await index.refresh { _ in }
        try append(status(day: 11, last: 4, total: 42), to: url)
        let appended = try await index.refresh { _ in }
        XCTAssertEqual(appended.days, ["2024-05-10": [.codex: 5], "2024-05-11": [.codex: 7]])
        try Data(response("replacement", day: 12, tokens: 19).utf8).write(to: url, options: .atomic)
        let replaced = try await index.refresh { _ in }
        XCTAssertEqual(replaced.days, ["2024-05-12": [.codex: 19]])
    }

    func testZstandardCodexArchiveAndCorruptRewriteRetainsKnownTotal() async throws {
        let home = try folder(), index = DailyTokenIndex(directory: home.appending(path: "db"), home: home, environment: [:])
        // One Zstandard frame with a single 17-token response at 2024-05-12 12:00 UTC.
        let encoded = "KLUv/QRYxQMAMggaGnBp2yZfZSuJfaRBlbfXcFVXYjApGF5KP+uKgKZRK7Ud+qcZIDwrJHv7DP7nS5m1sWSN49ehlJVlrO0MfuUiS7Kfr7aGNqWG5IRSFLF9vLKlf164wztMiJBQIbgikC4dz5Js1uToMwEEAEw/EIbVJlyfuFVnQqygGQ=="
        let url = try write("", in: home, at: ".codex/archived_sessions/rollout-z.jsonl.zst")
        let data = try XCTUnwrap(Data(base64Encoded: encoded))
        try data.write(to: url)
        let snapshot = try await index.refresh { _ in }
        let key = local.key(try XCTUnwrap(ISO8601DateFormatter().date(from: "2024-05-12T12:00:00Z")))
        XCTAssertEqual(snapshot.days[key], [.codex: 17])
        try data.dropLast(7).write(to: url)
        let subsequent = try await index.refresh { _ in }
        XCTAssertEqual(subsequent.unreadable, 1)
        XCTAssertEqual(subsequent.days, snapshot.days)
    }

    func testAgentDetailsDeduplicatePartialsAndUseLocalCalendarDays() async throws {
        let home = try folder(), first = stamp(10), next = stamp(11)
        func claude(output: Int) -> String {
            #"{"type":"assistant","timestamp":"\#(first)","message":{"id":"msg","usage":{"input_tokens":4,"cache_creation_input_tokens":2,"cache_read_input_tokens":8,"output_tokens":\#(output)}}}"# + "\n"
        }
        try write(claude(output: 1) + claude(output: 3), in: home, at: ".claude/projects/main/session.jsonl")
        try write(claude(output: 3), in: home, at: ".claude/projects/main/subagents/another.jsonl")
        let ag = #"{"type":"PLANNER_RESPONSE","step_index":5,"created_at":"\#(first)","input_tokens":7,"output_tokens":3,"cache_read_tokens":12}"#
        for root in ["antigravity", "antigravity-cli"] {
            try write(ag, in: home, at: ".gemini/\(root)/brain/replayed/.system_generated/logs/transcript.jsonl")
        }
        let grok = #"{"sessionId":"g","turns":[{"turnNumber":1,"endedAt":"\#(first)","totalTokens":4},{"turnNumber":2,"endedAt":"\#(next)","totalTokens":12}]}"#
        try write(grok, in: home, at: ".grok/sessions/g/usage.json")
        let sec = ISO8601DateFormatter().date(from: next)!.timeIntervalSince1970
        let kimi = #"{"timestamp":\#(sec),"message":{"type":"StatusUpdate","payload":{"message_id":"m","token_usage":{"input_other":2,"input_cache_read":3,"input_cache_creation":4,"output":5}}}}"#
        try write(kimi + "\n" + kimi, in: home, at: ".kimi/sessions/k/wire.jsonl")
        let snapshot = try await DailyTokenIndex(directory: home.appending(path: "index"), home: home, environment: [:]).refresh { _ in }
        XCTAssertEqual(snapshot.unreadable, 0)
        XCTAssertEqual(snapshot.days, ["2024-05-10": [.claude: 17, .antigravity: 22, .grok: 4],
                                       "2024-05-11": [.grok: 12, .kimi: 14]])
    }

    func testSQLiteSourcesUseAssistantReadingsAndOmitEmptyCounters() async throws {
        let home = try folder(), when = stamp(10)
        func database(_ path: String, _ sql: String) throws {
            let url = try write("", in: home, at: path)
            var db: OpaquePointer?
            XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
            defer { sqlite3_close(db) }
            XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        }
        try database("Library/Application Support/Cursor/User/globalStorage/state.vscdb", """
            CREATE TABLE cursorDiskKV(key TEXT, value TEXT);
            INSERT INTO cursorDiskKV VALUES('bubbleId:m','{"type":2,"bubbleId":"m","createdAt":"\(when)","tokenCount":{"inputTokens":12,"outputTokens":2}}'),
            ('bubbleId:user','{"type":1,"bubbleId":"user","createdAt":"\(when)","tokenCount":{"inputTokens":99}}');
            """)
        try database(".local/share/opencode/opencode.db", """
            CREATE TABLE message(id TEXT,time_created INTEGER,data TEXT);
            INSERT INTO message VALUES('o',unixepoch('\(when)')*1000,'{"role":"assistant","tokens":{"input":3,"output":2,"cache":{"read":7}}}'),
            ('given-total',unixepoch('\(when)')*1000,'{"role":"assistant","tokens":{"total":9,"input":20}}');
            """)
        try database(".copilot/session-store.db", """
            CREATE TABLE assistant_usage_events(id INTEGER,session_id TEXT,created_at TEXT,input_tokens INTEGER,output_tokens INTEGER);
            INSERT INTO assistant_usage_events VALUES(1,'s','\(when)',NULL,0);
            """)
        let snapshot = try await DailyTokenIndex(directory: home.appending(path: "db"), home: home, environment: [:]).refresh { _ in }
        XCTAssertEqual(snapshot.unreadable, 0)
        XCTAssertEqual(snapshot.days["2024-05-10"], [.cursor: 14, .opencode: 21])
    }

    func testCalendarGridIncludesLeapDayAndSpansDSTInLocalTime() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2024-01-31T19:00:00Z"))
        let january = UsageCalendarMonth(containing: date, timeZone: zone)
        XCTAssertEqual(january.key(january.moving(date, months: 1)), "2024-02-29")
        let march = UsageCalendarMonth(containing: january.moving(date, months: 2), timeZone: zone)
        XCTAssertEqual(march.dates.count, 35)
        XCTAssertEqual(march.dates.map(march.key).first, "2024-02-26")
        XCTAssertEqual(march.dates.map(march.key).last, "2024-03-31")
        XCTAssertEqual(march.dates.filter(march.includes).count, 31)
        let dst = march.dates.filter { ["2024-03-10", "2024-03-11"].contains(march.key($0)) }
        XCTAssertEqual(dst[1].timeIntervalSince(dst[0]), 23 * 3600)
    }

    func testYearCalendarKeepsWholeWeeksAndInitialThreeMonthsPlusPreview() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let anchor = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-28T20:00:00Z"))
        let range = UsageCalendarRange(anchoredOn: anchor, timeZone: zone)
        XCTAssertEqual(range.monthStarts.count, 12)
        XCTAssertEqual(range.monthStarts.map(range.key).first, "2026-02-01")
        XCTAssertEqual(range.monthStarts.map(range.key).last, "2027-01-01")
        XCTAssertTrue(range.weeks.allSatisfy { $0.count == 7 && range.calendar.component(.weekday, from: $0[0]) == 2 })
        let visible = range.weeks.flatMap { $0 }.filter(range.includes)
        XCTAssertEqual(visible.count, 365)
        XCTAssertEqual(Set(visible).count, visible.count)
        XCTAssertEqual(visible.map(range.key).last, "2027-01-31")
        let preview = range.weeks[range.initialWeeks].flatMap { $0 }.map(range.key)
        XCTAssertEqual(preview.first, "2026-09-28")
        XCTAssertEqual(preview.last, "2027-01-10")
        XCTAssertTrue((1...7).allSatisfy { preview.contains(String(format: "2027-01-%02d", $0)) })
        XCTAssertFalse(preview.contains("2027-01-11"))

        let leapDay = try XCTUnwrap(ISO8601DateFormatter().date(from: "2024-10-01T20:00:00Z"))
        let leapYear = UsageCalendarRange(anchoredOn: leapDay, timeZone: zone)
        XCTAssertEqual(leapYear.weeks.flatMap { $0 }.filter(leapYear.includes).count, 366)
    }

    func testResetCalendarKeepsConfirmedDateAndSeparatesCoincidentAgents() throws {
        var ledger = QuotaLedger()
        let midnight = local.calendar.date(from: DateComponents(year: 2024, month: 5, day: 10))!
        let due = midnight.addingTimeInterval(-60), next = midnight.addingTimeInterval(5 * 3600)
        func reading(_ agent: Agent, at time: Date, used: Double, reset: Date?) -> QuotaReading {
            let group = QuotaGroup(id: "g", name: "General", windows: [.fiveHours: QuotaWindow(used: used, resetAt: reset)!])
            return QuotaReading(agent: agent, account: "local", source: agent == .codex ? .codexAppServer : .antigravityCLI,
                                capturedAt: time, groups: [group])
        }
        let before = due.addingTimeInterval(-60)
        _ = ledger.record(reading(.codex, at: before, used: 90, reset: due), now: before)
        _ = ledger.record(reading(.antigravity, at: before, used: 20, reset: next), now: before)
        XCTAssertEqual(ledger.calendarResets(now: midnight).first?.status, .awaiting)
        _ = ledger.record(reading(.codex, at: midnight, used: 2, reset: next), now: midnight)
        let restored = try JSONDecoder().decode(QuotaLedger.self, from: JSONEncoder().encode(ledger))
        let events = restored.calendarResets(now: midnight)
        XCTAssertEqual(events.filter { $0.status == .confirmed }.map(\.time), [due])
        XCTAssertEqual(Set(events.filter { local.key($0.time) == "2024-05-10" }.map(\.agent)), [.codex, .antigravity])
        _ = ledger.record(reading(.antigravity, at: midnight, used: 20, reset: nil), now: midnight)
        XCTAssertFalse(ledger.calendarResets(now: midnight).contains { $0.agent == .antigravity })
    }

    func testOldLedgerPreservesConfirmedResetsAfterNotificationDedupExpires() throws {
        let when: TimeInterval = 1_715_515_200
        let legacy = #"{"readings":[],"buckets":{},"deliveredResets":{"codex:codexAppServer:local:g:week:1715515200":0},"seededThrough":{}}"#
        var ledger = try JSONDecoder().decode(QuotaLedger.self, from: Data(legacy.utf8))
        ledger.seed([], now: Date(timeIntervalSince1970: when + 40 * 86_400))
        XCTAssertEqual(ledger.calendarResets(now: .now).map(\.time), [Date(timeIntervalSince1970: when)])
    }
}

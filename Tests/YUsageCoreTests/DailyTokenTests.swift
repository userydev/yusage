import Foundation
import SQLite3
import XCTest
@testable import YUsageCore

final class DailyTokenTests: XCTestCase {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "YUsageTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        // Use the physical path that FileManager's directory enumerator returns to the index.
        let path = try folder.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath ?? folder.path
        return URL(fileURLWithPath: path, isDirectory: true)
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

    private func status(day: Int, last: Int, total: Int, id: String? = nil) -> String {
        let identity = id.map { "\"response_id\":\"\($0)\"," } ?? ""
        return #"{"timestamp":"\#(stamp(day))","type":"event_msg","payload":{\#(identity)"type":"token_count","info":{"last_token_usage":{"total_tokens":\#(last)},"total_token_usage":{"total_tokens":\#(total)}}}}"# + "\n"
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

    func testCodexReconcilesStatusBeforeResponseInFileAndAcrossRefreshes() async throws {
        for split in [false, true] {
            let home = try folder(), directory = home.appending(path: "index")
            let index = DailyTokenIndex(directory: directory, home: home, environment: [:])
            // Equal usage on a different day is a separate response.
            let text = status(day: 10, last: 7, total: 13) + status(day: 11, last: 7, total: 20, id: "shared")
            let file = try write(text, in: home, at: ".codex/sessions/rollout-active.jsonl")
            if split {
                let initial = try await index.refresh { _ in }
                XCTAssertEqual(initial.days["2024-05-11"], [.codex: 7])
            }
            try append(response("shared", day: 11, tokens: 7) + status(day: 11, last: 7, total: 20), to: file)
            try write(response("shared", day: 11, tokens: 7), in: home, at: ".codex/archived_sessions/rollout-copy.jsonl")
            let snapshot = try await DailyTokenIndex(directory: directory, home: home, environment: [:]).refresh { _ in }
            XCTAssertEqual(snapshot.unreadable, 0)
            XCTAssertEqual(snapshot.days, ["2024-05-10": [.codex: 7], "2024-05-11": [.codex: 7]])
        }
    }

    func testExistingCodexIndexReconcilesPreviouslyCountedEcho() async throws {
        let home = try folder(), directory = home.appending(path: "index")
        let index = DailyTokenIndex(directory: directory, home: home, environment: [:])
        try write(status(day: 10, last: 7, total: 13, id: "shared") + response("shared", day: 10, tokens: 7),
                  in: home, at: ".codex/sessions/rollout-active.jsonl")
        _ = try await index.refresh { _ in }
        do {
            var db: OpaquePointer?
            XCTAssertEqual(sqlite3_open(directory.appending(path: "daily-tokens.sqlite").path, &db), SQLITE_OK)
            defer { sqlite3_close(db) }
            let sql = """
                ALTER TABLE samples DROP COLUMN provisional;
                INSERT INTO samples SELECT file_id, 'legacy-duplicate', stamp, tokens FROM samples WHERE key='shared';
                PRAGMA user_version=2;
                """
            XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        }
        let repaired = try await index.refresh { _ in }
        XCTAssertEqual(repaired.unreadable, 0)
        XCTAssertEqual(repaired.days, ["2024-05-10": [.codex: 7]])
    }

    func testCodexFormatTransitionUsesResponseIDWhenPresent() async throws {
        let home = try folder()
        // Identical time and size with a different ID represents another response.
        try write(status(day: 10, last: 7, total: 13, id: "first") + response("second", day: 10, tokens: 7),
                  in: home, at: ".codex/sessions/rollout-distinct.jsonl")
        let index = DailyTokenIndex(directory: home.appending(path: "index"), home: home, environment: [:])
        let distinct = try await index.refresh { _ in }
        XCTAssertEqual(distinct.days, ["2024-05-10": [.codex: 14]])
        // An explicit match remains authoritative even if the response row was written later.
        try write(status(day: 10, last: 7, total: 13, id: "delayed") + response("delayed", day: 11, tokens: 7),
                  in: home, at: ".codex/sessions/rollout-delayed.jsonl")
        let delayed = try await index.refresh { _ in }
        XCTAssertEqual(delayed.days, ["2024-05-10": [.codex: 14], "2024-05-11": [.codex: 7]])
    }

    func testCodexKeepsIndependentEqualUsageWithoutResponseID() async throws {
        let home = try folder()
        let log = status(day: 10, last: 7, total: 13) + response("second", day: 10, tokens: 7)
        try write(log, in: home, at: ".codex/sessions/rollout-independent.jsonl")
        let index = DailyTokenIndex(directory: home.appending(path: "index"), home: home, environment: [:])
        let snapshot = try await index.refresh { _ in }
        XCTAssertEqual(snapshot.unreadable, 0)
        XCTAssertEqual(snapshot.days, ["2024-05-10": [.codex: 14]])
    }

    func testCodexReconcilesNonadjacentIDsAcrossAppendsAndForks() async throws {
        let home = try folder()
        let index = DailyTokenIndex(directory: home.appending(path: "index"), home: home, environment: [:])
        let statuses = status(day: 10, last: 7, total: 13, id: "a") +
            status(day: 10, last: 5, total: 18, id: "b") + status(day: 10, last: 3, total: 21)
        let active = try write(statuses, in: home, at: ".codex/sessions/rollout-active.jsonl")
        try write(statuses, in: home, at: ".codex/archived_sessions/rollout-fork.jsonl")
        let initial = try await index.refresh { _ in }
        XCTAssertEqual(initial.days, ["2024-05-10": [.codex: 15]])
        try append(response("a", day: 11, tokens: 4), to: active)
        let first = try await index.refresh { _ in }
        XCTAssertEqual(first.days, ["2024-05-10": [.codex: 8], "2024-05-11": [.codex: 4]])
        try append(response("b", day: 12, tokens: 6), to: active)
        let second = try await index.refresh { _ in }
        XCTAssertEqual(second.days, ["2024-05-10": [.codex: 3], "2024-05-11": [.codex: 4], "2024-05-12": [.codex: 6]])
    }

    func testFirstRefreshGateTimesOutWithoutPeer() async {
        let gate = FirstRefreshGate()
        let synchronized = await gate.waitForBoth(timeout: .milliseconds(30))
        XCTAssertFalse(synchronized)
    }

    func testConcurrentIndexesKeepSamplesAttachedToTheirSource() async throws {
        let home = try folder(), directory = home.appending(path: "index")
        let a = DailyTokenIndex(directory: directory, home: home, environment: [:])
        let b = DailyTokenIndex(directory: directory, home: home, environment: [:])
        _ = try await a.refresh { _ in }
        let first = response("first", day: 10, tokens: 3)
        let second = response("second", day: 11, tokens: 7)
        try write(String(repeating: first, count: 512), in: home, at: ".codex/sessions/rollout-first.jsonl")
        try write(String(repeating: second, count: 512), in: home, at: ".codex/sessions/rollout-second.jsonl")
        let gate = FirstRefreshGate()
        let report: @Sendable (DailyTokenSnapshot) async -> Void = { snapshot in
            if snapshot.indexed == 0 {
                let synchronized = await gate.waitForBoth()
                XCTAssertTrue(synchronized, "The second refresh did not reach the initial snapshot")
            }
        }
        async let left = a.refresh(report: report)
        async let right = b.refresh(report: report)
        let results = try await (left, right)
        for snapshot in [results.0, results.1] {
            XCTAssertEqual(snapshot.unreadable, 0)
            XCTAssertEqual(snapshot.days, ["2024-05-10": [.codex: 3], "2024-05-11": [.codex: 7]])
        }
        // Totals deduplicate by key, so also check the physical ownership of every row.
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(directory.appending(path: "daily-tokens.sqlite").path, &db, SQLITE_OPEN_READONLY, nil), SQLITE_OK)
        defer { sqlite3_close(db) }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let sql = """
            SELECT COUNT(*), COUNT(CASE WHEN sources.path LIKE '%/rollout-' || samples.key || '.jsonl' THEN 1 END)
            FROM samples LEFT JOIN sources ON sources.id=samples.file_id
            """
        XCTAssertEqual(sqlite3_prepare_v2(db, sql, -1, &statement, nil), SQLITE_OK)
        XCTAssertEqual(sqlite3_step(statement), SQLITE_ROW)
        XCTAssertEqual(sqlite3_column_int(statement, 0), 2)
        XCTAssertEqual(sqlite3_column_int(statement, 1), 2)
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

    func testYearCalendarIncludesEveryDayAndAlignsAllMonthHeadings() throws {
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
        XCTAssertEqual(range.monthStartWeeks, range.monthStartWeeks.sorted())
        XCTAssertEqual(Set(range.monthStartWeeks).count, 12)
        for (month, week) in zip(range.monthStarts, range.monthStartWeeks) {
            XCTAssertTrue(range.weeks[week].contains(month))
        }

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

// Release both refreshes only after each has discovered the files and read the initial totals.
private actor FirstRefreshGate {
    private var arrivals = 0

    func waitForBoth(timeout: Duration = .seconds(5)) async -> Bool {
        arrivals += 1
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while arrivals < 2 {
            guard !Task.isCancelled, clock.now < deadline else { return false }
            do { try await clock.sleep(until: min(deadline, clock.now.advanced(by: .milliseconds(10)))) }
            catch { return false }
        }
        return true
    }
}

extension DailyTokenTests {
    func testOversizeTitleIndexSkipsAcrossRefreshesAndResumesAfterNewline() async throws {
        let home = try folder(), directory = home.appending(path: "index")
        let valid = #"{"id":"one","thread_name":"First"}"#
        let title = try write(valid + "\n" + String(repeating: "x", count: 4_000_000), in: home, at: ".codex/session_index.jsonl")
        let index = DailyTokenIndex(directory: directory, home: home, environment: [:])
        _ = try await index.refresh { _ in }
        let db = try SQL(directory.appending(path: "daily-tokens.sqlite"))
        try db.run("SELECT skipping,offset,size FROM title_checkpoint") {
            XCTAssertEqual(sqlite3_column_int($0,0), 1)
            XCTAssertEqual(sqlite3_column_int64($0,1), sqlite3_column_int64($0,2))
        }
        try append(#"{"id":"bad","thread_name":"Still the same line"}"# + "\n" + #"{"id":"two","thread_name":"Second"}"#, to: title)
        _ = try await index.refresh { _ in }
        var ids: [String] = []
        try db.run("SELECT id FROM thread_titles ORDER BY id") { ids.append(SQL.text($0,0)) }
        XCTAssertEqual(ids, ["one","two"])
    }

    func testCorruptLastEnvelopePreservesTaskCompletion() async throws {
        for terminator in ["","\n"] {
            let home = try folder(), dir = home.appending(path: "index")
            let text = response("r", day: 5, tokens: 12)
                + #"{"type":"event_msg","timestamp":"2024-05-09T12:34:56Z","payload":{"type":"task_complete"}}"# + "\n"
                + #"{"timestamp":"2024-05-10T12:00:00Z","payload":"# + terminator
            let file = try write(text, in: home, at: ".codex/sessions/rollout-tail.jsonl")
            let index = DailyTokenIndex(directory: dir, home: home, environment: [:])
            _ = try await index.refresh { _ in }
            let service = UsageAnalysisService(index: index, files: UsageFiles(directory: home))
            let detail = try await service.sessionDetail(id: file.path, threshold: 200_000)
            XCTAssertEqual(detail?.summary.end, isoDate("2024-05-09T12:34:56Z"))
        }
    }

    func testTailRepairMatchesCleanIndexIncludingEqualStampsAndLateCorrections() async throws {
        let home = try folder(), incremental = home.appending(path: "incremental")
        func row(_ i: Int, _ second: Int, input: Int = 40_000) -> String {
            let time = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(1_700_000_000 + second)))
            return #"{"type":"assistant","timestamp":"\#(time)","message":{"id":"r\#(String(format: "%04d", i))","usage":{"input_tokens":\#(input),"output_tokens":1}}}"# + "\n"
        }
        let initial = (1...300).map { row($0, $0) }.joined()
        let source = try write(initial, in: home, at: ".claude/projects/p/session.jsonl")
        let index = DailyTokenIndex(directory: incremental, home: home, environment: [:])
        _ = try await index.refresh { _ in }
        let db = try SQL(incremental.appending(path: "daily-tokens.sqlite"), write: true)
        try db.run("CREATE TABLE span_deletions(seq INTEGER)")
        try db.run("CREATE TRIGGER trace_deletes AFTER DELETE ON request_spans BEGIN INSERT INTO span_deletions VALUES(old.seq); END")
        try append(row(301, 300), to: source)
        _ = try await index.refresh { _ in }
        try db.run("SELECT count(*) FROM span_deletions") { XCTAssertEqual(sqlite3_column_int($0,0), 1) }
        try append(row(302, 900) + row(303, 2700) + row(304, 4501), to: source)
        _ = try await index.refresh { _ in }
        try append(row(305, 200) + row(200, 195, input: 60_000), to: source)
        let actual = try await index.refresh { _ in }
        let clean = home.appending(path: "clean")
        let expected = try await DailyTokenIndex(directory: clean, home: home, environment: [:]).refresh { _ in }
        XCTAssertEqual(actual.days, expected.days)
        try db.run("ATTACH DATABASE ? AS clean", [.text(clean.appending(path: "daily-tokens.sqlite").path)])
        for (table, fields) in [("requests","*"), ("request_spans","*"),
                                ("sources","request_start,request_end,opening_context,active_duration")] {
            for (lhs, rhs) in [("main","clean"),("clean","main")] {
                try db.run("SELECT count(*) FROM (SELECT \(fields) FROM \(lhs).\(table) EXCEPT SELECT \(fields) FROM \(rhs).\(table))") {
                    XCTAssertEqual(sqlite3_column_int($0,0), 0, table)
                }
            }
        }
    }

    func testRefreshPairsExternalCommitWithItsCalendar() async throws {
        let home = try folder(), directory = home.appending(path: "index")
        try write(response("first", day: 5, tokens: 9), in: home, at: ".codex/sessions/rollout-one.jsonl")
        let index = DailyTokenIndex(directory: directory, home: home, environment: [:])
        let before = try await index.refresh { _ in }
        let after = try await index.refresh { _ in
            let db = try! SQL(directory.appending(path: "daily-tokens.sqlite"), write: true)
            try! db.run("UPDATE requests SET tokens=18 WHERE key='first'")
        }
        XCTAssertGreaterThan(after.revision, before.revision)
        XCTAssertEqual(after.days["2024-05-05"]?[.codex], 18)
    }
}

extension DailyTokenTests {
    func testKimiAppendNormalizesClockUnitsSkipsBadRecordsAndAdvancesCheckpoint() async throws {
        let home = try folder(), directory = home.appending(path: "index")
        let seconds = Int64(try XCTUnwrap(isoDate(stamp(10))).timeIntervalSince1970)
        func row(_ id: String, _ timestamp: Int64) -> String {
            #"{"timestamp":\#(timestamp),"message":{"type":"StatusUpdate","payload":{"message_id":"\#(id)","token_usage":{"output":7}}}}"# + "\n"
        }
        let log = try write(row("seconds", seconds), in: home, at: ".kimi/sessions/s/wire.jsonl")
        let index = DailyTokenIndex(directory: directory, home: home, environment: [:])
        _ = try await index.refresh { _ in }
        try append(row("milliseconds", (seconds + 900) * 1_000) + row("bad", .max)
                   + row("microseconds", (seconds + 1800) * 1_000_000), to: log)
        let imported = try await index.refresh { _ in }
        XCTAssertEqual(imported.unreadable, 1)
        XCTAssertEqual(imported.days, ["2024-05-10": [.kimi: 21]])
        let repeated = try await index.refresh { _ in }
        XCTAssertEqual(repeated.unreadable, 0)
        XCTAssertEqual(repeated.days, imported.days)
        let db = try SQL(directory.appending(path: "daily-tokens.sqlite"))
        try db.run("SELECT count(*),min(first),max(last) FROM request_spans") {
            XCTAssertEqual(sqlite3_column_int($0, 0), 3)
            XCTAssertEqual(sqlite3_column_int64($0, 1), seconds)
            XCTAssertEqual(sqlite3_column_int64($0, 2), seconds + 1800)
        }
        try db.run("SELECT offset,size FROM sources") { XCTAssertEqual(sqlite3_column_int64($0, 0), sqlite3_column_int64($0, 1)) }
        for invalid in [Double.infinity, -.infinity, Double.greatestFiniteMagnitude, Double(seconds) * 1_000_000] {
            XCTAssertThrowsError(try SQL.spanRange(at: invalid))
        }
    }

    func testStoredInvalidClockIsRepairedWithoutSourceFile() async throws {
        let home = try folder(), directory = home.appending(path: "index")
        let file = try write(response("recover", day: 10, tokens: 11) + response("invalid", day: 11, tokens: 7),
                             in: home, at: ".codex/sessions/rollout-v7.jsonl")
        let index = DailyTokenIndex(directory: directory, home: home, environment: [:])
        _ = try await index.refresh { _ in }
        let db = try SQL(directory.appending(path: "daily-tokens.sqlite"), write: true)
        try db.run("UPDATE samples SET stamp=CASE WHEN key='recover' THEN stamp*1000000 ELSE 1e100 END")
        try db.run("UPDATE requests SET stamp=(SELECT stamp FROM samples WHERE key=requests.key)")
        try db.run("UPDATE sources SET end=1e100,metadata=json_set(metadata,'$.end',1e100)")
        try db.run("PRAGMA user_version=7")
        try FileManager.default.removeItem(at: file)
        let repaired = try await index.refresh { _ in }
        XCTAssertEqual(repaired.unreadable, 1)
        XCTAssertEqual(repaired.days, ["2024-05-10": [.codex: 11]])
        try db.run("SELECT end,request_end,json_extract(metadata,'$.end') FROM sources") {
            let stamp = try XCTUnwrap(isoDate(self.stamp(10))).timeIntervalSince1970
            for column: Int32 in 0...2 { XCTAssertEqual(sqlite3_column_double($0, column), stamp) }
        }
    }

    func testLockedSourceKeepsPendingDetailsUntilRetry() async throws {
        let home = try folder(), directory = home.appending(path: "index")
        let file = try write("", in: home, at: ".local/share/opencode/opencode.db")
        let source = try SQL(file, write: true)
        try source.run("CREATE TABLE message(id TEXT,time_created INTEGER,data TEXT)")
        let data = #"{"role":"assistant","modelID":"known","tokens":{"input":5,"output":2}}"#
        try source.run("INSERT INTO message VALUES('original',unixepoch(?)*1000,?)", [.text(stamp(10)), .text(data)])
        let index = DailyTokenIndex(directory: directory, home: home, environment: [:])
        let original = try await index.refresh { _ in }
        let db = try SQL(directory.appending(path: "daily-tokens.sqlite"), write: true)
        try db.run("UPDATE sources SET size=?", [.integer(TokenReread.details)])
        try source.run("BEGIN EXCLUSIVE")
        defer { try? source.run("ROLLBACK") }
        try source.run("INSERT INTO message VALUES('appended',unixepoch(?)*1000000,?)", [.text(stamp(10)), .text(data)])
        let locked = try await index.refresh { _ in }
        XCTAssertEqual(locked.unreadable, 1)
        XCTAssertEqual(locked.days, original.days)
        try db.run("SELECT size,model,input,output,detailed FROM sources JOIN sample_details ON file_id=id") {
            XCTAssertEqual(sqlite3_column_int64($0, 0), TokenReread.details)
            XCTAssertEqual(SQL.text($0, 1), "known")
            XCTAssertEqual(sqlite3_column_int($0, 2), 5)
            XCTAssertEqual(sqlite3_column_int($0, 3), 2)
            XCTAssertEqual(sqlite3_column_int($0, 4), 1)
        }
        try source.run("COMMIT")
        let retry = try await index.refresh { _ in }
        XCTAssertEqual(retry.unreadable, 0)
        XCTAssertEqual(retry.days, ["2024-05-10": [.opencode: 14]])
        try db.run("SELECT min(size),count(*),sum(detailed) FROM sources JOIN sample_details ON id=file_id") {
            XCTAssertGreaterThan(sqlite3_column_int64($0, 0), 0)
            XCTAssertEqual(sqlite3_column_int($0, 1), 2)
            XCTAssertEqual(sqlite3_column_int($0, 2), 2)
        }
    }

    func testPartialJSONTailPreservesDetailsUntilCorruptionIsConfirmed() async throws {
        let home = try folder(), directory = home.appending(path: "index")
        let record = #"{"type":"assistant","timestamp":"2024-05-10T12:00:00Z","message":{"id":"m","model":"known","usage":{"input_tokens":5,"output_tokens":2}}}"#
        let url = try write(record, in: home, at: ".claude/projects/demo/session.jsonl")
        let index = DailyTokenIndex(directory: directory, home: home, environment: [:])
        let original = try await index.refresh { _ in }
        let db = try SQL(directory.appending(path: "daily-tokens.sqlite"), write: true)
        try db.run("UPDATE sources SET size=?", [.integer(TokenReread.details)])
        try Data("{broken".utf8).write(to: url)
        let partial = try await index.refresh { _ in }
        XCTAssertEqual(partial.unreadable, 1)
        XCTAssertEqual(partial.days, original.days)
        try db.run("SELECT count(*) FROM requests JOIN sources ON file_id=id WHERE size=? AND detailed AND model='known'",
                   [.integer(TokenReread.details)]) { XCTAssertEqual(sqlite3_column_int($0, 0), 1) }
        try append("\n", to: url)
        let damaged = try await index.refresh { _ in }
        XCTAssertEqual(damaged.unreadable, 1)
        XCTAssertEqual(damaged.days, original.days)
        try db.run("SELECT count(*) FROM requests JOIN sources ON file_id=id WHERE size=? AND detailed=0",
                   [.integer(TokenReread.totals)]) { XCTAssertEqual(sqlite3_column_int($0, 0), 1) }
    }

    func testCancelledLogReadAndValidationKeepPendingDetails() async throws {
        let home = try folder(), directory = home.appending(path: "index")
        let line = #"{"type":"assistant","timestamp":"2024-05-10T12:00:00Z","message":{"id":"m","model":"known","usage":{"input_tokens":5,"output_tokens":2}}}"# + "\n"
        let url = try write(line, in: home, at: ".claude/projects/demo/session.jsonl")
        let file = try XCTUnwrap(TokenFile.inspect(url, input: .claude, database: false))
        let index = DailyTokenIndex(directory: directory, home: home, environment: [:])
        _ = try await index.refresh { _ in }
        let db = try SQL(directory.appending(path: "daily-tokens.sqlite"), write: true)
        try db.run("UPDATE sources SET size=?", [.integer(TokenReread.details)])
        try await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            let parser = TokenLogParser(file: file, legacyTotal: 0)
            XCTAssertThrowsError(try parser.read(file, startingAt: 0)) { XCTAssertTrue($0 is CancellationError) }
            XCTAssertThrowsError(try TokenLogParser.validJSONLines(file)) { XCTAssertTrue($0 is CancellationError) }
        }.value
        let pass = Task {
            try await index.refresh { _ in withUnsafeCurrentTask { $0?.cancel() } }
        }
        do { _ = try await pass.value; XCTFail("Refresh should throw on cancellation") }
        catch is CancellationError {}
        try db.run("SELECT count(*) FROM sources JOIN requests ON file_id=id WHERE size=? AND detailed AND model='known'",
                   [.integer(TokenReread.details)]) { XCTAssertEqual(sqlite3_column_int($0, 0), 1) }
        let retry = try await index.refresh { _ in }
        XCTAssertEqual(retry.unreadable, 0)
        try db.run("SELECT count(*) FROM sources WHERE size>=0") { XCTAssertEqual(sqlite3_column_int($0, 0), 1) }
    }
}

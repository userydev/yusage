import Foundation
import SQLite3
import XCTest
@testable import YUsageCore

final class UsageAnalysisTests: XCTestCase {
    private var utc: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func day(_ number: Int) -> Date {
        utc.date(from: DateComponents(year: 2024, month: 5, day: number))!
    }

    private func folder() throws -> URL {
        let tmp = ProcessInfo.processInfo.environment["TMPDIR"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory
        let home = tmp.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: home) }
        // Match the index's physical source paths when fixtures seed older databases.
        let path = try home.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath ?? home.path
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private func write(_ content: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(content.utf8).write(to: file)
    }

    private func fixture(_ home: URL, _ name: String, _ path: String) throws {
        let file = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures/dashboard"))
        try write(try String(contentsOf: file, encoding: .utf8)
            .replacingOccurrences(of: "__MAIN__", with: home.appending(path: "checkout/pkg").path)
            .replacingOccurrences(of: "__TREE__", with: home.appending(path: "linked/pkg").path), to: home.appending(path: path))
    }

    private func setup(_ home: URL) throws -> (DailyTokenIndex, UsageAnalysisService) {
        try write("[remote \"origin\"]\n url = git@example.test:org/Repo.git\n", to: home.appending(path: "checkout/.git/config"))
        try write("../..\n", to: home.appending(path: "checkout/.git/worktrees/topic/commondir"))
        try write("gitdir: ../checkout/.git/worktrees/topic\n", to: home.appending(path: "linked/.git"))
        try fixture(home, "codex.jsonl", ".codex/sessions/rollout-main.jsonl")
        try fixture(home, "claude.jsonl", ".claude/projects/m/parent.jsonl")
        try fixture(home, "child.jsonl", ".claude/projects/m/parent/subagents/child.jsonl")
        try write("{\"id\":\"thread-1\",\"thread_name\":\"Script\"}\n", to: home.appending(path: ".codex/session_index.jsonl"))
        try fixture(home, "antigravity.jsonl", ".gemini/antigravity-cli/brain/a/.system_generated/logs/transcript.jsonl")
        try fixture(home, "kimi.jsonl", ".kimi/sessions/a/wire.jsonl")
        let encoded = home.appending(path: "checkout/pkg").path.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        try fixture(home, "grok.json", ".grok/sessions/\(encoded)/g/usage.json")
        let index = DailyTokenIndex(directory: home.appending(path: "index"), home: home, environment: [:])
        return (index, UsageAnalysisService(index: index, files: UsageFiles(directory: home)))
    }

    private func query() -> UsageAnalysisQuery {
        var q = UsageAnalysisQuery()
        q.calendar = utc
        q.interval = DateInterval(start: day(5), end: day(9))
        q.longContextThreshold = 100_000
        return q
    }

    func testProjectForDeletedDirectoriesPrunedWorktreesAndLocalClones() throws {
        let home = try folder()
        let main = home.appending(path: "example-dev", directoryHint: .isDirectory)
        try write("[remote \"origin\"]\n url = git@example.test:team/example.git\n", to: main.appending(path: ".git/config"))
        let linked = home.appending(path: "example-main", directoryHint: .isDirectory)
        try write("gitdir: ../example-dev/.git/worktrees/pruned", to: linked.appending(path: ".git"))
        let stale = home.appending(path: "older")
        try write("gitdir: ../example-main/.git/worktrees/also-pruned", to: stale.appending(path: ".git"))
        let clone = home.appending(path: "local-clone")
        try write("[remote \"origin\"]\n url = ../example-main\n", to: clone.appending(path: ".git/config"))
        let missingTree = linked.appending(path: ".claude/worktrees/deleted")
        var projects = TokenProjects()
        for (cwd, tree) in [(main.appending(path: "deleted/sub"), main), (stale, stale),
                            (missingTree.appending(path: "pkg"), missingTree), (clone, clone)] {
            let project = projects.resolve(cwd.path)
            XCTAssertEqual(project.name, "example", cwd.path)
            let worktree = project.worktree.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
            XCTAssertEqual(worktree, tree.standardizedFileURL.path)
        }
        let orphan = home.appending(path: "remaining-link")
        try write("gitdir: ../removed-repo/.git/worktrees/pruned", to: orphan.appending(path: ".git"))
        XCTAssertEqual(projects.resolve(orphan.path).name, "removed-repo")
        XCTAssertNil(projects.resolve("/\(UUID().uuidString)/not-a-repository").name)
    }

    func testActiveDurationAndExistingV5Backfill() async throws {
        let home = try folder(), (index, service) = try setup(home)
        let file = home.appending(path: ".claude/projects/m/activity.jsonl")
        let stamps = ["2024-05-05T00:00:00Z", "2024-05-05T00:01:00Z", "2024-05-05T00:31:00Z",
                      "2024-05-05T01:01:01Z", "2024-05-07T03:00:00Z", "2024-05-07T03:02:00Z"]
        let cwd = home.appending(path: "linked/.claude/worktrees/pruned/pkg").path
        let rows = stamps.enumerated().map { i, stamp in
            #"{"type":"assistant","timestamp":"\#(stamp)","cwd":"\#(cwd)","message":{"id":"active-\#(i)","usage":{"input_tokens":2,"output_tokens":1}}}"#
        }
        try write((rows + [rows[1]]).joined(separator: "\n"), to: file)
        _ = try await index.refresh { _ in }
        var q = query()
        q.interval = DateInterval(start: day(7), end: day(8))
        func checkSummary() async throws {
            let report = try await service.analysis(q)
            let s = try XCTUnwrap(report.sessions.first { $0.id == file.path })
            XCTAssertEqual(s.requests, 2)
            XCTAssertEqual(s.activeDuration, 60 + 1800 + 120)
            XCTAssertEqual(s.start, day(5))
            XCTAssertEqual(s.end, day(7).addingTimeInterval(3 * 3600 + 120))
            XCTAssertEqual(s.project, "Repo")
            let detail = try await service.sessionDetail(id: s.id, threshold: q.longContextThreshold)
            XCTAssertEqual(detail?.summary.requests, 6)
            XCTAssertEqual(detail?.summary.activeDuration, s.activeDuration)
        }
        try await checkSummary()
        let db = try SQL(home.appending(path: "index/daily-tokens.sqlite"), write: true)
        try db.run("PRAGMA user_version=5")
        try db.run("ALTER TABLE sources DROP COLUMN active_duration")
        try db.run("UPDATE sources SET project='stale-alias' WHERE path=?", [.text(file.path)])
        try await checkSummary()
    }

    func testCompactionAndContextEligibilitySurviveMigrationAndRangeFilters() async throws {
        let home = try folder()
        let file = home.appending(path: ".claude/projects/test/session.jsonl")
        // Fresh input would qualify as a rebuild unless the same request follows compaction.
        let contexts = [500_000, 200_000, 120_000, 2_000_001, 200_001, 2_000_000, 1_500_000]
        let rows = contexts.enumerated().map { i, size in
            let input = (i == 4 || i == 5) ? 1 : size
            return #"{"type":"assistant","timestamp":"2024-05-06T00:00:0\#(i)Z","message":{"id":"r\#(i)","usage":{"input_tokens":\#(input),"cache_read_input_tokens":\#(size-input),"output_tokens":1}}}"#
        }
        try write(rows.joined(separator: "\n"), to: file)
        let index = DailyTokenIndex(directory: home.appending(path: "index"), home: home, environment: [:])
        let service = UsageAnalysisService(index: index, files: UsageFiles(directory: home))
        _ = try await index.refresh { _ in }
        var q = query()
        q.longContextThreshold = 200_000
        let r = try await service.analysis(q)
        let s = try XCTUnwrap(r.sessions.first)
        let valid = contexts.filter { $0 <= 2_000_000 }
        XCTAssertEqual(r.totals.amount.tokens, Int64(contexts.reduce(0,+) + contexts.count))
        XCTAssertEqual(s.contextRequests, valid.count)
        XCTAssertEqual(s.peakContext, 2_000_000)
        XCTAssertEqual(r.totals.averageContext, Double(valid.reduce(0,+)) / Double(valid.count))
        XCTAssertEqual(s.averageContext, r.totals.averageContext)
        XCTAssertEqual(r.buckets.first { $0.sessions > 0 }?.averageContext, s.averageContext)
        XCTAssertEqual(r.contextBins.map(\.amount.tokens).reduce(0,+), Int64(valid.reduce(0,+) + valid.count))
        XCTAssertEqual(r.causes[.normal]?.tokens, 200_001 + 2_000_002)
        XCTAssertEqual(r.causes[.cacheRebuild]?.tokens, 120_001 + 1_500_001)
        XCTAssertEqual(r.totals.overThreshold.tokens, 500_001 + 200_002 + 2_000_001 + 1_500_001)
        XCTAssertEqual(s.overThreshold, r.totals.overThreshold)
        let detail = try await service.sessionDetail(id: s.id, threshold: q.longContextThreshold)
        XCTAssertEqual(detail?.points.map(\.index), [1, 2, 3, 5, 6, 7])
        XCTAssertEqual(detail?.points.filter(\.compaction).map(\.index), [2])
        XCTAssertEqual(detail?.points.filter(\.cacheRebuild).map(\.index), [3, 7])

        // A v5 database may have marked the drop as a rebuild. Querying only the
        // lower request still uses its predecessor outside the displayed interval.
        let db = try SQL(home.appending(path: "index/daily-tokens.sqlite"), write: true)
        try db.run("UPDATE requests SET rebuild=1 WHERE context=200000")
        try db.run("PRAGMA user_version=5")
        q.interval = DateInterval(start: day(6).addingTimeInterval(1), duration: 1)
        let slice = try await service.analysis(q)
        XCTAssertEqual(slice.totals.requests, 1)
        XCTAssertEqual(slice.causes[.normal]?.tokens, 200_001)
        XCTAssertNil(slice.causes[.cacheRebuild])
    }

    func testGrokTurnTotalsCountAsUsageWithoutContextOrHealthyContextAdvice() async throws {
        let (index, service) = try setup(try folder())
        _ = try await index.refresh { _ in }
        var q = query()
        q.agent = .grok
        let r = try await service.analysis(q)
        let s = try XCTUnwrap(r.sessions.first)
        XCTAssertGreaterThan(s.requests, 0)
        XCTAssertEqual(r.causes, [.normal: r.totals.amount])
        XCTAssertEqual(r.totals.contextRequests, 0)
        XCTAssertEqual(s.contextRequests, 0)
        XCTAssertEqual(s.peakContext, 0)
        XCTAssertNil(s.openingContext)
        XCTAssertTrue(r.contextBins.allSatisfy { $0.amount.tokens == 0 })
        XCTAssertEqual(r.totals.overThreshold.tokens, 0)
        let detail = try await service.sessionDetail(id: s.id, threshold: 1)
        XCTAssertEqual(detail?.points.count, 0)
        XCTAssertTrue(UsageInsights.make(report: r, metric: .tokens, cycles: [], now: day(9)).isEmpty)
    }

    func testLogsMetadataDedupAmountsAndDetails() async throws {
        let home = try folder(), (index, service) = try setup(home)
        let snap = try await index.refresh { _ in }
        XCTAssertEqual(snap.unreadable, 0)
        let report = try await service.analysis(query())
        XCTAssertEqual(report.totals.requests, 10)
        XCTAssertEqual(report.totals.sessions, 6)
        XCTAssertEqual(report.totals.requestsWithoutDetails, 1)
        XCTAssertEqual(report.totals.amountWithoutDetails.tokens, 4)
        XCTAssertEqual(report.totals.amount.tokens - report.totals.amount.pricedTokens, 4 + 48 + 14 + 3)
        XCTAssertEqual(report.totals.amount.tokens, snap.days.values.flatMap(\.values).reduce(0,+))
        XCTAssertEqual(report.causes[.cacheRebuild]?.tokens, 200_011)
        XCTAssertEqual(report.causes[.longContext]?.tokens, 200_017)
        XCTAssertEqual(report.causes[.subagent]?.tokens, 250_040 + 250_002)
        XCTAssertEqual(report.totals.longContextSessions, 2)
        let codex = try XCTUnwrap(report.sessions.first { $0.agent == .codex })
        XCTAssertEqual(codex.kind, .script)
        XCTAssertEqual(codex.title, "Script")
        XCTAssertEqual(codex.model, "gpt-6.2-sol")
        XCTAssertEqual(codex.firstOverThreshold, 2)
        XCTAssertEqual(codex.compactions, 1)
        XCTAssertNil(codex.resumeCommand)
        XCTAssertEqual(codex.contextSketch, [100_000,200_001,100_000])
        let detail = try await service.sessionDetail(id: codex.id, threshold: 100_000)
        XCTAssertEqual(detail?.summary, codex)
        XCTAssertEqual(detail?.tokenTypes.uncachedInput.tokens, 159001)
        XCTAssertEqual(detail?.tokenTypes.cacheRead.tokens, 141000)
        XCTAssertEqual(detail?.tokenTypes.cacheWrite.tokens, 100000)
        XCTAssertEqual(detail?.tokenTypes.output.tokens, 28)
        XCTAssertEqual(detail?.unclassifiedTokens, 4)
        XCTAssertEqual(detail?.largestUncachedInput?.index, 2)
        XCTAssertEqual(detail?.largestUncachedInput?.uncached, 99001)
        XCTAssertEqual(detail?.largestUncachedInput?.date, day(6).addingTimeInterval(3600))
        var partial = query()
        partial.interval = DateInterval(start: day(6), end: day(6).addingTimeInterval(3601))
        let slice = try await service.analysis(partial)
        let match = try XCTUnwrap(slice.sessions.first { $0.id == codex.id })
        XCTAssertEqual(match.latestRequest, day(6).addingTimeInterval(3600))
        XCTAssertLessThan(try XCTUnwrap(match.latestRequest), match.end)
        XCTAssertEqual(match.amount.tokens, 200011)
        XCTAssertEqual(detail?.points.filter(\.cacheRebuild).map(\.index), [2])
        let main = try XCTUnwrap(report.sessions.first { $0.title == "Chosen" })
        XCTAssertEqual(main.start, day(4).addingTimeInterval(12*3600))
        XCTAssertNil(main.resumeCommand)
        XCTAssertEqual(main.subagentsSpawned, 1)
        let child = try XCTUnwrap(report.sessions.first { $0.kind == .subagent })
        XCTAssertEqual(child.parentSessionID, "parent")
        XCTAssertNil(child.resumeCommand)
        XCTAssertEqual(child.requests, 2)
        XCTAssertEqual(child.cacheRebuilds, 1)
        XCTAssertEqual(report.projects.first?.project, "Repo")
        XCTAssertEqual(report.projects.first?.worktrees, 2)
        let db = try SQL(home.appending(path: "index/daily-tokens.sqlite"))
        var values: [String: [Int]] = [:]
        try db.run("SELECT key,input,read,write,output FROM requests") { r in
            values[SQL.text(r,0)] = (1...4).map { Int(sqlite3_column_int64(r,Int32($0))) }
        }
        XCTAssertEqual(values["r1"], [10_000,90_000,0,10])
        XCTAssertEqual(values["r2"], [99001,1000,100000,10])
        XCTAssertEqual(values["g/1"], [28,10,2,8])
        XCTAssertEqual(values["a/1"], [10,20,3,4])
        XCTAssertEqual(values["k"], [2,3,4,5])
    }

    func testFacetScopesBinsComparisonAndLocalBuckets() async throws {
        let (index, service) = try setup(try folder())
        _ = try await index.refresh { _ in }
        var q = query()
        q.previous = DateInterval(start: day(1), end: day(5))
        let all = try await service.analysis(q)
        XCTAssertEqual(all.buckets.map(\.start), (5..<9).map(day))
        XCTAssertEqual(all.buckets.map(\.sessions), [1,6,1,0])
        XCTAssertEqual(all.previousBuckets.count, 4)
        XCTAssertFalse(all.previousComplete)
        XCTAssertEqual(all.totals.activeDays, 3)
        XCTAssertEqual(all.contextBins.map(\.lower), [0,50000,100000,200000,400000,600000])
        XCTAssertEqual(all.rhythm.count, 7)
        XCTAssertEqual(all.rhythm[6][23].tokens, 100010)
        XCTAssertEqual(all.rhythm[0][1].tokens, 200011)
        q.unit = .week
        q.agent = .codex
        q.model = "gpt-6.2-sol"
        q.project = "Repo"
        q.previous = DateInterval(start: day(6), end: day(7))
        let filtered = try await service.analysis(q)
        XCTAssertEqual(filtered.buckets.map(\.start), [utc.date(byAdding: .day, value: -6, to: day(5))!,day(6)])
        XCTAssertEqual(filtered.totals.requests, 3)
        XCTAssertEqual(filtered.previousTotals?.requests, 2)
        XCTAssertTrue(filtered.previousComplete)
        XCTAssertEqual(filtered.agents.first { $0.agent == .codex }?.models.map(\.model), ["gpt-6.2-sol","codex-auto-review"])
        XCTAssertEqual(filtered.agents.first { $0.agent == .claude }?.models, [])
        XCTAssertEqual(filtered.agents.first { $0.agent == .codex }?.previous, filtered.previousTotals?.amount)
        q.model = nil
        q.project = ""
        let none = try await service.analysis(q)
        XCTAssertEqual(none.totals.requests, 0)
        XCTAssertEqual(none.projects.map(\.project), ["Repo"])
        XCTAssertEqual(none.agents.first { $0.agent == .antigravity }?.amount.tokens, 37)
        q.agent = nil
        let absent = try await service.analysis(q)
        XCTAssertEqual(absent.totals.requests, 2)
        q.project = nil
        q.calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        q.unit = .day
        let pacific = try await service.analysis(q)
        XCTAssertEqual(pacific.rhythm[6][18].tokens, 200011)
    }

    func testAppendKeepsModelAndRenamedThreadAndWholeSessionBounds() async throws {
        let home = try folder(), (index, service) = try setup(home)
        _ = try await index.refresh { _ in }
        let file = home.appending(path: ".codex/sessions/rollout-main.jsonl")
        func append(_ data: String, _ url: URL) throws {
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(data.utf8))
        }
        try append("""
            {"type":"token_usage_record","timestamp":"2024-05-07T00:01:00Z","payload":{"response_id":"r5","usage":{"total_tokens":12}}}
            {"type":"event_msg","timestamp":"2024-05-08T00:00:00Z","payload":{"type":"task_complete"}}

            """, file)
        try append(#"{"id":"thread-1","thread_name":"Renamed"}"#, home.appending(path: ".codex/session_index.jsonl"))
        let sub = """
            {"type":"session_meta","timestamp":"2024-05-06T00:00:00Z","payload":{"id":"child","source":{"subagent":{"thread_spawn":{"parent_thread_id":"thread-1"}}},"thread_source":"subagent"}}
            {"type":"token_usage_record","timestamp":"2024-05-06T01:00:00Z","payload":{"response_id":"c2","usage":{"total_tokens":1}}}
            """
        try write(sub, to: home.appending(path: ".codex/sessions/rollout-child.jsonl"))
        _ = try await index.refresh { _ in }
        var q = query()
        q.model = "codex-auto-review"
        q.interval = DateInterval(start: day(7).addingTimeInterval(30), duration: 120)
        let filtered = try await service.analysis(q)
        let session = try XCTUnwrap(filtered.sessions.first)
        XCTAssertEqual(session.requests, 1)
        XCTAssertEqual(session.title, "Renamed")
        XCTAssertEqual(session.start, day(5).addingTimeInterval(22*3600))
        XCTAssertEqual(session.end, day(8))
        let all = try await service.analysis(query())
        let child = try XCTUnwrap(all.sessions.first { $0.agent == .codex && $0.kind == .subagent })
        XCTAssertEqual(child.parentSessionID, "thread-1")
        XCTAssertNil(child.resumeCommand)
        let titles = home.appending(path: ".codex/session_index.jsonl")
        try write("{\"id\":\"thread-1\",\"thread_name\":\"Rewritten\"}\n" + String(repeating: " ", count: 256), to: titles)
        _ = try await index.refresh { _ in }
        let renamed = try await service.analysis(q)
        XCTAssertEqual(renamed.sessions.first?.title, "Rewritten")
    }

    func testThresholdInsideSpanAndDetailSampling() async throws {
        let home = try folder(), directory = home.appending(path: "index")
        let file = home.appending(path: ".claude/projects/a/long.jsonl")
        var json = ""
        for i in 1...501 {
            let input = i == 253 ? 80_010 : 1
            let read = i == 247 ? 120_000 : (i == 251 || i == 253 ? 0 : 80_000 + i)
            json += """
                {"type":"assistant","timestamp":"2024-05-06T00:00:00Z","message":{"id":"m\(String(format: "%04d", i))","usage":{"input_tokens":\(input),"cache_read_input_tokens":\(read),"output_tokens":2}}}

                """
        }
        try write(json, to: file)
        let index = DailyTokenIndex(directory: directory, home: home, environment: [:])
        _ = try await index.refresh { _ in }
        let service = UsageAnalysisService(index: index, files: UsageFiles(directory: home))
        var q = query()
        q.longContextThreshold = 80_200
        let report = try await service.analysis(q)
        let session = try XCTUnwrap(report.sessions.first)
        XCTAssertEqual(session.firstOverThreshold, 200)
        XCTAssertEqual(session.compactions, 1)
        XCTAssertEqual(session.contextSketch.count, 48)
        XCTAssertEqual(session.contextSketch.last, 80_502)
        XCTAssertEqual(session.contextSketch.max(), 120_001)
        let detail = try await service.sessionDetail(id: session.id, threshold: q.longContextThreshold)
        XCTAssertEqual(detail?.summary, session)
        XCTAssertEqual(detail?.points.count, 400)
        XCTAssertEqual(detail?.points.first { $0.context == session.peakContext }?.index, 247)
        XCTAssertEqual(detail?.points.filter(\.compaction).map(\.index), [251])
        XCTAssertEqual(detail?.points.filter(\.cacheRebuild).map(\.index), [253])
    }

    func testSaturatedEventSampleKeepsBothOrdinaryAndEventPeaks() async throws {
        let home = try folder()
        let index = DailyTokenIndex(directory: home.appending(path: "index"), home: home, environment: [:])
        let service = UsageAnalysisService(index: index, files: UsageFiles(directory: home))
        let peaks = [1, 247]
        for peak in peaks {
            let file = home.appending(path: ".claude/projects/a/peak-\(peak).jsonl")
            let lines = (1...501).map { i in
                let id = "\(peak)-" + String(format: "%04d", i)
                let size = i == peak ? 120_000 : 80_000
                return #"{"type":"assistant","timestamp":"2024-05-06T00:00:00Z","message":{"id":"\#(id)","usage":{"input_tokens":\#(size),"output_tokens":2}}}"#
            }
            try write(lines.joined(separator: "\n"), to: file)
        }
        _ = try await index.refresh { _ in }
        for peak in peaks {
            let id = home.appending(path: ".claude/projects/a/peak-\(peak).jsonl").path
            let result = try await service.sessionDetail(id: id, threshold: 200_000)
            let detail = try XCTUnwrap(result)
            XCTAssertEqual(detail.points.count, 400)
            XCTAssertEqual(detail.points.filter { $0.context == detail.summary.peakContext }.map(\.index), [peak])
            XCTAssertEqual(detail.points.filter(\.cacheRebuild).count, peak == 1 ? 399 : 400)
            XCTAssertEqual(detail.points.map(\.index), detail.points.map(\.index).sorted())
        }
    }

    func testReportDuringFirstRefreshAndStoredQuotaHistory() async throws {
        let home = try folder(), (index, service) = try setup(home)
        let q = query()
        _ = try await index.refresh { snapshot in
            if snapshot.indexed == 0 {
                do {
                    let partial = try await service.analysis(q)
                    XCTAssertEqual(partial.indexing, [.codex, .claude, .kimi, .antigravity, .grok])
                    XCTAssertEqual(partial.buckets.count, 4)
                } catch { XCTFail("Partial report: \(error)") }
            }
        }
        let complete = try await service.analysis(q)
        XCTAssertTrue(complete.indexing.isEmpty)
        XCTAssertEqual(Set(complete.agents.map(\.agent)), Set(Agent.displayedAgents))
        try fixture(home, "claude.jsonl", ".claude/projects/m/another.jsonl")
        _ = try await index.refresh { snapshot in
            if snapshot.indexed == 0 {
                let subsequent = try? await service.analysis(q)
                XCTAssertEqual(subsequent?.indexing, [])
            }
        }
        let missing = try await service.quotaCycles()
        XCTAssertTrue(missing.isEmpty)
        var ledger = QuotaLedger()
        let window = try XCTUnwrap(QuotaWindow(used: 99.5, resetAt: day(9)))
        let reading = QuotaReading(agent: .codex, account: "local", source: .codexAppServer, capturedAt: day(6),
                                   groups: [.init(id: "general", name: "General", windows: [.week: window])])
        _ = ledger.record(reading, now: day(6))
        try JSONEncoder().encode(ledger).write(to: home.appending(path: "quota.json"))
        let cycles = try await service.quotaCycles()
        XCTAssertEqual(cycles, ledger.quotaCycles())
        XCTAssertEqual(cycles.first?.reachedLimitAt, day(6))
        let repeated = try await service.quotaCycles()
        XCTAssertEqual(repeated, cycles)
        let ledgerURL = home.appending(path: "quota.json")
        try Data("invalid".utf8).write(to: ledgerURL, options: .atomic)
        let invalid = try await service.quotaCycles()
        XCTAssertTrue(invalid.isEmpty)
        try JSONEncoder().encode(ledger).write(to: ledgerURL, options: .atomic)
        let replaced = try await service.quotaCycles()
        XCTAssertEqual(replaced, cycles)
        try FileManager.default.removeItem(at: ledgerURL)
        let removed = try await service.quotaCycles()
        XCTAssertTrue(removed.isEmpty)
    }

    func testV3AndV4AreRebuilt() async throws {
        for version in [3,4] {
            let home = try folder(), (index, service) = try setup(home)
            let dir = home.appending(path: "index")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let db = try SQL(dir.appending(path: "daily-tokens.sqlite"), write: true)
            try db.run("CREATE TABLE samples(file_id INTEGER,key TEXT,stamp REAL,tokens INTEGER,provisional INTEGER)")
            try db.run("INSERT INTO samples VALUES(1,'obsolete',1,999,0)")
            try db.run("CREATE TABLE sources(id INTEGER,path TEXT,agent TEXT)")
            if version == 4 {
                try db.run("CREATE TABLE token_sample_details(obsolete INT)")
                try db.run("CREATE TABLE token_turn_models(obsolete INT)")
            }
            try db.run("PRAGMA user_version=\(version)")
            _ = try await index.refresh { _ in }
            try db.run("PRAGMA user_version") { XCTAssertEqual(Int(sqlite3_column_int($0,0)), SQL.tokenSchemaVersion) }
            try db.run("SELECT count(*) FROM sqlite_master WHERE name IN ('token_sample_details','token_turn_models')") {
                XCTAssertEqual(sqlite3_column_int($0,0), 0)
            }
            let report = try await service.analysis(query())
            XCTAssertEqual(report.totals.requests, 10)
        }
    }

    func testDatabaseAgentDetailsAndUnknownPrices() async throws {
        let home = try folder()
        let cursor = home.appending(path: "Library/Application Support/Cursor/User/globalStorage/state.vscdb")
        try write("", to: cursor)
        let c = try SQL(cursor, write: true)
        try c.run("CREATE TABLE cursorDiskKV(key TEXT,value TEXT)")
        try c.run("""
            INSERT INTO cursorDiskKV VALUES('bubbleId:m','{"type":2,"bubbleId":"m","createdAt":"2024-05-06T00:00:00Z",
            "modelInfo":{"modelName":"auto"},"tokenCount":{"inputTokens":10,"cacheReadTokens":4,"outputTokens":3}}')
            """)
        let opencode = home.appending(path: ".local/share/opencode/opencode.db")
        try write("", to: opencode)
        let o = try SQL(opencode, write: true)
        try o.run("CREATE TABLE message(id TEXT,time_created INTEGER,data TEXT)")
        try o.run("""
            INSERT INTO message VALUES('o',1714953600000,'{"role":"assistant","modelID":"gpt-6.2-sol",
            "tokens":{"input":1,"reasoning":2,"output":3,"cache":{"read":4,"write":5}}}')
            """)
        let index = DailyTokenIndex(directory: home.appending(path: "index"), home: home, environment: [:])
        _ = try await index.refresh { _ in }
        let service = UsageAnalysisService(index: index, files: UsageFiles(directory: home))
        let report = try await service.analysis(query())
        XCTAssertEqual(report.totals.amount.pricedTokens, 15)
        XCTAssertEqual(report.totals.tokenTypes.uncachedInput.tokens, 7)
        XCTAssertEqual(report.totals.tokenTypes.cacheRead.tokens, 8)
        XCTAssertEqual(report.totals.tokenTypes.cacheWrite.tokens, 5)
        XCTAssertEqual(report.totals.tokenTypes.output.tokens, 8)
        XCTAssertEqual(report.totals.amount.cost, (2 + 4*0.1 + 5*2.5 + 5*10)/1e6, accuracy: 1e-12)
        XCTAssertEqual(report.agents.first { $0.agent == .grok }?.amount.tokens, 13)
        let cursorSession = try XCTUnwrap(report.sessions.first { $0.agent == .grok })
        XCTAssertEqual(cursorSession.contextRequests, 1)
        try write(#"{"sessionId":"g","turns":[{"turnNumber":1,"endedAt":"2024-05-06T01:00:00Z","totalTokens":7}]}"#,
                  to: home.appending(path: ".grok/sessions/g/usage.json"))
        _ = try await index.refresh { _ in }
        var sharedQuery = query()
        sharedQuery.agent = .grok
        let shared = try await service.analysis(sharedQuery)
        XCTAssertEqual(shared.totals.amount.tokens, 20)
        XCTAssertEqual(Set(shared.agents.filter { $0.amount.tokens > 0 }.map(\.agent)), [.grok, .opencode])
        XCTAssertEqual(shared.sessions.map(\.agent), [.grok, .grok])
        let detail = try await service.sessionDetail(id: cursorSession.id, threshold: sharedQuery.longContextThreshold)
        XCTAssertEqual(detail?.summary.agent, .grok)
        XCTAssertEqual(detail?.points.count, 1)
        XCTAssertNil(ModelPrices.price(for: "codex-auto-review"))
        XCTAssertNil(ModelPrices.price(for: "auto"))
        XCTAssertNil(ModelPrices.price(for: "claude-opus-4-99"))
        XCTAssertEqual(ModelPrices.price(for: "gpt-6.2-sol", context: 272_001)?.output, 15)
        XCTAssertEqual(ModelPrices.price(for: "gemini-4-carbon", at: Date(timeIntervalSince1970: 1_796_083_200))?.effectiveFrom,
                       Date(timeIntervalSince1970: 1_796_083_200))
        XCTAssertEqual(ModelPrices.price(for: "claude-opus-5-5-20261001")?.input, 4)
        XCTAssertEqual(ModelPrices.price(for: "gemini-4-neon-high")?.cacheRead, 0.15)
    }
}

extension UsageAnalysisTests {
    func testLegacyFilesRemainVisibleThroughoutUpgradeAndRecoverIndividually() async throws {
        let home = try folder()
        let dir = home.appending(path: "index")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let db = try SQL(dir.appending(path: "daily-tokens.sqlite"), write: true)
        try db.run("CREATE TABLE sources(id INTEGER PRIMARY KEY,path TEXT UNIQUE,agent TEXT)")
        try db.run("CREATE TABLE samples(file_id INTEGER,key TEXT,stamp REAL,tokens INTEGER,provisional INTEGER)")
        let names = ["removed", "damaged", "healthy"]
        let stamp = day(6)
        for (i, name) in names.enumerated() {
            let file = home.appending(path: ".claude/projects/demo/\(name).jsonl")
            try db.run("INSERT INTO sources VALUES(?,?,'claude')", [.integer(Int64(i+1)), .text(file.path)])
            try db.run("INSERT INTO samples VALUES(?,?,?,50001,0)", [.integer(Int64(i+1)), .text(name == "healthy" ? "old-healthy-id" : name), .real(stamp.timeIntervalSince1970)])
            let row = #"{"type":"assistant","timestamp":"2024-05-06T00:00:00Z","message":{"id":"\#(name)","usage":{"input_tokens":50000,"output_tokens":1}}}"#
            if name == "healthy" { try write(row, to: file) }
            if name == "damaged" { try write(row.replacingOccurrences(of: name, with: "partial") + "\n{broken\n", to: file) }
        }
        try db.run("PRAGMA user_version=3")
        let index = DailyTokenIndex(directory: dir, home: home, environment: [:])
        let service = UsageAnalysisService(index: index, files: UsageFiles(directory: home))
        let snapshot = try await index.refresh { snapshot in
            XCTAssertEqual(snapshot.days.values.flatMap(\.values).reduce(0,+), 150_003)
        }
        XCTAssertEqual(snapshot.unreadable, 1)
        let report = try await service.analysis(query())
        XCTAssertEqual(report.totals.amount.tokens, 150_003)
        XCTAssertEqual(report.totals.requestsWithoutDetails, 2)
        XCTAssertEqual(report.totals.contextRequests, 1)
        XCTAssertEqual(report.causes[.normal]?.tokens, 50_001)
        let detail = try await service.sessionDetail(id: home.appending(path: ".claude/projects/demo/removed.jsonl").path, threshold: 1)
        XCTAssertNil(detail?.summary.openingContext)
        XCTAssertEqual(detail?.points.count, 0)
        try write(#"{"type":"assistant","timestamp":"2024-05-06T00:00:00Z","message":{"id":"damaged","usage":{"input_tokens":50000,"output_tokens":1}}}"#,
                  to: home.appending(path: ".claude/projects/demo/damaged.jsonl"))
        let recovered = try await index.refresh { _ in }
        XCTAssertEqual(recovered.days, snapshot.days)
        XCTAssertEqual(recovered.unreadable, 0)
        let updated = try await service.analysis(query())
        XCTAssertEqual(updated.totals.requestsWithoutDetails, 1)

        // Later upgrades apply the same per-file policy to sources with cached details.
        try db.run("PRAGMA user_version=6")
        try FileManager.default.removeItem(at: home.appending(path: ".claude/projects/demo/healthy.jsonl"))
        let later = try await index.refresh { _ in }
        let laterReport = try await service.analysis(query())
        XCTAssertEqual(later.days, recovered.days)
        XCTAssertEqual(laterReport.totals.requestsWithoutDetails, 2)
    }

    func testRebuildRequiresPriorReuseAndBothDetails() async throws {
        let home = try folder()
        let file = home.appending(path: ".claude/projects/demo/context.jsonl")
        // The first pair reproduces the review. Later pairs exercise both 50% boundaries,
        // a compaction, and a missing breakdown on either side.
        let parts: [(Int,Int)?] = [(10_000,0), (30_000,10_000), (20_000,20_000), (21_000,19_000),
                                   (60_000,60_000), (40_000,40_000), (40_000,0), nil, (60_000,0)]
        let rows = parts.enumerated().map { i, value in
            let usage = value.map { #""input_tokens":\#($0.0),"cache_read_input_tokens":\#($0.1),"output_tokens":0"# } ?? #""total_tokens":60000"#
            return #"{"type":"assistant","timestamp":"2024-05-06T00:00:0\#(i)Z","message":{"id":"r\#(i)","usage":{\#(usage)}}}"#
        }
        try write(rows.joined(separator: "\n"), to: file)
        let index = DailyTokenIndex(directory: home.appending(path: "idx"), home: home, environment: [:])
        _ = try await index.refresh { _ in }
        let service = UsageAnalysisService(index: index, files: UsageFiles(directory: home))
        let detail = try await service.sessionDetail(id: file.path, threshold: 200_000)
        XCTAssertEqual(detail?.points.filter(\.cacheRebuild).map(\.index), [4,6])
        XCTAssertEqual(detail?.summary.contextRequests, 8)
    }

    func testSameNamedRepositoriesAndEquivalentTransports() async throws {
        let home = try folder()
        let remotes = ["git@EXAMPLE.test:org-a/api.git", "https://example.test/org-a/api/",
                       "ssh://git@example.test/org-b/api.git", "", ""]
        for (i, remote) in remotes.enumerated() {
            let cwd = home.appending(path: "checkout-\(i)/api")
            try write("[remote \"origin\"]\nurl = \(remote)\n", to: cwd.appending(path: ".git/config"))
            try write(#"{"type":"assistant","timestamp":"2024-05-06T00:00:00Z","cwd":"\#(cwd.path)","message":{"id":"r\#(i)","usage":{"input_tokens":5,"output_tokens":0}}}"#,
                      to: home.appending(path: ".claude/projects/demo/\(i).jsonl"))
        }
        let index = DailyTokenIndex(directory: home.appending(path: "idx"), home: home, environment: [:])
        _ = try await index.refresh { _ in }
        let service = UsageAnalysisService(index: index, files: UsageFiles(directory: home))
        var q = query()
        let report = try await service.analysis(q)
        XCTAssertEqual(Set(report.projects.compactMap(\.project)), ["org-a/api","org-b/api","checkout-3/api","checkout-4/api"])
        let a = try XCTUnwrap(report.projects.first { $0.project == "org-a/api" })
        XCTAssertEqual(a.projectKey, "example.test/org-a/api")
        XCTAssertEqual(a.worktrees, 2)
        for filter in [a.projectKey, a.project] {
            q.project = filter
            let filtered = try await service.analysis(q)
            XCTAssertEqual(filtered.totals.requests, 2)
            XCTAssertTrue(filtered.sessions.allSatisfy { $0.projectKey == a.projectKey })
        }
    }

    func testPriceAcrossEffectiveDateAndHaikuPromptTiers() async throws {
        let home = try folder()
        let models = ["gemini-4-argon","gemini-4-carbon","claude-haiku-5-5-20261101"]
        let midnight = Date(timeIntervalSince1970: 1_796_083_200)
        let timestamps = ["2026-11-30T23:59:59Z","2026-12-01T00:00:00Z","2026-12-01T00:00:01Z"]
        for (m, model) in models.enumerated() {
            let rows = timestamps.enumerated().map { i, stamp in
                let input = i == 2 ? 2 : 1
                return #"{"type":"assistant","timestamp":"\#(stamp)","message":{"id":"\#(m)-\#(i)","model":"\#(model)","usage":{"input_tokens":\#(input),"cache_read_input_tokens":99998,"cache_creation_input_tokens":1,"output_tokens":10}}}"#
            }
            try write(rows.joined(separator: "\n"), to: home.appending(path: ".claude/projects/demo/\(m).jsonl"))
        }
        let index = DailyTokenIndex(directory: home.appending(path: "idx"), home: home, environment: [:])
        _ = try await index.refresh { _ in }
        let service = UsageAnalysisService(index: index, files: UsageFiles(directory: home))
        var q = query()
        q.interval = DateInterval(start: midnight.addingTimeInterval(-5), end: midnight.addingTimeInterval(5))
        for model in models {
            q.model = model
            let report = try await service.analysis(q)
            let expected: Double
            if model.hasPrefix("claude") {
                let low = 0.1 + 99998.0*0.01 + 0.125 + 10*0.5
                expected = 2*low + 5*(low + 0.1)
            } else {
                let old = 2 + 99998.0*0.1 + 10*10
                expected = old*5 + 4
            }
            XCTAssertEqual(report.totals.amount.cost, expected/1e6, accuracy: 1e-12)
        }
    }

    func testResumeCommandsRequireCanonicalIDs() async throws {
        let home = try folder(), (index, service) = try setup(home)
        _ = try await index.refresh { _ in }
        let db = try SQL(home.appending(path: "index/daily-tokens.sqlite"), write: true)
        let valid = UUID().uuidString.lowercased()
        for id in [valid, "-" + valid, "--last", valid + " ", "'" + valid, "x" + String(valid.dropFirst())] {
            try db.run("UPDATE sources SET resume_id=? WHERE kind!='subagent'", [.text(id)])
            let report = try await service.analysis(query())
            for s in report.sessions where s.agent == .codex || s.agent == .claude {
                let prefix = s.agent == .codex ? "codex resume " : "claude --resume "
                XCTAssertEqual(s.resumeCommand, id == valid && s.kind != .subagent ? prefix + valid : nil)
            }
        }
    }
}

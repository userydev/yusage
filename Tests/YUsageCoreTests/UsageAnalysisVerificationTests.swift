import Foundation
import SQLite3
import XCTest
@testable import YUsageCore

final class UsageAnalysisVerificationTests: XCTestCase {
    private func directory() throws -> URL {
        let tmp = ProcessInfo.processInfo.environment["TMPDIR"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory
        let url = tmp.appending(path: "YUsage-Verification-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    func testRealIndex() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["YUSAGE_REAL_INDEX"] == "1")
        let directory = try directory()
        let index = DailyTokenIndex(directory: directory)
        let service = UsageAnalysisService(index: index, files: UsageFiles())
        let began = Date()
        let snapshot = try await index.refresh { _ in }
        let indexed = Date()
        var query = UsageAnalysisQuery()
        query.interval = DateInterval(start: Calendar.current.date(byAdding: .day, value: -30, to: indexed)!, end: indexed)
        let report = try await service.analysis(query)
        let elapsed = Date().timeIntervalSince(indexed)
        if let busy = report.sessions.max(by: { $0.requests < $1.requests }) {
            let beganDetail = Date()
            let detail = try await service.sessionDetail(id: busy.id, threshold: query.longContextThreshold)
            print("DETAIL requests=\(detail?.summary.requests ?? 0) points=\(detail?.points.count ?? 0) elapsed=\(Date().timeIntervalSince(beganDetail))s")
            XCTAssertGreaterThanOrEqual(detail?.summary.requests ?? 0, busy.requests)
            XCTAssertLessThanOrEqual(detail?.points.count ?? 0, 400)
        }
        let total = report.totals.amount
        func percent(_ ratio: Double) -> String { String(format: "%.2f%%", ratio * 100) }
        func share(_ amount: UsageAmount) -> String { percent(total.cost == 0 ? 0 : amount.cost / total.cost) }
        print("REAL files=\(snapshot.indexed)/\(snapshot.fileCount) unreadable=\(snapshot.unreadable) index=\(indexed.timeIntervalSince(began))s query=\(elapsed)s")
        print("REAL USD=\(total.cost) tokens=\(total.tokens) priced=\(percent(Double(total.pricedTokens)/Double(max(1,total.tokens)))) requests=\(report.totals.requests) sessions=\(report.totals.sessions) missingDetails=\(report.totals.requestsWithoutDetails)")
        for cause in UsageCause.allCases { print("CAUSE", cause.rawValue, share(report.causes[cause] ?? UsageAmount())) }
        for bin in report.contextBins { print("BIN", bin.lower, share(bin.amount)) }
        for s in report.sessions.prefix(10) { print("SESSION", s.agent.rawValue, s.title ?? "—", s.requests, s.peakContext, share(s.amount)) }
        print("TOP TEN", share(report.sessions.prefix(10).reduce(UsageAmount()) { $0 + $1.amount }))
        for p in report.projects { print("PROJECT", p.project ?? "—", share(p.amount)) }
        let cycles = try await service.quotaCycles()
        for insight in UsageInsights.make(report: report, metric: .cost, cycles: cycles, now: indexed) {
            switch insight.kind {
            case .longestSession(let s): print("INSIGHT longest", s.title ?? "—", s.activeDuration / 3600, "h")
            default: print("INSIGHT", insight.kind)
            }
        }
        let local = UsageCalendarMonth(containing: indexed)
        for bucket in report.buckets where bucket.start >= query.interval.start {
            guard let next = query.calendar.date(byAdding: .day, value: 1, to: bucket.start), next <= indexed else { continue }
            let amounts = (snapshot.days[local.key(bucket.start)] ?? [:]).reduce(into: [Agent: Int64]()) { totals, row in
                totals[row.key.quotaOwner, default: 0] += row.value
            }
            XCTAssertEqual(bucket.byAgent.mapValues(\.tokens), amounts)
        }
        XCTAssertGreaterThan(report.totals.requests, 0)
        XCTAssertEqual(report.buckets.reduce(Int64(0)) { $0 + $1.byAgent.values.reduce(0) { $0 + $1.tokens } }, total.tokens)
    }

    func testYearPerformance() async throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["YUSAGE_BENCHMARK"] == "1")
        let count = env["YUSAGE_BENCH_REQUESTS"].flatMap(Int.init) ?? 300_000
        let files = max(1, count / 30)
        let dir = try directory()
        let db = try SQL(dir.appending(path: "daily-tokens.sqlite"), write: true)
        try db.prepareTokenSchema()
        try db.run("BEGIN")
        let epoch = 1_735_689_600
        // Thirty requests per session, three context bands, a rebuild, two models and an hour boundary.
        try db.run("""
            WITH RECURSIVE ids(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM ids WHERE i < ?)
            INSERT INTO sources(id,path,agent,kind,project,start,end,metadata)
              SELECT i,'/benchmark/'||i,'codex',iif(i%7=0,'subagent','main'),'project-'||(i%100),
                ?+(i%365)*86400+(i%24)*3600,?+(i%365)*86400+(i%24)*3600+4500,'{}' FROM ids
            """, [.integer(Int64(files)), .integer(Int64(epoch)), .integer(Int64(epoch))])
        try db.run("""
            WITH RECURSIVE turns(j) AS (VALUES(0) UNION ALL SELECT j+1 FROM turns WHERE j<29)
            INSERT INTO requests
              SELECT agent,id||'/'||j,id,start+j*150,1000+j*12000+10,iif(j<20,'gpt-6.2-sol','gpt-6.2-astra'),
                1000+iif(j=18,j*12000,0),iif(j=18,0,j*12000),0,10,1,1000+j*12000,j=18
              FROM sources CROSS JOIN turns
            """)
        // Roll up one representative session with the production writer, then shift its identical
        // shape for the remaining synthetic sessions, all starting exactly on hour boundaries.
        try db.run("UPDATE sources SET request_start=start,request_end=end,opening_context=1000,active_duration=4350")
        try db.rebuildSpans(1)
        try db.run("""
            INSERT INTO request_spans
              SELECT s.id,r.seq+CAST((s.start-t.start)/900 AS INTEGER)*\(SQL.quarterStride),r.first+s.start-t.start,r.last+s.start-t.start,r.model,r.detailed,r.rebuild,r.n,
                     r.input,r.read,r.write,r.output,r.low,r.high,r.contexts,s.id||substr(r.first_key,instr(r.first_key,'/'))
              FROM sources s CROSS JOIN request_spans r JOIN sources t ON t.id=r.file_id WHERE r.file_id=1 AND s.id>1
            """)
        try db.run("COMMIT")
        let index = DailyTokenIndex(directory: dir)
        let service = UsageAnalysisService(index: index, files: UsageFiles(directory: dir))
        var q = UsageAnalysisQuery()
        q.unit = .week
        q.interval = DateInterval(start: Date(timeIntervalSince1970: Double(epoch)), duration: 366*86400)
        let start = Date()
        let report = try await service.analysis(q)
        let elapsed = Date().timeIntervalSince(start)
        let detailStart = Date()
        let detail = try await service.sessionDetail(id: "/benchmark/1", threshold: 200_000)
        let detailElapsed = Date().timeIntervalSince(detailStart)
        print("BENCH requests=\(report.totals.requests) sessions=\(report.sessions.count) analysis=\(elapsed)s detail=\(detailElapsed)s")
        XCTAssertEqual(report.totals.requests, files * 30)
        XCTAssertEqual(report.sessions.count, files)
        XCTAssertEqual(detail?.points.count, 30)
        XCTAssertLessThan(elapsed, 1.5)
        XCTAssertLessThan(detailElapsed, 0.2)
    }
}

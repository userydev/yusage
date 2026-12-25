import CryptoKit
import Foundation
import XCTest
import zlib
@testable import YUsageCore

final class ClaudeDesktopCacheTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_000_000)
    private let org = "fixture-org"

    private func entry(_ key: Data, _ json: String, at date: Date) -> Data {
        func le<T: FixedWidthInteger>(_ value: T) -> Data {
            withUnsafeBytes(of: value.littleEndian) { Data($0) }
        }
        func footer(_ data: Data, isHeader: Bool) -> Data {
            let checksum = data.withUnsafeBytes { UInt32(crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, UInt32($0.count))) }
            return le(UInt64(0xf4fa6f45970d41d8)) + le(UInt32(isHeader ? 3 : 1)) + le(checksum)
                + le(UInt32(isHeader ? data.count : 0)) + le(UInt32(0))
        }
        let dateFormat = DateFormatter()
        dateFormat.locale = Locale(identifier: "en_US_POSIX")
        dateFormat.timeZone = TimeZone(secondsFromGMT: 0)
        dateFormat.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        let headers = Data("HTTP/1.1 200\0date:\(dateFormat.string(from: date))\0content-type:application/json\0content-encoding:zstd\0".utf8)
        // Single Zstandard frame with a raw block, no dependency on external tools.
        let body = Data(json.utf8)
        let frame = Data([0x28,0xb5,0x2f,0xfd,0,0x38]) + le(UInt32(body.count * 8 + 1)).prefix(3) + body
        var bytes = le(UInt64(0xfcfb6d1ba7725c30)) + le(UInt32(5)) + le(UInt32(key.count)) + le(UInt64(0))
        bytes += key + frame + footer(frame, isHeader: false)
        bytes += headers + Data(SHA256.hash(data: key)) + footer(headers, isHeader: true)
        return bytes
    }

    func testPlanAndInventoryHaveIndependentTimestampsAndOnlyMatchCurrentOrganization() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let dir = home.appending(path: "Library/Application Support/Claude/Cache.noindex/Cache_Data")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let files = UsageFiles(directory: home)
        let env = ["CLAUDE_CODE_ACCOUNT_UUID": "alice", "CLAUDE_CODE_ORGANIZATION_UUID": org]
        let captured = now.addingTimeInterval(-100)
        let start = now.addingTimeInterval(-3_600).formatted(.iso8601)
        let reset = now.addingTimeInterval(600)
        let end = reset.formatted(.iso8601)
        let key = ClaudeDesktopCache.key(organization: org, query: "?via=plan&pace=1")
        let cardKey = ClaudeDesktopCache.key(organization: org, query: "?cedar_ember=1&skip_spend=1")
        let quota = """
        {"five_hour":{"utilization":0,"resets_at":null},"seven_day":{"utilization":10,"resets_at":"\(end)"},
         "seven_day_breakdown":{"window_started_at":"\(start)"},"cedar_ember":null}
        """
        let cards = """
        {"seven_day":{"utilization":7},"cedar_ember":{"eligible":true,"grants":[
        {"id":"secret-id","resets_left":1,"resets_total":1,"starts_at":"\(start)","ends_at":"\(end)","paused":false,"usable_now":true},
        {"id":"secret-id","resets_left":1,"resets_total":1,"starts_at":"\(start)","ends_at":"\(end)","paused":false},
        {"id":"paused","resets_left":1,"resets_total":1,"starts_at":"\(start)","ends_at":"\(end)","paused":true},
        {"id":"blocked","resets_left":1,"resets_total":1,"starts_at":"\(start)","ends_at":"\(end)","paused":false,"usable_now":false},
        {"id":"expired","resets_left":1,"resets_total":1,"starts_at":"\(start)","ends_at":"\(start)","paused":false},
        {"id":"future","resets_left":2,"resets_total":2,"starts_at":"\(end)","paused":false,"usable_now":false}]}}
        """
        try entry(key, quota, at: captured).write(to: dir.appending(path: ClaudeDesktopCache.filename(key)))
        try entry(cardKey, cards, at: now.addingTimeInterval(-800)).write(to: dir.appending(path: ClaudeDesktopCache.filename(cardKey)))
        let profile = ClaudeCacheIdentity.current(home: home, environment: env)
        let status = Data(#"{"rate_limits":{"five_hour":{"used_percentage":5}}}"#.utf8)
        try LocalProviders.captureClaudeStatusLine(status, into: files, identity: profile, at: now)
        let result = ClaudeLocalQuota.read(files: files, home: home, at: now, environment: env)
        let q = try XCTUnwrap(result.reading)
        XCTAssertEqual(q.source, .claudeDesktopCache)
        XCTAssertEqual(q.capturedAt, captured)
        XCTAssertEqual(q.groups.first?.windows[.week]?.resetAt, reset)
        XCTAssertEqual(q.groups.first?.windows[.week]?.remaining, 90)
        XCTAssertEqual(q.groups.first?.windows[.week]?.startAt, now.addingTimeInterval(-3_600))
        XCTAssertNil(q.groups.first?.windows[.fiveHours]?.resetAt)
        let c = try XCTUnwrap(result.credits)
        XCTAssertEqual(c.capturedAt, now.addingTimeInterval(-800))
        XCTAssertEqual(c.availableCount(at: now), 1)
        XCTAssertEqual(c.availableCount(at: reset), 0)
        XCTAssertEqual(c.nextExpiry(at: now), reset)
        XCTAssertEqual(c.scheduled?.first?.quantity, 2)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(c), as: UTF8.self).contains("secret-id"))
        let later = ClaudeLocalQuota.read(files: files, home: home, at: now.addingTimeInterval(901), environment: env)
        XCTAssertEqual(later.reading?.source, .claudeStatusLine)
        XCTAssertEqual(later.credits?.availableCount, 1)
        let changed = ClaudeLocalQuota.read(files: files, home: home, at: now,
                                            environment: ["CLAUDE_CODE_ORGANIZATION_UUID": "other"])
        XCTAssertNil(changed.reading)
        XCTAssertNil(changed.credits)
    }

    func testDesktopWithoutCLIAndSeparateAccountSources() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let files = UsageFiles(directory: home)
        let paths = ClaudeQuotaPaths(files: files, home: home)
        try FileManager.default.createDirectory(at: paths.cache, withIntermediateDirectories: true)
        let account = UUID().uuidString, org = UUID().uuidString
        try Data(#"{"lastKnownAccountUuid":"\#(account)","lastActiveOrgUuid":"\#(org)"}"#.utf8)
            .write(to: paths.desktopProfile)
        let key = ClaudeDesktopCache.key(organization: org, query: "")
        let plan = #"{"five_hour":{"utilization":17},"cedar_ember":{"eligible":true,"grants":[]}}"#
        try entry(key, plan, at: now).write(to: paths.cache.appending(path: ClaudeDesktopCache.filename(key)))
        let history = #"{"samples":[{"org":"\#(org)","t":\#(Int(now.timeIntervalSince1970)*1000),"u":{"fh":7}}]}"#
        try Data(history.utf8).write(to: paths.history)
        func read(_ mode: ClaudeQuotaMode, _ env: [String: String] = [:]) -> ProbeReport {
            ClaudeLocalQuota.read(files: files, home: home, at: now, environment: env, mode: mode)
        }
        for mode: ClaudeQuotaMode in [.automatic, .desktop] {
            let report = read(mode)
            XCTAssertEqual(report.reading?.source, .claudeDesktopCache)
            XCTAssertEqual(report.reading?.groups.first?.windows[.fiveHours]?.used, 17)
            XCTAssertNotNil(report.credits)
            XCTAssertEqual(report.historicalReadings.count, 1)
        }
        XCTAssertEqual(read(.statusLine).issue, .noLocalSnapshot)
        XCTAssertNil(read(.automatic, ["ANTHROPIC_API_KEY": "fixture"]).reading)
        for id in [account, UUID().uuidString] {
            let env = ["CLAUDE_CODE_ACCOUNT_UUID": id, "CLAUDE_CODE_ORGANIZATION_UUID": org]
            let line = Data(#"{"rate_limits":{"five_hour":{"used_percentage":33}}}"#.utf8)
            try LocalProviders.captureClaudeStatusLine(line, into: files,
                identity: ClaudeCacheIdentity.current(home: home, environment: env), at: now)
            let cli = read(.statusLine, env)
            XCTAssertEqual(cli.reading?.source, .claudeStatusLine)
            XCTAssertNil(cli.credits)
            XCTAssertTrue(cli.historicalReadings.isEmpty)
            XCTAssertEqual(read(.desktop, env).reading?.source, .claudeDesktopCache)
            let auto = read(.automatic, env)
            XCTAssertEqual(auto.reading?.source, id == account ? .claudeDesktopCache : .claudeStatusLine)
            XCTAssertEqual(auto.credits == nil, id != account)
            XCTAssertEqual(auto.historicalReadings.isEmpty, id != account)
        }
        try Data("{}".utf8).write(to: paths.desktopProfile)
        XCTAssertNil(read(.desktop).reading)
        XCTAssertNil(read(.automatic, ["CLAUDE_CODE_ORGANIZATION_UUID": org]).reading)
    }

    func testWrongKeyCorruptionTruncationAndOldCacheAreRejected() throws {
        let key = ClaudeDesktopCache.key(organization: org, query: "")
        let good = entry(key, "{}", at: now)
        XCTAssertNotNil(ClaudeDesktopCache.unpack(good, key: key, now: now))
        XCTAssertNil(ClaudeDesktopCache.unpack(good, key: Data(repeating: 1, count: key.count), now: now))
        XCTAssertNil(ClaudeDesktopCache.unpack(good, key: key, now: now.addingTimeInterval(9 * 86_400)))
        XCTAssertNil(ClaudeDesktopCache.unpack(good, key: key, now: now.addingTimeInterval(-300)))
        for i in 0..<good.count {
            XCTAssertNil(ClaudeDesktopCache.unpack(good.prefix(i), key: key, now: now))
        }
        for i in [24 + key.count + 2, good.count - 9, good.count - 30, good.count - 65] {
            var corrupt = good
            corrupt[i] ^= 0xff
            XCTAssertNil(ClaudeDesktopCache.unpack(corrupt, key: key, now: now))
        }
    }

    func testScopedLimitsAndHistoryKeepSeparateObservationTimes() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let files = UsageFiles(directory: home)
        let paths = ClaudeQuotaPaths(files: files, home: home)
        try FileManager.default.createDirectory(at: paths.cache, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let env = ["CLAUDE_CODE_ORGANIZATION_UUID": org, "CLAUDE_CODE_ACCOUNT_UUID": "user"]
        let captured = now.addingTimeInterval(-1200)
        let reset = now.addingTimeInterval(7200)
        let key = ClaudeDesktopCache.key(organization: org, query: "?via=plan&pace=1")
        let json = """
        {"seven_day":{"utilization":10,"utilization_precise":9.7,"resets_at":"\(reset.formatted(.iso8601))"},
         "seven_day_breakdown":{"rows":[{"key":"claude_code","percent":100},{"key":"chat","percent":0},{"key":"private","percent":42}]},
         "limits":[{"kind":"weekly_all"},{"kind":"weekly_scoped","percent":0,"scope":{"model":{"display_name":"Fable"}}}],
         "weekly_scoped_shares":[{"limit_index":1,"allowance_percent_of_weekly":50}],
         "pace":{"state":"on_track"},"extra_usage":{"is_enabled":true,"used_credits":105,"monthly_limit":1000,"currency":"USD","decimal_places":2}}
        """
        try entry(key,json,at:captured).write(to: paths.cache.appending(path: ClaudeDesktopCache.filename(key)))
        func read(_ amount: Int, at time: Date) throws -> QuotaReading {
            let text = """
            {"samples":[{"org":"\(org)","t":\(Int(now.timeIntervalSince1970)*1000),"u":{"fh":0,"sd":\(amount)}}]}
            """
            try Data(text.utf8).write(to: paths.history)
            let report = ClaudeLocalQuota.read(files: files, home: home, at: time, environment: env)
            XCTAssertEqual(report.historicalReadings.last?.groups, report.reading?.groups)
            return try XCTUnwrap(report.reading)
        }
        let r = try read(10, at: now)
        XCTAssertEqual(r.capturedAt, now)
        XCTAssertEqual(r.source, .claudeDesktop)
        XCTAssertEqual(r.groups[0].windows[.week]?.remaining, 90.3)
        XCTAssertEqual(r.groups[0].windows[.week]?.resetAt, reset)
        let d = try XCTUnwrap(r.claudeDetails)
        XCTAssertEqual(d.models.first?.weeklyShare, 50)
        XCTAssertEqual(d.models.first?.used, 0)
        XCTAssertEqual(d.distribution, ["claude_code":100,"chat":0])
        XCTAssertEqual(d.extraUsed, 1.05)
        XCTAssertEqual(d.extraLimit, 10)
        XCTAssertEqual(d.capturedAt, captured)
        XCTAssertEqual(d.pace, "on_track")
        var ledger = QuotaLedger()
        let old = try XCTUnwrap(ProviderDecoders.claudeDesktop(Data(contentsOf: paths.history), organization: org, at: now).last)
        ledger.seed([old], now: now)
        XCTAssertTrue(ledger.reconcileClaudeSnapshot(r))
        XCTAssertEqual(ledger.readings[.claude]?.claudeDetails, d)
        XCTAssertFalse(ledger.reconcileClaudeSnapshot(r))
        XCTAssertNil(ledger.lastResets?[.claude])
        XCTAssertEqual(try read(14, at: now).groups[0].windows[.week]?.remaining, 86)
        for other in [try read(2, at: now), try read(10, at: reset)] {
            XCTAssertNil(other.claudeDetails)
            XCTAssertNil(other.groups.first?.windows[.week]?.resetAt)
        }
    }
}

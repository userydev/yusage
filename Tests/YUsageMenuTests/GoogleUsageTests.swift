import Foundation
import XCTest
@testable import YUsage
import YUsageCore

final class GoogleUsageTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }
    private func time(_ stamp: String) -> Date {
        ISO8601DateFormatter().date(from: stamp + ":00Z")!
    }
    private let english = """
    Updated 8 min ago
    Current usage 17% used Resets at 01:30
    Weekly limit 64.5% used Resets Jan 3 at 9:21 PM
    Use AI credits 0 credits remaining
    """
    private let flow = "1,234 Google Flow credits Resets Jan 7 at 12:05 AM"
    private let colab = "Available: 125.25 compute units Usage rate: approximately 1 per hour"

    func testPanelLabelsKeepThreeBalancesAndResolveResetAcrossMidnightAndYear() throws {
        let now = time("2026-12-31T22:26")
        let report = GoogleUsage.parse(gemini: english, flow: flow, colab: colab, now: now, calendar: calendar)
        let reading = try XCTUnwrap(report.reading)
        XCTAssertNil(report.issue)
        XCTAssertEqual(reading.agent, .gemini)
        XCTAssertFalse(reading.source.canConfirmReset)
        XCTAssertEqual(reading.capturedAt, time("2026-12-31T22:18"))
        let windows = try XCTUnwrap(reading.groups.first?.windows)
        XCTAssertEqual(windows[.fiveHours]?.remaining, 83)
        XCTAssertEqual(windows[.fiveHours]?.resetAt, time("2027-01-01T01:30"))
        XCTAssertEqual(windows[.week]?.remaining, 35.5)
        XCTAssertEqual(windows[.week]?.resetAt, time("2027-01-03T21:21"))
        XCTAssertEqual(report.googleBalances[.ai]?.value, 0)
        XCTAssertEqual(report.googleBalances[.flow]?.value, 1234)
        XCTAssertEqual(report.googleBalances[.flow]?.resetAt, time("2027-01-07T00:05"))
        XCTAssertEqual(report.googleBalances[.colab]?.value, 125.25)
        XCTAssertNil(report.googleBalances[.colab]?.resetAt)
    }

    func testPastedChineseLabels() throws {
        let text = """
        更新时间：2 分钟前 当前用量 已使用 0％ 重置时间：下午 4:05
        每周限额 已使用 100% 重置时间：6月9日 上午12:10 剩余点数：5,000
        Flow 点数：432 重置时间：6月15日 18:20 可用：8.88 个计算单元
        """
        let report = GoogleUsage.parse(gemini: text, flow: text, colab: text,
                                       now: time("2026-06-06T12:00"), calendar: calendar)
        let windows = try XCTUnwrap(report.reading?.groups.first?.windows)
        XCTAssertEqual(windows[.fiveHours]?.remaining, 100)
        XCTAssertEqual(windows[.fiveHours]?.resetAt, time("2026-06-06T16:05"))
        XCTAssertEqual(windows[.week]?.remaining, 0)
        XCTAssertEqual(windows[.week]?.resetAt, time("2026-06-09T00:10"))
        XCTAssertEqual(report.googleBalances[.ai]?.value, 5000)
        XCTAssertEqual(report.googleBalances[.flow]?.value, 432)
        XCTAssertEqual(report.googleBalances[.flow]?.resetAt, time("2026-06-15T18:20"))
        XCTAssertEqual(report.googleBalances[.colab]?.value, 8.88)
    }

    func testUnrecognizedOrMissingDataNeverBecomesZeroOrAnInventedReset() {
        for label in ["101% used", "39% remaining", "-3% used", "1,500% used"] {
            let report = GoogleUsage.parse(gemini: "Current usage \(label) Weekly limit 5% used 20 credits remaining")
            XCTAssertNil(report.reading)
            XCTAssertTrue(report.googleBalances.isEmpty)
        }
        let report = GoogleUsage.parse(gemini: "Current usage 1% used Resets at 17:00 Weekly limit 2% used Resets at 08:00",
                                       flow: "3,500 AI credits", colab: "Usage rate: 12 compute units per hour",
                                       now: time("2026-12-13T07:12"), calendar: calendar)
        XCTAssertEqual(report.reading?.groups.first?.windows.count, 2)
        XCTAssertNil(report.reading?.groups.first?.windows[.week]?.resetAt)
        XCTAssertNil(report.reading?.groups.first?.windows[.fiveHours]?.resetAt)
        XCTAssertTrue(report.googleBalances.isEmpty)
        XCTAssertEqual(GoogleUsage.parse(gemini: String(repeating: "x", count: 65537) + english).issue, .noLocalSnapshot)
    }

    func testRestrictBrowserAccessToOfficialPanels() {
        XCTAssertEqual(GooglePanels.allows(URL(string: "https://flow.google.com/")!), .flow)
        XCTAssertEqual(GooglePanels.allows(URL(string: "https://colab.research.google.com/notebooks/pro.ipynb")!), .colab)
        for url in ["http://flow.google.com/", "https://flow.google.com.other.com/", "https://flow.google.com@other.com",
                    "https://colab.research.google.com/drive/private", "https://flow.google.com/project/123"] {
            XCTAssertNil(GooglePanels.allows(URL(string: url)!))
        }
        XCTAssertFalse(Agent.gemini.quotaNeedsNetwork)
        XCTAssertNil(LocalProviders.executable(for: .gemini))
    }

    @MainActor
    func testPartialReadsPersistAcrossLaunchAndIgnoreOldPanels() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = UsageFiles(directory: root)
        let store = UsageStore(files: files, offline: true) { _ in
            XCTFail("No live queries in offline mode")
            return ProbeReport()
        }
        let now = Date.now
        await store.refreshManually(.gemini)
        XCTAssertNil(store.manualChecks[.gemini])
        XCTAssertTrue(store.acceptGoogleUsage(GoogleUsage.parse(gemini: english, flow: flow, now: now)))
        XCTAssertFalse(store.acceptGoogleUsage(GoogleUsage.parse()))
        XCTAssertTrue(store.acceptGoogleUsage(GoogleUsage.parse(colab: colab, now: now)))
        XCTAssertFalse(store.acceptGoogleUsage(GoogleUsage.parse(gemini: english, now: now.addingTimeInterval(-3600))))
        let loaded = UsageStore(files: files, offline: true)
        XCTAssertEqual(loaded.quota.googleBalances?.count, 3)
        XCTAssertEqual(loaded.quota.googleBalances?[.colab]?.value, 125.25)
        XCTAssertEqual(loaded.menuReading(for: .gemini)?.groups.first?.windows[.week]?.used, 64.5)
        XCTAssertTrue(loaded.acceptGoogleUsage(GoogleUsage.parse(gemini: "Current usage 4% used Weekly limit 8% used")))
        XCTAssertNil(loaded.quota.googleBalances?[.ai])
        XCTAssertFalse(loaded.acceptGoogleUsage(GoogleUsage.parse(gemini: english, now: now)))
        XCTAssertNil(loaded.quota.googleBalances?[.ai])
        XCTAssertEqual(loaded.quota.googleBalances?[.flow]?.value, 1234)
        let json = try String(contentsOf: root.appendingPathComponent("quota.json"), encoding: .utf8)
        XCTAssertFalse(json.contains("Current usage"))
        XCTAssertFalse(json.contains("compute units"))
    }

    func testManualBrowserReadCannotBeSwallowedByPassiveRefresh() throws {
        var queue = RefreshQueue()
        XCTAssertTrue(queue.begin(agents: [.gemini], forceCredits: false))
        XCTAssertFalse(queue.begin(agents: [.gemini], forceCredits: false, manual: true))
        XCTAssertTrue(try XCTUnwrap(queue.active).manualAgents.isEmpty)
        queue.finishProbe(.gemini)
        queue.advance()
        XCTAssertEqual(queue.active?.manualAgents, [.gemini])
    }

    func testImportedPanelPreservesProvenanceAndReportedAge() {
        let time = Date.now
        let text = english.replacingOccurrences(of: "8 min ago", with: "2 hours ago")
        let report = GoogleUsage.parse(gemini: text, flow: flow, now: time, imported: true)
        XCTAssertEqual(report.reading?.source, .geminiImport)
        XCTAssertEqual(report.reading?.capturedAt, time.addingTimeInterval(-7200))
        XCTAssertTrue(report.googleBalances[.flow]?.imported == true)
        XCTAssertFalse(report.reading?.source.canConfirmReset == true)
    }
}

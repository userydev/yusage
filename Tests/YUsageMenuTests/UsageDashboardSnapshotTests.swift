import AppKit
import SwiftUI
import XCTest
import YUsageCore
@testable import YUsage

private final class SnapshotWindow: NSWindow {
    override var backingScaleFactor: CGFloat { 2 }
}

@MainActor
final class UsageDashboardSnapshotTests: XCTestCase {
    func testFullPageSnapshots() async throws {
        guard let path = ProcessInfo.processInfo.environment["YUSAGE_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set YUSAGE_SNAPSHOT_DIR to render the usage calendar.")
        }
        let output = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let temporary = output.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let files = UsageFiles(directory: temporary)
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 11, minute: 4))!
        try seedEvents(files, now: now)
        let states = ["default","default-wide","default-wide-dark","default-medium","default-dark","narrow","rhythm-round","rhythm-bead","session-open","session-open-other","session-open-unassigned","cause-long","year-by-cause","week-drill","tokens",
                      "solo-codex","solo-model","pending-filter","partial-failure","session-open-tiny","no-intersection","indexing","few-days","no-quota","empty","threshold-40","unpriced","read-error","limited-details","unreadable-logs"]
        for en in [false,true] {
            for name in states where !en || name == "default" || name == "default-wide" || name == "session-open" || ["partial-failure", "limited-details", "unreadable-logs"].contains(name) {
                let wide = name.hasPrefix("default-wide") || name.hasPrefix("rhythm-")
                let width: CGFloat = wide ? 1100 : name == "default-medium" ? 720 : name == "default-dark" ? 640 : name == "narrow" ? 420 : 850
                let dark = name.hasSuffix("-dark")
                let mode: UsageAnalysisFixtureProvider.State = switch name {
                case "few-days": .fewDays
                case "indexing", "partial-failure": .indexing
                case "limited-details": .limitedDetails
                case "session-open-tiny": .skewedProjects
                case "no-quota": .noQuota
                case "empty": .empty
                case "read-error": .failed
                default: .normal
                }
                let provider = UsageAnalysisFixtureProvider(state: mode, now: now)
                let analysis = UsageAnalysisStore(provider: provider, insights: UsageInsights.make(report:metric:cycles:now:), clock: { now })
                let range = UsageCalendarRange(anchoredOn: now)
                var query = UsageAnalysisQuery()
                query.interval = DateInterval(start: range.monthStarts.first!, end: now)
                let year = try await (mode == .failed ? UsageAnalysisFixtureProvider(now: now) : provider).analysis(query)
                var snapshot = DailyTokenSnapshot()
                for b in year.buckets {
                    snapshot.days[range.key(b.start)] = b.byAgent.mapValues(\.tokens)
                }
                if name == "unreadable-logs" { snapshot.unreadable = 2 }
                var settings = UsageSettings()
                settings.language = en ? .english : .simplifiedChinese
                if name == "rhythm-round" { settings.shape = .round }
                if name == "rhythm-bead" { settings.shape = .bead }
                if name == "threshold-40" { settings.longContextThreshold = 400_000; analysis.threshold = 400_000 }
                try files.write(settings, to: "settings.json")
                let store = UsageStore(files: files)
                let tokens = TokenCalendarStore(files: files, snapshot: snapshot)
                switch name {
                case "cause-long": analysis.selectCause(.longContext)
                case "limited-details": analysis.metric = .tokens; analysis.grouping = .cause
                case "tokens": analysis.metric = .tokens
                case "year-by-cause": analysis.changeRange(.year); analysis.grouping = .cause
                case "week-drill":
                    analysis.changeRange(.year)
                    analysis.enterWeek(Calendar.current.date(byAdding: .day, value: -14, to: Calendar.current.startOfDay(for: now))!)
                case "solo-codex": analysis.agent = .codex
                case "solo-model": analysis.model = "gpt-6.2-sol"
                case "unpriced": analysis.agent = .cursor
                case "no-intersection":
                    analysis.model = "gemini-4-neon-high"
                    analysis.project = ProjectFilter(try XCTUnwrap(year.projects.first { $0.projectKey == "example.test/sample/web-app" }))
                default: break
                }
                analysis.refresh(debounce: false)
                await analysis.waitForReport()
                if name == "partial-failure" || name == "unreadable-logs" {
                    analysis.indexUpdated(snapshot, scanFinished: true, failed: name == "partial-failure")
                    await analysis.waitForReport()
                    XCTAssertGreaterThan(analysis.dashboard.amount.tokens, 0)
                }
                if mode == .failed { XCTAssertNotNil(analysis.error) } else { XCTAssertNotNil(analysis.report) }
                if name.hasPrefix("session-open") {
                    let report = try XCTUnwrap(analysis.report)
                    let ranked = analysis.ranked(report.sessions)
                    let session: UsageSessionSummary?
                    switch name {
                    case "session-open-tiny": session = ranked.first { $0.projectKey == "example.test/sample/tiny" }
                    case "session-open-other":
                        let groups = ProjectGroup.make(report.projects, metric: analysis.effective)
                        let keys = try XCTUnwrap(groups.first { $0.key == .other }).otherProjects.map(\.key)
                        session = ranked.first { keys.contains($0.projectKey ?? "") }
                    case "session-open-unassigned": session = ranked.first { ($0.projectKey ?? "").isEmpty }
                    default: session = ranked.first
                    }
                    analysis.openSession(try XCTUnwrap(session).id)
                    await analysis.waitForDetail()
                    XCTAssertNotNil(analysis.detail)
                }
                if name == "pending-filter" {
                    analysis.agent = .codex
                    XCTAssertTrue(analysis.reportIsStale)
                }
                let state = name.hasPrefix("default") ? "default" : name
                let file = "\(state)-\(Int(width))-\(dark ? "dark" : "light")-\(en ? "en" : "zh").png"
                try render(store: store, tokens: tokens, analysis: analysis, now: now, width: width, dark: dark,
                           fixtureAgents: [.codex,.claude,.antigravity,.cursor,.grok], file: output.appendingPathComponent(file))
            }
        }
    }

    func testRealFullPageSnapshots() async throws {
        let env = ProcessInfo.processInfo.environment
        guard env["YUSAGE_REAL_SNAPSHOT"] == "1", let path = env["YUSAGE_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set YUSAGE_REAL_SNAPSHOT=1 and YUSAGE_SNAPSHOT_DIR to render local log data.")
        }
        let output = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let tmp = env["TMPDIR"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory
        let directory = tmp.appendingPathComponent("YUsage-RealSnapshot-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = UsageFiles(directory: directory), live = UsageFiles()
        // Use actual quota and reset-card records. All index and settings writes stay in the temporary directory.
        if let quota = live.read(QuotaLedger.self, from: "quota.json") { try files.write(quota, to: "quota.json") }
        if let credit = live.read(CreditLedger.self, from: "credits.json") { try files.write(credit, to: "credits.json") }
        let store = UsageStore(files: files), tokens = store.tokenCalendar
        await tokens.refresh()?.value
        XCTAssertFalse(tokens.failed)
        XCTAssertGreaterThan(tokens.snapshot.indexed, 0)
        let now = Date.now
        let provider = tokens.makeUsageAnalysisProvider()
        let variants: [(name: String, width: CGFloat, dark: Bool, language: AppLanguage)] = [
            ("default", 850, false, .simplifiedChinese), ("default", 640, true, .simplifiedChinese),
            ("session-open", 850, false, .simplifiedChinese), ("cause-long", 850, false, .simplifiedChinese),
            ("year", 850, false, .simplifiedChinese), ("tokens", 850, false, .simplifiedChinese),
            ("default", 850, false, .english)
        ]
        for v in variants {
            store.setLanguage(v.language)
            let analysis = UsageAnalysisStore(provider: provider, insights: UsageInsights.make(report:metric:cycles:now:), clock: { now })
            switch v.name {
            case "year": analysis.changeRange(.year)
            case "tokens": analysis.metric = .tokens
            case "cause-long": analysis.selectCause(.longContext)
            default: break
            }
            analysis.refresh(debounce: false)
            await analysis.waitForReport()
            let report = try XCTUnwrap(analysis.report)
            XCTAssertGreaterThan(report.totals.requests, 0)
            if v.name == "session-open" {
                let first = try XCTUnwrap(analysis.ranked(report.sessions).first)
                XCTAssertEqual(first.amount.cost, report.sessions.map(\.amount.cost).max())
                analysis.openSession(first.id)
                await analysis.waitForDetail()
                XCTAssertNotNil(analysis.detail)
            }
            let file = "real-\(v.name)-\(Int(v.width))-\(v.dark ? "dark" : "light")-\(v.language == .english ? "en" : "zh").png"
            try render(store: store, tokens: tokens, analysis: analysis, now: now, width: v.width, dark: v.dark,
                       fixtureAgents: nil, file: output.appendingPathComponent(file))
        }
    }

    private func render(store: UsageStore, tokens: TokenCalendarStore, analysis: UsageAnalysisStore, now: Date,
                        width: CGFloat, dark: Bool, fixtureAgents: [Agent]?, file: URL) throws {
        let page = UsageCalendarPanel(store: store, tokens: tokens, analysis: analysis, snapshotWidth: width,
                                      fixedNow: now, fixtureAgents: fixtureAgents)
            .environment(\.locale, store.locale.foundation)
            .environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.displayScale, 2)
            .accentColor(.blue)
            .frame(width: width).fixedSize(horizontal: false, vertical: true)
        try autoreleasepool {
            // Menus and link buttons are AppKit-backed. Capture the hosting view
            // so the screenshots include the same native controls as the window.
            let host = NSHostingView(rootView: page)
            host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            var height = ceil(host.fittingSize.height)
            var bounds = NSRect(x: 0, y: 0, width: width, height: height)
            let window = SnapshotWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = host.appearance
            window.contentView = host
            host.frame = bounds
            host.layoutSubtreeIfNeeded()
            // Native controls resolve their final metrics after the host joins the window.
            height = ceil(host.fittingSize.height)
            bounds.size.height = height
            window.setContentSize(bounds.size)
            host.frame = bounds
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width*2),
                pixelsHigh: Int(height*2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            bitmap.size = bounds.size
            host.cacheDisplay(in: bounds, to: bitmap)
            XCTAssertGreaterThan(height, analysis.error != nil ? 200 : 500)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: file)
        }
    }

    private func seedEvents(_ files: UsageFiles, now: Date) throws {
        let expiry = now.addingTimeInterval(10 * 3600 + 24*60)
        var credit = CreditLedger()
        _ = credit.record(CreditReading(agent: .codex, source: "fixture", account: "local", capturedAt: now,
                                       value: .inventory(count: 1, grants: nil),
                                       inventoryExpirations: [.init(quantity: 1, expiresAt: expiry)]))
        var quota = QuotaLedger()
        let group = QuotaGroup(id: "general", name: "General", windows: [.fiveHours: QuotaWindow(used: 31, resetAt: now.addingTimeInterval(11*3600+43*60))!])
        _ = quota.record(QuotaReading(agent: .antigravity, account: "local", source: .antigravityCLI, capturedAt: now, groups: [group]), now: now)
        try files.write(credit, to: "credits.json")
        try files.write(quota, to: "quota.json")
    }
}

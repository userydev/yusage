import AppKit
import SwiftUI
import XCTest
@testable import YUsageCore
@testable import YUsage

private final class NewsSnapshotWindow: NSWindow {
    override var backingScaleFactor: CGFloat { 2 }
}

@MainActor
final class ResetNewsSnapshotTests: XCTestCase {
    func testDesignStates() throws {
        try renderStates([
            "mb-pinned-unread", "mb-rotate-unread", "mb-card-unread", "mb-events-unread", "mb-read", "mb-reduced-motion",
            "pop-unread", "pop-conditions", "pop-many", "pop-upcoming-read", "pop-local-item", "pop-empty",
            "msgs-unread", "msgs-filter-codex", "msgs-filter-empty", "msgs-unread-only", "msgs-due", "msgs-retracted",
            "msgs-empty", "msgs-notify-off", "msgs-notify-denied", "msgs-sources-failing", "msgs-offline", "msgs-narrow", "quota-banner"
        ])
    }

    func testPopoverWithAssumedPacificTime() throws {
        try renderStates(["pop-inferred"])
    }

    func testPartialPlanTitles() throws {
        try renderStates(["msgs-partial", "pop-partial", "quota-partial"])
    }

    func testCodexMessagesWithHealthyMirror() throws {
        try renderStates(["msgs-codex-mirror", "msgs-codex-mirror-sources"])
    }

    func testUsageGuides() throws {
        guard let path = ProcessInfo.processInfo.environment["YUSAGE_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set YUSAGE_SNAPSHOT_DIR to render the Agent Management pages.")
        }
        let output = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let files = NewsFixture.files()
        defer { try? FileManager.default.removeItem(at: files.directory) }
        let now = NewsFixture.now
        try seedQuota(files, now: now, conditions: true)
        var ledger = CreditLedger()
        _ = ledger.record(CreditReading(agent: .codex, source: "fixture", account: "fixture", capturedAt: now,
            value: .inventory(count: 2, grants: nil), inventoryExpiry: now.addingTimeInterval(86_400)))
        try files.write(ledger, to: "credits.json")
        for language: AppLanguage in [.simplifiedChinese, .english] {
            var settings = UsageSettings()
            settings.language = language
            try files.write(settings, to: "settings.json")
            let english = language == .english
            let store = UsageStore(files: files, offline: true) { _ in
                XCTFail("Displaying a guide must not start a probe")
                return ProbeReport()
            }
            for agent in Agent.displayedAgents {
                try autoreleasepool {
                    let navigation = WorkspaceNavigation()
                    navigation.select(.account(agent))
                    let page = WorkspacePanel(store: store, navigation: navigation, fixedNow: now)
                        .frame(width: english ? 540 : 920, height: 715)
                    let name = "guide-\(agent.rawValue)-\(language.rawValue).png"
                    try render(page, store: store, dark: english, file: output.appendingPathComponent(name))
                    if [.gemini, .claude, .codex, .copilot, .antigravity].contains(agent) {
                        let wide = WorkspacePanel(store: store, navigation: navigation, fixedNow: now)
                            .frame(width: 1320, height: 855)
                        try render(wide, store: store, dark: english, file: output.appendingPathComponent("methods-" + name))
                    }
                    if agent == .gemini {
                        let compact = WorkspacePanel(store: store, navigation: navigation, fixedNow: now)
                            .frame(width: 540, height: 440)
                        try render(compact, store: store, dark: !english, file: output.appendingPathComponent("compact-" + name))
                    }
                    if [.gemini, .copilot, .codex].contains(agent) {
                        let readings = UsageGuide.sections(for: agent).flatMap(\.topics).filter { $0.source.isLocal }
                        for (index, topic) in readings.enumerated() {
                            let detail = UsageTopicDetails(topic: topic, agent: agent, store: store, now: now)
                                .frame(width: 432).padding()
                            try render(detail, store: store, dark: english, file: output.appendingPathComponent("reading-\(index)-" + name))
                        }
                    }
                    let width: CGFloat = english ? 508 : 682
                    for (index, category) in GuideCategory.categories(for: agent).enumerated() {
                        let article = UsageGuideArticle(results: UsageGuideResults(agent: agent, category: category, query: ""),
                                                        category: category, agent: agent, store: store, now: now, width: width)
                            .frame(width: width).padding(16)
                        try render(article, store: store, dark: english, file: output.appendingPathComponent("article-\(index)-" + name))
                        if agent == .gemini && index == 0 {
                            let wide = UsageGuideArticle(results: UsageGuideResults(agent: agent, category: category, query: ""),
                                                         category: category, agent: agent, store: store, now: now, width: 1490)
                                .frame(width: 1490, height: 810, alignment: .top).clipped().padding(16)
                            try render(wide, store: store, dark: english, file: output.appendingPathComponent("wide-" + name))
                        }
                    }
                }
            }
        }
    }

    private func renderStates(_ states: [String]) throws {
        guard let path = ProcessInfo.processInfo.environment["YUSAGE_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set YUSAGE_SNAPSHOT_DIR to render reset messages.")
        }
        let output = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let oldZone = NSTimeZone.default
        NSTimeZone.default = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        defer { NSTimeZone.default = oldZone }
        for name in states {
            let now = name == "msgs-due" ? NewsFixture.due : NewsFixture.now
            let files = NewsFixture.files()
            defer { try? FileManager.default.removeItem(at: files.directory) }
            var ledger: CreditLedger
            if name == "pop-inferred" {
                let original = NewsFixture.items[0]
                let lead = try XCTUnwrap(ResetPostParser.parse(source: .tibo, url: XCTUnwrap(original.sourceURL),
                    text: "Global reset tomorrow at 4pm", published: XCTUnwrap(isoDate("2026-12-01T06:13:50Z"))))
                var unread = CreditLedger()
                _ = unread.record([lead, try XCTUnwrap(NewsFixture.items[1].publication)], now: now)
                let item = try XCTUnwrap(unread.activity.first { $0.isPreview })
                XCTAssertEqual(item.summary(in: .english, at: now),
                               "about tomorrow 8:00 AM · PT Dec 1, 4:00 PM · 9 hr left · Assumed Pacific Time")
                ledger = unread
            } else {
                ledger = try NewsFixture.ledger(name)
            }
            if name == "quota-banner" {
                _ = ledger.record(CreditReading(agent: .codex, source: "fixture", account: "fixture", capturedAt: now,
                    value: .inventory(count: 2, grants: nil), inventoryExpiry: now.addingTimeInterval(7 * 86_400)))
            }
            try files.write(ledger, to: "credits.json")
            try seedQuota(files, now: now, conditions: name == "pop-conditions")
            for language: AppLanguage in [.simplifiedChinese, .english] {
                var settings = UsageSettings()
                settings.language = language
                try files.write(settings, to: "settings.json")
                let store = UsageStore(files: files)
                store.notificationAuthorization = name == "msgs-notify-off" ? .undetermined : name == "msgs-notify-denied" ? .denied : .allowed
                let codexMirror = name.hasPrefix("msgs-codex-mirror")
                store.sourceStatuses = PublicResetSource.polled.map { source in
                    let failed = name == "msgs-offline" || name == "msgs-sources-failing" && source == .claudeDevs
                        || codexMirror && source == .tibo
                    return PublicSourceStatus(source: source, lastSuccess: now.addingTimeInterval(failed ? -38*60 : -120),
                                              lastFailure: failed ? now : nil)
                }
                for dark in [false, true] {
                    let suffix = (dark ? "dark" : "light") + "-" + (language == .english ? "en" : "zh")
                    let file = output.appendingPathComponent(name + "-" + suffix + ".png")
                    try autoreleasepool {
                        if name.hasPrefix("mb-") {
                            let news = MenuNews(alerts: store.credit.alerting(at: now))
                            let mode: MenuMode = name == "mb-rotate-unread" ? .rotate : name == "mb-events-unread" ? .events : .pinned
                            var selection = MenuSelection()
                            if mode == .rotate {
                                for seconds in [-24, -12, 0] {
                                    _ = selection.advance(mode: mode, panelOpen: false, now: now.addingTimeInterval(Double(seconds)),
                                                          eligible: store.activeAgents)
                                }
                            }
                            let visible = selection.agents(mode: mode, pinned: name == "mb-card-unread" ? [.codex] : [.codex, .claude],
                                                           pendingEvent: news.alerts.first?.agent, eligible: store.activeAgents)
                            let glyphs = visible.map { MenuGlyph(agent: $0, group: store.group(for: $0), newsMark: news.mark(for: $0), notice: nil) }
                            @MainActor func renderFrame(_ date: Date, to url: URL) throws {
                                let image = MenuGlyphImage.make(glyphs, palette: .color, shape: .square, frame: .square,
                                    now: date, dark: dark, motion: name != "mb-reduced-motion", hiddenArrival: news.hiddenArrival(visible: visible))
                                let view = Image(nsImage: image).resizable().interpolation(.none)
                                    .frame(width: image.size.width * 4, height: image.size.height * 4).padding(12)
                                try render(view, store: store, dark: dark, file: url)
                            }
                            try renderFrame(now, to: file)
                            if ["mb-pinned-unread", "mb-card-unread", "mb-reduced-motion"].contains(name) {
                                let still = name == "mb-reduced-motion"
                                let phase = still ? "-second-" : "-dim-"
                                let second = output.appendingPathComponent(name + phase + suffix + ".png")
                                try renderFrame(now.addingTimeInterval(1), to: second)
                                let identical = try Data(contentsOf: file) == Data(contentsOf: second)
                                XCTAssertEqual(identical, still, name)
                            }
                        } else if name.hasPrefix("pop-") {
                            try render(MenuQuotaPanel(store: store, fixedNow: now, openWorkspace: {}), store: store, dark: dark, file: file)
                        } else {
                            let navigation = WorkspaceNavigation()
                            let agent: Agent? = name == "msgs-filter-codex" || codexMirror ? .codex : name == "msgs-filter-empty" ? .claude : nil
                            if name.hasPrefix("quota-") { XCTAssertEqual(navigation.selection, .overview) }
                            else { navigation.select(.messages(agent)) }
                            navigation.showsSources = name == "msgs-sources-failing" || name == "msgs-codex-mirror-sources"
                            navigation.unreadOnly = name == "msgs-unread-only"
                            let height: CGFloat = switch name {
                            case "quota-banner": 718
                            case "msgs-unread": 805
                            default: 740
                            }
                            let page = WorkspacePanel(store: store, navigation: navigation, fixedNow: now)
                                .frame(width: name == "msgs-narrow" ? 540 : 1040, height: height)
                            try render(page, store: store, dark: dark, file: file)
                        }
                    }
                }
            }
        }
    }

    private func render(_ page: some View, store: UsageStore, dark: Bool, file: URL) throws {
        let view = page.background(Color(nsColor: .windowBackgroundColor))
            .environment(\.locale, store.locale.foundation).environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.displayScale, 2).accentColor(.blue)
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let bounds = NSRect(origin: .zero, size: host.fittingSize)
        let window = NewsSnapshotWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.contentView = host
        host.frame = bounds
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(bounds.width * 2)),
            pixelsHigh: Int(ceil(bounds.height * 2)), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = bounds.size
        host.cacheDisplay(in: bounds, to: bitmap)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: file)
    }

    private func seedQuota(_ files: UsageFiles, now: Date, conditions: Bool) throws {
        var ledger = QuotaLedger()
        for (agent, short, long): (Agent, Double?, Double) in [
            (.codex, 63, 39), (.claude, 77, 72), (.gemini, 83, 56), (.antigravity, 100, 100),
            (.grok, nil, 61), (.kimi, 89, 71), (.copilot, nil, 73)
        ] {
            let source: QuotaSource = switch agent {
            case .codex: .codexAppServer
            case .claude: .claudeDesktopCache
            case .gemini: .geminiWeb
            case .antigravity: .antigravityCLI
            case .kimi: .kimiCode
            case .copilot: .copilotCLI
            default: .grokCLI
            }
            var windows: [QuotaPeriod: QuotaWindow] = [:]
            if let short { windows[.fiveHours] = QuotaWindow(used: 100 - short, resetAt: now.addingTimeInterval(47 * 60)) }
            windows[agent == .copilot ? .month : .week] = QuotaWindow(used: 100 - long, resetAt: now.addingTimeInterval(2 * 86_400))
            // Include enough synthetic quota samples to show both consumption heatmaps.
            var history: [QuotaReading] = []
            for period in QuotaPeriod.allCases {
                guard let window = windows[period] else { continue }
                let count = period == .fiveHours ? 48 : 36
                let increments = (0..<count).map { Double([0, 1, 0, 4, 2, 0, 8, 0, 1, 3, 0][$0 % 11]) }
                let total = increments.reduce(0, +)
                var used = 0.0
                for offset in 0...count {
                    if offset > 0 { used += increments[offset - 1] }
                    let time = now.addingTimeInterval(Double((offset - count) * period.bucketMinutes * 60))
                    let point = try XCTUnwrap(QuotaWindow(used: window.used * used / total, resetAt: window.resetAt))
                    let group = QuotaGroup(id: "general", name: "共用额度", windows: [period: point])
                    history.append(QuotaReading(agent: agent, account: "fixture", source: source, capturedAt: time, groups: [group]))
                }
            }
            if conditions && agent == .gemini { windows[.week] = QuotaWindow(used: 44, resetAt: nil) }
            if conditions && agent == .claude { windows[.fiveHours] = QuotaWindow(used: 100, resetAt: now) }
            let date = conditions && agent == .grok ? now.addingTimeInterval(-2400) : now
            let group = QuotaGroup(id: "general", name: "共用额度", windows: windows)
            let reading = QuotaReading(agent: agent, account: "fixture", source: source, capturedAt: date, groups: [group],
                                       codexCreditBalance: agent == .codex ? .amount(120) : nil)
            _ = ledger.record(reading, now: now)
            if !conditions { ledger.seed(history, now: now) }
        }
        ledger.googleBalances = [
            .ai: GoogleBalance(value: 850, capturedAt: now, resetAt: nil, imported: false),
            .flow: GoogleBalance(value: 1050, capturedAt: now, resetAt: nil, imported: false),
            .colab: GoogleBalance(value: 96, capturedAt: now, resetAt: nil, imported: false)
        ]
        let routine = UsageNotice(id: "routine", agent: .codex, kind: .reset, title: "Codex 额度已重置",
            body: "5 小时额度进入新周期", observedAt: NewsFixture.time("2026-12-01T18:47"))
        let encoder = JSONEncoder()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(ledger)) as? [String: Any])
        json["lastResets"] = try JSONSerialization.jsonObject(with: encoder.encode([Agent.codex: routine]))
        let quota = try JSONDecoder().decode(QuotaLedger.self, from: JSONSerialization.data(withJSONObject: json))
        try files.write(quota, to: "quota.json")
    }
}

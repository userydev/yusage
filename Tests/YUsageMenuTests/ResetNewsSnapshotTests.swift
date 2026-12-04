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
            "pop-unread", "pop-many", "pop-upcoming-read", "pop-local-item", "pop-empty",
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
            let ledger: CreditLedger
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
            try files.write(ledger, to: "credits.json")
            try seedQuota(files, now: now)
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
                            navigation.select(name.hasPrefix("quota-") ? .overview : .messages(agent))
                            navigation.showsSources = name == "msgs-sources-failing" || name == "msgs-codex-mirror-sources"
                            navigation.unreadOnly = name == "msgs-unread-only"
                            let page = WorkspacePanel(store: store, navigation: navigation, fixedNow: now)
                                .frame(width: name == "msgs-narrow" ? 540 : 1040, height: 740)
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

    private func seedQuota(_ files: UsageFiles, now: Date) throws {
        var ledger = QuotaLedger()
        for (agent, short, long): (Agent, Double?, Double) in [
            (.codex, 63, 39), (.claude, 77, 72), (.antigravity, 100, 100), (.cursor, nil, 73), (.grok, nil, 61)
        ] {
            let source: QuotaSource = switch agent {
            case .codex: .codexAppServer
            case .claude: .claudeCLI
            case .antigravity: .antigravityCLI
            case .cursor: .cursorDesktop
            default: .grokCLI
            }
            var windows: [QuotaPeriod: QuotaWindow] = [:]
            if let short { windows[.fiveHours] = QuotaWindow(used: 100 - short, resetAt: now.addingTimeInterval(47 * 60)) }
            windows[agent == .cursor ? .month : .week] = QuotaWindow(used: 100 - long, resetAt: now.addingTimeInterval(2 * 86_400))
            let group = QuotaGroup(id: "general", name: "共用额度", windows: windows)
            _ = ledger.record(QuotaReading(agent: agent, account: "fixture", source: source, capturedAt: now, groups: [group]), now: now)
        }
        let routine = UsageNotice(id: "routine", agent: .codex, kind: .reset, title: "Codex 额度已重置",
            body: "5 小时额度进入新周期", observedAt: NewsFixture.time("2026-12-01T18:47"))
        let encoder = JSONEncoder()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(ledger)) as? [String: Any])
        json["lastResets"] = try JSONSerialization.jsonObject(with: encoder.encode([Agent.codex: routine]))
        let quota = try JSONDecoder().decode(QuotaLedger.self, from: JSONSerialization.data(withJSONObject: json))
        try files.write(quota, to: "quota.json")
    }
}

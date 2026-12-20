import AppKit
import SwiftUI
import XCTest
@testable import YUsage
@testable import YUsageCore

@MainActor
final class SessionMonitorTests: XCTestCase {
    func testLiveReadoutAndBreakdown() async throws {
        guard ProcessInfo.processInfo.environment["YUSAGE_LIVE_CODEX"] == "1" else {
            throw XCTSkip("Set YUSAGE_LIVE_CODEX=1 to check a local Codex session.")
        }
        let list = await CodexSessionLocator.snapshot()
        let session = try XCTUnwrap(list.sessions.first)
        let reader = CodexSessionReader()
        let first = try await reader.read(session.logURL)
        let tokens = SessionTokenBreakdown(first.usage)
        XCTAssertEqual(tokens.total, first.usage.total)
        XCTAssertGreaterThanOrEqual(tokens.fresh, 0)
        XCTAssertLessThanOrEqual(first.usage.reasoning, first.usage.output)
        let second = try await reader.read(session.logURL)
        XCTAssertEqual(SessionTokenBreakdown(second.usage).total, second.usage.total)
        print("Live readout: matched=\(list.focusedID == session.id), requests=\(first.requests), default project=\(first.estimates.project > 0), catalog=\(first.estimates.availableSkills), partial=\(first.isPartial)")
    }

    func testLiveTabSwitchResizesMenuWithoutChangingQuotaSettings() async throws {
        guard ProcessInfo.processInfo.environment["YUSAGE_LIVE_CODEX"] == "1" else {
            throw XCTSkip("Set YUSAGE_LIVE_CODEX=1 to check the local menu tab.")
        }
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = UsageStore(files: UsageFiles(directory: directory), offline: true)
        let controller = NSHostingController(rootView: MenuQuotaPanel(store: store, openWorkspace: {}))
        controller.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 381, height: 500),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.alphaValue = 0
        window.contentViewController = controller
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        let quota = controller.view.fittingSize
        let pinned = store.settings.pinned
        store.showsSessionTab = true
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(50))
            if controller.view.fittingSize.height > 440 { break }
        }
        let readout = controller.view.fittingSize
        XCTAssertEqual(readout.width, quota.width, accuracy: 1)
        XCTAssertGreaterThan(readout.height, 440)
        XCTAssertLessThan(readout.height, 660)
        store.showsSessionTab = false
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(controller.view.fittingSize.height, quota.height, accuracy: 1)
        XCTAssertEqual(store.settings.pinned, pinned)
    }

    func testAgedRunningStatusAndMeasuredAdvice() {
        let date = Date()
        var d = CodexSessionDiagnostics()
        d.status = .running
        d.updatedAt = date
        XCTAssertEqual(MenuSessionReadout.status(d, at: date), "运行中")
        XCTAssertEqual(MenuSessionReadout.status(d, at: date.addingTimeInterval(181)), "暂无新活动")
        d.status = .failed
        XCTAssertEqual(MenuSessionReadout.status(d, at: date), "本轮失败")
        d.usage = .init(total: 100, input: 85, cached: 60, written: 5, output: 15, reasoning: 8, unclassified: 0)
        let tokens = SessionTokenBreakdown(d.usage)
        XCTAssertEqual(tokens.total, 100)
        XCTAssertEqual(tokens.fresh, 20)
        XCTAssertEqual(tokens.input, 85)
        XCTAssertTrue(SessionExplanation.mix(tokens, requests: 3, locale: .english)?.contains("60%") == true)
        var detail = UsageSessionDetail()
        detail.unclassifiedTokens = 300
        XCTAssertEqual(SessionTokenBreakdown(detail).total, 300)
        XCTAssertTrue(SessionExplanation.summary(detail, locale: .simplifiedChinese)?.contains("缺少分项") == true)
    }

    func testSessionReadoutFitsPopover() throws {
        let session = CodexSessionLocator.Session(id: "test", title: "Example", project: "calendar-demo",
                                                  logURL: URL(fileURLWithPath: "/fixture"), updatedAt: .now)
        var d = CodexSessionDiagnostics()
        d.updatedAt = .now
        d.status = .running
        d.model = "gpt-6.2-sol"
        d.requests = 34
        d.contextWindow = 258_400
        d.openingInput = 18_900
        d.usage = .init(total: 1_220_000, input: 1_210_000, cached: 1_000_000, written: 0, output: 10_000, reasoning: 4000, unclassified: 0)
        d.last = .init(total: 87_205, input: 87_000, cached: 75_000, written: 0, output: 205, reasoning: 120, unclassified: 0)
        d.estimates.base = 4123
        d.estimates.project = 836
        d.estimates.developer = 869
        d.estimates.tools = 900
        d.estimates.memory = 2550
        d.estimates.environment = 147
        d.estimates.skills = 1564
        d.estimates.availableSkills = 32
        d.estimates.user = 1321
        d.estimates.loadedSkills = ["example-skill"]
        d.estimates.toolOutput = 37_400
        d.estimates.toolCalls = 28
        d.estimates.largestToolName = "read_file"
        d.estimates.largestToolOutput = 10_245
        for locale in [AppLocale.simplifiedChinese, .english] {
            let page = MenuSessionReadout(session: session, value: d, locale: locale)
                .frame(width: 355).padding(12).background(Color(nsColor: .windowBackgroundColor))
                .environment(\.locale, locale.foundation)
            let host = NSHostingView(rootView: page)
            let size = host.fittingSize
            XCTAssertEqual(size.width, 379, accuracy: 1)
            XCTAssertLessThan(size.height, 480)
            XCTAssertGreaterThan(size.height, 380)
            if let path = ProcessInfo.processInfo.environment["YUSAGE_SNAPSHOT_DIR"] {
                let output = URL(fileURLWithPath: path, isDirectory: true)
                try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
                let name = locale == .english ? "session-tab-en.png" : "session-tab-zh.png"
                let bounds = NSRect(origin: .zero, size: size)
                let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
                window.contentView = host
                host.frame = bounds
                host.layoutSubtreeIfNeeded()
                let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: bounds))
                host.cacheDisplay(in: bounds, to: bitmap)
                try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: output.appending(path: name))
            }
        }
    }
}

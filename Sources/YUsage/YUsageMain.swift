import AppKit
import Combine
import SwiftUI
import YUsageCore

@main
struct YUsageMain {
    @MainActor
    static func main() async {
        let root = ProcessInfo.processInfo.environment["YUSAGE_DATA_DIR"]
        let files = root.map { UsageFiles(directory: URL(fileURLWithPath: $0, isDirectory: true)) } ?? UsageFiles()
        if CommandLine.arguments.contains("--probe-public-feeds") {
            let report = await PublicResetPolling().poll(agents: [.codex, .antigravity], now: .now)
            for source in PublicResetSource.allCases {
                let newest = report.latest[source].map { "\($0.publishedAt.formatted(.iso8601)) \($0.sourceURL.absoluteString)" }
                let status = report.issues[source].map { "读取失败（\($0)）" } ?? "读取成功"
                print("\(source.agent.name) · \(source.label) · \(status) · \(newest ?? "暂无可核实帖子")")
            }
            if !report.failed.isEmpty { exit(EXIT_FAILURE) }
            return
        }
        if CommandLine.arguments.contains("--probe") {
            await probe(files)
            return
        }
        if CommandLine.arguments.contains("--capture-claude-statusline") {
            captureClaudeInput(files)
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = UsageApplication(files: files)
        app.delegate = delegate
        app.run()
        withExtendedLifetime(delegate) {}
    }

    private static func captureClaudeInput(_ files: UsageFiles) {
        var input = Data()
        var overLimit = false
        while let chunk = try? FileHandle.standardInput.read(upToCount: 65_536), !chunk.isEmpty {
            try? FileHandle.standardOutput.write(contentsOf: chunk)
            if !overLimit, input.count + chunk.count <= 1_000_000 { input.append(chunk) }
            else { overLimit = true }
        }
        if !overLimit { try? LocalProviders.captureClaudeStatusLine(input, into: files) }
    }

    private static func probe(_ files: UsageFiles) async {
        let providers = LocalProviders(files: files)
        var lines: [ProbeLine] = []
        await withTaskGroup(of: (Agent, ProbeReport).self) { group in
            for agent in Agent.allCases {
                group.addTask { (agent, await providers.read(agent)) }
            }
            for await (agent, result) in group {
                lines.append(ProbeLine(
                    agent: agent.name, source: result.reading?.source.label, issue: result.issue?.label,
                    capturedAt: result.reading?.capturedAt, groups: result.reading?.groups ?? [],
                    cards: result.credits?.availableCount,
                    login: result.login.map { $0 == .authenticated ? "已验证登录" : "已发现鉴权配置" }
                ))
            }
        }
        if let credits = await providers.readAntigravityCredits(), case .balance = credits.value {
            print("Antigravity 本机接口返回 AI 积分余额")
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let data = try? encoder.encode(lines.sorted { $0.agent < $1.agent }) {
            print(String(decoding: data, as: UTF8.self))
        }
    }
}

private struct ProbeLine: Encodable {
    let agent: String
    let source: String?
    let issue: String?
    let capturedAt: Date?
    let groups: [QuotaGroup]
    let cards: Int?
    let login: String?
}

@MainActor
private final class UsageApplication: NSObject, NSApplicationDelegate {
    private let store: UsageStore
    private let popover = NSPopover()
    private let workspaceNavigation = WorkspaceNavigation()
    private var workspace: NSWindow?
    private var item: NSStatusItem?
    private var changes: AnyCancellable?
    private var tick: Timer?
    private var animation: Timer?
    private var wake: NSObjectProtocol?
    private var activation: NSObjectProtocol?
    private var displayOptions: NSObjectProtocol?
    private var menuSelection = MenuSelection()
    private var lastMinute = Int.min
    private var animatedNotice: String?

    init(files: UsageFiles) {
        store = UsageStore(files: files)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item = status
        status.button?.target = self
        status.button?.action = #selector(togglePanel)
        status.button?.imagePosition = .imageOnly
        popover.behavior = .transient
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let panelHost = NSHostingController(rootView: QuotaPanel(
            store: store,
            openWorkspace: { [weak self] route in self?.showWorkspace(route) },
            close: { [weak self] in self?.popover.performClose(nil) }
        ))
        panelHost.sizingOptions = []
        popover.contentViewController = panelHost
        refreshFrontmostApplication()
        updateGlyph()
        changes = store.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in
                self?.updateGlyph()
                self?.startAnimation()
            }
        }
        tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickMenu() }
        }
        wake = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshFrontmostApplication()
                await self?.store.refresh(forceCredits: true)
            }
        }
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshFrontmostApplication() }
        }
        displayOptions = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.updateGlyph() }
        }
        store.start()
        if CommandLine.arguments.contains("--show-workspace") {
            showWorkspace()
        } else if CommandLine.arguments.contains("--show-panel") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                self?.showPanel()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWorkspace()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        tick?.invalidate()
        animation?.invalidate()
        if let wake { NSWorkspace.shared.notificationCenter.removeObserver(wake) }
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        if let displayOptions { NSWorkspace.shared.notificationCenter.removeObserver(displayOptions) }
    }

    @objc private func togglePanel() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPanel()
        }
    }

    private func showPanel() {
        guard !popover.isShown, let button = item?.button, button.window != nil else { return }
        let bounds = button.window?.screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 690, height: 760)
        popover.contentSize = NSSize(width: min(690, bounds.width - 24), height: min(745, bounds.height - 36))
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    private func showWorkspace(_ route: WorkspaceRoute = .calendar) {
        popover.performClose(nil)
        workspaceNavigation.select(route)
        if workspace == nil {
            let initialSize = NSSize(width: 920, height: 715)
            let minimumSize = NSSize(width: 540, height: 440)
            let frameName = NSWindow.FrameAutosaveName("YUsageWorkspace")
            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: initialSize),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
            )
            window.title = "YUsage"
            window.isReleasedWhenClosed = false
            let sidebarButton = NSButton(image: NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: nil)!,
                                         target: self, action: #selector(toggleWorkspaceSidebar))
            sidebarButton.isBordered = false
            sidebarButton.toolTip = "显示或隐藏侧栏"
            sidebarButton.setAccessibilityLabel("显示或隐藏侧栏")
            sidebarButton.frame.size = NSSize(width: 36, height: 24)
            let accessory = NSTitlebarAccessoryViewController()
            accessory.layoutAttribute = .right
            accessory.view = sidebarButton
            window.addTitlebarAccessoryViewController(accessory)
            let host = NSHostingController(rootView: WorkspacePanel(
                store: store, navigation: workspaceNavigation
            ))
            host.sizingOptions = []
            window.contentViewController = host
            let restored = window.setFrameUsingName(frameName)
            let contentSize = window.contentRect(forFrameRect: window.frame).size
            window.contentMinSize = minimumSize
            if !restored || contentSize.width < minimumSize.width || contentSize.height < minimumSize.height {
                window.setContentSize(initialSize)
                window.center()
            }
            window.setFrameAutosaveName(frameName)
            workspace = window
        }
        NSApp.activate()
        workspace?.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleWorkspaceSidebar() {
        if let workspace, workspace.contentLayoutRect.width < WorkspaceNavigation.compactWidth {
            workspaceNavigation.compactSidebar.toggle()
        } else {
            workspaceNavigation.showsSidebar.toggle()
        }
    }

    private func visibleAgents(at now: Date) -> [Agent] {
        let eligible = store.activeAgents
        let pending = store.credit.activity.first { eligible.contains($0.agent) && store.credit.unread.contains($0.id) }
        let recent = store.lastNotice.flatMap { now.timeIntervalSince($0.observedAt) <= 4 ? $0.agent : nil }
        return menuSelection.agents(
            mode: store.settings.mode, pinned: store.settings.pinned,
            pendingEvent: pending?.agent ?? recent, eligible: eligible
        )
    }

    private func refreshFrontmostApplication() {
        let app = NSWorkspace.shared.frontmostApplication
        guard app?.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        if menuSelection.setFrontmost(bundleIdentifier: app?.bundleIdentifier, now: .now) {
            updateGlyph()
        }
    }

    private func tickMenu() {
        let now = Date.now
        let minute = Int(now.timeIntervalSince1970 / 60)
        let changed = menuSelection.advance(
            mode: store.settings.mode, panelOpen: popover.isShown, now: now, eligible: store.activeAgents
        )
        let pulse = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion &&
            visibleAgents(at: now).contains { store.credit.hasUnread(agent: $0) }
        if changed || store.settings.mode == .events || minute != lastMinute || pulse {
            updateGlyph()
        }
        lastMinute = minute
    }

    private func startAnimation() {
        guard let current = store.lastNotice, current.kind == .reset, animatedNotice != current.id,
              Date.now.timeIntervalSince(current.observedAt) < 1,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        animatedNotice = current.id
        animation?.invalidate()
        animation = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateGlyph()
                if Date.now.timeIntervalSince(current.observedAt) >= 0.9 {
                    self?.animation?.invalidate()
                    self?.animation = nil
                }
            }
        }
    }

    private func updateGlyph() {
        let now = Date.now
        let glyphs = visibleAgents(at: now).map { agent in
            MenuGlyph(
                agent: agent, group: store.group(for: agent), creditMessage: store.credit.hasUnread(agent: agent),
                notice: store.lastNotice?.agent == agent ? store.lastNotice : nil
            )
        }
        if glyphs.isEmpty {
            item?.button?.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "YUsage")
            item?.button?.toolTip = "YUsage · Agent 与登录"
            item?.button?.setAccessibilityLabel("YUsage · Agent 与登录")
            return
        }
        let appearance = item?.button?.effectiveAppearance ?? NSApp.effectiveAppearance
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        item?.button?.image = MenuGlyphImage.make(glyphs, palette: store.settings.selectedMenuPalette, now: now, dark: dark,
                                                 motion: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        let text = glyphs.map { glyph in
            let periods = glyph.agent.periods(in: glyph.group)
            let windows = periods.map { period in
                guard let window = glyph.group?.windows[period] else { return period.name + "暂无额度" }
                let value = window.remaining.formatted(.number.precision(.fractionLength(0...1)))
                let reset = window.resetAt.map { $0 <= now ? "到点待确认" : PanelDate.reset($0, relativeTo: now) + " 重置" }
                return period.name + "剩余 \(value)%" + (reset.map { " · " + $0 } ?? "")
            }.joined(separator: "，")
            let stale = store.quota.readings[glyph.agent]?.isStale(at: now) == true ? "，上次读数" : ""
            let unread = glyph.creditMessage ? "，有未读重置卡消息" : ""
            return glyph.agent.name + " " + (periods.isEmpty ? "暂无额度" : windows) + stale + unread
        }.joined(separator: "\n")
        if let button = item?.button, button.toolTip != text {
            button.toolTip = text
            button.setAccessibilityLabel("YUsage " + text)
        }
    }
}

import AppKit
import Combine
import SwiftUI
import YUsageCore

@main
struct YUsageMain {
    @MainActor
    static func main() async {
        if CommandLine.arguments.dropFirst().first == "--validate-feed" {
            guard CommandLine.arguments.count == 3 else {
                print("用法：YUsage --validate-feed <文件>")
                exit(EXIT_FAILURE)
            }
            do {
                let file = try FileHandle(forReadingFrom: URL(fileURLWithPath: CommandLine.arguments[2]))
                defer { try? file.close() }
                let data = try file.read(upToCount: CuratedResetFeed.maxBytes + 1) ?? Data()
                let result = try CuratedResetFeed.validate(data)
                result.diagnostics.forEach { print($0) }
                print("通过 \(result.leads.count)，跳过 \(result.diagnostics.count - result.leads.count)")
                if !result.isValid { exit(EXIT_FAILURE) }
            } catch {
                print("拒收：\(error.localizedDescription)")
                exit(EXIT_FAILURE)
            }
            return
        }
        let root = ProcessInfo.processInfo.environment["YUSAGE_DATA_DIR"]
        let files = root.map { UsageFiles(directory: URL(fileURLWithPath: $0, isDirectory: true)) } ?? UsageFiles()
        if CommandLine.arguments.contains("--probe-public-feeds") {
            let report = await PublicResetPolling().poll(now: .now)
            for source in PublicResetSource.polled {
                let newest = report.latest[source].map { "\($0.publishedAt.formatted(.iso8601)) \($0.sourceURL.absoluteString)" }
                let status = report.issues[source].map { "读取失败（\($0)）" } ?? "读取成功"
                print("\(source.agent?.name ?? "全部 Agent") · \(source.label) · \(status) · \(newest ?? "暂无可核实帖子")")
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
                    codexCreditBalance: result.reading?.codexCreditBalance,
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
    let codexCreditBalance: CodexCreditBalance?
    let login: String?
}

struct ResetAnimation {
    let start: ContinuousClock.Instant
    var deadline: ContinuousClock.Instant { start.advanced(by: .milliseconds(900)) }

    init?(noticeAge: TimeInterval, now: ContinuousClock.Instant) {
        guard noticeAge < 0.9 else { return nil }
        start = now.advanced(by: .seconds(-max(0, noticeAge)))
    }

    func opacity(at now: ContinuousClock.Instant) -> Double {
        let progress = start.duration(to: now) / .milliseconds(600)
        return 0.6 + 0.4 * min(1, max(0, progress))
    }
}

@MainActor
private final class UsageApplication: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let store: UsageStore
    private let popover = NSPopover()
    private var localPopoverClickMonitor: Any?
    private var globalPopoverClickMonitor: Any?
    private let workspaceNavigation = WorkspaceNavigation()
    private var workspace: NSWindow?
    private weak var sidebarButton: NSButton?
    private var item: NSStatusItem?
    private var changes: AnyCancellable?
    private var tick: Timer?
    private var animation: Timer?
    private var newsPulse: Timer?
    private var wake: NSObjectProtocol?
    private var activation: NSObjectProtocol?
    private var displayOptions: NSObjectProtocol?
    private var menuSelection = MenuSelection()
    private var lastMinute = Int.min
    private var animatedNotice: String?
    private var resetAnimation: ResetAnimation?
    private var chromeLocale: AppLocale?

    init(files: UsageFiles) {
        store = UsageStore(files: files)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item = status
        status.button?.target = self
        status.button?.action = #selector(statusItemClicked(_:))
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        status.button?.imagePosition = .imageOnly
        popover.delegate = self
        popover.behavior = .transient
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        refreshFrontmostApplication()
        updateGlyph()
        changes = store.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in
                self?.startAnimation()
                self?.updateGlyph()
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
        store.openMessages = { [weak self] in self?.showWorkspace(.messages($0)) }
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

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { await store.refreshNotificationAuthorization() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWorkspace()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopPopoverClickMonitoring()
        tick?.invalidate()
        newsPulse?.invalidate()
        animation?.invalidate()
        if let wake { NSWorkspace.shared.notificationCenter.removeObserver(wake) }
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        if let displayOptions { NSWorkspace.shared.notificationCenter.removeObserver(displayOptions) }
    }

    @objc private func statusItemClicked(_ button: NSStatusBarButton) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || (event.type == .leftMouseUp && event.modifierFlags.contains(.control)) {
            showStatusMenu(from: button)
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            showPanel()
        }
    }

    private func showStatusMenu(from button: NSStatusBarButton) {
        popover.performClose(nil)
        let menu = NSMenu()
        menu.addItem(withTitle: store.locale.text("打开主窗口"), action: #selector(openWorkspaceFromStatusMenu),
                     keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: store.locale.text("退出 YUsage"), action: #selector(NSApplication.terminate(_:)),
                     keyEquivalent: "q").target = NSApp
        menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: button.bounds.minY), in: button)
    }

    @objc private func openWorkspaceFromStatusMenu() { showWorkspace() }

    private func showPanel() {
        guard !popover.isShown, let button = item?.button, button.window != nil else { return }
        let panelHost = NSHostingController(rootView: MenuQuotaPanel(store: store) { [weak self] in
            self?.showWorkspace()
        })
        panelHost.sizingOptions = [.preferredContentSize]
        popover.contentViewController = panelHost
        popover.contentSize = panelHost.view.fittingSize
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        if popover.isShown { startPopoverClickMonitoring() }
    }

    func popoverDidClose(_ notification: Notification) {
        if !popover.isShown { stopPopoverClickMonitoring() }
    }

    private func startPopoverClickMonitoring() {
        stopPopoverClickMonitoring()
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localPopoverClickMonitor = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
            MainActor.assumeIsolated { self?.dismissPopoverIfOutside(event) }
            return event
        }
        globalPopoverClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            Task { @MainActor in self?.popover.performClose(nil) }
        }
    }

    private func stopPopoverClickMonitoring() {
        if let localPopoverClickMonitor { NSEvent.removeMonitor(localPopoverClickMonitor) }
        if let globalPopoverClickMonitor { NSEvent.removeMonitor(globalPopoverClickMonitor) }
        localPopoverClickMonitor = nil
        globalPopoverClickMonitor = nil
    }

    private func dismissPopoverIfOutside(_ event: NSEvent) {
        guard popover.isShown, event.window !== popover.contentViewController?.view.window else { return }
        if let button = item?.button, let window = button.window {
            let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
            let click = event.window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
            if anchor.contains(click) { return }
        }
        popover.performClose(nil)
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
            sidebarButton.frame.size = NSSize(width: 36, height: 24)
            self.sidebarButton = sidebarButton
            localizeSidebarButton(in: store.locale)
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

    private func localizeSidebarButton(in locale: AppLocale) {
        let label = locale.text("显示或隐藏侧栏")
        sidebarButton?.toolTip = label
        sidebarButton?.setAccessibilityLabel(label)
    }

    @objc private func toggleWorkspaceSidebar() {
        if let workspace, workspace.contentLayoutRect.width < WorkspaceNavigation.compactWidth {
            workspaceNavigation.compactSidebar.toggle()
        } else {
            workspaceNavigation.showsSidebar.toggle()
        }
    }

    private func visibleAgents(at now: Date, news: MenuNews) -> [Agent] {
        let eligible = store.activeAgents
        let pending = news.alerts.first { eligible.contains($0.agent) }
        let recent = store.lastNotice.flatMap { $0.kind == .reset && now.timeIntervalSince($0.observedAt) <= 4 ? $0.agent : nil }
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
        let news = MenuNews(alerts: store.credit.alerting(at: now))
        let visible = visibleAgents(at: now, news: news)
        let pulse = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion &&
            visible.contains { news.mark(for: $0) != nil }
        if changed || store.settings.mode == .events || minute != lastMinute || pulse {
            updateGlyph()
        }
        lastMinute = minute
    }

    private func startAnimation() {
        guard let current = store.lastNotice, current.kind == .reset, animatedNotice != current.id,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let timing = ResetAnimation(noticeAge: Date.now.timeIntervalSince(current.observedAt),
                                          now: .now) else { return }
        animatedNotice = current.id
        resetAnimation = timing
        animation?.invalidate()
        animation = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.animatedNotice == current.id else { return }
                if ContinuousClock.now >= timing.deadline {
                    self.animation?.invalidate()
                    self.animation = nil
                    self.resetAnimation = nil
                }
                self.updateGlyph()
            }
        }
    }

    private func updateGlyph() {
        let now = Date.now
        let locale = store.locale
        if chromeLocale != locale {
            chromeLocale = locale
            item?.button?.setAccessibilityHelp(locale.text("点按查看剩余额度。弹窗底部可打开主窗口和快捷设置。"))
            localizeSidebarButton(in: locale)
        }
        let news = MenuNews(alerts: store.credit.alerting(at: now))
        let visible = visibleAgents(at: now, news: news)
        let arrival = news.hiddenArrival(visible: visible)
        let motion = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if motion, let arrival, (0..<15).contains(now.timeIntervalSince(arrival)) {
            if newsPulse == nil {
                newsPulse = Timer.scheduledTimer(withTimeInterval: 1.0 / 15, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.updateGlyph() }
                }
            }
        } else {
            newsPulse?.invalidate()
            newsPulse = nil
        }
        let glyphs = visible.map { agent in
            MenuGlyph(
                agent: agent, group: store.group(for: agent), newsMark: news.mark(for: agent),
                notice: store.lastNotice?.agent == agent ? store.lastNotice : nil
            )
        }
        let appearance = item?.button?.effectiveAppearance ?? NSApp.effectiveAppearance
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let opacity = store.lastNotice?.id == animatedNotice ? resetAnimation?.opacity(at: .now) : nil
        item?.button?.image = MenuGlyphImage.make(glyphs, palette: store.settings.selectedMenuPalette,
                                                 shape: store.settings.shape, frame: store.settings.selectedMenuFrame,
                                                 now: now, dark: dark,
                                                 motion: motion, resetOpacity: opacity ?? 1, hiddenArrival: arrival)
        let unread = store.credit.messages(at: now).filter { store.credit.isUnread($0.id) }
        if let tip = MenuNews.tooltip(unread, locale: locale) {
            if item?.button?.toolTip != tip {
                item?.button?.toolTip = tip
                item?.button?.setAccessibilityLabel(tip)
            }
            return
        }
        if glyphs.isEmpty {
            let title = "YUsage · " + locale.text("Agent 与登录")
            item?.button?.toolTip = title
            item?.button?.setAccessibilityLabel(title)
            return
        }
        let text = glyphs.map { glyph in
            let periods = glyph.agent.periods(in: glyph.group)
            let windows = periods.map { period in
                let name = locale.period(period)
                guard let window = glyph.group?.windows[period] else { return locale.text("%@暂无额度", name) }
                let value = formatQuotaPercent(window.remaining, locale: locale)
                let reset = window.resetAt.map {
                    $0 <= now ? locale.text("到点待确认") : locale.text("%@ 重置", PanelDate.reset($0, relativeTo: now, locale: locale))
                }
                return locale.text("%@剩余 %@", name, value) + (reset.map { " · " + $0 } ?? "")
            }.joined(separator: locale.text("，"))
            let stale = store.quota.readings[glyph.agent]?.isStale(at: now) == true ? locale.text("，上次读数") : ""
            return glyph.agent.name + " " + (periods.isEmpty ? locale.text("暂无额度") : windows) + stale
        }.joined(separator: "\n")
        if let button = item?.button, button.toolTip != text {
            button.toolTip = text
            button.setAccessibilityLabel("YUsage " + text)
        }
    }
}

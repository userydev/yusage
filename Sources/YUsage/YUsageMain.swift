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
        if let origin = CommandLine.arguments.dropFirst().first, origin.hasPrefix("chrome-extension://") {
            guard origin == ChromeBridge.origin else { return }
            ChromeBridge.run(files: files)
            return
        }
        if CommandLine.arguments.contains("--capture-claude-statusline") {
            captureClaudeInput(files)
            return
        }
        if CommandLine.arguments.contains("--probe-claude-local") {
            let report = await LocalProviders(files: files).read(.claude, claudeMode: claudeMode(files))
            if let snapshot = report.reading {
                print(snapshot.source.label, snapshot.capturedAt.formatted(.iso8601))
                for period in [QuotaPeriod.fiveHours, .week] {
                    if let window = snapshot.groups.first?.windows[period] {
                        print(period.rawValue, window.remaining, window.resetAt?.formatted(.iso8601) ?? "—")
                    }
                }
                if let cards = report.credits {
                    print("重置卡", cards.availableCount ?? 0, cards.earliestExpiry?.formatted(.iso8601) ?? "—")
                }
            } else {
                print(ProbeIssue.noLocalSnapshot.label)
            }
            return
        }
        if CommandLine.arguments.contains("--offline"),
           CommandLine.arguments.contains("--probe") || CommandLine.arguments.contains("--probe-public-feeds") {
            print("离线模式只支持 --probe-claude-local")
            return
        }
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
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = UsageApplication(files: files)
        app.delegate = delegate
        app.run()
        withExtendedLifetime(delegate) {}
    }

    private static func claudeMode(_ files: UsageFiles) -> ClaudeQuotaMode {
        files.read(UsageSettings.self, from: "settings.json")?.claudeMode ?? .automatic
    }

    private static func captureClaudeInput(_ files: UsageFiles) {
        var input = Data()
        var capture = claudeMode(files) != .desktop
        while let chunk = try? FileHandle.standardInput.read(upToCount: 65_536), !chunk.isEmpty {
            try? FileHandle.standardOutput.write(contentsOf: chunk)
            if capture, input.count + chunk.count <= 1_000_000 { input.append(chunk) }
            else { capture = false }
        }
        if capture { try? LocalProviders.captureClaudeStatusLine(input, into: files) }
    }

    private static func probe(_ files: UsageFiles) async {
        let providers = LocalProviders(files: files)
        let mode = claudeMode(files)
        var lines: [ProbeLine] = []
        await withTaskGroup(of: (Agent, ProbeReport).self) { group in
            for agent in Agent.displayedAgents {
                group.addTask { (agent, await providers.read(agent, claudeMode: mode)) }
            }
            for await (agent, result) in group {
                for client in Agent.supportedAgents where client.quotaOwner == agent {
                    lines.append(ProbeLine(
                        agent: client.name, source: result.reading?.source.label, issue: result.issue?.label,
                        capturedAt: result.reading?.capturedAt, groups: result.reading?.groups ?? [],
                        cards: result.credits?.availableCount,
                        codexCreditBalance: result.reading?.codexCreditBalance,
                        login: result.login.map { $0 == .authenticated ? "已验证登录" : "已发现鉴权配置" }
                    ))
                }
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

/// The menu sleeps until its next visible change. Store and workspace events can wake it earlier.
struct MenuSchedule {
    private(set) var period: QuotaPeriod?
    private var alternateAt: Date?

    mutating func update(at now: Date, display: MenuQuotaDisplay, next: Date, rotation: Date?,
                         resetAt: Date?, pulse: Bool, motion: Bool) -> (deadline: Date, opacity: Double) {
        var due = min(next, rotation ?? .distantFuture)
        if display == .alternate {
            if now >= (alternateAt ?? .distantPast) {
                period = period == .fiveHours ? .week : .fiveHours
                alternateAt = now.addingTimeInterval(5)
            }
            due = min(due, alternateAt ?? .distantFuture)
        } else {
            alternateAt = nil
            period = nil
        }
        if motion && pulse { due = min(due, Date(timeIntervalSince1970: floor(now.timeIntervalSince1970) + 1)) }
        if let resetAt {
            let age = now.timeIntervalSince(resetAt)
            if age < 4 { due = min(due, resetAt.addingTimeInterval(4)) }
            if motion && (0..<0.6).contains(age) {
                return (min(due, now.addingTimeInterval(0.08)), 0.6 + 0.4 * age / 0.6)
            }
        }
        return (due, 1)
    }
}

@MainActor
private final class UsageApplication: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private let store: UsageStore
    private let popover = NSPopover()
    private weak var popoverAnchor: NSStatusBarButton?
    private var localPopoverClickMonitor: Any?
    private var globalPopoverClickMonitor: Any?
    private let workspaceNavigation = WorkspaceNavigation()
    private var workspace: NSWindow?
    private weak var sidebarButton: NSButton?
    private var combinedItem: NSStatusItem?
    private var agentItems: [Agent: NSStatusItem] = [:]
    private let newsDot = MenuNewsDot()
    private var observers = Set<AnyCancellable>()
    private var tick: Timer?
    private var updatePending = false
    private var menuSelection = MenuSelection()
    private var running: Set<String> = []
    private var schedule = MenuSchedule()
    private var rotatingQuotaPeriod: QuotaPeriod? { schedule.period }
    private var chromeLocale: AppLocale?

    init(files: UsageFiles) {
        store = UsageStore(files: files, offline: CommandLine.arguments.contains("--offline"))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        combinedItem = makeStatusItem()
        popover.delegate = self
        popover.behavior = .transient
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let workspace = NSWorkspace.shared
        let center = workspace.notificationCenter
        // Permission, progress and error changes only affect the panels.
        func observe<Value>(_ value: Published<Value>.Publisher) {
            value.dropFirst().sink { [weak self] _ in self?.requestUpdate() }.store(in: &observers)
        }
        observe(store.$settings)
        observe(store.$quota)
        observe(store.$clients)
        observe(store.$credit)
        observe(store.$lastReset)
        center.publisher(for: NSWorkspace.didWakeNotification).sink { [weak self] _ in
            self?.refreshFrontmostApplication()
            self?.requestUpdate()
            Task { await self?.store.refreshAfterWake() }
        }.store(in: &observers)
        center.publisher(for: NSWorkspace.didActivateApplicationNotification).sink { [weak self] _ in
            self?.refreshFrontmostApplication()
        }.store(in: &observers)
        center.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification).sink { [weak self] _ in
            self?.requestUpdate()
        }.store(in: &observers)
        let supported = Set(Agent.supportedAgents.compactMap(\.desktopBundleIdentifier))
        workspace.publisher(for: \.runningApplications).map { apps in
            supported.intersection(apps.lazy.compactMap { $0.isTerminated ? nil : $0.bundleIdentifier })
        }.removeDuplicates().sink { [weak self] ids in
            guard let self else { return }
            self.running = ids
            if self.menuSelection.effectiveMode(self.store.settings.mode) == .followApps { self.requestUpdate() }
        }.store(in: &observers)
        refreshFrontmostApplication()
        requestUpdate()
        store.openMessages = { [weak self] in self?.showWorkspace(.messages($0)) }
        store.start()
        if CommandLine.arguments.contains("--show-quotas") || CommandLine.arguments.contains("--show-workspace") {
            showWorkspace()
        } else if CommandLine.arguments.contains("--show-panel") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                if let self, let button = self.firstStatusButton {
                    self.showPanel(from: button)
                }
            }
        }
    }

    private func makeStatusItem(autosaveName: String? = nil) -> NSStatusItem {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let autosaveName { status.autosaveName = autosaveName }
        status.button?.target = self
        status.button?.action = #selector(statusItemClicked(_:))
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        status.button?.imagePosition = .imageOnly
        return status
    }

    private var firstStatusButton: NSStatusBarButton? {
        if let combinedItem, combinedItem.isVisible { return combinedItem.button }
        return Agent.allCases.lazy.compactMap { self.agentItems[$0]?.button }.first
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { await store.refreshNotificationAuthorization() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Activating a menu-bar app to present a sheet can also trigger a reopen.
        // Reuse its existing route so the sheet's presenting view stays mounted.
        if let workspace, workspace.isVisible {
            (workspace.attachedSheet ?? workspace).makeKeyAndOrderFront(nil)
        } else {
            showWorkspace()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopPopoverClickMonitoring()
        tick?.invalidate()
        observers.removeAll()
        store.stop()
        newsDot.stop()
    }

    @objc private func statusItemClicked(_ button: NSStatusBarButton) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || (event.type == .leftMouseUp && event.modifierFlags.contains(.control)) {
            showStatusMenu(from: button)
        } else if popover.isShown && popoverAnchor === button {
            popover.performClose(nil)
        } else {
            showPanel(from: button)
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

    private func showPanel(from button: NSStatusBarButton) {
        guard button.window != nil else { return }
        if popover.isShown { popover.close() }
        let panelHost = NSHostingController(rootView: MenuQuotaPanel(store: store) { [weak self] in
            self?.showWorkspace()
        })
        panelHost.sizingOptions = [.preferredContentSize]
        popover.contentViewController = panelHost
        popover.contentSize = panelHost.view.fittingSize
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        if popover.isShown {
            popoverAnchor = button
            startPopoverClickMonitoring()
            requestUpdate()
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if !popover.isShown {
            popoverAnchor = nil
            popover.contentViewController = nil
            stopPopoverClickMonitoring()
            requestUpdate()
        }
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
        if let button = popoverAnchor, let window = button.window {
            let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
            let click = event.window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
            if anchor.contains(click) { return }
        }
        popover.performClose(nil)
    }

    private func showWorkspace(_ route: WorkspaceRoute = .overview) {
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
            window.title = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "YUsage"
            window.isReleasedWhenClosed = false
            window.delegate = self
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

    func windowWillClose(_ notification: Notification) {
        // Drop the SwiftUI view tree and its timelines when only the menu bar remains.
        if notification.object as? NSWindow === workspace { workspace = nil }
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

    private func combinedMenuWidth(_ eligible: [Agent], reservingNews: Bool) -> CGFloat {
        let counts = Dictionary(uniqueKeysWithValues: eligible.map { agent in
            let glyph = MenuGlyph(agent: agent, group: store.group(for: agent), newsMark: nil, notice: nil)
            return (agent, glyph.periods(compact: false, preferredPeriod: rotatingQuotaPeriod).count)
        })
        let single = MenuGlyphImage.combinedWidth(periodCounts: counts.values.max().map { [$0] } ?? [],
                                                reservingNews: reservingNews)
        guard menuSelection.effectiveMode(store.settings.mode) == .pinned else { return single }
        // Keep the slot wide enough for the full pinned list while a foreground app takes priority.
        let pinned = MenuSelection().agents(mode: .pinned, pinned: store.settings.pinned,
                                            pendingEvent: nil, eligible: eligible)
        let fallback = MenuGlyphImage.combinedWidth(periodCounts: pinned.compactMap { counts[$0] },
                                                   reservingNews: reservingNews)
        return max(single, fallback)
    }

    private func refreshFrontmostApplication() {
        let app = NSWorkspace.shared.frontmostApplication
        guard app?.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        if menuSelection.setFrontmost(bundleIdentifier: app?.bundleIdentifier, now: .now) {
            requestUpdate()
        }
    }

    private func requestUpdate() {
        guard !updatePending else { return }
        updatePending = true
        Task { @MainActor [weak self] in
            self?.updatePending = false
            self?.updateGlyph()
        }
    }

    private func updateGlyph() {
        let now = Date.now
        let mode = menuSelection.effectiveMode(store.settings.mode)
        let eligible = store.activeAgents
        _ = menuSelection.advance(mode: mode, panelOpen: popover.isShown, now: now, eligible: eligible)
        let locale = store.locale
        if chromeLocale != locale {
            chromeLocale = locale
            localizeSidebarButton(in: locale)
        }
        let snapshot = store.menuNews(at: now)
        let news = snapshot.news
        let reset = store.lastReset
        let recent = reset.flatMap { now.timeIntervalSince($0.observedAt) < 4 ? $0.agent : nil }
        let pending = news.alerts.first { eligible.contains($0.agent.quotaOwner) }
        let visible = menuSelection.agents(mode: mode, pinned: store.settings.pinned, pendingEvent: pending?.agent ?? recent,
                                           eligible: eligible, runningBundleIdentifiers: running)
        let separate = mode == .followApps && !visible.isEmpty
        synchronizeAgentItems(separate ? visible : [])
        let glyphs = visible.map { agent in
            MenuGlyph(agent: agent, group: store.group(for: agent), newsMark: news.mark(for: agent),
                      notice: reset?.agent == agent ? .reset : nil)
        }
        let motion = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let frame = schedule.update(at: now, display: store.settings.menuQuotaDisplay, next: snapshot.nextUpdate,
                                    rotation: menuSelection.rotationAt, resetAt: reset?.observedAt,
                                    pulse: !separate && glyphs.contains { $0.newsMark != nil }, motion: motion)
        tick?.invalidate()
        let timer = Timer(fire: frame.deadline, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.requestUpdate() }
        }
        tick = timer
        RunLoop.main.add(timer, forMode: .common)
        if separate {
            for glyph in glyphs {
                guard let item = agentItems[glyph.agent] else { continue }
                let alerts = news.alerts.filter { $0.agent == glyph.agent }
                updateStatusItem(item, glyphs: [glyph], compact: true, arrival: alerts.map(\.observedAt).max(),
                                 alertTooltip: MenuNews.tooltip(alerts, locale: locale), now: now, opacity: frame.opacity)
            }
        } else if let combinedItem {
            updateStatusItem(combinedItem, glyphs: glyphs, compact: false, arrival: news.hiddenArrival(visible: visible),
                             alertTooltip: snapshot.tooltip, now: now, opacity: frame.opacity,
                             minimumWidth: combinedMenuWidth(eligible, reservingNews: !news.alerts.isEmpty))
        }
    }

    private func synchronizeAgentItems(_ agents: [Agent]) {
        let desired = Set(agents)
        for agent in agentItems.keys.filter({ !desired.contains($0) }) {
            guard let item = agentItems.removeValue(forKey: agent) else { continue }
            if item.button === popoverAnchor { popover.performClose(nil) }
            NSStatusBar.system.removeStatusItem(item)
        }
        for agent in agents where agentItems[agent] == nil {
            agentItems[agent] = makeStatusItem(autosaveName: "YUsage.\(agent.rawValue)")
        }
        if let status = combinedItem, status.isVisible != agents.isEmpty {
            if !agents.isEmpty { newsDot.stop() }
            if !agents.isEmpty && status.button === popoverAnchor { popover.performClose(nil) }
            status.isVisible = agents.isEmpty
        }
    }

    private func updateStatusItem(_ item: NSStatusItem, glyphs: [MenuGlyph], compact: Bool, arrival: Date?,
                                  alertTooltip: String?, now: Date, opacity: Double, minimumWidth: CGFloat = 0) {
        guard let button = item.button else { return }
        let locale = store.locale
        let motion = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let appearance = button.effectiveAppearance
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let image = MenuGlyphImage.make(glyphs, palette: store.settings.selectedMenuPalette,
                                        shape: store.settings.shape, frame: store.settings.selectedMenuFrame,
                                        now: now, dark: dark, motion: motion, resetOpacity: opacity,
                                        hiddenArrival: arrival, drawsDot: compact, compact: compact,
                                        preferredPeriod: rotatingQuotaPeriod, minimumWidth: minimumWidth)
        if compact && item.length != image.size.width { item.length = image.size.width }
        button.image = image
        if !compact { newsDot.update(button: button, arrival: arrival, now: now, motion: motion, dark: dark) }
        button.setAccessibilityHelp(locale.text("点按查看剩余额度。弹窗底部可打开主窗口和快捷设置。"))
        if !compact, let alertTooltip {
            if button.toolTip != alertTooltip {
                button.toolTip = alertTooltip
                button.setAccessibilityLabel(alertTooltip)
            }
            return
        }
        if glyphs.isEmpty {
            let title = "YUsage · " + locale.text("Agent 管理")
            button.toolTip = title
            button.setAccessibilityLabel(title)
            return
        }
        let text = glyphs.map { glyph in
            let periods = glyph.periods(compact: compact, preferredPeriod: rotatingQuotaPeriod)
            let windows = periods.map { period in
                let name = locale.period(period)
                guard let window = glyph.group?.windows[period] else { return locale.text("%@暂无额度", name) }
                let value = formatQuotaPercent(window.remaining, locale: locale)
                let reset = window.resetAt.map {
                    $0 <= now ? locale.text("到点待确认") : locale.text("%@ 重置", PanelDate.reset($0, relativeTo: now, locale: locale))
                }
                return locale.text("%@剩余 %@", name, value) + " · " + (reset ?? locale.text("重置时间未知"))
            }.joined(separator: locale.text("，"))
            let stale = store.menuReading(for: glyph.agent)?.isStale(at: now) == true ? locale.text("，上次读数") : ""
            return glyph.agent.name + " " + (periods.isEmpty ? locale.text("暂无额度") : windows) + stale
        }.joined(separator: "\n")
        let tooltip = alertTooltip.map { text + "\n" + $0 } ?? text
        if button.toolTip != tooltip {
            button.toolTip = tooltip
            button.setAccessibilityLabel("YUsage " + tooltip)
        }
    }
}

import AppKit
import Combine
import SwiftUI
import UserNotifications
import YUsageCore

enum MenuPalette: String, CaseIterable, Codable, Identifiable {
    case black, color
    var id: Self { self }
    var name: String { self == .black ? "黑色" : "彩色" }
}

enum MenuFrameShape: String, CaseIterable, Codable, Identifiable, Sendable {
    case square, round
    var id: Self { self }
    var name: String { self == .square ? "方形" : "圆形" }
}

enum MenuQuotaDisplay: String, CaseIterable, Codable, Identifiable {
    case together, alternate
    var id: Self { self }
    var name: String { self == .together ? "同时显示" : "每 5 秒轮换" }
}

struct UsageSettings: Codable {
    var shape: PixelShape = .square
    var mode: MenuMode = .pinned
    var menuQuotaDisplay: MenuQuotaDisplay = .together
    var pinned: [Agent] = [.codex, .claude]
    var group: [Agent: String] = [:]
    var resets: Set<Agent> = []
    var publicFeeds: Bool?
    private(set) var migratedPublicNotifications = false
    var mutedPublicNotifications: Set<Agent>? = []
    var mutedArrivals: Set<Agent> = []
    var readsPublicFeeds: Bool { publicFeeds != false }
    var publicSubscriptions: Set<Agent> {
        readsPublicFeeds ? Set(Agent.supportedAgents.filter(isMonitoring)) : []
    }
    func allowsNotification(_ item: UsageNotice, authorization: NotificationPermission) -> Bool {
        guard authorization == .allowed, isMonitoring(item.agent) else { return false }
        switch item.kind {
        case .reset: return resetNotificationsEnabled(item.agent)
        case .arrival: return arrivalNotificationsEnabled(item.agent)
        case .announcement:
            if case .scheduled = item.details { return arrivalNotificationsEnabled(item.agent) }
            return publicNotificationsEnabled(item.agent)
        }
    }

    func arrivalNotificationsEnabled(_ agent: Agent) -> Bool {
        (agent == .codex || agent == .claude) && !mutedArrivals.contains(agent)
    }

    func resetNotificationsEnabled(_ agent: Agent) -> Bool {
        resets.contains { $0.quotaOwner == agent.quotaOwner }
    }

    func publicNotificationsEnabled(_ agent: Agent) -> Bool {
        guard let mutedPublicNotifications else { return true }
        return Agent.allCases.contains { $0.quotaOwner == agent.quotaOwner && !mutedPublicNotifications.contains($0) }
    }

    var paused: Set<Agent>?
    func isMonitoring(_ agent: Agent) -> Bool {
        guard Agent.supportedAgents.contains(agent) else { return false }
        guard let paused else { return true }
        return Agent.allCases.contains { $0.quotaOwner == agent.quotaOwner && !paused.contains($0) }
    }

    mutating func setMonitoring(_ enabled: Bool, for agent: Agent) {
        let clients = Agent.allCases.filter { $0.quotaOwner == agent.quotaOwner }
        var paused = paused ?? []
        if enabled { paused.subtract(clients) } else { paused.formUnion(clients) }
        self.paused = paused
    }

    var menuPalette: MenuPalette?
    var menuFrame: MenuFrameShape?
    var language: AppLanguage?
    var claudeMode: ClaudeQuotaMode = .automatic
    // Preserve the older preference when saving quota settings.
    private(set) var longContextThreshold: Int?
    private enum CodingKeys: String, CodingKey {
        case shape, mode, pinned, group, resets, publicFeeds, mutedPublicNotifications, paused, menuPalette, menuFrame, language
        case menuQuotaDisplay, mutedArrivals, claudeMode
        case longContextThreshold
    }
    private enum LegacyKey: CodingKey { case credits }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        shape = try c.decodeIfPresent(PixelShape.self, forKey: .shape) ?? shape
        mode = try c.decodeIfPresent(MenuMode.self, forKey: .mode) ?? mode
        menuQuotaDisplay = try c.decodeIfPresent(MenuQuotaDisplay.self, forKey: .menuQuotaDisplay) ?? menuQuotaDisplay
        pinned = try c.decodeIfPresent([Agent].self, forKey: .pinned) ?? pinned
        group = try c.decodeIfPresent([Agent: String].self, forKey: .group) ?? group
        resets = try c.decodeIfPresent(Set<Agent>.self, forKey: .resets) ?? resets
        publicFeeds = try c.decodeIfPresent(Bool.self, forKey: .publicFeeds)
        mutedPublicNotifications = try c.decodeIfPresent(Set<Agent>.self, forKey: .mutedPublicNotifications)
        if mutedPublicNotifications == nil {
            migratedPublicNotifications = true
            let legacy = try decoder.container(keyedBy: LegacyKey.self)
            let enabled = try legacy.decodeIfPresent(Set<Agent>.self, forKey: .credits) ?? []
            mutedPublicNotifications = enabled.isEmpty ? [] : Set(Agent.allCases).subtracting(enabled)
        }
        // Through 0.1.5 the public notification switch also muted personal card arrivals.
        // Capture that preference once, before a user changes either switch.
        mutedArrivals = try c.decodeIfPresent(Set<Agent>.self, forKey: .mutedArrivals)
            ?? (mutedPublicNotifications ?? []).intersection([.codex, .claude])
        paused = try c.decodeIfPresent(Set<Agent>.self, forKey: .paused)
        menuPalette = try c.decodeIfPresent(MenuPalette.self, forKey: .menuPalette)
        menuFrame = try c.decodeIfPresent(MenuFrameShape.self, forKey: .menuFrame)
        language = try c.decodeIfPresent(AppLanguage.self, forKey: .language)
        claudeMode = try c.decodeIfPresent(String.self, forKey: .claudeMode).flatMap(ClaudeQuotaMode.init) ?? .automatic
        longContextThreshold = try c.decodeIfPresent(Int.self, forKey: .longContextThreshold)
    }
    var selectedMenuPalette: MenuPalette { menuPalette ?? .color }
    var selectedMenuFrame: MenuFrameShape { menuFrame ?? .square }
    var selectedLanguage: AppLanguage { language ?? .system }
}

struct LocalAgentClient: Equatable {
    let app: URL?
    let cli: URL?
    var installed: Bool { app != nil || cli != nil }
}

struct RefreshQueue {
    struct Request {
        var agents: Set<Agent>
        var forceCredits: Bool
        var onWake = false
        var retryFailures = false
        var manualAgents: Set<Agent> = []

        func shouldProbe(_ agent: Agent, monitoring: Bool) -> Bool {
            agents.contains(agent) && (monitoring || manualAgents.contains(agent))
        }
    }

    private(set) var active: Request?
    private var pending: Request?

    /// The caller that starts the first round drains all queued requests.
    mutating func begin(agents: Set<Agent>, forceCredits: Bool, manual: Bool = false, onWake: Bool = false,
                        retryFailures: Bool = false) -> Bool {
        guard let active else {
            self.active = Request(agents: agents, forceCredits: forceCredits, onWake: onWake,
                                  retryFailures: retryFailures, manualAgents: manual ? agents : [])
            return true
        }
        // A passive Gemini check in flight never reads browsers. Queue a separate manual check.
        var shared = agents.intersection(active.agents)
        if manual && !active.manualAgents.contains(.gemini) { shared.remove(.gemini) }
        if manual { self.active?.manualAgents.formUnion(shared) }
        let missing = agents.subtracting(shared)
        let needsForce = forceCredits && !active.forceCredits
        let needsRetry = retryFailures && !active.retryFailures
        if !missing.isEmpty || needsForce || onWake || needsRetry {
            var next = pending ?? Request(agents: [], forceCredits: false)
            next.agents.formUnion(missing)
            if manual { next.manualAgents.formUnion(missing) }
            next.onWake = next.onWake || onWake
            next.forceCredits = next.forceCredits || needsForce
            next.retryFailures = next.retryFailures || needsRetry
            pending = next
        }
        return false
    }

    // Remove a skipped background probe before yielding. A manual request arriving
    // before the task group consumes its nil result must start a fresh probe.
    mutating func startProbe(_ agent: Agent, monitoring: Bool) -> Bool {
        guard active?.shouldProbe(agent, monitoring: monitoring) == true else {
            finishProbe(agent)
            return false
        }
        return true
    }

    mutating func finishProbe(_ agent: Agent) {
        active?.agents.remove(agent)
        active?.manualAgents.remove(agent)
    }

    mutating func advance(currentSubscriptions: Set<Agent>? = nil) {
        active = pending
        pending = nil
        if let currentSubscriptions { active?.agents = currentSubscriptions }
    }
}

enum AccountStatus: Equatable {
    case connected, localConfiguration, missing, signIn, permission, cached, noQuota, waiting, unavailable, inClient

    var label: String {
        switch self {
        case .connected: "额度已连接"
        case .localConfiguration: "已发现鉴权配置"
        case .missing: "未安装"
        case .signIn: "待登录"
        case .permission: "待读取授权"
        case .cached: "仅有上次读数"
        case .noQuota: "已登录 · 暂无额度"
        case .waiting: "等待读取"
        case .unavailable: "暂不可用"
        case .inClient: "在客户端查看登录状态"
        }
    }
}

@MainActor
final class UsageStore: ObservableObject {
    @Published private(set) var quota: QuotaLedger
    @Published private(set) var credit: CreditLedger {
        didSet { cachedMenuNews = nil }
    }
    private var cachedMenuNews: MenuNewsSnapshot?

    func menuNews(at now: Date) -> MenuNewsSnapshot {
        if let cachedMenuNews, cachedMenuNews.isCurrent(at: now, locale: locale) { return cachedMenuNews }
        let snapshot = MenuNewsSnapshot(ledger: credit, now: now, locale: locale)
        cachedMenuNews = snapshot
        return snapshot
    }

    @Published private(set) var settings: UsageSettings
    @Published private(set) var issues: [Agent: ProbeIssue] = [:]
    @Published private(set) var clients: [Agent: LocalAgentClient] = [:]
    @Published private(set) var login: [Agent: LoginEvidence] = [:]
    @Published private(set) var refreshing = false
    enum ManualCheck {
        case checking
        case finished(at: Date, updated: Bool, issue: ProbeIssue?)
    }
    @Published private(set) var manualChecks: [Agent: ManualCheck] = [:]
    var locale: AppLocale { settings.selectedLanguage.resolved() }
    @Published private(set) var notificationIssue = false
    @Published var notificationAuthorization: NotificationPermission = .undetermined
    @Published var sourceStatuses: [PublicSourceStatus] = []
    @Published private(set) var retryingPublicSources = false
    var openMessages: ((Agent?) -> Void)?
    @Published private(set) var diskIssue = false
    @Published private(set) var lastReset: (agent: Agent, observedAt: Date)?

    let offline: Bool
    private let files: UsageFiles
    var claudeQuotaPaths: ClaudeQuotaPaths { ClaudeQuotaPaths(files: files) }
    private let providers: LocalProviders
    private let quotaProbe: @Sendable (Agent, Bool, ClaudeQuotaMode) async -> ProbeReport
    private lazy var publicCredits = PublicResetPolling()
    private let notifications = SystemNotifications()
    private let permissionAccess: any NotificationPermissionAccess
    private var lastCreditPoll: Date?
    private var chromeUpdates: AnyCancellable?
    private var polling: [Task<Void, Never>] = []
    private var quotaNeedsSave = false
    private var refreshPolicy = QuotaRefreshPolicy()
    private var quotaQueue = RefreshQueue()
    private var creditQueue = RefreshQueue()

    init(files: UsageFiles = UsageFiles(), offline: Bool = false, permissionAccess: (any NotificationPermissionAccess)? = nil,
         quotaProbe: (@Sendable (Agent) async -> ProbeReport)? = nil) {
        self.offline = offline
        self.permissionAccess = permissionAccess ?? notifications
        self.files = files
        let providers = LocalProviders(files: files)
        self.providers = providers
        self.quotaProbe = { agent, manual, mode in
            if let quotaProbe { return await quotaProbe(agent) }
            if agent == .gemini {
                var result = GoogleChrome.read(files: files)
                let recent = result.reading?.isStale(at: .now) == false
                if manual || !recent {
                    let panel = await GooglePanels.read(includeBrowser: manual)
                    if let reading = panel.reading, reading.capturedAt > (result.reading?.capturedAt ?? .distantPast) {
                        result.reading = reading
                        if let balance = panel.googleBalances[.ai],
                           balance.capturedAt > (result.googleBalances[.ai]?.capturedAt ?? .distantPast) {
                            result.googleBalances[.ai] = balance
                        } else if result.googleBalances[.ai]?.fromGoogleOne != true {
                            result.googleBalances[.ai] = nil
                        }
                    }
                    for (unit, balance) in panel.googleBalances where unit != .ai {
                        result.googleBalances[unit] = balance
                    }
                }
                if result.reading == nil && result.googleBalances.isEmpty { result.issue = .noLocalSnapshot }
                return result
            }
            return await providers.read(agent, claudeMode: mode)
        }
        var cachedQuota = files.read(QuotaLedger.self, from: "quota.json") ?? QuotaLedger()
        cachedQuota.discardUnverifiedKimiWeek()
        quota = cachedQuota
        credit = files.read(CreditLedger.self, from: "credits.json") ?? CreditLedger()
        settings = files.read(UsageSettings.self, from: "settings.json") ?? UsageSettings()
        if settings.migratedPublicNotifications { saveSettings() }
        if credit.hasExpiredUnread(at: .now) {
            credit.trim(at: .now)
            persist(credit, to: "credits.json")
        }
        discoverClients()
    }

    func start() {
        guard polling.isEmpty else { return }
        if !offline {
            chromeUpdates = DistributedNotificationCenter.default().publisher(for: ChromeBridge.notification)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    guard let self, self.isMonitoring(.gemini) else { return }
                    self.acceptGoogleUsage(GoogleChrome.read(files: self.files))
                }
        }
        notifications.configure(locale: locale) { [weak self] id, agent in
            self?.openNotice(id: id, agent: agent)
        }
        let permission = Task { await refreshNotificationAuthorization() }
        func poll(every seconds: TimeInterval, _ action: @escaping @MainActor (UsageStore) async -> Void) {
            polling.append(Task { [weak self] in
                await permission.value
                while !Task.isCancelled {
                    if let self { await action(self) } else { return }
                    do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
                }
            })
        }
        poll(every: QuotaRefreshPolicy.pollInterval) { await $0.refresh() }
        if !offline { poll(every: 300) { await $0.refreshCreditSources() } }
    }

    func stop() {
        polling.forEach { $0.cancel() }
        polling.removeAll()
        chromeUpdates = nil
        flushQuota()
    }

    func retryAt(_ agent: Agent, now: Date) -> Date? {
        refreshPolicy.retryAt(agent.quotaOwner, now: now)
    }

    func refreshManually(_ agent: Agent) async {
        let owner = agent.quotaOwner
        guard owner.monitorsQuota, !(offline && (owner.quotaNeedsNetwork || owner == .gemini)),
              retryAt(owner, now: .now) == nil else { return }
        if case .checking = manualChecks[owner] { return }
        await refresh(agent: owner)
    }

    func refresh(forceCredits: Bool = false, agent only: Agent? = nil, monitoringOnly: Bool = false) async {
        discoverClients()
        let candidates = only.map { [$0.quotaOwner] } ?? availableAgents.filter(isMonitoring)
        let manual = only != nil && !monitoringOnly
        let activity = offline || manual || forceCredits || candidates.allSatisfy({ !$0.quotaNeedsNetwork })
            ? QuotaActivity() : QuotaActivity.current()
        let selected = candidates.filter {
            refreshPolicy.shouldRead($0, reading: quota.readings[$0], activity: activity,
                                     manual: manual || forceCredits, now: .now)
        }
        guard !selected.isEmpty || forceCredits else { return }
        // Mark only admitted requests. An existing refresh may drain this request.
        if manual, let owner = selected.first { manualChecks[owner] = .checking }
        guard quotaQueue.begin(agents: Set(selected), forceCredits: forceCredits, manual: manual) else { return }
        refreshing = true
        defer { refreshing = false }
        while let request = quotaQueue.active {
            if !request.agents.isEmpty { await probeQuotas(request.agents) }
            if request.forceCredits { await refreshCreditSources(force: true) }
            quotaQueue.advance()
        }
    }

    private func readQuota(_ agent: Agent) async -> ProbeReport? {
        guard !offline || agent == .claude || agent == .opencode else { return nil }
        guard quotaQueue.startProbe(agent, monitoring: isMonitoring(agent)) else { return nil }
        return await quotaProbe(agent, quotaQueue.active?.manualAgents.contains(agent) == true, settings.claudeMode)
    }

    private func probeQuotas(_ selected: Set<Agent>) async {
        let mode = settings.claudeMode
        defer { flushQuota() }
        await withTaskGroup(of: (Agent, ProbeReport?).self) { group in
            for agent in selected { group.addTask { (agent, await self.readQuota(agent)) } }
            for await (agent, report) in group {
                if agent == .claude, mode != settings.claudeMode { continue }
                let manual = quotaQueue.active?.manualAgents.contains(agent) == true
                quotaQueue.finishProbe(agent)
                guard let report else {
                    if manual { manualChecks[agent] = .finished(at: .now, updated: false, issue: .unavailable) }
                    continue
                }
                let updated = agent == .gemini ? acceptGoogleUsage(report) : await apply(report, for: agent)
                if manual, case .checking = manualChecks[agent] {
                    flushQuota()
                    manualChecks[agent] = .finished(at: .now, updated: updated, issue: report.issue)
                }
            }
        }
    }

    private func apply(_ report: ProbeReport, for agent: Agent) async -> Bool {
        let mode = settings.claudeMode
        let previousQuota = quota.readings[agent]?.capturedAt
        let previousCards = credit.readings[agent]?.capturedAt
        refreshPolicy.record(agent, issue: report.issue, now: .now)
        if issues[agent] != report.issue { issues[agent] = report.issue }
        if login[agent] != report.login { login[agent] = report.login }

        // Inventory can change while the quota snapshot stays the same.
        if let cards = report.credits {
            await recordCredit(cards)
            if agent == .claude, mode != settings.claudeMode { return false }
        } else if agent == .claude, credit.readings[agent] != nil {
            _ = credit.clearMissingClaudeInventory()
            persist(credit, to: "credits.json")
        }
        let cardsChanged = credit.readings[agent]?.capturedAt != previousCards
        var next = quota
        let reconciled = agent == .claude && next.reconcileClaudeSnapshot(report.reading)
        if !reconciled, let previousQuota, let reading = report.reading, previousQuota >= reading.capturedAt,
           agent == .claude || report.historicalReadings.isEmpty { return cardsChanged }
        guard reconciled || report.reading != nil || !report.historicalReadings.isEmpty else { return cardsChanged }
        let now = Date.now
        if !report.historicalReadings.isEmpty { next.seed(report.historicalReadings, now: now) }
        let resets = report.reading.map { next.record($0, now: now) } ?? []
        quota = next
        quotaNeedsSave = true
        if !resets.isEmpty {
            flushQuota()
            await publish(resets)
        }
        return cardsChanged || quota.readings[agent]?.capturedAt != previousQuota
    }

    // Automatic probes share one atomic write. Flush before a reset notification, manual feedback or exit.
    private func flushQuota() {
        guard quotaNeedsSave else { return }
        do {
            try files.write(quota, to: "quota.json")
            quotaNeedsSave = false
        } catch { diskIssue = true }
    }

    @discardableResult
    func acceptGoogleUsage(_ report: ProbeReport) -> Bool {
        var next = quota
        if issues[.gemini] != report.issue { issues[.gemini] = report.issue }
        if report.issue == nil, case .finished = manualChecks[.gemini] { manualChecks[.gemini] = nil }
        var changed = false
        if let reading = report.reading, reading.agent == .gemini, [.geminiUsage, .geminiImport, .geminiWeb].contains(reading.source),
           reading.capturedAt > (next.readings[.gemini]?.capturedAt ?? .distantPast) {
            _ = next.record(reading, now: .now)
            changed = true
            // The desktop panel may belong to a different account after a sign-in change.
            if reading.source != .geminiWeb && report.googleBalances[.ai] == nil &&
                next.googleBalances?[.ai]?.fromGoogleOne != true { next.googleBalances?[.ai] = nil }
        }
        for (unit, balance) in report.googleBalances {
            if unit == .ai && balance.fromGoogleOne != true &&
                balance.capturedAt != next.readings[.gemini]?.capturedAt { continue }
            if let old = next.googleBalances?[unit], old.capturedAt >= balance.capturedAt { continue }
            if next.googleBalances == nil { next.googleBalances = [:] }
            next.googleBalances?[unit] = balance
            changed = true
        }
        if changed {
            quota = next
            quotaNeedsSave = true
            flushQuota()
        }
        return changed
    }

    var availableAgents: [Agent] {
        MenuSelection.quotaAgents(Agent.supportedAgents.filter {
            clients[$0]?.installed == true || quota.readings[$0] != nil || ($0 == .gemini && quota.googleBalances?.isEmpty == false)
        })
    }

    var activeAgents: [Agent] { availableAgents.filter { $0.monitorsQuota && isMonitoring($0) } }
    var pinnedQuotaAgents: [Agent] { MenuSelection.quotaAgents(settings.pinned) }

    func isMonitoring(_ agent: Agent) -> Bool { settings.isMonitoring(agent) }

    func setMonitoring(_ enabled: Bool, for agent: Agent) {
        settings.setMonitoring(enabled, for: agent)
        sourcesChanged(refresh: false)
    }

    func setClaudeMode(_ mode: ClaudeQuotaMode) {
        guard settings.claudeMode != mode else { return }
        settings.claudeMode = mode
        saveSettings()
        // Drop only the current display and reset baseline. Keep history, notices and preferences.
        quotaQueue.finishProbe(.claude)
        manualChecks[.claude] = nil
        issues[.claude] = nil
        if quota.reconcileClaudeSnapshot(nil) {
            quotaNeedsSave = true
            flushQuota()
        }
        if mode == .statusLine, credit.clearMissingClaudeInventory() {
            persist(credit, to: "credits.json")
        }
        if isMonitoring(.claude) {
            Task { await refresh(agent: .claude, monitoringOnly: true) }
        }
    }

    func accountStatus(for agent: Agent, at now: Date) -> AccountStatus {
        let agent = agent.quotaOwner
        if login[agent] == .localConfiguration { return .localConfiguration }
        if clients[agent]?.cli == nil && desktopApplications(for: agent).isEmpty && agent != .gemini { return .missing }
        if issues[agent] == .signInRequired { return .signIn }
        if issues[agent] == .credentialsUnavailable { return .permission }
        if issues[agent] == .noWindows, login[agent] == .authenticated { return .noQuota }
        if let reading = quota.readings[agent] {
            return reading.source == .claudeDesktop || reading.source == .geminiImport || reading.isStale(at: now) || issues[agent] != nil ? .cached : .connected
        }
        if login[agent] == .authenticated { return .noQuota }
        if issues[agent] == .noLocalSnapshot { return .waiting }
        if !agent.monitorsQuota || issues[agent] == .unsupportedClient { return .inClient }
        return issues[agent] == nil ? .waiting : .unavailable
    }

    func desktopApplications(for agent: Agent) -> [URL] {
        Agent.allCases.compactMap { $0.quotaOwner == agent.quotaOwner ? clients[$0]?.app : nil }
    }

    private func discoverClients() {
        let detected = Dictionary(uniqueKeysWithValues: Agent.supportedAgents.map { agent in
            let app = agent.desktopBundleIdentifier.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            return (agent, LocalAgentClient(app: app, cli: LocalProviders.executable(for: agent)))
        })
        if clients != detected { clients = detected }
    }

    func group(for agent: Agent) -> QuotaGroup? {
        guard let reading = menuReading(for: agent) else { return nil }
        return reading.groups.first { $0.id == settings.group[reading.agent] } ?? reading.groups.first
    }

    func menuReading(for agent: Agent) -> QuotaReading? {
        quota.readings[agent.quotaOwner]
    }

    func setGroup(_ group: String, for agent: Agent) { settings.group[agent] = group; saveSettings() }
    func setShape(_ shape: PixelShape) { settings.shape = shape; saveSettings() }
    func setMenuPalette(_ palette: MenuPalette) { settings.menuPalette = palette; saveSettings() }
    func setMenuFrame(_ frame: MenuFrameShape) { settings.menuFrame = frame; saveSettings() }
    func setMenuQuotaDisplay(_ display: MenuQuotaDisplay) { settings.menuQuotaDisplay = display; saveSettings() }
    func setLanguage(_ language: AppLanguage) { settings.language = language; saveSettings(); notifications.registerActions(locale: locale) }
    func setMode(_ mode: MenuMode) { settings.mode = mode; saveSettings() }

    func togglePinned(_ agent: Agent) {
        let owner = agent.quotaOwner
        var pinned = pinnedQuotaAgents
        if pinned.contains(owner) {
            guard pinned.count > 1 else { return }
            pinned.removeAll { $0 == owner }
        } else {
            pinned.append(owner)
            if pinned.count > 4 { pinned.removeFirst() }
        }
        settings.pinned = pinned
        saveSettings()
    }

    func sendTestNotification() async {
        await refreshNotificationAuthorization()
        guard notificationAuthorization == .allowed else { notificationIssue = true; return }
        let posted = await notifications.post(UsageNotice(
            id: "yusage-test-notification", agent: .codex, kind: .reset, title: "YUsage 测试通知",
            body: "此通知用于确认本机通知权限。", observedAt: .now
        ), locale: locale)
        notificationIssue = !posted
    }

    func refreshNotificationAuthorization() async {
        let current = await permissionAccess.permission()
        if notificationAuthorization != current { notificationAuthorization = current }
    }

    func enableNotifications() async {
        await refreshNotificationAuthorization()
        switch notificationAuthorization {
        case .denied:
            permissionAccess.openSettings()
        case .undetermined:
            await permissionAccess.authorize()
            await refreshNotificationAuthorization()
        case .allowed: break
        }
    }

    @discardableResult
    func setAlerts(_ enabled: Bool, kind: NoticeKind, agent: Agent) -> Task<Void, Never>? {
        let clients = Agent.allCases.filter { $0.quotaOwner == agent.quotaOwner }
        switch kind {
        case .reset:
            if enabled { settings.resets.insert(agent.quotaOwner) } else { settings.resets.subtract(clients) }
        case .arrival:
            guard agent == .codex || agent == .claude else { return nil }
            if enabled { settings.mutedArrivals.remove(agent) } else { settings.mutedArrivals.insert(agent) }
        case .announcement:
            var muted = settings.mutedPublicNotifications ?? []
            if enabled { muted.subtract(clients) } else { muted.formUnion(clients) }
            settings.mutedPublicNotifications = muted
        }
        saveSettings()
        guard enabled else { return nil }
        return Task { await enableNotifications() }
    }

    func publicNotificationsEnabled(_ agent: Agent) -> Bool {
        settings.publicNotificationsEnabled(agent)
    }

    func setPublicFeeds(_ enabled: Bool) {
        settings.publicFeeds = enabled
        sourcesChanged()
    }

    private func sourcesChanged(refresh: Bool = true) {
        saveSettings()
        let selected = settings.publicSubscriptions
        sourceStatuses.removeAll { status in
            status.source.agent.map { !selected.contains($0) } ?? selected.isEmpty
        }
        if refresh { Task { await refreshCreditSources() } }
    }

    func markRead(id: String) {
        credit.markRead(id: id)
        persist(credit, to: "credits.json")
    }

    func markAllRead(agent: Agent?) {
        credit.markAllRead(agent: agent)
        persist(credit, to: "credits.json")
    }

    func openNotice(_ item: UsageNotice) {
        openNotice(id: item.id, agent: item.agent)
    }

    func openNotice(id: String, agent: Agent?, openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }) {
        let current = credit.activity.first { $0.id == id }
        if current != nil { markRead(id: id) }
        if let current, current.retraction == nil, let url = current.sourceURL { openURL(url) }
        else { openMessages?(current?.agent ?? agent) }
    }

    func codexCreditValue(at now: Date) -> String? {
        guard let reading = quota.readings[.codex], let balance = reading.codexCreditBalance else { return nil }
        let value: String
        switch balance {
        case let .amount(amount):
            let formatted = amount.formatted(.number.locale(locale.foundation).precision(.fractionLength(0...2)))
            value = locale.text("积分 %@", formatted)
        case .unlimited:
            value = locale.text("积分不限量")
        }
        return reading.isStale(at: now) ? locale.text("上次 %@", value) : value
    }

    func refreshAfterWake() async {
        async let quotas: Void = refresh()
        await refreshCreditSources(onWake: true)
        await quotas
    }

    func retryFailedPublicSources() {
        guard !retryingPublicSources, sourceStatuses.contains(where: { $0.canRetry(at: .now) }) else { return }
        retryingPublicSources = true
        Task { await refreshCreditSources(retryFailures: true) }
    }

    private func refreshCreditSources(force: Bool = false, onWake: Bool = false, retryFailures: Bool = false) async {
        guard !offline else { return }
        guard creditQueue.begin(agents: settings.publicSubscriptions, forceCredits: force,
                                onWake: onWake, retryFailures: retryFailures) else { return }
        while let request = creditQueue.active {
            await pollCreditSources(request)
            if request.retryFailures { retryingPublicSources = false }
            creditQueue.advance(currentSubscriptions: settings.publicSubscriptions)
        }
    }

    private func pollCreditSources(_ request: RefreshQueue.Request) async {
        let announcements = files.announcements().filter { isMonitoring($0.agent) }
        if !announcements.isEmpty {
            let notices = credit.record(announcements, now: .now)
            persist(credit, to: "credits.json")
            await publish(notices)
        }
        let publicReport = await publicCredits.poll(agents: request.agents, now: .now, onWake: request.onWake,
                                                    retryFailures: request.retryFailures)
        let selected = settings.publicSubscriptions
        let statuses = publicReport.statuses.filter { $0.source.agent.map(selected.contains) ?? !selected.isEmpty }
        if statuses != sourceStatuses { sourceStatuses = statuses }
        let leads = publicReport.leads.filter { selected.contains($0.agent) }
        let successful = publicReport.successfulSources.intersection(sourceStatuses.map(\.source))
        if !leads.isEmpty || !successful.isEmpty || credit.hasExpiredUnread(at: .now) {
            let result = credit.record(leads, now: .now, successfulSources: successful)
            persist(credit, to: "credits.json")
            notifications.withdraw(result.withdrawn)
            await publish(result.toNotify)
        }
        if isMonitoring(.antigravity), request.forceCredits || request.onWake || !request.retryFailures,
           request.forceCredits || (lastCreditPoll ?? credit.readings[.antigravity]?.capturedAt)
               .map({ Date.now.timeIntervalSince($0) >= 900 }) ?? true {
            if !request.forceCredits {
                let activity = QuotaActivity.current()
                guard activity.active.contains(.antigravity) || activity.running.contains(.antigravity) else { return }
            }
            lastCreditPoll = .now
            if let balance = await providers.readAntigravityCredits() { await recordCredit(balance) }
        }
    }

    private func recordCredit(_ reading: CreditReading) async {
        if let previous = credit.readings[reading.agent], previous.source == reading.source,
           previous.account == reading.account, previous.capturedAt >= reading.capturedAt { return }
        let notices = credit.record(reading)
        persist(credit, to: "credits.json")
        await publish(notices)
    }

    private func publish(_ notices: [UsageNotice]) async {
        for item in notices {
            guard isMonitoring(item.agent) else { continue }
            lastReset = item.kind == .reset ? (item.agent, item.observedAt) : nil
            if settings.allowsNotification(item, authorization: notificationAuthorization) {
                let posted = await notifications.post(item, locale: locale)
                notificationIssue = !posted
            }
        }
    }

    private func saveSettings() { persist(settings, to: "settings.json") }

    private func persist(_ value: some Encodable, to name: String) {
        do { try files.write(value, to: name) } catch { diskIssue = true }
    }
}

@MainActor
protocol NotificationPermissionAccess {
    func permission() async -> NotificationPermission
    func authorize() async
    func openSettings()
}

@MainActor
private final class SystemNotifications: NSObject, UNUserNotificationCenterDelegate, NotificationPermissionAccess {
    func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private var center: UNUserNotificationCenter?

    private var receive: ((String, Agent?) -> Void)?

    func configure(locale: AppLocale, receive: @escaping (String, Agent?) -> Void) {
        self.receive = receive
        registerActions(locale: locale)
    }

    func registerActions(locale: AppLocale) {
        notificationCenter()?.setNotificationCategories([NewsNotification.actions(locale)])
    }

    func permission() async -> NotificationPermission {
        guard let center = notificationCenter() else { return .undetermined }
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .denied: return .denied
        case .authorized, .provisional, .ephemeral: return .allowed
        default: return .undetermined
        }
    }

    func authorize() async {
        _ = try? await notificationCenter()?.requestAuthorization(options: [.alert, .sound])
    }

    func withdraw(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        notificationCenter()?.removePendingNotificationRequests(withIdentifiers: ids)
        notificationCenter()?.removeDeliveredNotifications(withIdentifiers: ids)
    }

    func post(_ item: UsageNotice, locale: AppLocale) async -> Bool {
        guard let center = notificationCenter() else { return false }
        let text = NewsNotification.content(item, locale: locale, now: .now)
        do {
            try await center.add(UNNotificationRequest(identifier: item.id, content: text, trigger: nil))
            return true
        } catch {
            return false
        }
    }

    private func notificationCenter() -> UNUserNotificationCenter? {
        if let center { return center }
        guard Bundle.main.bundleIdentifier != nil else { return nil }
        let value = UNUserNotificationCenter.current()
        value.delegate = self
        center = value
        return value
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard [UNNotificationDefaultActionIdentifier, NewsNotification.openAction].contains(response.actionIdentifier) else { return }
        let data = response.notification.request.content.userInfo
        guard let id = data["noticeID"] as? String else { return }
        let agent = (data["agent"] as? String).flatMap(Agent.init(rawValue:))
        await MainActor.run { receive?(id, agent) }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

enum NotificationPermission { case undetermined, denied, allowed }

enum NewsNotification {
    static let category = "reset-news.original"
    static let openAction = "reset-news.open"
    static func actions(_ locale: AppLocale) -> UNNotificationCategory {
        let open = UNNotificationAction(identifier: openAction, title: locale.text("查看原帖"), options: [.foreground])
        return UNNotificationCategory(identifier: category, actions: [open], intentIdentifiers: [], options: [])
    }

    static func content(_ item: UsageNotice, locale: AppLocale, now: Date) -> UNMutableNotificationContent {
        let text = UNMutableNotificationContent()
        text.sound = .default
        guard item.category != nil else {
            text.title = item.localizedTitle(in: locale)
            text.body = item.localizedBody(in: locale)
            return text
        }
        text.title = "YUsage"
        text.body = item.localizedTitle(in: locale) + " · " + item.summary(in: locale, at: now, style: .full)
        if let quote = item.quote {
            text.body += "\n" + (item.author.map { locale.text("@%@：%@", $0, quote) } ?? quote)
        }
        text.userInfo = ["noticeID": item.id, "agent": item.agent.rawValue]
        if let url = item.sourceURL {
            text.categoryIdentifier = category
            text.userInfo["sourceURL"] = url.absoluteString
        }
        return text
    }
}

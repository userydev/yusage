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
    var readsPublicFeeds: Bool { publicFeeds != false }
    var publicSubscriptions: Set<Agent> {
        readsPublicFeeds ? Set(Agent.allCases).subtracting(paused ?? []) : []
    }
    func allowsNotification(_ item: UsageNotice, authorization: NotificationPermission) -> Bool {
        guard authorization == .allowed, paused?.contains(item.agent) != true else { return false }
        return item.kind == .reset ? resets.contains(item.agent) : mutedPublicNotifications?.contains(item.agent) != true
    }
    var paused: Set<Agent>?
    var menuPalette: MenuPalette?
    var menuFrame: MenuFrameShape?
    var language: AppLanguage?
    private var storedLongContextThreshold: Int?
    var longContextThreshold: Int {
        get { storedLongContextThreshold ?? 200_000 }
        set { storedLongContextThreshold = newValue }
    }
    private enum CodingKeys: String, CodingKey {
        case shape, mode, pinned, group, resets, publicFeeds, mutedPublicNotifications, paused, menuPalette, menuFrame, language
        case menuQuotaDisplay
        case storedLongContextThreshold = "longContextThreshold"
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
        paused = try c.decodeIfPresent(Set<Agent>.self, forKey: .paused)
        menuPalette = try c.decodeIfPresent(MenuPalette.self, forKey: .menuPalette)
        menuFrame = try c.decodeIfPresent(MenuFrameShape.self, forKey: .menuFrame)
        language = try c.decodeIfPresent(AppLanguage.self, forKey: .language)
        storedLongContextThreshold = try c.decodeIfPresent(Int.self, forKey: .storedLongContextThreshold)
    }
    var selectedMenuPalette: MenuPalette { menuPalette ?? .color }
    var selectedMenuFrame: MenuFrameShape { menuFrame ?? .square }
    var selectedLanguage: AppLanguage { language ?? .system }
}

struct LocalAgentClient {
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
        if manual { self.active?.manualAgents.formUnion(agents.intersection(active.agents)) }
        let missing = agents.subtracting(active.agents)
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
    case connected, sharedGrok, localConfiguration, missing, signIn, permission, cached, noQuota, waiting, unavailable, inClient

    var label: String {
        switch self {
        case .connected: "额度已连接"
        case .sharedGrok: "已关联 Grok Build"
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
    @Published private(set) var claudeSigningIn = false
    @Published private(set) var claudeSignInMessage: String?
    var locale: AppLocale { settings.selectedLanguage.resolved() }
    @Published private(set) var notificationIssue = false
    @Published var notificationAuthorization: NotificationPermission = .undetermined
    @Published var sourceStatuses: [PublicSourceStatus] = []
    @Published private(set) var retryingPublicSources = false
    var openMessages: ((Agent?) -> Void)?
    @Published private(set) var diskIssue = false
    @Published private(set) var lastNotice: UsageNotice?

    let tokenCalendar: TokenCalendarStore
    private let files: UsageFiles
    private let providers: LocalProviders
    private let quotaProbe: @Sendable (Agent) async -> ProbeReport
    private let publicCredits = PublicResetPolling()
    private let notifications = SystemNotifications()
    private let permissionAccess: any NotificationPermissionAccess
    private var lastCreditPoll: Date?
    private var polling: Task<Void, Never>?
    private var creditPolling: Task<Void, Never>?
    private var quotaQueue = RefreshQueue()
    private var creditQueue = RefreshQueue()

    init(files: UsageFiles = UsageFiles(), permissionAccess: (any NotificationPermissionAccess)? = nil,
         quotaProbe: (@Sendable (Agent) async -> ProbeReport)? = nil) {
        self.permissionAccess = permissionAccess ?? notifications
        self.files = files
        tokenCalendar = TokenCalendarStore(files: files)
        let providers = LocalProviders(files: files)
        self.providers = providers
        self.quotaProbe = quotaProbe ?? { await providers.read($0) }
        quota = files.read(QuotaLedger.self, from: "quota.json") ?? QuotaLedger()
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
        guard polling == nil else { return }
        notifications.configure(locale: locale) { [weak self] id, agent in
            self?.openNotice(id: id, agent: agent)
        }
        let permission = Task { await refreshNotificationAuthorization() }
        polling = Task { [weak self] in
            await permission.value
            while !Task.isCancelled {
                await self?.refresh()
                do { try await Task.sleep(for: .seconds(180)) } catch { break }
            }
        }
        creditPolling = Task { [weak self] in
            await permission.value
            while !Task.isCancelled {
                await self?.refreshCreditSources()
                do { try await Task.sleep(for: .seconds(300)) } catch { break }
            }
        }
    }

    func refresh(forceCredits: Bool = false, agent only: Agent? = nil, monitoringOnly: Bool = false) async {
        discoverClients()
        let selected = only.map { agent in
            agent == .cursor && cursorUsesGrokQuota ? [agent, .grok] : [agent]
        } ?? Agent.allCases.filter { agent in
            (clients[agent]?.installed == true || quota.readings[agent] != nil) && isMonitoring(agent)
        }
        guard quotaQueue.begin(agents: Set(selected), forceCredits: forceCredits,
                               manual: only != nil && !monitoringOnly) else { return }
        refreshing = true
        defer { refreshing = false }
        while let request = quotaQueue.active {
            if !request.agents.isEmpty { await probeQuotas(request.agents) }
            if request.forceCredits { await refreshCreditSources(force: true) }
            quotaQueue.advance()
        }
    }

    private func readQuota(_ agent: Agent) async -> ProbeReport? {
        defer { quotaQueue.finishProbe(agent) }
        guard quotaQueue.active?.shouldProbe(agent, monitoring: isMonitoring(agent)) == true else { return nil }
        return await quotaProbe(agent)
    }

    private func probeQuotas(_ selected: Set<Agent>) async {
        await withTaskGroup(of: (Agent, ProbeReport?).self) { group in
            for agent in selected {
                group.addTask { (agent, await self.readQuota(agent)) }
            }
            for await (agent, report) in group {
                guard let report else { continue }
                issues[agent] = report.issue
                login[agent] = report.login
                if agent == .claude, report.login == .authenticated { claudeSignInMessage = nil }
                if report.reading != nil || !report.historicalReadings.isEmpty {
                    var next = quota
                    next.seed(report.historicalReadings, now: .now)
                    let resets = report.reading.map { next.record($0, now: .now) } ?? []
                    quota = next
                    persist(quota, to: "quota.json")
                    await publish(resets)
                }
                if let report = report.credits { await recordCredit(report) }
            }
        }
    }

    func signInClaude() async {
        guard !claudeSigningIn, let executable = clients[.claude]?.cli else { return }
        claudeSigningIn = true
        claudeSignInMessage = nil
        defer { claudeSigningIn = false }
        do {
            let completed = try await ClaudeCodeSignIn.run(executable: executable)
            while refreshing { try await Task.sleep(for: .milliseconds(250)) }
            await refresh(agent: .claude)
            if login[.claude] != .authenticated {
                claudeSignInMessage = completed ? "暂未检测到 Claude Code 的新登录" : "登录尚未完成，可以重试"
            }
        } catch {
            claudeSignInMessage = "未能启动 Claude Code 登录"
        }
    }

    var activeAgents: [Agent] {
        Agent.allCases.filter { agent in
            agent.monitorsQuota && isMonitoring(agent) && issues[agent] != .sharedGrokAccount &&
                (clients[agent]?.installed == true || quota.readings[agent] != nil)
        }
    }

    var cursorUsesGrokQuota: Bool { issues[.cursor] == .sharedGrokAccount }
    var cursorUsesGrokQuotaInMenu: Bool { cursorUsesGrokQuota && isMonitoring(.cursor) }
    var pinnedQuotaAgents: [Agent] {
        MenuSelection.pinnedQuotaAgents(settings.pinned, cursorUsesGrokQuota: cursorUsesGrokQuotaInMenu)
    }

    func isMonitoring(_ agent: Agent) -> Bool { settings.paused?.contains(agent) != true }

    func setMonitoring(_ enabled: Bool, for agent: Agent) {
        var paused = settings.paused ?? []
        if enabled { paused.remove(agent) } else { paused.insert(agent) }
        settings.paused = paused
        sourcesChanged()
    }

    func accountStatus(for agent: Agent, at now: Date) -> AccountStatus {
        if login[agent] == .localConfiguration { return .localConfiguration }
        if clients[agent]?.installed != true { return .missing }
        if issues[agent] == .sharedGrokAccount { return .sharedGrok }
        if issues[agent] == .signInRequired { return .signIn }
        if issues[agent] == .credentialsUnavailable { return .permission }
        if issues[agent] == .noWindows, login[agent] == .authenticated { return .noQuota }
        if let reading = quota.readings[agent] {
            return reading.source == .claudeDesktop || reading.isStale(at: now) || issues[agent] != nil ? .cached : .connected
        }
        if login[agent] == .authenticated { return .noQuota }
        if !agent.monitorsQuota || issues[agent] == .unsupportedClient { return .inClient }
        return issues[agent] == nil ? .waiting : .unavailable
    }

    private func discoverClients() {
        clients = Dictionary(uniqueKeysWithValues: Agent.allCases.map { agent in
            let app = agent.desktopBundleIdentifier.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            return (agent, LocalAgentClient(app: app, cli: LocalProviders.executable(for: agent)))
        })
    }

    func group(for agent: Agent) -> QuotaGroup? {
        guard let reading = menuReading(for: agent) else { return nil }
        return reading.groups.first { $0.id == settings.group[reading.agent] } ?? reading.groups.first
    }

    func menuReading(for agent: Agent) -> QuotaReading? {
        quota.readings[agent.quotaOwner(cursorUsesGrokQuota: cursorUsesGrokQuota)]
    }

    func setGroup(_ group: String, for agent: Agent) { settings.group[agent] = group; saveSettings() }
    func setLongContextThreshold(_ value: Int) { settings.longContextThreshold = value; saveSettings() }
    func setShape(_ shape: PixelShape) { settings.shape = shape; saveSettings() }
    func setMenuPalette(_ palette: MenuPalette) { settings.menuPalette = palette; saveSettings() }
    func setMenuFrame(_ frame: MenuFrameShape) { settings.menuFrame = frame; saveSettings() }
    func setMenuQuotaDisplay(_ display: MenuQuotaDisplay) { settings.menuQuotaDisplay = display; saveSettings() }
    func setLanguage(_ language: AppLanguage) { settings.language = language; saveSettings(); notifications.registerActions(locale: locale) }
    func setMode(_ mode: MenuMode) { settings.mode = mode; saveSettings() }

    func togglePinned(_ agent: Agent) {
        let owner = agent.quotaOwner(cursorUsesGrokQuota: cursorUsesGrokQuotaInMenu)
        var pinned = pinnedQuotaAgents
        if pinned.contains(owner) {
            guard pinned.count > 1 else { return }
            pinned.removeAll { $0 == owner }
        } else {
            pinned.append(owner)
            if pinned.count > 2 { pinned.removeFirst() }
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
        notificationAuthorization = await permissionAccess.permission()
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
        if kind == .reset {
            if enabled { settings.resets.insert(agent) } else { settings.resets.remove(agent) }
        } else {
            var muted = settings.mutedPublicNotifications ?? []
            if enabled { muted.remove(agent) } else { muted.insert(agent) }
            settings.mutedPublicNotifications = muted
        }
        saveSettings()
        guard enabled else { return nil }
        return Task { await enableNotifications() }
    }

    func publicNotificationsEnabled(_ agent: Agent) -> Bool {
        settings.mutedPublicNotifications?.contains(agent) != true
    }

    func setPublicFeeds(_ enabled: Bool) {
        settings.publicFeeds = enabled
        sourcesChanged()
    }

    private func sourcesChanged() {
        saveSettings()
        let selected = settings.publicSubscriptions
        sourceStatuses.removeAll { status in
            status.source.agent.map { !selected.contains($0) } ?? selected.isEmpty
        }
        Task { await refreshCreditSources() }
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

    func receiptCount(for agent: Agent, at now: Date) -> Int? {
        guard let reading = credit.readings[agent], now.timeIntervalSince(reading.capturedAt) < 1_800,
              case let .inventory(count, grants) = reading.value else { return nil }
        let expired = grants?.filter { $0.expiresAt.map { $0 <= now } ?? false }.count ?? 0
        return max(0, count - expired)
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
        await refreshCreditSources(force: true, onWake: true)
        await quotas
    }

    func retryFailedPublicSources() {
        guard !retryingPublicSources, sourceStatuses.contains(where: { $0.canRetry(at: .now) }) else { return }
        retryingPublicSources = true
        Task { await refreshCreditSources(retryFailures: true) }
    }

    private func refreshCreditSources(force: Bool = false, onWake: Bool = false, retryFailures: Bool = false) async {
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
        sourceStatuses = publicReport.statuses.filter { status in
            status.source.agent.map(selected.contains) ?? !selected.isEmpty
        }
        let leads = publicReport.leads.filter { selected.contains($0.agent) }
        let successful = publicReport.successfulSources.intersection(sourceStatuses.map(\.source))
        if !leads.isEmpty || !successful.isEmpty || credit.hasExpiredUnread(at: .now) {
            let result = credit.record(leads, now: .now, successfulSources: successful)
            persist(credit, to: "credits.json")
            notifications.withdraw(result.withdrawn)
            await publish(result.toNotify)
        }
        if isMonitoring(.antigravity), request.forceCredits || request.onWake || !request.retryFailures,
           request.forceCredits || lastCreditPoll.map({ Date.now.timeIntervalSince($0) >= 900 }) ?? true {
            lastCreditPoll = .now
            if let balance = await providers.readAntigravityCredits() { await recordCredit(balance) }
        }
    }

    private func recordCredit(_ reading: CreditReading) async {
        let notices = credit.record(reading)
        persist(credit, to: "credits.json")
        await publish(notices)
    }

    private func publish(_ notices: [UsageNotice]) async {
        for item in notices {
            guard isMonitoring(item.agent) else { continue }
            lastNotice = item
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

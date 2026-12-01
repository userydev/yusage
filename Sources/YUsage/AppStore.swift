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

struct UsageSettings: Codable {
    var shape: PixelShape = .square
    var mode: MenuMode = .pinned
    var pinned: [Agent] = [.codex, .claude]
    var group: [Agent: String] = [:]
    var resets: Set<Agent> = []
    var credits: Set<Agent> = []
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
        case shape, mode, pinned, group, resets, credits, paused, menuPalette, menuFrame, language
        case storedLongContextThreshold = "longContextThreshold"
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
        var manualAgents: Set<Agent> = []

        func shouldProbe(_ agent: Agent, monitoring: Bool) -> Bool {
            agents.contains(agent) && (monitoring || manualAgents.contains(agent))
        }
    }

    private(set) var active: Request?
    private var pending: Request?

    /// The caller that starts the first round drains all queued requests.
    mutating func begin(agents: Set<Agent>, forceCredits: Bool, manual: Bool = false) -> Bool {
        guard let active else {
            self.active = Request(agents: agents, forceCredits: forceCredits, manualAgents: manual ? agents : [])
            return true
        }
        if manual { self.active?.manualAgents.formUnion(agents.intersection(active.agents)) }
        let missing = agents.subtracting(active.agents)
        let needsForce = forceCredits && !active.forceCredits
        if !missing.isEmpty || needsForce {
            var next = pending ?? Request(agents: [], forceCredits: false)
            next.agents.formUnion(missing)
            if manual { next.manualAgents.formUnion(missing) }
            next.forceCredits = next.forceCredits || needsForce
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
    @Published private(set) var credit: CreditLedger
    @Published private(set) var settings: UsageSettings
    @Published private(set) var issues: [Agent: ProbeIssue] = [:]
    @Published private(set) var clients: [Agent: LocalAgentClient] = [:]
    @Published private(set) var login: [Agent: LoginEvidence] = [:]
    @Published private(set) var refreshing = false
    @Published private(set) var claudeSigningIn = false
    @Published private(set) var claudeSignInMessage: String?
    var locale: AppLocale { settings.selectedLanguage.resolved() }
    @Published private(set) var notificationIssue = false
    @Published private(set) var failedPublicSources: Set<PublicResetSource> = []
    @Published private(set) var latestPublicPosts: [Agent: PublicCreditLead] = [:]
    @Published private(set) var diskIssue = false
    @Published private(set) var lastNotice: UsageNotice?

    let tokenCalendar: TokenCalendarStore
    private let files: UsageFiles
    private let providers: LocalProviders
    private let quotaProbe: @Sendable (Agent) async -> ProbeReport
    private let publicCredits = PublicResetPolling()
    private let notifications = SystemNotifications()
    private var lastCreditPoll: Date?
    private var polling: Task<Void, Never>?
    private var creditPolling: Task<Void, Never>?
    private var quotaQueue = RefreshQueue()
    private var creditQueue = RefreshQueue()

    private struct AlertKey: Hashable {
        let agent: Agent
        let kind: NoticeKind
    }
    private var alertAuthorizations: [AlertKey: Task<Void, Never>] = [:]

    init(files: UsageFiles = UsageFiles(), quotaProbe: (@Sendable (Agent) async -> ProbeReport)? = nil) {
        self.files = files
        tokenCalendar = TokenCalendarStore(files: files)
        let providers = LocalProviders(files: files)
        self.providers = providers
        self.quotaProbe = quotaProbe ?? { await providers.read($0) }
        quota = files.read(QuotaLedger.self, from: "quota.json") ?? QuotaLedger()
        credit = files.read(CreditLedger.self, from: "credits.json") ?? CreditLedger()
        settings = files.read(UsageSettings.self, from: "settings.json") ?? UsageSettings()
        discoverClients()
    }

    func start() {
        guard polling == nil else { return }
        polling = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                do { try await Task.sleep(for: .seconds(180)) } catch { break }
            }
        }
        creditPolling = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshCreditSources()
                do { try await Task.sleep(for: .seconds(300)) } catch { break }
            }
        }
    }

    func refresh(forceCredits: Bool = false, agent only: Agent? = nil, monitoringOnly: Bool = false) async {
        discoverClients()
        let selected = only.map { [$0] } ?? Agent.allCases.filter { agent in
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
        Agent.allCases.filter { $0.monitorsQuota && isMonitoring($0) && (clients[$0]?.installed == true || quota.readings[$0] != nil) }
    }

    func isMonitoring(_ agent: Agent) -> Bool { settings.paused?.contains(agent) != true }

    func setMonitoring(_ enabled: Bool, for agent: Agent) {
        var paused = settings.paused ?? []
        if enabled { paused.remove(agent) } else { paused.insert(agent) }
        settings.paused = paused
        saveSettings()
    }

    func accountStatus(for agent: Agent, at now: Date) -> AccountStatus {
        if login[agent] == .localConfiguration { return .localConfiguration }
        if clients[agent]?.installed != true { return .missing }
        if issues[agent] == .signInRequired { return .signIn }
        if issues[agent] == .credentialsUnavailable { return .permission }
        if issues[agent] == .noWindows, login[agent] == .authenticated { return .noQuota }
        if let reading = quota.readings[agent] {
            return reading.source == .claudeDesktop || reading.isStale(at: now) || issues[agent] != nil ? .cached : .connected
        }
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
        let all = quota.readings[agent]?.groups ?? []
        return all.first { $0.id == settings.group[agent] } ?? all.first
    }

    func setGroup(_ group: String, for agent: Agent) { settings.group[agent] = group; saveSettings() }
    func setLongContextThreshold(_ value: Int) { settings.longContextThreshold = value; saveSettings() }
    func setShape(_ shape: PixelShape) { settings.shape = shape; saveSettings() }
    func setMenuPalette(_ palette: MenuPalette) { settings.menuPalette = palette; saveSettings() }
    func setMenuFrame(_ frame: MenuFrameShape) { settings.menuFrame = frame; saveSettings() }
    func setLanguage(_ language: AppLanguage) { settings.language = language; saveSettings() }
    func setMode(_ mode: MenuMode) { settings.mode = mode; saveSettings() }

    func togglePinned(_ agent: Agent) {
        if settings.pinned.contains(agent) {
            guard settings.pinned.count > 1 else { return }
            settings.pinned.removeAll { $0 == agent }
        } else {
            settings.pinned.append(agent)
            if settings.pinned.count > 2 { settings.pinned.removeFirst() }
        }
        saveSettings()
    }

    func sendTestNotification() async {
        let allowed = await notifications.authorize()
        notificationIssue = !allowed
        guard allowed else { return }
        let posted = await notifications.post(UsageNotice(
            id: "yusage-test-notification", agent: .codex, kind: .reset, title: "YUsage 测试通知",
            body: "此通知用于确认本机通知权限。", observedAt: .now
        ), locale: locale)
        notificationIssue = !posted
    }

    func setAlerts(_ enabled: Bool, kind: NoticeKind, agent: Agent) {
        let key = AlertKey(agent: agent, kind: kind)
        let selection: WritableKeyPath<UsageSettings, Set<Agent>> = kind == .reset ? \.resets : \.credits
        if !enabled {
            alertAuthorizations.removeValue(forKey: key)?.cancel()
            if settings[keyPath: selection].contains(agent) {
                settings[keyPath: selection].remove(agent)
                saveSettings()
            }
            return
        }
        guard !settings[keyPath: selection].contains(agent), alertAuthorizations[key] == nil else { return }
        alertAuthorizations[key] = Task {
            guard !Task.isCancelled else { return }
            let allowed = await notifications.authorize()
            guard !Task.isCancelled else { return }
            alertAuthorizations[key] = nil
            notificationIssue = !allowed
            guard allowed else { return }
            settings[keyPath: selection].insert(agent)
            saveSettings()
            if kind != .reset { await refreshCreditSources() }
        }
    }

    func markRead(_ agent: Agent) {
        credit.markRead(agent: agent)
        persist(credit, to: "credits.json")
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

    private func refreshCreditSources(force: Bool = false) async {
        guard creditQueue.begin(agents: creditSubscriptions, forceCredits: force) else { return }
        while let request = creditQueue.active {
            await pollCreditSources(subscribed: request.agents, force: request.forceCredits)
            creditQueue.advance(currentSubscriptions: creditSubscriptions)
        }
    }

    private var creditSubscriptions: Set<Agent> {
        settings.credits.filter { isMonitoring($0) }
    }

    private func pollCreditSources(subscribed: Set<Agent>, force: Bool) async {
        let announcements = files.announcements().filter { isMonitoring($0.agent) }
        if !announcements.isEmpty {
            let notices = credit.record(announcements, now: .now)
            persist(credit, to: "credits.json")
            await publish(notices)
        }
        let publicReport = await publicCredits.poll(agents: subscribed, now: .now)
        failedPublicSources = publicReport.failed
        for agent in subscribed { latestPublicPosts[agent] = publicReport.latestPost(for: agent) }
        let leads = publicReport.leads.filter { settings.credits.contains($0.agent) && isMonitoring($0.agent) }
        if !leads.isEmpty {
            let notices = credit.record(leads, now: .now).toNotify
            persist(credit, to: "credits.json")
            await publish(notices)
        }
        if isMonitoring(.antigravity), force || lastCreditPoll.map({ Date.now.timeIntervalSince($0) >= 900 }) ?? true {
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
            let active = item.kind == .reset ? settings.resets : settings.credits
            if active.contains(item.agent) {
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
private final class SystemNotifications: NSObject, UNUserNotificationCenterDelegate {
    private var center: UNUserNotificationCenter?

    func authorize() async -> Bool {
        guard let center = notificationCenter() else { return false }
        return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func post(_ item: UsageNotice, locale: AppLocale) async -> Bool {
        guard let center = notificationCenter() else { return false }
        let text = UNMutableNotificationContent()
        text.title = item.localizedTitle(in: locale)
        text.body = item.localizedBody(in: locale)
        text.sound = .default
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

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

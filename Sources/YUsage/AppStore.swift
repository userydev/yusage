import AppKit
import Combine
import SwiftUI
import UserNotifications
import YUsageCore

enum PixelShape: String, CaseIterable, Codable, Identifiable {
    case square, round, bead
    var id: Self { self }
    var name: String {
        switch self {
        case .square: "方块"
        case .round: "圆形"
        case .bead: "拼豆"
        }
    }
    var symbol: String {
        switch self {
        case .square: "square.fill"
        case .round: "circle.fill"
        case .bead: "circle"
        }
    }
}

enum MenuMode: String, CaseIterable, Codable, Identifiable {
    case pinned, rotate, events
    var id: Self { self }
    var name: String {
        switch self {
        case .pinned: "自选常驻"
        case .rotate: "单格轮询"
        case .events: "事件优先"
        }
    }
}

struct UsageSettings: Codable {
    var shape: PixelShape = .square
    var mode: MenuMode = .pinned
    var pinned: [Agent] = [.codex, .claude]
    var group: [Agent: String] = [:]
    var resets: Set<Agent> = []
    var credits: Set<Agent> = []
}

@MainActor
final class UsageStore: ObservableObject {
    @Published private(set) var quota: QuotaLedger
    @Published private(set) var credit: CreditLedger
    @Published private(set) var settings: UsageSettings
    @Published private(set) var issues: [Agent: ProbeIssue] = [:]
    @Published private(set) var refreshing = false
    @Published private(set) var notificationIssue = false
    @Published private(set) var publicFeedUnavailable = false
    @Published private(set) var diskIssue = false
    @Published private(set) var lastNotice: UsageNotice?

    private let files: UsageFiles
    private let providers: LocalProviders
    private let publicCredits = CodexPublicCreditFeed()
    private let notifications = SystemNotifications()
    private var lastCreditPoll: Date?
    private var polling: Task<Void, Never>?
    private var creditPolling: Task<Void, Never>?
    private var creditRefreshing = false

    init(files: UsageFiles = UsageFiles()) {
        self.files = files
        providers = LocalProviders(files: files)
        quota = files.read(QuotaLedger.self, from: "quota.json") ?? QuotaLedger()
        credit = files.read(CreditLedger.self, from: "credits.json") ?? CreditLedger()
        settings = files.read(UsageSettings.self, from: "settings.json") ?? UsageSettings()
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

    func refresh(forceCredits: Bool = false) async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        let providers = self.providers
        await withTaskGroup(of: (Agent, ProbeReport).self) { group in
            for agent in Agent.allCases {
                group.addTask { (agent, await providers.read(agent)) }
            }
            for await (agent, report) in group {
                var next = quota
                if !report.historicalReadings.isEmpty { next.seed(report.historicalReadings, now: .now) }
                let resets = report.reading.map { next.record($0, now: .now) } ?? []
                quota = next
                issues[agent] = report.issue
                persist(quota, to: "quota.json")
                await publish(resets)
                if let report = report.credits { await recordCredit(report) }
            }
        }
        if forceCredits { await refreshCreditSources(force: true) }
    }

    func group(for agent: Agent) -> QuotaGroup? {
        let all = quota.readings[agent]?.groups ?? []
        return all.first { $0.id == settings.group[agent] } ?? all.first
    }

    func setGroup(_ group: String, for agent: Agent) { settings.group[agent] = group; saveSettings() }
    func setShape(_ shape: PixelShape) { settings.shape = shape; saveSettings() }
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
        ))
        notificationIssue = !posted
    }

    func toggleAlerts(_ kind: NoticeKind, agent: Agent) async {
        let enabled = kind == .reset ? settings.resets.contains(agent) : settings.credits.contains(agent)
        if !enabled {
            let allowed = await notifications.authorize()
            notificationIssue = !allowed
            guard allowed else { return }
        }
        if kind == .reset {
            if enabled { settings.resets.remove(agent) } else { settings.resets.insert(agent) }
        } else {
            if enabled { settings.credits.remove(agent) } else { settings.credits.insert(agent) }
        }
        saveSettings()
        if !enabled, kind != .reset, agent == .codex { await refreshCreditSources(force: true) }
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

    private func refreshCreditSources(force: Bool = false) async {
        guard !creditRefreshing else { return }
        creditRefreshing = true
        defer { creditRefreshing = false }
        let announcements = files.announcements()
        if !announcements.isEmpty {
            let notices = credit.record(announcements, now: .now)
            persist(credit, to: "credits.json")
            await publish(notices)
        }
        if settings.credits.contains(.codex) {
            do {
                let leads = try await publicCredits.read(now: .now)
                let notices = credit.record(leads, now: .now)
                persist(credit, to: "credits.json")
                publicFeedUnavailable = false
                await publish(notices)
            } catch {
                publicFeedUnavailable = true
            }
        }
        if force || lastCreditPoll.map({ Date.now.timeIntervalSince($0) >= 900 }) ?? true {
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
            lastNotice = item
            let active = item.kind == .reset ? settings.resets : settings.credits
            if active.contains(item.agent) {
                let posted = await notifications.post(item)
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

    func post(_ item: UsageNotice) async -> Bool {
        guard let center = notificationCenter() else { return false }
        let text = UNMutableNotificationContent()
        text.title = item.title
        text.body = item.body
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

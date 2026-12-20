import Foundation
import YUsageCore

enum NewsMark { case horn, ticket }

enum MessageSourceOutage: Equatable {
    case all
    case agent(Agent)

    static func current(in statuses: [PublicSourceStatus], selection: Agent?) -> Self? {
        let scoped = statuses.filter { selection == nil || $0.source.agent == selection || $0.source.agent == nil }
        if !scoped.isEmpty && scoped.allSatisfy(\.isFailing) { return .all }
        for status in scoped where status.isFailing {
            guard let agent = status.source.agent else { continue }
            if scoped.filter({ $0.source.agent == agent }).allSatisfy(\.isFailing) { return .agent(agent) }
        }
        return nil
    }

    func message(in locale: AppLocale) -> String {
        switch self {
        case .all: locale.text("消息来源暂时不可用，恢复后会自动补读。")
        case let .agent(agent): locale.text("%@ 的自动消息来源暂时不可用，正在等待重试。", agent.name)
        }
    }
}

struct MenuNews {
    let alerts: [UsageNotice]
    func mark(for agent: Agent) -> NewsMark? {
        let items = alerts.filter { $0.agent.quotaOwner == agent.quotaOwner }
        if items.contains(where: { $0.category == .quotaReset }) { return .horn }
        return items.isEmpty ? nil : .ticket
    }

    func hiddenArrival(visible: [Agent]) -> Date? {
        alerts.filter { !visible.contains($0.agent.quotaOwner) }.map(\.observedAt).max()
    }

    static func tooltip(_ unread: [UsageNotice], locale: AppLocale) -> String? {
        guard !unread.isEmpty else { return nil }
        let titles = unread.map { $0.localizedTitle(in: locale) }.joined(separator: locale.text("；"))
        return locale.text("%lld 条未读：%@", unread.count, titles)
    }
}

final class MenuNewsSnapshot {
    let news: MenuNews
    let tooltip: String?
    private let minute: Int
    private let locale: AppLocale
    private let nextEffective: Date?

    init(ledger: CreditLedger, now: Date, locale: AppLocale) {
        let unread = ledger.messages(at: now).filter { ledger.isUnread($0.id) }
        news = MenuNews(alerts: unread.filter { $0.isInAlertWindow(at: now) })
        tooltip = MenuNews.tooltip(unread, locale: locale)
        minute = Int(now.timeIntervalSince1970 / 60)
        self.locale = locale
        nextEffective = news.alerts.filter(\.isPreview).compactMap(\.effectiveAt).min()
    }

    func isCurrent(at date: Date, locale: AppLocale) -> Bool {
        self.locale == locale && Int(date.timeIntervalSince1970 / 60) == minute && nextEffective.map { date < $0 } != false
    }
}

struct PopoverNews {
    let candidates: [UsageNotice]
    let unreadCount: Int
    var rows: ArraySlice<UsageNotice> { candidates.prefix(3) }
    init(ledger: CreditLedger, now: Date) {
        candidates = ledger.messages(at: now).filter {
            guard $0.retraction == nil else { return false }
            return ledger.isUnread($0.id) || ($0.schedule(at: now) == .upcoming &&
                ($0.effectiveAt?.timeIntervalSince(now) ?? .infinity) <= 86_400)
        }
        unreadCount = candidates.filter { ledger.isUnread($0.id) }.count
    }
}

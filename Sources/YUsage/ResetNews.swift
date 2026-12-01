import Foundation
import YUsageCore

enum NewsMark { case horn, ticket }

struct MenuNews {
    let alerts: [UsageNotice]
    func mark(for agent: Agent) -> NewsMark? {
        let items = alerts.filter { $0.agent == agent }
        if items.contains(where: { $0.category == .quotaReset }) { return .horn }
        return items.isEmpty ? nil : .ticket
    }

    func hiddenArrival(visible: [Agent]) -> Date? {
        alerts.filter { !visible.contains($0.agent) }.map(\.observedAt).max()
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

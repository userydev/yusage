import Foundation
import YUsageCore

/// A read-only projection of one snapshot. Never fall back to a check time or another product's balance.
struct UsageGuideReading {
    struct Window {
        let groupID: String
        let label: String
        let caption: String
        let remaining: Double
        let amount: String
        let reset: String?

        var description: String { [label, amount, reset].compactMap { $0 }.joined(separator: "  ·  ") }
    }

    let values: [String]
    let source: String
    let capturedAt: Date
    let stale: Bool
    let windows: [Window]
    /// Match the menu and overview. A second group is not a second period of the selected one.
    var summaryWindows: ArraySlice<Window> {
        windows.prefix(2).prefix { $0.groupID == windows.first?.groupID }
    }
    /// Short form for a tile whose label already includes its unit.
    let summary: String

    @MainActor func origin(relativeTo now: Date, locale: AppLocale) -> String {
        let stamp = PanelDate.stamp(capturedAt, relativeTo: now)
        return source + "  ·  " + locale.text(stale ? "上次读数 %@" : "读数 %@", stamp)
    }

    @MainActor
    static func make(_ kind: UsageTopic.Source, for agent: Agent, store: UsageStore, now: Date) -> Self? {
        guard kind.isLocal else { return nil }
        let locale = store.locale
        let owner = agent.quotaOwner
        let quota = store.menuReading(for: owner)
        let credit = store.credit.readings[owner]
        // A failed probe leaves the previous sample in place, even when only a minute old.
        // Independent balances and card inventories keep their own timestamps.
        let quotaStale = store.issues[owner] != nil || quota?.isStale(at: now) == true
        func number(_ value: Double) -> String {
            value.formatted(.number.locale(locale.foundation))
        }
        func reset(_ time: Date?) -> String? {
            guard let time else { return nil }
            return time > now ? locale.text("%@ 重置", PanelDate.reset(time, relativeTo: now, locale: locale))
                : locale.text("到点待确认")
        }
        func snapshot(_ values: [String], _ source: String, _ captured: Date, stale: Bool? = nil,
                      windows: [Window] = [], summary: String? = nil) -> Self? {
            guard let first = values.first else { return nil }
            return Self(values: values, source: source, capturedAt: captured,
                        stale: stale ?? (now.timeIntervalSince(captured) > 1800), windows: windows, summary: summary ?? first)
        }
        switch kind {
        case .plan, .web: return nil
        case .windows:
            guard let quota else { return nil }
            var windows: [Window] = []
            var groups = quota.groups
            if let selected = store.group(for: owner),
               let index = groups.firstIndex(where: { $0.id == selected.id }), index > 0 {
                groups.insert(groups.remove(at: index), at: 0)
            }
            for group in groups {
                let showGroup = quota.groups.count > 1 || owner == .copilot || owner == .antigravity
                let name = showGroup ? locale.group(group.name) : nil
                for period in QuotaPeriod.allCases {
                    guard let window = group.windows[period] else { continue }
                    let label = [name, locale.period(period, short: true)].compactMap { $0 }.joined(separator: " ")
                    let amount = locale.text("剩余 %@", formatQuotaPercent(window.remaining, locale: locale))
                    let caption = switch period {
                    case .fiveHours: locale.text("5 小时剩余")
                    case .week: locale.text("本周剩余")
                    case .month: locale.text("本月剩余")
                    }
                    windows.append(Window(groupID: group.id, label: label, caption: [name, caption].compactMap { $0 }.joined(separator: " · "),
                                          remaining: window.remaining, amount: amount, reset: reset(window.resetAt)))
                }
            }
            return snapshot(windows.map(\.description), locale.text(quota.source.label), quota.capturedAt,
                            stale: quotaStale, windows: windows)
        case .inventory:
            guard let credit, let count = credit.availableCount(at: now) else { return nil }
            if let quota, quota.source == .codexAppServer || quota.source == .claudeDesktopCache,
               quota.account != credit.account { return nil }
            let expiry = credit.nextExpiry(at: now).map { locale.text(" · 最早到期 %@", PanelDate.dateAndTime($0)) }
            var lines = [locale.cardCount(count) + (expiry ?? "")]
            for batch in credit.scheduled ?? [] where batch.startsAt > now {
                lines.append(locale.text("%@ 生效 · %@", PanelDate.dateAndTime(batch.startsAt), locale.cardCount(batch.quantity)))
            }
            return snapshot(lines, owner == .codex ? "Codex App Server" : "Claude Desktop", credit.capturedAt, summary: locale.cardCount(count))
        case .codexCredits:
            guard let quota, let balance = quota.codexCreditBalance, let value = store.codexCreditValue(at: now) else { return nil }
            let compact = switch balance {
            case .amount(let amount): amount.formatted(.number.locale(locale.foundation).precision(.fractionLength(0...2)))
            case .unlimited: locale.text("不限量")
            }
            return snapshot([value], locale.text(quota.source.label), quota.capturedAt, stale: quotaStale,
                            summary: compact)
        case .google(let unit):
            guard let balance = store.quota.googleBalances?[unit] else { return nil }
            let origin = switch unit {
            case .ai: balance.fromGoogleOne == true ? "Google One" : "Gemini"
            case .flow: "Flow"
            case .colab: "Colab"
            }
            let source = balance.imported ? locale.text("手动导入") : origin
            let amount = number(balance.value) + " " + locale.text(unit == .colab ? "计算单元" : "点数")
            let line = [amount, reset(balance.resetAt)].compactMap { $0 }.joined(separator: "  ·  ")
            return snapshot([line], source, balance.capturedAt, summary: number(balance.value))
        case .balance:
            guard let credit, case let .balance(value, unit) = credit.value else { return nil }
            return snapshot([number(value) + " " + locale.text(unit)], "Antigravity CLI", credit.capturedAt,
                            summary: unit == "Google AI 积分" ? number(value) : nil)
        case .claudeExtra:
            guard let info = quota?.claudeDetails else { return nil }
            let amounts = info.extraUsage(in: locale)
            return snapshot(amounts, "Claude Desktop", info.capturedAt, summary: amounts.prefix(2).joined(separator: " · "))
        case .grokSpend:
            guard let quota, let info = quota.grokDetails else { return nil }
            let used = info.spend(in: locale).map { locale.text("已用 %@", $0) }
            let amounts = [info.paymentStatus(in: locale), used].compactMap { $0 }
            return snapshot(amounts, locale.text(quota.source.label), quota.capturedAt, stale: quotaStale,
                            summary: amounts.joined(separator: " · "))
        }
    }
}

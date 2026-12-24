import Foundation
import YUsageCore

/// A read-only projection of one snapshot. Never fall back to a check time or another product's balance.
struct UsageGuideReading {
    struct Window {
        let label: String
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

    @MainActor
    static func make(_ kind: UsageTopic.Source, for agent: Agent, store: UsageStore, now: Date) -> Self? {
        guard kind.isLocal else { return nil }
        let locale = store.locale
        let owner = agent.quotaOwner
        let quota = store.menuReading(for: owner)
        let credit = store.credit.readings[owner]
        func number(_ value: Double) -> String {
            value.formatted(.number.locale(locale.foundation))
        }
        func reset(_ time: Date?) -> String? {
            guard let time else { return nil }
            return time > now ? locale.text("%@ 重置", PanelDate.reset(time, relativeTo: now, locale: locale))
                : locale.text("到点待确认")
        }
        func snapshot(_ values: [String], _ source: String, _ captured: Date, stale: Bool? = nil,
                      windows: [Window] = []) -> Self? {
            guard !values.isEmpty else { return nil }
            return Self(values: values, source: source, capturedAt: captured,
                        stale: stale ?? (now.timeIntervalSince(captured) > 1800), windows: windows)
        }
        switch kind {
        case .plan, .web: return nil
        case .windows:
            guard let quota else { return nil }
            var windows: [Window] = []
            for group in quota.groups {
                let showGroup = quota.groups.count > 1 || owner == .copilot || owner == .antigravity
                let name = showGroup ? locale.group(group.name) : nil
                for period in QuotaPeriod.allCases {
                    guard let window = group.windows[period] else { continue }
                    let label = [name, locale.period(period, short: true)].compactMap { $0 }.joined(separator: " ")
                    let amount = locale.text("剩余 %@", formatQuotaPercent(window.remaining, locale: locale))
                    windows.append(Window(label: label, remaining: window.remaining, amount: amount, reset: reset(window.resetAt)))
                }
            }
            return snapshot(windows.map(\.description), locale.text(quota.source.label), quota.capturedAt,
                            stale: quota.isStale(at: now), windows: windows)
        case .inventory:
            guard let credit, let count = credit.availableCount(at: now) else { return nil }
            if let quota, quota.source == .codexAppServer || quota.source == .claudeDesktopCache,
               quota.account != credit.account { return nil }
            let expiry = credit.nextExpiry(at: now).map { locale.text(" · 最早到期 %@", PanelDate.dateAndTime($0)) }
            var lines = [locale.cardCount(count) + (expiry ?? "")]
            for batch in credit.scheduled ?? [] where batch.startsAt > now {
                lines.append(locale.text("%@ 生效 · %@", PanelDate.dateAndTime(batch.startsAt), locale.cardCount(batch.quantity)))
            }
            return snapshot(lines, owner == .codex ? "Codex App Server" : "Claude Desktop", credit.capturedAt)
        case .codexCredits:
            guard let quota, let value = store.codexCreditValue(at: now) else { return nil }
            return snapshot([value], locale.text(quota.source.label), quota.capturedAt, stale: quota.isStale(at: now))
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
            return snapshot([line], source, balance.capturedAt)
        case .balance:
            guard let credit, case let .balance(value, unit) = credit.value else { return nil }
            return snapshot([number(value) + " " + locale.text(unit)], "Antigravity CLI", credit.capturedAt)
        case .claudeExtra:
            guard let info = quota?.claudeDetails else { return nil }
            return snapshot(info.extraUsage(in: locale), "Claude Desktop", info.capturedAt)
        case .grokSpend:
            guard let quota, let info = quota.grokDetails else { return nil }
            let used = info.spend(in: locale).map { locale.text("已用 %@", $0) }
            return snapshot([info.paymentStatus(in: locale), used].compactMap { $0 },
                            locale.text(quota.source.label), quota.capturedAt, stale: quota.isStale(at: now))
        }
    }
}

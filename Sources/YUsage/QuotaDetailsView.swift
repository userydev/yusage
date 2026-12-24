import SwiftUI
import YUsageCore

extension QuotaReading {
    var hasQuotaDetails: Bool {
        switch agent {
        case .claude: claudeDetails != nil
        case .codex: codexDetails != nil || groups.count > 1
        case .antigravity: !groups.isEmpty
        case .grok: grokDetails != nil
        default: false
        }
    }
}

struct QuotaDetailsView: View {
    let reading: QuotaReading
    let locale: AppLocale
    let now: Date
    var showsGroups = true

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 7) {
            if let info = reading.claudeDetails {
                claude(info)
            }
            if let info = reading.codexDetails {
                codex(info)
            }
            if let info = reading.grokDetails {
                payment(info)
            }
            if showsGroups, reading.agent == .antigravity || (reading.agent == .codex && reading.groups.count > 1) {
                ForEach(reading.groups) { group in
                    row(locale.group(group.name), QuotaPeriod.allCases.compactMap { period in
                        guard let window = group.windows[period] else { return nil }
                        let reset = window.resetAt.map { $0 > now ? locale.text("%@ 重置", PanelDate.dateAndTime($0)) : locale.text("到点待确认") }
                        return [locale.period(period, short: true), locale.text("剩余 %@", percent(window.remaining)), reset]
                            .compactMap { $0 }.joined(separator: " ")
                    }.joined(separator: "      "))
                }
            }
        }
        .font(.callout).monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(.secondary.opacity(0.065), in: RoundedRectangle(cornerRadius: 6))
        .padding(.vertical, 3)
        .textSelection(.enabled)
    }

    private func percent(_ n: Double) -> String { formatQuotaPercent(n, locale: locale) }

    private func row(_ title: String, _ value: String, warning: Bool = false) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Text(value).foregroundStyle(warning ? Color.orange : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func claude(_ info: ClaudeDetails) -> some View {
        ForEach(info.models, id: \.name) { model in
            let share = model.weeklyShare.map { locale.text("上限占总周额度 %@", percent($0)) }
            let time = model.resetAt.map { $0 > now ? locale.text("%@ 重置", PanelDate.dateAndTime($0)) : locale.text("到点待确认") }
            row(model.name, [locale.text("模型周额度剩余 %@", percent(100 - model.used)), share, time]
                .compactMap { $0 }.joined(separator: "  ·  "))
        }
        let parts = [("claude_code","Claude Code"),("chat","Chat"),("cowork","Cowork"),("other",locale.text("其他"))]
        let breakdown = parts.compactMap { key, name in
            info.distribution[key].map { name + " " + percent($0) }
        }
        if !breakdown.isEmpty { row(locale.text("本周消耗构成"), breakdown.joined(separator: "  ·  ")) }
        if let pace = info.pace {
            let warning = ["at_risk","off_track","over_pace","critical","warning"].contains(pace)
            let name = pace == "on_track" ? locale.text("正常") : warning ? locale.text("消耗偏快") : pace
            let estimate = info.runsOutAt.flatMap { $0 > now ? locale.text("预计 %@ 用尽", PanelDate.dateAndTime($0)) : nil }
            row(locale.text("使用进度"), [name, estimate].compactMap { $0 }.joined(separator: "  ·  "), warning: warning || estimate != nil)
        }
        if let enabled = info.extraEnabled {
            row(locale.text("额外消费"), info.extraUsage(in: locale).joined(separator: "  ·  "),
                warning: enabled && info.limitReached == true)
        }
        row(locale.text("本地缓存"), "Claude Desktop  ·  " + PanelDate.dateAndTime(info.capturedAt))
    }

    @ViewBuilder private func codex(_ info: CodexDetails) -> some View {
        if let plan = info.plan {
            row(locale.text("订阅套餐"), plan.capitalized + (info.sharesChatGPTAllowance ? "  ·  " + locale.text("可能与 ChatGPT 共享额度") : ""))
        }
        if let allowed = info.ordinaryUsageAllowed {
            row(locale.text("订阅额度"), locale.text(allowed ? "可用" : "暂不可用"), warning: !allowed)
        }
        if let reached = info.spendControlReached {
            row(locale.text("消费限额"), locale.text(reached ? "已达消费上限" : "未达上限"), warning: reached)
        }
        if let reason = info.limitReason {
            row(locale.text("限制原因"), reason, warning: true)
        }
    }

    @ViewBuilder private func payment(_ info: GrokDetails) -> some View {
        row(locale.text("订阅额度"), locale.text("Cursor 与 Grok 共用"))
        if let status = info.paymentStatus(in: locale) { row(locale.text("按量付费"), status) }
        if let used = info.spend(in: locale) { row(locale.text("额外消费已用"), used) }
    }
}

extension GrokDetails {
    func paymentStatus(in locale: AppLocale) -> String? {
        guard let mode else { return nil }
        switch mode.lowercased() {
        case "enabled", "on": return locale.text("已开启")
        case "disabled", "off": return locale.text("未开启")
        default: return mode
        }
    }

    func spend(in locale: AppLocale) -> String? {
        usedCents.map { (Double($0) / 100).formatted(.currency(code: "USD").locale(locale.foundation)) }
    }
}

extension ClaudeDetails {
    func extraUsage(in locale: AppLocale) -> [String] {
        let status = extraEnabled.map { enabled in
            locale.text(enabled && limitReached == true ? "已达消费上限" : enabled ? "已开启" : "未开启")
        }
        let format = FloatingPointFormatStyle<Double>.Currency(code: currency ?? "USD").locale(locale.foundation)
        let used = extraUsed.map { locale.text("已用 %@", $0.formatted(format)) }
        let cap = extraLimit.map { locale.text("月上限 %@", $0.formatted(format)) }
        return [status, used, cap].compactMap { $0 }
    }
}

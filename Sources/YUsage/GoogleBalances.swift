import AppKit
import SwiftUI
import YUsageCore

private extension GoogleUnit {
    var caption: String {
        switch self {
        case .ai: "Google AI 点数"
        case .flow: "Flow 可用点数"
        case .colab: "Colab 计算单元"
        }
    }
}

struct GoogleBalancesRow: View {
    @ObservedObject var store: UsageStore
    let now: Date
    private var locale: AppLocale { store.locale }

    private var agy: (value: Double, captured: Date)? {
        guard store.activeAgents.contains(.antigravity),
              let credit = store.credit.readings[.antigravity],
              case let .balance(value, _) = credit.value else { return nil }
        return (value, credit.capturedAt)
    }

    // Chrome and agy don't expose a comparable account ID. Compact equal
    // readings visually, retaining both source timestamps and never summing.
    @ViewBuilder private func aiColumn(_ balance: GoogleBalance?, _ cli: (value: Double, captured: Date)) -> some View {
        let same = balance?.value == cli.value
        let source = balance?.fromGoogleOne == true ? "Google One" : "Gemini"
        let amount = cli.value.formatted(.number.locale(locale.foundation))
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(locale.text(GoogleUnit.ai.caption)).foregroundStyle(.secondary)
                if balance == nil || same { Text(amount).font(.callout.weight(.semibold)) }
            }
            if let balance {
                let number = same ? "" : "  " + balance.value.formatted(.number.locale(locale.foundation))
                Text(source + number + "  ·  " + PanelDate.stamp(balance.capturedAt, relativeTo: now))
            }
            let number = same || balance == nil ? "" : "  " + amount
            Text("Antigravity" + number + "  ·  " + PanelDate.stamp(cli.captured, relativeTo: now))
        }
        .monospacedDigit()
        .help(locale.text("两处登录账号可能不同。相同读数只显示一次，保留各自时间，不相加。"))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(GoogleUnit.allCases, id: \.self) { unit in
                if unit != .ai { Divider() }
                let balance = store.quota.googleBalances?[unit]
                Group {
                    if unit == .ai, let agy {
                        aiColumn(balance, agy)
                    } else {
                        balanceColumn(unit, balance)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
        .font(.caption)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(.secondary.opacity(0.065), in: RoundedRectangle(cornerRadius: 6))
        .padding(.vertical, 3)
    }

    private func balanceColumn(_ unit: GoogleUnit, _ balance: GoogleBalance?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(locale.text(unit.caption)).foregroundStyle(.secondary)
                Text(balance?.value.formatted(.number.locale(locale.foundation)) ?? "—")
                    .font(.callout.weight(.semibold)).monospacedDigit()
            }.lineLimit(1).minimumScaleFactor(0.8)
            if let balance {
                let stamp = PanelDate.stamp(balance.capturedAt, relativeTo: now)
                Text(locale.text(balance.imported && unit != .ai ? "导入 %@" : "读数 %@", stamp))
                    .foregroundStyle(.secondary)
                if let reset = balance.resetAt {
                    Text(reset > now ? locale.text("%@ 重置", PanelDate.reset(reset, relativeTo: now, locale: locale))
                         : locale.text("到点待确认")).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct GoogleImportButton: View {
    @ObservedObject var store: UsageStore
    @State private var presenting = false

    var body: some View {
        Button(store.locale.text("导入读数")) { presenting = true }
            .controlSize(.small)
            .sheet(isPresented: $presenting) { GoogleImportSheet(store: store) }
    }
}

private struct GoogleImportSheet: View {
    @ObservedObject var store: UsageStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var report = ProbeReport()
    private var locale: AppLocale { store.locale }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(locale.text("导入 Google 用量")).font(.title2.bold())
                Spacer()
                Button(locale.text("粘贴")) {
                    // A menu-bar app has no standard Edit menu to route Paste to the sheet.
                    guard let value = NSPasteboard.general.string(forType: .string),
                          !value.isEmpty, value.utf8.count <= 65_536 else { return }
                    text = text.isEmpty ? value : text + "\n" + value
                }
                .keyboardShortcut("v", modifiers: .command)
            }
            Text(locale.text("粘贴 Gemini 的当前与每周用量、Flow 点数或 Colab 可用计算单元。保留原文标签，仅保存识别到的数值和时间。"))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .frame(height: 140)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary.opacity(0.35)))
                .accessibilityLabel(locale.text("用量面板原文"))
                .onChange(of: text) { _, value in
                    report = GoogleUsage.parse(gemini: value, flow: value, colab: value, imported: true)
                }
            if let windows = report.reading?.groups.first?.windows {
                ForEach([QuotaPeriod.fiveHours, .week]) { period in
                    if let window = windows[period] {
                        let percent = formatQuotaPercent(window.used, locale: locale)
                        Text(locale.text("%@ · 已用 %@", locale.period(period), percent) + " · " +
                             (window.resetAt.map { locale.text("%@ 重置", PanelDate.dateAndTime($0)) }
                              ?? locale.text("重置时间未知")))
                    }
                }
            }
            ForEach(GoogleUnit.allCases, id: \.self) { unit in
                if let balance = report.googleBalances[unit] {
                    Text(locale.text(unit.caption) + "  " + balance.value.formatted(.number.locale(locale.foundation)) +
                         (balance.resetAt.map { " · " + locale.text("%@ 重置", PanelDate.dateAndTime($0)) } ?? ""))
                }
            }
            HStack {
                if report.issue != nil { Text(locale.text("未识别到用量")).foregroundStyle(.secondary) }
                Spacer()
                Button(locale.text("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(locale.text("保存快照")) {
                    store.acceptGoogleUsage(report)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(report.reading == nil && report.googleBalances.isEmpty)
            }
        }.padding(20).frame(width: 490)
    }
}

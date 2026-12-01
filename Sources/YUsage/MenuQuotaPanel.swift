import SwiftUI
import YUsageCore

struct MenuQuotaPanel: View {
    @ObservedObject var store: UsageStore
    var fixedNow: Date? = nil
    let openWorkspace: () -> Void
    @State private var showsQuickSettings = false
    @Environment(\.colorScheme) private var appearance
    private var locale: AppLocale { store.locale }

    var body: some View {
        let agents = store.activeAgents
        let groups = Dictionary(uniqueKeysWithValues: agents.compactMap { agent in
            store.group(for: agent).map { (agent, $0) }
        })
        let periods = QuotaPeriod.allCases.filter { period in groups.values.contains { $0.windows[period] != nil } }
        VStack {
            TimelineView(.periodic(from: .now, by: 60)) { tick in
                let now = fixedNow ?? tick.date
                let news = PopoverNews(ledger: store.credit, now: now)
                if !news.rows.isEmpty { messageSection(news, now: now) }
            }
            if agents.isEmpty {
                Text(locale.text("暂无剩余额度")).foregroundStyle(.secondary)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 15, verticalSpacing: 8) {
                    GridRow {
                        Text(locale.text("剩余额度")).frame(maxWidth: .infinity, alignment: .leading)
                        if periods.isEmpty {
                            Text("—").frame(width: 52, alignment: .trailing)
                        }
                        ForEach(periods) { period in
                            Text(locale.period(period, short: true)).frame(width: 52, alignment: .trailing)
                        }
                    }
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Divider().gridCellUnsizedAxes(.horizontal)
                    ForEach(agents) { agent in
                        GridRow {
                            HStack(spacing: 7) {
                                AgentMark(agent: agent).foregroundStyle(Color(nsColor: agent.ink(dark: appearance == .dark)))
                                    .frame(width: 15, height: 15).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(agent.name).font(.system(size: 13, weight: .medium))
                                    if agent == .codex, let value = store.codexCreditValue(at: .now) {
                                        Text(value).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            if periods.isEmpty {
                                value(nil).accessibilityLabel(locale.text("%@，暂无额度", agent.name))
                            }
                            ForEach(periods) { period in
                                let remaining = groups[agent]?.windows[period]?.remaining
                                value(remaining)
                                    .accessibilityLabel(remaining.map {
                                        locale.text("%@，%@，剩余 %@", agent.name, locale.period(period),
                                                    formatQuotaPercent($0, locale: locale))
                                    } ?? locale.text("%@，%@，暂无记录", agent.name, locale.period(period)))
                            }
                        }
                    }
                }
            }
            Divider()
            if showsQuickSettings {
                VStack(alignment: .leading, spacing: 8) {
                    MenuDisplaySettings(store: store)
                    PublicFeedsToggle(store: store)
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(minWidth: 235, alignment: .leading)
                Divider()
            }
            footer
        }
        // Same width with or without the message section, so the quota columns never shift.
        .frame(width: 355)
        .padding(.horizontal, 13).padding(.vertical, 11)
        .fixedSize()
    }

    static func summaryLineLimit(for category: NoticeCategory?) -> Int? {
        category == .quotaReset ? 2 : nil
    }

    private func messageSection(_ news: PopoverNews, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(news.unreadCount > 0 ? locale.text("新消息 · %lld", news.unreadCount) : locale.text("即将生效"))
                    .font(.callout.bold())
                Spacer()
                if news.unreadCount > 0 {
                    Button(locale.text("全部已读")) { store.markAllRead(agent: nil) }
                }
            }
            ForEach(news.rows) { item in
                Button { store.openNotice(item) } label: {
                    HStack(alignment: .top, spacing: 6) {
                        AgentMark(agent: item.agent).foregroundStyle(Color(nsColor: item.agent.ink(dark: appearance == .dark)))
                            .frame(width: 17, height: 17)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                if store.credit.isUnread(item.id) { Circle().fill(.red).frame(width: 5, height: 5) }
                                Text(item.localizedTitle(in: locale)).fontWeight(.medium).lineLimit(1)
                            }
                            Text(item.summary(in: locale, at: now)).font(.caption).foregroundStyle(.secondary)
                                .lineLimit(Self.summaryLineLimit(for: item.category))
                        }
                        Spacer(minLength: 2)
                        Text(locale.text(item.sourceURL == nil ? "查看 ›" : "原帖 ↗")).foregroundStyle(Color.accentColor).fixedSize()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Button(news.candidates.count > 3 ? locale.text("查看全部 %lld 条", news.candidates.count) : locale.text("打开消息页")) {
                store.openMessages?(nil)
            }
            Divider()
        }
        .font(.callout).buttonStyle(.link).frame(width: 355)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Button(action: openWorkspace) {
                Image(systemName: "macwindow").frame(width: 20, height: 16)
            }
            .accessibilityLabel(locale.text("打开主窗口"))
            .help(locale.text("打开主窗口"))

            Button {
                showsQuickSettings.toggle()
            } label: {
                Image(systemName: "gearshape").frame(width: 20, height: 16)
            }
            .accessibilityLabel(locale.text("快捷设置"))
            .accessibilityValue(locale.text(showsQuickSettings ? "已展开" : "已收起"))
            .help(locale.text("快捷设置"))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func value(_ remaining: Double?) -> some View {
        Text(remaining.map { formatQuotaPercent($0, locale: locale) } ?? "—")
            .font(.system(size: 15, weight: .semibold)).monospacedDigit()
            .foregroundStyle(remaining == nil ? Color.secondary : Color.primary)
            .frame(width: 52, alignment: .trailing)
    }
}

struct MenuDisplaySettings: View {
    @ObservedObject var store: UsageStore
    private var locale: AppLocale { store.locale }

    var body: some View {
        Picker(locale.text("菜单栏风格"), selection: Binding(get: { store.settings.selectedMenuPalette }, set: store.setMenuPalette)) {
            ForEach(MenuPalette.allCases) { Text(locale.text($0.name)).tag($0) }
        }
        PixelShapePicker(store: store)
        Picker(locale.text("额度外框"), selection: Binding(get: { store.settings.selectedMenuFrame }, set: store.setMenuFrame)) {
            ForEach(MenuFrameShape.allCases) { Text(locale.text($0.name)).tag($0) }
        }
        Divider()
        Picker(locale.text("菜单栏显示"), selection: Binding(get: { store.settings.mode }, set: store.setMode)) {
            ForEach(MenuMode.allCases) { Text(locale.text($0.name)).tag($0) }
        }
        Divider()
        Picker(locale.text("产品语言"), selection: Binding(get: { store.settings.selectedLanguage }, set: store.setLanguage)) {
            ForEach(AppLanguage.allCases) { option in
                Text(option.name(in: locale)).tag(option)
            }
        }
        Menu(locale.text("常驻 Agent")) {
            ForEach(store.activeAgents) { agent in
                Button { store.togglePinned(agent) } label: {
                    Label(agent.name, systemImage: store.settings.pinned.contains(agent) ? "checkmark.square" : "square")
                }
            }
        }
    }
}

import AppKit
import SwiftUI
import YUsageCore

struct QuotaPanel: View {
    @ObservedObject var store: UsageStore
    let openWorkspace: (WorkspaceRoute) -> Void
    @State private var expanded: Agent?
    @Environment(\.colorScheme) private var appearance

    private let inset: CGFloat = 16
    private var dark: Bool { appearance == .dark }
    private var paper: Color { Color(nsColor: .controlBackgroundColor) }
    private var warningColor: Color {
        dark ? Color.orange : Color(red: 0.53, green: 0.29, blue: 0.09)
    }
    private var ticketColor: Color {
        dark ? Color(red: 1, green: 0.48, blue: 0.48) : Color(red: 0.71, green: 0.14, blue: 0.20)
    }

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.periodic(from: .now, by: 30)) { timeline in
                VStack(spacing: 0) {
                    header
                    Divider()
                    if store.activeAgents.isEmpty {
                        VStack(spacing: 9) {
                            Text("暂无启用的额度监控").foregroundStyle(.secondary)
                            Button("打开 Agent 与登录") { openWorkspace(.account(.codex)) }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        overview(width: geometry.size.width, now: timeline.date)
                    }
                    if store.notificationIssue || store.diskIssue {
                        Text(store.notificationIssue ? "系统通知暂不可用" : "本机记录暂无法保存")
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, inset).padding(.vertical, 6)
                    }
                }
                .background(paper)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            Text("额度一览").font(.system(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
            Spacer()
            Button { Task { await store.refresh(forceCredits: true) } } label: {
                Group {
                    if store.refreshing { ProgressView().controlSize(.small) }
                    else { Image(systemName: "arrow.clockwise") }
                }.frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .disabled(store.refreshing)
            .help("刷新本机额度").accessibilityLabel(store.refreshing ? "正在读取额度" : "刷新本机额度")
            menuSettings
        }
        .buttonStyle(.plain)
        .padding(.horizontal, inset).padding(.vertical, 9)
    }

    private var usageHeading: some View {
        HStack(spacing: 5) {
            Text("使用信息")
            ForEach(0..<5, id: \.self) { level in
                PixelMark(shape: store.settings.shape, color: levelColor(level, ink: .primary), size: 5)
                    .accessibilityHidden(true)
            }
        }
        .help("色深表示消耗，淡色空心表示未观测。时段按列从左到右，每列从上到下。")
    }

    private var menuSettings: some View {
        Menu {
            Picker("菜单栏风格", selection: Binding(get: { store.settings.selectedMenuPalette }, set: store.setMenuPalette)) {
                ForEach(MenuPalette.allCases) { Text($0.name).tag($0) }
            }
            PixelShapePicker(store: store)
            Divider()
            Picker("菜单栏显示", selection: Binding(get: { store.settings.mode }, set: store.setMode)) {
                ForEach(MenuMode.allCases) { Text($0.name).tag($0) }
            }
            Menu("常驻 Agent") {
                ForEach(store.activeAgents) { agent in
                    Button { store.togglePinned(agent) } label: {
                        Label(agent.name, systemImage: store.settings.pinned.contains(agent) ? "checkmark.square" : "square")
                    }
                }
            }
            Divider()
            Button("发送测试通知") { Task { await store.sendTestNotification() } }
            Button("退出 YUsage") { NSApp.terminate(nil) }
        } label: { Image(systemName: "gearshape").frame(width: 26, height: 26) }
        .pickerStyle(.menu)
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("显示与应用设置").accessibilityLabel("显示与应用设置")
    }

    private func modelGroupMenu(_ groups: [QuotaGroup], selected: QuotaGroup, agent: Agent) -> some View {
        Menu {
            ForEach(groups) { option in Button(option.name) { store.setGroup(option.id, for: agent) } }
        } label: {
            HStack(spacing: 4) {
                Text(selected.name).font(.caption).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .help(selected.name).accessibilityLabel("选择 \(agent.name) 额度模型组")
    }

    private func balanceButton(_ agent: Agent, value: String) -> some View {
        Button { toggleRecords(for: agent) } label: {
            HStack(spacing: 4) {
                Image(systemName: "ticket")
                Text(value).lineLimit(1)
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain).help("查看" + recordTitle(agent))
        .accessibilityLabel("\(agent.name) \(recordTitle(agent))，\(value)")
    }

    private func supportsRecords(_ agent: Agent, activity: [UsageNotice]) -> Bool {
        [.codex, .claude, .antigravity].contains(agent) || store.credit.readings[agent] != nil || !activity.isEmpty
    }

    @ViewBuilder
    private func agentUpdates(_ agent: Agent, activity: [UsageNotice], now: Date, ink: Color) -> some View {
        let unread = activity.filter { store.credit.unread.contains($0.id) }
        if let message = unread.first {
            Button { showRecords(for: agent) } label: {
                HStack(spacing: 7) {
                    Image(systemName: "ticket.fill").foregroundStyle(ticketColor)
                    Text(shortTitle(message)).fontWeight(.semibold)
                    Spacer(minLength: 2)
                    Text(unread.count > 1 ? "\(unread.count) 条未读" : "查看记录")
                        .font(.caption).foregroundStyle(ticketColor)
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(ticketColor)
                }
                .font(.system(size: 14)).padding(.horizontal, 8).padding(.vertical, 6)
                .background(ticketColor.opacity(dark ? 0.15 : 0.075), in: RoundedRectangle(cornerRadius: 4))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).padding(.top, 4)
            .help(message.body).accessibilityLabel("\(message.title)，查看 \(agent.name) 发放记录")
        }
        if let reset = store.quota.lastResets?[agent], now.timeIntervalSince(reset.observedAt) < 43_200 {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: "clock.arrow.circlepath").foregroundStyle(ink)
                Text(shortTitle(reset)).font(.system(size: 14, weight: .semibold))
                Text(reset.body).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(PanelDate.stamp(reset.observedAt, relativeTo: now)).font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 5).accessibilityElement(children: .combine)
        }
        if expanded == agent { records(agent, activity: activity, now: now) }
    }

    private func heatmap(_ tiles: [HeatTile], agent: Agent, period: QuotaPeriod, ink: Color, width: CGFloat) -> some View {
        let observed = tiles.filter { $0.intensity != nil }.count
        let gap: CGFloat = width < 118 ? 1 : 1.5
        let pixel = min(7, max(3, (width - gap * CGFloat(period.columns - 1)) / CGFloat(period.columns)))
        return Group {
            if observed == 0 {
                Text("暂无观测").font(.caption).foregroundStyle(.secondary)
            } else {
                VStack(spacing: gap) {
                    ForEach(0..<QuotaPeriod.rows, id: \.self) { row in
                        HStack(spacing: gap) {
                            ForEach(0..<period.columns, id: \.self) { column in
                                let tile = tiles[column * QuotaPeriod.rows + row]
                                PixelMark(shape: store.settings.shape, color: tile.intensity.map { levelColor($0, ink: ink) },
                                          size: pixel)
                                    .contentShape(Rectangle()).help(tileText(tile))
                            }
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(agent.name) \(period.name)时段消耗，\(period.bucketCaption)，\(observed) 个已观测时段")
    }

    private func agentMenu(_ agent: Agent, quota: Bool, cards: Bool) -> some View {
        Menu {
            if quota {
                Toggle(isOn: Binding(get: { store.settings.resets.contains(agent) }, set: { _ in
                    Task { await store.toggleAlerts(.reset, agent: agent) }
                })) { Label("额度重置提醒", systemImage: "bell") }
            }
            if cards {
                Toggle(isOn: Binding(get: { store.settings.credits.contains(agent) }, set: { _ in
                    Task { await store.toggleAlerts(.announcement, agent: agent) }
                })) { Label(agent == .antigravity ? "公开额度与发放公告" : "发放和到账提醒", systemImage: "bell.badge") }
                Button((expanded == agent ? "收起" : "查看") + recordTitle(agent)) { toggleRecords(for: agent) }
            }
            Button("Agent 与登录…") { openWorkspace(.account(agent)) }
        } label: { Image(systemName: "ellipsis").frame(width: 24, height: 20) }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("\(agent.name) 提醒与记录").accessibilityLabel("\(agent.name) 提醒与记录")
    }

    private func records(_ agent: Agent, activity: [UsageNotice], now: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(recordTitle(agent)).fontWeight(.semibold)
                Spacer()
                Button("收起记录") { expanded = nil }.buttonStyle(.link)
            }
            if let reading = store.credit.readings[agent] {
                let expiry = reading.earliestExpiry.map { " · 最早到期 " + PanelDate.dateAndTime($0) } ?? ""
                Text((creditValue(agent, now: now) ?? "") + " · " + PanelDate.dateAndTime(reading.capturedAt) + expiry)
                    .foregroundStyle(.secondary)
            }
            if activity.isEmpty, store.settings.credits.contains(agent), let latest = store.latestPublicPosts[agent] {
                Link("最近公开公告 · " + PanelDate.dateAndTime(latest.publishedAt), destination: latest.sourceURL)
            } else if activity.isEmpty {
                Text(agent == .antigravity ? "暂无公开额度或发放公告" : "暂无发放或到账记录").foregroundStyle(.secondary)
            }
            let sources = PublicResetSource.allCases.filter { $0.agent == agent }
            if !sources.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack { ForEach(sources, id: \.self) { Link($0.label, destination: $0.pageURL) } }
                    VStack(alignment: .leading) { ForEach(sources, id: \.self) { Link($0.label, destination: $0.pageURL) } }
                }
                let failed = sources.filter { store.failedPublicSources.contains($0) }
                if store.settings.credits.contains(agent), !failed.isEmpty {
                    Text("等待重试 · " + failed.map(\.label).joined(separator: "、")).foregroundStyle(.secondary)
                }
            } else if agent == .claude {
                Link("Claude 官方重置卡说明", destination: URL(string: "https://support.claude.com/en/articles/17007452-what-is-a-limit-reset")!)
            }
            ForEach(activity) { item in
                Divider()
                HStack(alignment: .firstTextBaseline) {
                    Text(shortTitle(item)).fontWeight(.medium)
                    Spacer()
                    let prefix = item.publication == nil ? "" : (item.sourceURL?.host == "bsky.app" ? "镜像 " : "发布 ")
                    Text(prefix + PanelDate.stamp(item.publication?.publishedAt ?? item.observedAt, relativeTo: now)).foregroundStyle(.secondary)
                }
                Text(item.body).foregroundStyle(.secondary)
                if let url = item.sourceURL {
                    Link(item.publication != nil && url.host == "x.com" ? "查看 X 原帖" : "查看公告", destination: url)
                }
            }
        }
        .font(.callout).padding(9).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.055), in: RoundedRectangle(cornerRadius: 5)).padding(.top, 4)
    }

    private func showRecords(for agent: Agent) {
        expanded = agent
        if store.credit.hasUnread(agent: agent) { store.markRead(agent) }
    }

    private func toggleRecords(for agent: Agent) {
        if expanded == agent { expanded = nil } else { showRecords(for: agent) }
    }

    private func recordTitle(_ agent: Agent) -> String { agent == .antigravity ? "积分与发放记录" : "重置卡记录" }

    private func creditValue(_ agent: Agent, now: Date) -> String? {
        guard let reading = store.credit.readings[agent] else { return nil }
        let value: String
        switch reading.value {
        case let .inventory(count, _): value = "\(store.receiptCount(for: agent, at: now) ?? count) 张"
        case let .balance(balance, unit): value = balance.formatted() + " " + unit
        }
        return now.timeIntervalSince(reading.capturedAt) > 1_800 ? "上次 " + value : value
    }

    private func shortTitle(_ item: UsageNotice) -> String {
        let prefix = item.agent.name + " "
        return item.title.hasPrefix(prefix) ? String(item.title.dropFirst(prefix.count)) : item.title
    }

    private func levelColor(_ level: Int, ink: Color) -> Color {
        ink.opacity([dark ? 0.24 : 0.16, 0.35, 0.55, 0.77, 1.0][level])
    }

    private func countdown(until date: Date, now: Date) -> String {
        let minutes = Int(ceil(date.timeIntervalSince(now) / 60))
        guard minutes > 0 else { return "到点待确认" }
        let parts = [(minutes / 1_440, "天"), (minutes / 60 % 24, "小时"), (minutes % 60, "分")]
        return parts.filter { $0.0 > 0 }.map { "\($0.0)\($0.1)" }.joined(separator: " ") + "后"
    }

    private func tileText(_ tile: HeatTile) -> String {
        let span = PanelDate.dateAndTime(tile.start) + "–" + PanelDate.stamp(tile.end, relativeTo: tile.start)
        let value = tile.usedPoints.map { "消耗 \($0.formatted(.number.precision(.fractionLength(0...2)))) 个百分点" } ?? "暂无观测"
        return span + " · " + value
    }
}

private extension QuotaPanel {
    func overview(width: CGFloat, now: Date) -> some View {
        let agents = store.activeAgents
        let showsMonthlyQuota = agents.contains { store.group(for: $0)?.windows[.month] != nil }
        let columns = QuotaOverviewColumns(width: max(0, min(1_040, width - 2 * inset)),
                                           showsMonthlyQuota: showsMonthlyQuota)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    ForEach(agents) { agent in
                        overviewAgent(agent, columns: columns, now: now)
                        if agent != agents.last { Divider() }
                    }
                } header: {
                    overviewHeadings(columns)
                }
            }
            .frame(width: columns.width)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 16)
        }
    }

    func overviewHeadings(_ columns: QuotaOverviewColumns) -> some View {
        HStack(spacing: columns.gap) {
            Text("Agent").frame(width: columns.agentWidth, alignment: .leading)
            Text("5 小时额度剩余").frame(width: columns.quotaWidth, alignment: .leading)
            Text(columns.showsMonthlyQuota ? "周 / 月额度剩余" : "周额度剩余")
                .frame(width: columns.quotaWidth, alignment: .leading)
            usageHeading.frame(width: columns.usageWidth, alignment: .leading)
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.vertical, 12)
        .background(paper)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("额度与使用信息")
    }

    func overviewAgent(_ agent: Agent, columns: QuotaOverviewColumns, now: Date) -> some View {
        let reading = store.quota.readings[agent]
        let group = store.group(for: agent)
        let activity = store.credit.activity.filter { $0.agent == agent }
        let ink = Color(nsColor: agent.ink(dark: dark))
        let stale = reading?.isStale(at: now) == true
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .top, spacing: columns.gap) {
                overviewIdentity(agent, reading: reading, group: group, ink: ink, now: now,
                                 hasRecords: supportsRecords(agent, activity: activity),
                                 inlineActions: columns.agentWidth >= 156)
                    .frame(width: columns.agentWidth, alignment: .leading)
                    .padding(.top, 4)
                overviewMetric(agent, period: .fiveHours, window: group?.windows[.fiveHours],
                               stale: stale, ink: ink, now: now)
                    .frame(width: columns.quotaWidth, alignment: .leading)
                longerQuota(agent, group: group, showsPeriod: columns.showsMonthlyQuota,
                            stale: stale, ink: ink, now: now)
                    .frame(width: columns.quotaWidth, alignment: .leading)
                usageInfo(agent, reading: reading, group: group, ink: ink, now: now, width: columns.usageWidth)
                    .frame(width: columns.usageWidth, alignment: .leading)
                    .padding(.top, 3)
            }
            .frame(minHeight: 54, alignment: .topLeading)
            agentUpdates(agent, activity: activity, now: now, ink: ink)
        }
        .padding(.vertical, 11)
    }

    func longerQuota(_ agent: Agent, group: QuotaGroup?, showsPeriod: Bool,
                     stale: Bool, ink: Color, now: Date) -> some View {
        let periods = [QuotaPeriod.week, .month].filter { group?.windows[$0] != nil }
        return VStack(alignment: .leading, spacing: 9) {
            if periods.isEmpty {
                overviewMetric(agent, period: .week, window: nil, stale: stale, ink: ink, now: now)
            }
            ForEach(periods) { period in
                VStack(alignment: .leading, spacing: 3) {
                    if showsPeriod {
                        Text(period.name).font(.caption).foregroundStyle(.secondary)
                    }
                    overviewMetric(agent, period: period, window: group?.windows[period],
                                   stale: stale, ink: ink, now: now)
                }
            }
        }
    }

    @ViewBuilder
    func usageInfo(_ agent: Agent, reading: QuotaReading?, group: QuotaGroup?, ink: Color,
                   now: Date, width: CGFloat) -> some View {
        let periods = QuotaPeriod.allCases.filter { group?.windows[$0] != nil }
        if let group, !periods.isEmpty {
            let gap: CGFloat = 12
            let sharedWidth = (width - gap * CGFloat(periods.count - 1)) / CGFloat(periods.count)
            let sideBySide = sharedWidth >= 102
            let tileWidth = min(139, sideBySide ? sharedWidth : width)
            let arrangement = sideBySide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: gap))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
            arrangement {
                ForEach(periods) { period in
                    if let window = group.windows[period] {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(period.name + " · 已用 " + formatQuotaPercent(window.used))
                                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.8)
                            heatmap(store.quota.heatmap(for: reading, group: group.id, period: period, now: now),
                                    agent: agent, period: period, ink: ink, width: tileWidth)
                        }
                        .frame(width: tileWidth, alignment: .leading)
                    }
                }
            }
        } else {
            Text("—").font(.system(size: 19, weight: .medium)).foregroundStyle(.secondary)
                .accessibilityLabel(agent.name + "，暂无用量读数")
        }
    }

    func overviewIdentity(_ agent: Agent, reading: QuotaReading?, group: QuotaGroup?, ink: Color, now: Date,
                          hasRecords: Bool, inlineActions: Bool) -> some View {
        let actions = agentMenu(agent, quota: !agent.periods(in: group).isEmpty, cards: hasRecords)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                AgentMark(agent: agent).foregroundStyle(ink)
                    .frame(width: 19, height: 19).accessibilityHidden(true)
                Text(agent.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    .help(reading.map { $0.source.label + " · " + PanelDate.dateAndTime($0.capturedAt) } ?? agent.name)
                if inlineActions {
                    Spacer(minLength: 4)
                    actions
                }
            }
            if let reading, reading.isStale(at: now) {
                Text("上次读数 " + PanelDate.stamp(reading.capturedAt, relativeTo: now))
                    .font(.caption).foregroundStyle(warningColor)
            } else if group?.windows.isEmpty != false || store.issues[agent] != nil {
                Text(store.issues[agent]?.label ?? (store.refreshing ? "正在读取额度…" : "暂无额度读数"))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let groups = reading?.groups, groups.count > 1, let group {
                modelGroupMenu(groups, selected: group, agent: agent)
            }
            if let value = creditValue(agent, now: now) {
                balanceButton(agent, value: value)
            }
            if group?.windows.isEmpty != false {
                Button("管理登录") { openWorkspace(.account(agent)) }.buttonStyle(.link).font(.caption)
            }
            if !inlineActions {
                actions
            }
        }
    }

    @ViewBuilder
    func overviewMetric(_ agent: Agent, period: QuotaPeriod, window: QuotaWindow?, stale: Bool, ink: Color, now: Date) -> some View {
        if let window {
            let remaining = formatQuotaPercent(window.remaining)
            let overdue = window.resetAt.map { $0 <= now } ?? false
            let reset = window.resetAt.map { PanelDate.reset($0, relativeTo: now) }
            let timing = overdue ? "到点待确认" : reset.map { $0 + " 重置" } ?? "重置时间未知"
            let detail = window.resetAt.map { PanelDate.dateAndTime($0) + " · " + countdown(until: $0, now: now) }
            let fill = stale ? Color.secondary : window.remaining <= 10 ? warningColor : ink
            VStack(alignment: .leading, spacing: 5) {
                Text(remaining).font(.system(size: 24, weight: .semibold))
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(dark ? 0.20 : 0.14))
                        Capsule().fill(fill).frame(width: geometry.size.width * window.remaining / 100)
                    }
                }
                .frame(maxWidth: 152).frame(height: 4)
                Text(timing).font(.caption).foregroundStyle(overdue ? warningColor : Color.secondary)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            .monospacedDigit()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(agent.name)，\(period.name)，剩余 \(remaining)，\(timing)")
            .help(detail.map { "下次重置 " + $0 } ?? timing)
        } else {
            Text("—").font(.system(size: 19, weight: .medium)).foregroundStyle(.secondary)
                .frame(height: 54, alignment: .topLeading)
                .accessibilityLabel("\(agent.name)，\(period.name)，未报告")
                .help("未报告该周期的额度")
        }
    }

}

private struct QuotaOverviewColumns {
    let width: CGFloat
    let showsMonthlyQuota: Bool

    var gap: CGFloat { width < 630 ? 10 : 20 }
    private var contentWidth: CGFloat { max(0, width - 3 * gap) }
    var agentWidth: CGFloat { min(214, max(132, contentWidth * 0.225), contentWidth * 0.30) }
    var quotaWidth: CGFloat { min(158, max(93, contentWidth * 0.16), contentWidth * 0.21) }
    var usageWidth: CGFloat { contentWidth - agentWidth - 2 * quotaWidth }
}

func formatQuotaPercent(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...1))) + "%"
}

@MainActor
enum PanelDate {
    static let clock = formatter("HH:mm")
    static let full = formatter("MM/dd HH:mm")

    static func dateAndTime(_ date: Date) -> String { full.string(from: date) }
    static func stamp(_ date: Date, relativeTo now: Date) -> String {
        Calendar.current.isDate(date, inSameDayAs: now) ? clock.string(from: date) : dateAndTime(date)
    }

    static func reset(_ date: Date, relativeTo now: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return "今天 " + clock.string(from: date) }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "明天 " + clock.string(from: date)
        }
        return dateAndTime(date)
    }
    private static func formatter(_ pattern: String) -> DateFormatter {
        let value = DateFormatter()
        value.locale = Locale(identifier: "en_US_POSIX")
        value.dateFormat = pattern
        return value
    }
}

import AppKit
import SwiftUI
import YUsageCore

struct QuotaPanel: View {
    @ObservedObject var store: UsageStore
    let openWorkspace: (WorkspaceRoute) -> Void
    var close: (() -> Void)? = nil
    @State private var expanded: Agent?
    @Environment(\.colorScheme) private var appearance

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            VStack(spacing: 0) {
                header
                Divider()
                appearanceBar
                Divider()
                ScrollView {
                    VStack(spacing: 0) {
                        if store.activeAgents.isEmpty {
                            VStack(spacing: 8) {
                                Text("暂无启用的额度监控").foregroundStyle(.secondary)
                                Button("打开 Agent 与登录") { openWorkspace(.account(.codex)) }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(32)
                        }
                        ForEach(store.activeAgents) { agent in
                            agentSection(agent, now: timeline.date)
                            if agent != store.activeAgents.last { Divider() }
                        }
                    }
                }
                Divider()
                footer
            }
            .background(paper)
        }
        .frame(minWidth: 660, idealWidth: 690)
    }

    private var dark: Bool { appearance == .dark }
    private var paper: Color { dark ? Color(red: 0.105, green: 0.115, blue: 0.155) : Color(red: 0.992, green: 0.988, blue: 1) }
    private var field: Color { dark ? Color(red: 0.16, green: 0.17, blue: 0.23) : Color(red: 0.944, green: 0.937, blue: 0.968) }
    private var line: Color { .secondary.opacity(dark ? 0.27 : 0.21) }
    private var brand: Color { Color(nsColor: Agent.codex.ink(dark: dark)) }
    private var pink: Color { dark ? Color(red: 1, green: 0.61, blue: 0.77) : Color(red: 0.68, green: 0.18, blue: 0.40) }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 3).fill(brand).frame(width: 34, height: 34)
                VStack(spacing: 2) {
                    HStack(spacing: 2) { Rectangle().fill(paper); Rectangle().fill(paper) }
                    HStack(spacing: 2) { Rectangle().fill(.clear); Rectangle().fill(paper.opacity(0.65)) }
                }
                .frame(width: 18, height: 18)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("YUsage").font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(brand)
                Text("额度一览").font(.system(size: 21, weight: .bold))
            }
            Spacer()
            if store.refreshing { ProgressView().controlSize(.small).padding(.trailing, 5).accessibilityLabel("正在读取额度") }
            Button { Task { await store.refresh(forceCredits: true) } } label: {
                Image(systemName: "arrow.clockwise").frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .disabled(store.refreshing)
            .help("刷新本机额度")
            .accessibilityLabel("刷新本机额度")
            if close != nil {
                Button { openWorkspace(.overview) } label: {
                    Image(systemName: "macwindow").frame(width: 26, height: 26)
                }
                .buttonStyle(.plain).help("打开主窗口").accessibilityLabel("打开主窗口")
            }
            menuSettings
            if let close {
                Button(action: close) { Image(systemName: "chevron.up").frame(width: 26, height: 26) }
                    .buttonStyle(.plain).help("收起").accessibilityLabel("收起")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private var menuSettings: some View {
        Menu {
            if close != nil {
                Button("Agent 与登录…") { openWorkspace(.account(.codex)) }
            }
            Picker("菜单栏显示", selection: Binding(get: { store.settings.mode }, set: { store.setMode($0) })) {
                ForEach(MenuMode.allCases) { Text($0.name).tag($0) }
            }
            Section("常驻 Agent") {
                ForEach(store.activeAgents) { agent in
                    Button { store.togglePinned(agent) } label: {
                        Label(agent.name, systemImage: store.settings.pinned.contains(agent) ? "checkmark.square" : "square")
                    }
                }
            }
            Divider()
            Button("发送测试通知") { Task { await store.sendTestNotification() } }
            Button("退出 YUsage") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "gearshape")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("菜单栏与应用设置")
    }

    private var appearanceBar: some View {
        HStack {
            HStack(spacing: 4) {
                Text("时段用量 低")
                ForEach(0..<5, id: \.self) { level in
                    PixelMark(shape: store.settings.shape, color: levelColor(level, ink: brand), size: 8)
                }
                Text("高")
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("色深代表时段内额度消耗")
            Spacer()
            HStack(spacing: 2) {
                ForEach(PixelShape.allCases) { style in
                    Button { store.setShape(style) } label: {
                        Label(style.name, systemImage: style.symbol)
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .foregroundStyle(style == store.settings.shape ? brand : Color.secondary)
                            .background {
                                if style == store.settings.shape {
                                    RoundedRectangle(cornerRadius: 3).fill(paper)
                                    RoundedRectangle(cornerRadius: 3).strokeBorder(line)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(style == store.settings.shape ? .isSelected : [])
                }
            }
            .padding(2)
            .background(field, in: RoundedRectangle(cornerRadius: 5))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("热力图像素样式")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private func agentSection(_ agent: Agent, now: Date) -> some View {
        let reading = store.quota.readings[agent]
        let group = store.group(for: agent)
        let periods = agent.periods(in: group)
        let ink = Color(nsColor: agent.ink(dark: dark))
        return VStack(spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: agent.symbol)
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(ink)
                    .frame(width: 28, height: 28)
                    .background(ink.opacity(0.12), in: RoundedRectangle(cornerRadius: 3))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(agent.name).font(.system(size: 14, weight: .bold))
                    if let reading {
                        Text("\(reading.source.label) · \(PanelDate.dateAndTime(reading.capturedAt))")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let groups = reading?.groups, groups.count > 1, let group {
                    Menu {
                        ForEach(groups) { option in Button(option.name) { store.setGroup(option.id, for: agent) } }
                    } label: {
                        Text(group.name).font(.system(size: 11)).lineLimit(1)
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                    .accessibilityLabel("选择 \(agent.name) 额度模型组")
                }
                stateLabel(agent, reading: reading, group: group, now: now)
                if !periods.isEmpty {
                    bell(enabled: store.settings.resets.contains(agent), tint: ink, title: "\(agent.name) 重置提醒") {
                        Task { await store.toggleAlerts(.reset, agent: agent) }
                    }
                }
            }
            if periods.isEmpty {
                HStack {
                    Text("等待读取订阅额度").foregroundStyle(.secondary)
                    Spacer()
                    Button("管理登录") { openWorkspace(.account(agent)) }
                }
                .padding(9)
            } else {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(periods) { period in
                        metric(reading, group: group, period: period, ink: ink, now: now)
                    }
                }
            }
            if let reset = store.quota.lastResets?[agent], now.timeIntervalSince(reset.observedAt) < 43_200 {
                noticeCard(reset, symbol: "clock.arrow.circlepath", tint: ink)
            }
            if [.codex, .claude, .antigravity].contains(agent) || store.credit.readings[agent] != nil ||
                store.credit.activity.contains(where: { $0.agent == agent }) {
                creditRow(agent, now: now)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    private func stateLabel(_ agent: Agent, reading: QuotaReading?, group: QuotaGroup?, now: Date) -> some View {
        let minimum = group?.windows.values.map(\.remaining).min()
        let overdue = group?.windows.values.contains { $0.resetAt.map { $0 <= now } ?? false } ?? false
        let status: String
        if reading?.isStale(at: now) == true { status = "上次读数" }
        else if let issue = store.issues[agent] { status = issue.label }
        else if reading == nil { status = store.refreshing ? "正在读取" : "等待读取" }
        else if overdue { status = "到点待确认" }
        else if minimum == 0 { status = "额度用尽" }
        else if let minimum, minimum <= 10 { status = "余量偏低" }
        else { status = "可用" }
        return Text(status)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(minimum == 0 && reading?.isStale(at: now) == false ? Color.orange : Color.secondary)
            .padding(.horizontal, 5).padding(.vertical, 3)
            .background(field, in: RoundedRectangle(cornerRadius: 3))
            .help(store.issues[agent]?.label ?? status)
    }

    private func metric(_ reading: QuotaReading?, group: QuotaGroup?, period: QuotaPeriod, ink: Color, now: Date) -> some View {
        let window = group?.windows[period]
        let tiles = store.quota.heatmap(for: reading, group: group?.id ?? "", period: period, now: now)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                heatmap(tiles, period: period, ink: ink, hasWindow: window != nil)
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(period.name).font(.system(size: 11, weight: .semibold))
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(window.map { percent($0.remaining) } ?? "—")
                            .font(.system(size: 24, weight: .semibold, design: .monospaced))
                            .foregroundStyle((window?.remaining ?? 0) > 0 ? ink : Color.secondary)
                        Text("剩余").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Text(window.map { "已用 " + percent($0.used) } ?? "未报告该窗口")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundStyle(.secondary).accessibilityHidden(true)
                if let reset = window?.resetAt {
                    Text("重置 " + PanelDate.dateAndTime(reset)).font(.system(size: 14, weight: .semibold))
                    Spacer(minLength: 4)
                    Text(countdown(until: reset, now: now))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(reset <= now ? Color.orange : Color.secondary)
                } else {
                    Text("重置时间未知").foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, minHeight: 91, alignment: .topLeading)
        .padding(9)
        .background(ink.opacity(dark ? 0.055 : 0.028), in: RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(line))
    }

    private func heatmap(_ tiles: [HeatTile], period: QuotaPeriod, ink: Color, hasWindow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(spacing: 2) {
                ForEach(0..<QuotaPeriod.rows, id: \.self) { row in
                    HStack(spacing: 2) {
                        ForEach(0..<period.columns, id: \.self) { column in
                            let tile = tiles[column * QuotaPeriod.rows + row]
                            PixelMark(shape: store.settings.shape, color: levelColor(tile.intensity, ink: ink), size: 9)
                                .help(tileText(tile, period: period))
                        }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(period.name)用量热力图，\(tiles.filter { $0.intensity != nil }.count) 个已观测时段")
            HStack {
                Text(tiles.first.map { PanelDate.edge($0.start, period: period) } ?? "—")
                Spacer()
                Text(hasWindow && !tiles.contains(where: { $0.usedPoints != nil }) ? "等待记录" : period.bucketCaption)
                Spacer()
                Text(tiles.last.map { PanelDate.edge($0.end, period: period) } ?? "—")
            }
            .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(width: CGFloat(period.columns * 11 - 2))
    }

    private func creditRow(_ agent: Agent, now: Date) -> some View {
        let reading = store.credit.readings[agent]
        let activity = store.credit.activity.filter { $0.agent == agent }
        let isOpen = expanded == agent
        let unread = store.credit.hasUnread(agent: agent)
        let available = store.receiptCount(for: agent, at: now)
        let title = agent == .antigravity ? "AI 积分与额度公告" : "重置卡"
        let value: String
        switch reading?.value {
        case let .inventory(count, _): value = "\(available ?? count) 张"
        case let .balance(balance, _): value = "\(balance.formatted()) 积分"
        case nil: value = "暂无账户读数"
        }
        let expiry = reading?.earliestExpiry.map { "最早到期 " + PanelDate.dateAndTime($0) }
        return VStack(spacing: 5) {
            HStack(spacing: 6) {
                Button {
                    expanded = isOpen ? nil : agent
                    if !isOpen { store.markRead(agent) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: unread || (available ?? 0) > 0 ? "ticket.fill" : "ticket")
                            .foregroundStyle(unread || (available ?? 0) > 0 ? pink : Color.secondary)
                        Text(title).foregroundStyle(.secondary)
                        Text(value).fontWeight(.semibold)
                        Spacer()
                        if unread { Text("未读").foregroundStyle(pink) }
                        else if let reading, now.timeIntervalSince(reading.capturedAt) > 1_800 {
                            Text("上次读数").foregroundStyle(.secondary)
                        }
                        else if let expiry { Text(expiry).foregroundStyle(.secondary) }
                        Image(systemName: isOpen ? "chevron.down" : "chevron.right").foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8).frame(height: 30)
                    .background(field, in: RoundedRectangle(cornerRadius: 3))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(agent.name) \(title) \(value)")
                bell(enabled: store.settings.credits.contains(agent), tint: pink,
                     title: agent == .antigravity ? "Antigravity 公开额度与发放公告" : "\(agent.name) 发放和到账提醒") {
                    Task { await store.toggleAlerts(.announcement, agent: agent) }
                }
            }
            if isOpen {
                VStack(alignment: .leading, spacing: 5) {
                    if activity.isEmpty, store.settings.credits.contains(agent), let latest = store.latestPublicPosts[agent] {
                        Link("最近公开公告 · \(PanelDate.dateAndTime(latest.publishedAt))", destination: latest.sourceURL)
                    } else if activity.isEmpty {
                        Text(agent == .antigravity ? "暂无公开额度或发放公告" : "暂无发放或到账记录").foregroundStyle(.secondary)
                    }
                    let sources = PublicResetSource.allCases.filter { $0.agent == agent }
                    if !sources.isEmpty {
                        HStack {
                            Text("公开来源").foregroundStyle(.secondary)
                            ForEach(sources, id: \.self) { source in
                                Link(source.label, destination: source.pageURL)
                            }
                        }
                        let failed = sources.filter { store.failedPublicSources.contains($0) }
                        if store.settings.credits.contains(agent), !failed.isEmpty {
                            Text("等待重试 · " + failed.map(\.label).joined(separator: "、")).foregroundStyle(.secondary)
                        }
                    }
                    if agent == .claude {
                        Link("Claude 官方重置卡说明", destination: URL(string: "https://support.claude.com/en/articles/17007452-what-is-a-limit-reset")!)
                    }
                    ForEach(activity.prefix(5)) { item in
                        noticeCard(item, symbol: "ticket", tint: pink)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if let message = activity.first(where: { store.credit.unread.contains($0.id) }) {
                noticeCard(message, symbol: "ticket.fill", tint: pink)
            }
        }
        .font(.system(size: 12))
    }

    private func noticeCard(_ item: UsageNotice, symbol: String, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.top, 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.system(size: 16, weight: .semibold))
                Text(item.body).font(.system(size: 12)).foregroundStyle(.secondary)
                if let url = item.sourceURL { Link(item.publication != nil && url.host == "x.com" ? "查看 X 原帖" : "查看公告", destination: url).font(.system(size: 12)) }
            }
            Spacer(minLength: 6)
            let dateLabel = item.publication == nil ? "" : (item.sourceURL?.host == "bsky.app" ? "镜像 " : "发布 ")
            Text(dateLabel + PanelDate.dateAndTime(item.publication?.publishedAt ?? item.observedAt))
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(10)
        .background(tint.opacity(dark ? 0.15 : 0.085), in: RoundedRectangle(cornerRadius: 4))
        .accessibilityElement(children: .contain)
    }

    private var footer: some View {
        HStack {
            if store.notificationIssue { Text("系统通知暂不可用") }
            else if store.diskIssue { Text("本机记录暂无法保存") }
            else { Text("热力图记录本机观测到的额度消耗") }
            Spacer()
            Text(TimeZone.current.abbreviation() ?? "本地时间")
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private func bell(enabled: Bool, tint: Color, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: enabled ? "bell.fill" : "bell")
                .font(.system(size: 13)).foregroundStyle(enabled ? tint : Color.secondary)
                .frame(width: 25, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(title + (enabled ? "已开启" : "已关闭"))
        .accessibilityLabel(title).accessibilityValue(enabled ? "开启" : "关闭")
    }

    private func levelColor(_ level: Int?, ink: Color) -> Color {
        guard let level else { return field.opacity(0.68) }
        if level == 0 { return field }
        return ink.opacity([0.0, 0.25, 0.48, 0.74, 1.0][level])
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1))) + "%"
    }

    private func countdown(until date: Date, now: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        guard seconds > 0 else { return "到点待确认" }
        let minutes = Int(ceil(seconds / 60))
        let parts = [(minutes / 1_440, " 天"), (minutes / 60 % 24, " 时"), (minutes % 60, " 分")]
        return "剩 " + parts.filter { $0.0 > 0 }.map { "\($0.0)\($0.1)" }.joined(separator: " ")
    }

    private func tileText(_ tile: HeatTile, period: QuotaPeriod) -> String {
        let span = PanelDate.dateAndTime(tile.start) + "–" + PanelDate.clock.string(from: tile.end)
        let value = tile.usedPoints.map { "消耗 \($0.formatted(.number.precision(.fractionLength(0...2)))) 个百分点" } ?? "暂无观测"
        return span + " · " + value
    }
}

private struct PixelMark: View {
    let shape: PixelShape
    let color: Color
    let size: CGFloat

    var body: some View {
        Group {
            switch shape {
            case .square: RoundedRectangle(cornerRadius: 2).fill(color)
            case .round: Circle().fill(color)
            case .bead: Circle().strokeBorder(color, lineWidth: 1.7)
            }
        }
        .frame(width: size, height: size)
    }
}

@MainActor
private enum PanelDate {
    static let clock = formatter("HH:mm")
    static let day = formatter("MM/dd")
    static let full = formatter("MM/dd HH:mm")

    static func dateAndTime(_ date: Date) -> String { full.string(from: date) }
    static func edge(_ date: Date, period: QuotaPeriod) -> String {
        (period == .fiveHours ? clock : day).string(from: date)
    }

    private static func formatter(_ pattern: String) -> DateFormatter {
        let value = DateFormatter()
        value.locale = Locale(identifier: "en_US_POSIX")
        value.dateFormat = pattern
        return value
    }
}

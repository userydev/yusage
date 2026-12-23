import SwiftUI
import YUsageCore

struct MessagesPanel: View {
    @ObservedObject var store: UsageStore
    @Binding var agent: Agent?
    @Binding var unreadOnly: Bool
    @Binding var showsSources: Bool
    @State private var hidePermission = false
    @State private var hideFailure = false
    @Environment(\.colorScheme) private var appearance
    var fixedNow: Date? = nil
    private var locale: AppLocale { store.locale }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { tick in
            let now = fixedNow ?? tick.date
            let outage = MessageSourceOutage.current(in: store.sourceStatuses, selection: agent)
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text(locale.text("消息")).font(.system(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { showsSources.toggle() } label: {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .overlay(alignment: .topTrailing) {
                                if outage != nil {
                                    Circle().fill(.yellow).frame(width: 6, height: 6).offset(x: 3, y: -2)
                                }
                            }
                    }
                    .accessibilityLabel(locale.text("消息来源")).help(locale.text("消息来源"))
                    AppSettingsButton(store: store)
                }
                .buttonStyle(.plain).padding(.horizontal, 16).padding(.vertical, 9)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        filters(store.credit.activity)
                        alerts(outage)
                        messageList(store.credit.messages(at: now, unreadOnly: unreadOnly, agent: agent), now: now)
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .background(Color(nsColor: .controlBackgroundColor))
            .overlay(alignment: .topTrailing) {
                if showsSources {
                    GeometryReader { geo in
                        ZStack(alignment: .topTrailing) {
                            Color.clear.contentShape(Rectangle()).onTapGesture { showsSources = false }
                            sources(now).frame(width: min(geo.size.width - 24, 370))
                                .padding(.trailing, 12).padding(.top, 42)
                        }
                    }
                    .onExitCommand { showsSources = false }
                }
            }
        }
    }

    private func filters(_ items: [UsageNotice]) -> some View {
        let agents = Agent.displayedAgents.filter { candidate in
            [.codex, .claude, .antigravity].contains(candidate) || candidate == agent || items.contains { $0.agent.quotaOwner == candidate }
        }
        let selection = Picker(locale.text("按 Agent 筛选"), selection: $agent) {
            Text(locale.text("全部")).tag(nil as Agent?)
            ForEach(agents) { Text($0.name).tag(Optional($0)) }
        }.labelsHidden()
        let controls = HStack(spacing: 10) {
            Toggle(isOn: $unreadOnly) { Text(locale.text("只看未读")) }
                .toggleStyle(UnreadCheckboxStyle()).fixedSize()
            Spacer(minLength: 4)
            Button(agent.map { locale.text("%@ 全部标为已读", $0.name) } ?? locale.text("全部标为已读")) {
                store.markAllRead(agent: agent)
            }.buttonStyle(.link).fixedSize().disabled(!items.contains { (agent == nil || $0.agent.quotaOwner == agent) && store.credit.isUnread($0.id) })
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { selection.pickerStyle(.segmented).fixedSize(); controls }
            VStack(alignment: .leading, spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    selection.pickerStyle(.segmented).fixedSize()
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 2)], spacing: 2) {
                        ForEach([nil] + agents.map(Optional.some), id: \.self) { option in
                            Button {
                                agent = option
                            } label: {
                                Text(option?.name ?? locale.text("全部")).frame(maxWidth: .infinity)
                                    .padding(.vertical, 4).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .background(Color.secondary.opacity(agent == option ? 0.23 : 0.07),
                                        in: RoundedRectangle(cornerRadius: 4))
                            .accessibilityAddTraits(agent == option ? .isSelected : [])
                        }
                    }.accessibilityLabel(locale.text("按 Agent 筛选"))
                }
                controls
            }
        }.controlSize(.small)
    }

    @ViewBuilder private func alerts(_ outage: MessageSourceOutage?) -> some View {
        if store.notificationAuthorization != .allowed && !hidePermission {
            banner("bell", color: .blue, text: locale.text("系统通知没有开启。开启后，全员重置、重置预告和重置卡到账会推送到通知中心。"),
                   action: locale.text(store.notificationAuthorization == .denied ? "打开系统设置" : "开启系统通知"),
                   perform: { Task { await store.enableNotifications() } }, dismiss: { hidePermission = true })
        }
        if let outage, !hideFailure {
            banner("exclamationmark.triangle", color: .orange, text: outage.message(in: locale),
                   action: locale.text("查看来源"), perform: { showsSources = true }, dismiss: { hideFailure = true })
        }
    }

    private func banner(_ icon: String, color: Color, text: String, action: String,
                        perform: @escaping () -> Void, dismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text).frame(maxWidth: .infinity, alignment: .leading)
            Button(action, action: perform).buttonStyle(.link)
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.plain).accessibilityLabel(locale.text("不再显示"))
        }.font(.callout).fixedSize(horizontal: false, vertical: true)
            .padding(9).background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder private func messageList(_ scoped: [UsageNotice], now: Date) -> some View {
        if scoped.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "tray").font(.largeTitle).foregroundStyle(.secondary)
                if unreadOnly { Text(locale.text("没有未读消息")).font(.headline) }
                else if let agent {
                    Text(locale.text("%@ 最近 90 天没有重置消息", agent.name)).font(.headline)
                    if agent == .claude { Text(locale.text("来源：ClaudeDevs · X 和 YUsage 精选。")) }
                } else {
                    Text(locale.text("还没有重置消息")).font(.headline)
                    Text(locale.text("Codex、Claude Code、Antigravity 的全员重置、重置预告和重置卡公告会出现在这里，每条都能打开原帖。"))
                    Text(locale.text("YUsage 在后台定时读取 4 个公开来源和 YUsage 精选。"))
                }
            }.multilineTextAlignment(.center).font(.callout).foregroundStyle(Color.primary.opacity(0.78))
                .frame(maxWidth: .infinity).padding(.vertical, 72)
        } else {
            let groups = Dictionary(grouping: scoped) { group($0, now: now) }
            ForEach(["即将生效", "今天", "昨天", "本周", "更早"], id: \.self) { key in
                if let rows = groups[key] {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        Text(locale.text(key)).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        ForEach(rows) { item in
                            NewsRow(store: store, item: item, now: now, upcoming: key == "即将生效")
                            if item.id != rows.last?.id && key != "即将生效" { Divider() }
                        }
                    }
                }
            }
            Text(locale.text("保留最近 90 天。5 小时、周、月额度的例行重置不在这里，见「额度一览」。"))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func group(_ item: UsageNotice, now: Date) -> String {
        if item.retraction == nil && item.schedule(at: now) == .upcoming { return "即将生效" }
        let date = item.schedule(at: now) == .elapsed ? item.effectiveAt ?? now : item.publishedAt ?? item.observedAt
        var cal = Calendar.current
        cal.timeZone = NSTimeZone.default
        if cal.isDate(now, inSameDayAs: date) { return "今天" }
        if let yesterday = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(yesterday, inSameDayAs: date) { return "昨天" }
        return cal.isDate(date, equalTo: now, toGranularity: .weekOfYear) ? "本周" : "更早"
    }

    private func ago(_ date: Date, _ now: Date) -> String {
        locale.text("%lld 分钟前", max(0, Int(now.timeIntervalSince(date) / 60)))
    }

    private func sources(_ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(locale.text("消息来源")).font(.headline)
                Spacer()
                if store.retryingPublicSources {
                    ProgressView().controlSize(.small).accessibilityLabel(locale.text("正在重试"))
                } else if store.sourceStatuses.contains(where: \.isFailing) {
                    Button(locale.text("重试"), action: store.retryFailedPublicSources)
                        .buttonStyle(.link)
                        .disabled(!store.sourceStatuses.contains { $0.canRetry(at: now) })
                        .help(locale.text("重试失败的消息来源"))
                }
            }
            ForEach(PublicResetSource.polled, id: \.self) { source in
                let status = store.sourceStatuses.first { $0.source == source }
                let enabled = store.settings.readsPublicFeeds && (source.agent.map(store.isMonitoring) ?? Agent.allCases.contains(where: store.isMonitoring))
                let ok = status?.isFailing == false && status?.lastSuccess != nil
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Circle().fill(enabled && ok ? Color.green : enabled && status?.isFailing == true ? .orange : .secondary)
                        .frame(width: 6, height: 6)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            if let agent = source.agent {
                                AgentMark(agent: agent).frame(width: 13, height: 13)
                                    .foregroundStyle(Color(nsColor: agent.ink(dark: appearance == .dark)))
                                    .accessibilityHidden(true)
                            }
                            Text(locale.text(source.label)).fontWeight(.medium)
                        }
                        let last = status?.lastSuccess.map { ago($0, now) }
                        let health: String = if !enabled { locale.text("已暂停") }
                        else if ok, let last { locale.text("正常 · %@", last) }
                        else if status?.isFailing == true { last.map { locale.text("等待重试 · 上次成功 %@", $0) } ?? locale.text("等待重试") }
                        else { locale.text("等待读取") }
                        Text([health, source.readingMethod.map { locale.text($0) }].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(Color.primary.opacity(0.74))
                    }
                    Spacer()
                    Link(locale.text("主页 ↗"), destination: source.pageURL)
                }
            }
            Divider()
            Text(locale.text("读取公开来源不带你的账户信息。可在齿轮菜单关闭「读取公开重置消息」；暂停某个 Agent 的额度监控也会停读它的来源。"))
                .font(.caption).foregroundStyle(Color.primary.opacity(0.74)).fixedSize(horizontal: false, vertical: true)
        }.padding(12)
            .background { RoundedRectangle(cornerRadius: 9).fill(.regularMaterial).shadow(radius: 5) }
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.quaternary).allowsHitTesting(false))
    }
}

private struct UnreadCheckboxStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(configuration.isOn ? Color.accentColor : Color.primary.opacity(0.75))
                configuration.label
            }
        }.buttonStyle(.plain)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.checkbox) }
    }
}

private struct NewsRow: View {
    @ObservedObject var store: UsageStore
    let item: UsageNotice
    let now: Date
    let upcoming: Bool
    @State private var hover = false
    @Environment(\.colorScheme) private var appearance
    private var locale: AppLocale { store.locale }
    private var unread: Bool { store.credit.isUnread(item.id) && item.retraction == nil }
    private var secondaryInk: Color { Color.primary.opacity(appearance == .dark ? 0.75 : 0.69) }
    private var elapsed: Bool { item.retraction == nil && item.schedule(at: now) == .elapsed }
    private var badge: (String, Color) {
        if item.retraction != nil { return ("已撤回", secondaryInk) }
        if elapsed { return ("已过预计时间", appearance == .dark ? .yellow : Color(red: 0.42, green: 0.32, blue: 0.02)) }
        if item.isPreview { return ("重置预告", appearance == .dark ? Color(red: 0.45, green: 0.74, blue: 1) : Color(red: 0.05, green: 0.32, blue: 0.65)) }
        if item.category == .quotaReset {
            let label = item.publication?.hasLimitedAudience == true ? "额度已重置" : "全员重置"
            return (label, appearance == .dark ? .green : Color(red: 0.10, green: 0.46, blue: 0.25))
        }
        return (item.category == .cardArrival ? "到账" : "重置卡", appearance == .dark ? .orange : Color(red: 0.62, green: 0.32, blue: 0.06))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            AgentMark(agent: item.agent.quotaOwner).foregroundStyle(Color(nsColor: item.agent.quotaOwner.ink(dark: appearance == .dark)))
                .frame(width: 19, height: 19).padding(.leading, 7)
                .overlay(alignment: .leading) {
                    if unread { Circle().fill(.red).frame(width: 5, height: 5).accessibilityLabel(locale.text("未读")) }
                }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(locale.text(badge.0)).font(.caption2.bold()).foregroundStyle(badge.1)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background((elapsed ? Color.yellow : badge.1).opacity(elapsed ? 0.20 : 0.10), in: RoundedRectangle(cornerRadius: 4))
                        .fixedSize()
                    Text(item.localizedTitle(in: locale)).font(.system(size: 14, weight: .semibold))
                        .strikethrough(item.retraction != nil).foregroundStyle(item.retraction == nil ? Color.primary : .secondary)
                }
                if upcoming { schedule }
                Text(item.metadata(locale, at: now, upcoming: upcoming)).font(.caption).foregroundStyle(secondaryInk)
                if let quote = item.quote {
                    Text("“" + quote + "”").font(.callout).foregroundStyle(secondaryInk).strikethrough(item.retraction != nil)
                        .padding(.leading, 7).overlay(alignment: .leading) { Rectangle().fill(.quaternary).frame(width: 2) }
                }
                if upcoming { actions }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if upcoming, let value = item.countdown(locale, at: now) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(value).font(.system(size: 21, weight: .semibold)).monospacedDigit()
                    Text(locale.text("后生效")).font(.caption).foregroundStyle(.secondary)
                }
            } else if !upcoming { actions }
        }
        .padding(.horizontal, 6).padding(.vertical, upcoming ? 10 : 5)
        .background(Color.secondary.opacity(upcoming ? 0.075 : 0), in: RoundedRectangle(cornerRadius: 7))
        .onHover { hover = $0 }.accessibilityElement(children: .contain)
    }

    private var schedule: some View {
        let stamp = item.effectiveResetStamp(locale, at: now, style: .full)
        let time = Text(stamp?.local ?? "").bold() + Text(stamp?.pacific ?? "")
        let scope = Text(item.localizedScope(locale).map { " · " + $0 } ?? "")
        let timing = time + scope
        return VStack(alignment: .leading, spacing: 2) {
            if item.isCalibrated {
                let note = Text(locale.text("时间经 YUsage 精选校准"))
                ViewThatFits(in: .horizontal) {
                    (timing + Text(" · ") + note).fixedSize()
                    VStack(alignment: .leading, spacing: 2) { timing; note }
                }
            } else { timing }
        }.font(.callout)
    }

    private var actions: some View {
        HStack(spacing: 6) {
            if upcoming { openLink }
            if let url = item.sourceURL {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.absoluteString, forType: .string)
                } label: {
                    if upcoming { Text(locale.text("复制链接")) } else { Image(systemName: "doc.on.doc") }
                }.opacity(upcoming || hover ? 1 : 0).accessibilityLabel(locale.text("复制链接")).help(locale.text("复制链接"))
            }
            if unread {
                Button { store.markRead(id: item.id) } label: {
                    if upcoming { Text(locale.text("标为已读")) }
                    else { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(secondaryInk) }
                }.buttonStyle(.plain)
                    .foregroundStyle(upcoming ? Color.accentColor : secondaryInk)
                    .help(locale.text("标为已读")).accessibilityLabel(locale.text("标为已读"))
            }
            if !upcoming { openLink }
        }.buttonStyle(.link).font(.caption)
    }

    @ViewBuilder private var openLink: some View {
        if let url = item.sourceURL {
            Button(locale.text(url.host == "x.com" ? "查看 X 原帖 ↗" : "查看原文 ↗")) { store.openNotice(item) }
        }
    }
}

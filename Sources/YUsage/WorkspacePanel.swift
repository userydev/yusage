import AppKit
import SwiftUI
import YUsageCore

enum WorkspaceRoute: Hashable {
    case overview
    case messages(Agent?)
    case account(Agent)
}

@MainActor
final class WorkspaceNavigation: ObservableObject {
    @Published var selection: WorkspaceRoute? = .overview { didSet { compactSidebar = false } }
    @Published var unreadOnly = false
    @Published var showsSources = false
    @Published var showsSidebar = true
    @Published var compactSidebar = false
    static let compactWidth: CGFloat = 760

    func select(_ route: WorkspaceRoute) {
        unreadOnly = false
        showsSources = false
        switch route {
        case .account(let agent): selection = .account(agent.quotaOwner)
        case .messages(let agent): selection = .messages(agent?.quotaOwner)
        default: selection = route
        }
    }
}

struct WorkspacePanel: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var navigation: WorkspaceNavigation
    var fixedNow: Date? = nil
    @Environment(\.colorScheme) private var appearance
    private var locale: AppLocale { store.locale }

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < WorkspaceNavigation.compactWidth
            ZStack(alignment: .leading) {
                HSplitView {
                    if !compact && navigation.showsSidebar { sidebar.frame(minWidth: 188, idealWidth: 195, maxWidth: 218) }
                    Group {
                        switch navigation.selection {
                        case .account(let agent): AgentMethodPanel(agent: agent, store: store, fixedNow: fixedNow).id(agent)
                        case .overview, nil: QuotaPanel(store: store, openWorkspace: navigation.select, fixedNow: fixedNow)
                        case .messages(let agent):
                            MessagesPanel(store: store, agent: Binding(get: { agent }, set: { navigation.selection = .messages($0) }),
                                          unreadOnly: $navigation.unreadOnly, showsSources: $navigation.showsSources, fixedNow: fixedNow)
                        }
                    }
                    .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)
                }
                if compact && navigation.compactSidebar {
                    Color.black.opacity(0.15).onTapGesture { navigation.compactSidebar = false }
                    sidebar.frame(width: 195).background(.regularMaterial).onExitCommand { navigation.compactSidebar = false }
                }
            }
        }
        .environment(\.locale, locale.foundation)
    }

    private var messagesRoute: WorkspaceRoute {
        if case .messages(let agent) = navigation.selection { return .messages(agent) }
        return .messages(nil)
    }

    private var sidebar: some View {
        List(selection: $navigation.selection) {
            HStack(spacing: 8) {
                Image(systemName: "square.grid.3x3").frame(width: 18)
                Text(locale.text("额度一览"))
            }
            .foregroundStyle(navigation.selection == .overview ? Color.white : .primary)
            .tag(WorkspaceRoute.overview)
            HStack(spacing: 8) {
                Image(systemName: "tray").frame(width: 18)
                Text(locale.text("消息"))
                let unread = store.menuNews(at: fixedNow ?? .now).unreadCount
                if unread > 0 {
                    Spacer()
                    Text(String(unread)).font(.caption.bold()).monospacedDigit()
                        .foregroundStyle(.red).accessibilityLabel(locale.text("%lld 条未读", unread))
                }
            }
            .foregroundStyle(navigation.selection == messagesRoute ? Color.white : .primary)
            .tag(messagesRoute)
            Section(locale.text("Agent 管理")) {
                ForEach(Agent.displayedAgents) { agent in
                    let status = store.accountStatus(for: agent, at: fixedNow ?? .now)
                    HStack(spacing: 8) {
                        AgentMark(agent: agent)
                            .foregroundStyle(Color(nsColor: agent.ink(dark: appearance == .dark)))
                            .frame(width: 18, height: 17)
                            .accessibilityHidden(true)
                        Text(agent == .grok ? "Grok / Cursor" : agent.name)
                            .foregroundStyle(navigation.selection == .account(agent) ? Color.white : .primary)
                            .fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 2)
                        PixelMark(shape: store.settings.shape, color: status == .missing ? nil : status.tint, size: 8)
                            .frame(width: 12)
                            .accessibilityElement(children: .ignore)
                            .help(locale.text(status.label))
                            .accessibilityLabel(locale.text(status.label))
                    }
                    .tag(WorkspaceRoute.account(agent))
                }
            }
        }
        .listStyle(.sidebar)
    }
}

private extension AccountStatus {
    var tint: Color {
        switch self {
        case .connected: .green
        case .signIn, .permission: .orange
        default: .secondary
        }
    }
}

private extension Agent {
    var managementName: String { quotaOwner == .grok ? "Grok Build / Cursor" : name }
}

private struct AgentMethodPanel: View {
    let agent: Agent
    @ObservedObject var store: UsageStore
    @Environment(\.colorScheme) private var appearance
    private var locale: AppLocale { store.locale }

    let fixedNow: Date?
    @State private var query = ""
    @State private var category: GuideCategory?
    @State private var expanded: Set<String> = []
    @State private var dialog: Dialog?

    private enum Dialog: Identifiable {
        case topic(UsageTopic), method, googleImport, about
        var id: String {
            switch self {
            case .topic(let topic): topic.id
            case .method: "method"
            case .googleImport: "import"
            case .about: "about"
            }
        }
    }

    private var paper: Color {
        appearance == .dark ? Color(red: 0.114, green: 0.118, blue: 0.133) : Color(red: 0.965, green: 0.969, blue: 0.98)
    }

    var body: some View {
        GeometryReader { geometry in
            let inset: CGFloat = geometry.size.width < 620 ? 16 : 24
            let width = geometry.size.width - 2 * inset
            TimelineView(.periodic(from: .now, by: 30)) { timeline in
                let now = fixedNow ?? timeline.date
                let results = UsageGuideResults(agent: agent, category: category, query: query)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                            managementHeader(now).id("management")
                            if let overview = results.overview {
                                GuideQuotaCard(section: overview, agent: agent, store: store, now: now, width: width) {
                                    dialog = .topic($0)
                                }
                                .padding(.bottom, 10)
                            } else if agent.monitorsQuota {
                                compactQuota(now)
                            }
                            Section {
                                if category == nil && !results.searching {
                                    GuideCategoryCards(categories: GuideCategory.categories(for: agent), locale: locale, width: width) {
                                        category = $0
                                    }
                                } else {
                                    directory(results, now: now)
                                }
                            } header: {
                                UsageGuideControls(locale: locale, results: results, category: $category,
                                                   query: $query, expanded: $expanded)
                                    .background(paper)
                            }
                        }
                        .padding(.horizontal, inset).padding(.bottom, 24)
                    }
                    .onChange(of: category?.id) { resetScroll(proxy) }
                    .onChange(of: query) { resetScroll(proxy) }
                }
            }
        }
        .background(paper)
        .sheet(item: $dialog) { selection in
            switch selection {
            case .googleImport:
                GoogleImportSheet(store: store)
            case .method:
                guideSheet(locale.text("额度获取方式")) { methodSteps }
            case .about:
                guideSheet(locale.text("关于用量与权益")) {
                    Text(locale.text("资料核对 %@ · 权益因账号和地区而异，余额与费用请以官网为准。", UsageGuide.reviewed))
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .topic(let topic):
                guideSheet(topic.title(locale)) {
                    TimelineView(.periodic(from: .now, by: 30)) { timeline in
                        UsageTopicDetails(topic: topic, agent: agent, store: store, now: fixedNow ?? timeline.date)
                    }
                    GuideOfficialLink(topic: topic, locale: locale)
                }
            }
        }
    }

    private func resetScroll(_ proxy: ScrollViewProxy) {
        expanded.removeAll()
        proxy.scrollTo("management", anchor: .top)
    }

    @ViewBuilder private func directory(_ results: UsageGuideResults, now: Date) -> some View {
        if results.sections.isEmpty {
            ContentUnavailableView {
                Label(locale.text("没有匹配的项目"), systemImage: "magnifyingglass")
            } actions: {
                Button(locale.text("清除搜索")) { query = "" }
            }
            .padding(.vertical, 28)
        } else {
            ForEach(results.sections) { section in
                UsageGuideGroup(section: section, agent: agent, store: store, now: now, ink: ink,
                                expanded: $expanded, showHeading: results.searching || results.sections.count > 1)
            }
        }
    }

    private func compactQuota(_ now: Date) -> some View {
        let quota = UsageGuideReading.make(.windows, for: agent, store: store, now: now)
        return Button {
            query = ""
            category = nil
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "chart.bar.fill").foregroundStyle(ink)
                if let quota {
                    ForEach(Array(quota.windows.prefix(2).enumerated()), id: \.offset) { _, item in
                        Text(item.label + "  " + item.amount).fontWeight(.medium).monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text(locale.text("暂无额度读数"))
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.caption)
            }
            .font(.callout).foregroundStyle(quota?.stale == false ? Color.primary : Color.secondary)
            .padding(.horizontal, 16).padding(.vertical, 11).contentShape(Rectangle())
        }
        .buttonStyle(.plain).modifier(GuideSurface())
        .help(locale.text("返回权益目录"))
    }

    private func managementHeader(_ now: Date) -> some View {
        let refresh = QuotaRefreshButton(agent: agent, store: store, now: now, compact: true)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                AgentMark(agent: agent)
                    .font(.system(size: 29, weight: .medium))
                    .foregroundStyle(agent == .gemini
                                     ? AnyShapeStyle(LinearGradient(colors: [.pink, .purple, .blue, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing))
                                     : AnyShapeStyle(ink))
                    .frame(width: 30, height: 30).accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        Text(agent.managementName).font(.system(size: 23, weight: .bold)).accessibilityAddTraits(.isHeader)
                        status(now)
                    }
                    .fixedSize()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(agent.managementName).font(.system(size: 19, weight: .bold)).accessibilityAddTraits(.isHeader)
                        status(now)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if agent.monitorsQuota {
                    Toggle(locale.text("额度监控"), isOn: monitoring)
                        .toggleStyle(.switch).controlSize(.small)
                        .help(locale.text("显示额度并接收已开启的提醒"))
                        .fixedSize().padding(.trailing, 5)
                    refresh.fixedSize()
                }
                moreActions
            }
            .frame(height: 75)
            if agent.monitorsQuota, let message = refresh.feedback {
                Text(message).font(.callout).foregroundStyle(.secondary)
                    .monospacedDigit().padding(.bottom, 12)
            }
        }
    }

    private func status(_ now: Date) -> some View {
        HStack(spacing: 6) {
            if store.offline && (agent.quotaNeedsNetwork || agent == .gemini) {
                let offline = locale.text("本次启动仅显示缓存，已暂停联网查询。")
                Image(systemName: "wifi.slash").accessibilityLabel(offline).help(offline)
            }
            if agent == .opencode {
                Text(locale.text("仅检查登录配置"))
            } else if let reading = store.menuReading(for: agent) {
                let stamp = PanelDate.stamp(reading.capturedAt, relativeTo: now)
                let stale = reading.isStale(at: now)
                let label = locale.text(stale ? "上次读数 %@" : "本机读数 · %@", stamp)
                Text(label).fixedSize()
                    .help(locale.text(reading.source.label) + " · " + label)
            }
        }
        .font(.callout).monospacedDigit().foregroundStyle(.secondary)
    }

    private var moreActions: some View {
        Menu {
            Button { dialog = .method } label: {
                Label(locale.text("额度获取方式"), systemImage: "internaldrive")
            }
            if agent == .gemini {
                Button { dialog = .googleImport } label: {
                    Label(locale.text("导入读数"), systemImage: "square.and.arrow.down")
                }
            }
            Divider()
            Button { dialog = .about } label: {
                Label(locale.text("关于用量与权益"), systemImage: "info.circle")
            }
        } label: {
            Image(systemName: "ellipsis").frame(width: 15, height: 19)
        }
        .menuIndicator(.hidden).fixedSize()
        .help(locale.text("更多操作")).accessibilityLabel(locale.text("更多操作"))
    }

    private func guideSheet(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        let body = VStack(alignment: .leading, spacing: 14) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
        return VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(verbatim: title).font(.title2.bold())
                Spacer()
                Button { dialog = nil } label: {
                    Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel(locale.text("关闭"))
            }
            ViewThatFits(in: .vertical) {
                body.fixedSize(horizontal: false, vertical: true)
                ScrollView { body }
            }
            .frame(maxHeight: 320)
        }
        .frame(width: 432)
        .padding(22)
    }

    private var methodSteps: some View {
        let steps = agent.quotaSteps(paths: store.claudeQuotaPaths)
        return VStack(alignment: .leading, spacing: 10) {
            Text(locale.text(agent == .claude ? "只读本地文件，不执行命令，不联网" : agent.quotaAccess))
                .font(.callout).foregroundStyle(.secondary)
            if agent == .gemini {
                Text(locale.text("扩展使用 Chrome 默认账号。退出 YUsage 或离线启动后，扩展仍会查询。关闭 Gemini 监控可暂停扩展。"))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                methodStep(step, number: steps.count > 1 ? index + 1 : nil)
            }
        }
    }

    private func methodStep(_ step: QuotaStep, number: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if let number {
                Text(String(number))
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(ink)
                    .frame(width: 20, height: 20)
                    .background(ink.opacity(0.10), in: Circle())
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(locale.text(step.title)).fontWeight(.semibold)
                Text(locale.text(step.explanation))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if agent == .gemini, let url = URL(string: step.value), GooglePanels.allows(url) != nil {
                    Link(step.value, destination: url)
                } else {
                    Text(verbatim: step.value)
                        .font(.system(.callout, design: .monospaced))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(.vertical, 5)
    }

    private var monitoring: Binding<Bool> {
        Binding(
            get: { store.isMonitoring(agent) },
            set: { enabled in
                store.setMonitoring(enabled, for: agent)
                if enabled { Task { await store.refresh(agent: agent, monitoringOnly: true) } }
            }
        )
    }

    private var ink: Color { Color(nsColor: agent.ink(dark: appearance == .dark)) }
}

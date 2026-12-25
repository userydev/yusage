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
    @Published var selection: WorkspaceRoute? = .overview {
        didSet { compactSidebar = false; focusMethods = false }
    }
    private(set) var focusMethods = false
    @Published var unreadOnly = false
    @Published var showsSources = false
    @Published var showsSidebar = true
    @Published var compactSidebar = false
    static let compactWidth: CGFloat = 760

    func showMethods(for agent: Agent) {
        select(.account(agent))
        focusMethods = true
    }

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
    @State private var showingUpdate = false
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
                        case .account(let agent):
                            AgentMethodPanel(agent: agent, store: store, fixedNow: fixedNow,
                                             focusMethods: navigation.focusMethods).id(agent)
                        case .overview, nil:
                            QuotaPanel(store: store, openWorkspace: navigation.select,
                                       showMethods: navigation.showMethods, fixedNow: fixedNow)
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
        .sheet(isPresented: $showingUpdate) {
            ProductUpdateSheet(locale: locale, offline: store.offline)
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
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button { showingUpdate = true } label: {
                HStack(spacing: 7) {
                    Image(systemName: "arrow.down.circle").foregroundStyle(Color.accentColor)
                    Text(locale.text("检查更新")).fontWeight(.medium)
                    Spacer(minLength: 2)
                    if let version = ProductUpdate.installedVersion {
                        Text(verbatim: "v" + version).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
                .padding(.horizontal, 15).frame(height: 42).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(locale.text("检查 YUsage 的新版本"))
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
        }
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
    let focusMethods: Bool
    @State private var query = ""
    @State private var category: GuideCategory?
    @State private var dialog: Dialog?

    private enum Dialog: Identifiable {
        case topic(UsageTopic), googleImport
        var id: String {
            switch self {
            case .topic(let topic): topic.id
            case .googleImport: "import"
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
                let home = category == nil && !results.searching
                let split = home && width >= 1030
                let directoryWidth = split ? (width - 24) * 0.56 : width
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: home ? [] : [.sectionHeaders]) {
                            Color.clear.frame(height: 0).id("management")
                            if home {
                                managementHeader(now)
                                if let overview = results.overview {
                                    GuideQuotaCard(section: overview, agent: agent, store: store, now: now, width: width) {
                                        dialog = .topic($0)
                                    }
                                    .padding(.bottom, 10)
                                }
                                if !split {
                                    methodShortcut { proxy.scrollTo("methods", anchor: .top) }
                                }
                            }
                            Section {
                                if home {
                                    if split {
                                        HStack(alignment: .top, spacing: 24) {
                                            directory(width: directoryWidth)
                                            methodSteps
                                        }
                                    } else {
                                        directory(width: width)
                                        methodTitle.id("methods")
                                        methodSteps
                                    }
                                } else {
                                    UsageGuideArticle(results: results, category: category, agent: agent, store: store,
                                                      now: now, width: width)
                                }
                            } header: {
                                HStack(alignment: .center, spacing: 24) {
                                    UsageGuideControls(locale: locale, agentName: agent.managementName, results: results,
                                                       category: $category, query: $query)
                                        .frame(width: directoryWidth)
                                    if split { methodTitle }
                                }
                                .background(paper)
                            }
                        }
                        .padding(.horizontal, inset).padding(.bottom, 24)
                    }
                    .onChange(of: category?.id) { resetScroll(proxy) }
                    .onChange(of: query) { resetScroll(proxy) }
                    .onAppear {
                        if focusMethods && !split { proxy.scrollTo("methods", anchor: .top) }
                    }
                }
            }
        }
        .background(paper)
        .sheet(item: $dialog) { selection in
            switch selection {
            case .googleImport:
                GoogleImportSheet(store: store)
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
        proxy.scrollTo("management", anchor: .top)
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
                if agent == .gemini {
                    Button { dialog = .googleImport } label: {
                        Image(systemName: "square.and.arrow.down").frame(width: 15, height: 19)
                    }
                    .help(locale.text("导入读数")).accessibilityLabel(locale.text("导入读数"))
                }
            }
            .frame(height: 75)
            if agent == .claude {
                claudeSource.padding(.bottom, 14)
            }
            if agent.monitorsQuota, let message = refresh.feedback {
                Text(message).font(.callout).foregroundStyle(.secondary)
                    .monospacedDigit().padding(.bottom, 12)
            }
        }
    }

    private var claudeSource: some View {
        let mode = store.settings.claudeMode
        let title = Label(locale.text("Claude 额度仅在本地读取，不主动请求 Claude API"), systemImage: "lock.shield")
            .font(.callout.weight(.medium))
        let picker = Picker(locale.text("Claude 额度来源"), selection: Binding(
            get: { store.settings.claudeMode }, set: store.setClaudeMode
        )) {
            ForEach(ClaudeQuotaMode.allCases, id: \.self) { item in
                Text(locale.text(item.title)).tag(item)
            }
        }
        .labelsHidden().fixedSize().controlSize(.small)
        return VStack(alignment: .leading, spacing: 5) {
            ViewThatFits(in: .horizontal) {
                HStack { title.fixedSize(); Spacer(minLength: 12); picker }
                VStack(alignment: .leading, spacing: 6) {
                    title.fixedSize(horizontal: false, vertical: true)
                    picker
                }
            }
            Text(locale.text(mode.detail)).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                let stale = reading.isStale(at: now) || store.issues[agent.quotaOwner] != nil
                let label = locale.text(reading.source == .geminiImport ? "导入快照 · %@" :
                                        (stale ? "上次读数 %@" : "本机读数 · %@"), stamp)
                Text(label).fixedSize()
                    .help(locale.text(reading.source.label) + " · " + label)
            }
        }
        .font(.callout).monospacedDigit().foregroundStyle(.secondary)
    }

    private func directory(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            GuideCategoryCards(categories: GuideCategory.categories(for: agent), locale: locale, width: width) {
                category = $0
            }
            Label(locale.text("内置权益资料 · %@ 核对 · 随应用版本更新", UsageGuide.reviewed), systemImage: "book.closed")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func methodShortcut(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Label(locale.text("额度获取方式"), systemImage: "terminal")
                    .fontWeight(.medium).fixedSize()
                Text(locale.text(agent.methodSummary(store.settings.claudeMode))).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "arrow.down").foregroundStyle(.secondary)
            }
            .font(.callout).padding(.horizontal, 5).padding(.vertical, 5)
            .multilineTextAlignment(.leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(agent.refreshHelp(paths: store.claudeQuotaPaths, locale: locale, mode: store.settings.claudeMode))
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

    private var methodTitle: some View {
        HStack {
            Text(locale.text("额度获取方式")).font(.system(size: 17, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Label(locale.text(agent.quotaAccess), systemImage: agent.quotaNeedsNetwork || agent == .gemini ? "network" : "internaldrive")
                .font(.callout).foregroundStyle(.secondary)
        }
        .frame(height: 59)
    }

    private var methodSteps: some View {
        let steps = agent.quotaSteps(paths: store.claudeQuotaPaths, mode: store.settings.claudeMode)
        return VStack(alignment: .leading, spacing: 18) {
            Label(locale.text(agent.quotaPrivacy), systemImage: "info.circle")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                QuotaStepView(step: step, number: index + 1, locale: locale)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(GuideSurface())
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

private struct QuotaStepView: View {
    let step: QuotaStep
    let number: Int
    let locale: AppLocale
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Text(String(number))
                .font(.system(.callout, design: .rounded, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 23, height: 23)
                .background(Color.accentColor.opacity(0.1), in: Circle())
            VStack(alignment: .leading, spacing: 6) {
                Text(locale.text(step.title)).font(.system(size: 14, weight: .semibold))
                    .padding(.top, 2)
                Text(locale.text(step.explanation)).font(.callout).lineSpacing(2)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Text(verbatim: step.value)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button {
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(step.value, forType: .string)
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .foregroundStyle(copied ? Color.green : Color.secondary)
                            .frame(width: 21, height: 21).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(locale.text(copied ? "已复制" : "复制内容"))
                    .accessibilityLabel(locale.text(copied ? "已复制" : "复制内容") + " · " + locale.text(step.title))
                    .task(id: copied) {
                        guard copied else { return }
                        try? await Task.sleep(for: .seconds(1.5))
                        if !Task.isCancelled { copied = false }
                    }
                }
                .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 6)
                .background(.secondary.opacity(0.085), in: RoundedRectangle(cornerRadius: 8))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

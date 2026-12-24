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
    @State private var showSteps = false
    @State private var query = ""
    @State private var category: String?
    @State private var expanded: Set<String>

    init(agent: Agent, store: UsageStore, fixedNow: Date?) {
        self.agent = agent
        self.store = store
        self.fixedNow = fixedNow
        _expanded = State(initialValue: Set(UsageGuide.sections(for: agent).first?.topics.prefix(1).map(\.id) ?? []))
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let now = fixedNow ?? timeline.date
            let sections = UsageGuide.sections(for: agent, category: category, matching: query)
            Form {
                HStack(spacing: 12) {
                    AgentMark(agent: agent)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(ink)
                        .frame(width: 25, height: 25)
                        .frame(width: 42, height: 42)
                        .background(ink.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityHidden(true)
                    Text(agent.managementName).font(.title2.bold())
                        .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if agent.monitorsQuota {
                        HStack(spacing: 8) {
                            Text(locale.text("额度监控"))
                            Toggle(locale.text("额度监控"), isOn: monitoring)
                                .labelsHidden().toggleStyle(.switch).controlSize(.small)
                        }
                        .help(locale.text("显示额度并接收已开启的提醒"))
                        .fixedSize()
                    }
                }
                .padding(.vertical, 4)

                Section {
                    QuotaMethodRow(agent: agent, store: store, now: now)
                    if store.offline && agent.quotaNeedsNetwork {
                        Text(locale.text("本次启动仅显示缓存，已暂停联网查询。")).foregroundStyle(.secondary)
                    }
                    if agent == .gemini {
                        Text(locale.text("扩展使用 Chrome 默认账号。退出 YUsage 或离线启动后，扩展仍会查询。关闭 Gemini 监控可暂停扩展。"))
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    DisclosureGroup(locale.text("额度获取方式"), isExpanded: $showSteps) {
                        let steps = agent.quotaSteps(paths: store.claudeQuotaPaths)
                        ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                            methodStep(step, number: steps.count > 1 ? index + 1 : nil)
                        }
                    }
                }

                UsageGuideControls(locale: locale, sections: UsageGuide.sections(for: agent),
                                   topics: sections.flatMap(\.topics), category: $category,
                                   query: $query, expanded: $expanded)
                ForEach(sections) { section in
                    Section(section.title(locale)) {
                        ForEach(section.topics) { topic in
                            UsageGuideRow(topic: topic, agent: agent, store: store, now: now, expanded: $expanded)
                        }
                    }
                }
            }
            .formStyle(.grouped)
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

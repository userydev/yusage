import AppKit
import SwiftUI
import YUsageCore

enum WorkspaceRoute: Hashable {
    case calendar, overview
    case messages(Agent?)
    case account(Agent)
}

@MainActor
final class WorkspaceNavigation: ObservableObject {
    @Published var selection: WorkspaceRoute? = .calendar { didSet { compactSidebar = false } }
    @Published var unreadOnly = false
    @Published var showsSources = false
    @Published var showsSidebar = true
    @Published var compactSidebar = false
    static let compactWidth: CGFloat = 760

    func select(_ route: WorkspaceRoute) {
        unreadOnly = false
        showsSources = false
        selection = route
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
                        case .account(let agent): AgentAccountPanel(agent: agent, store: store).id(agent)
                        case .overview: QuotaPanel(store: store, openWorkspace: navigation.select, fixedNow: fixedNow)
                        case .messages(let agent):
                            MessagesPanel(store: store, agent: Binding(get: { agent }, set: { navigation.selection = .messages($0) }),
                                          unreadOnly: $navigation.unreadOnly, showsSources: $navigation.showsSources, fixedNow: fixedNow)
                        case .calendar, nil: UsageCalendarPanel(store: store, tokens: store.tokenCalendar)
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
                Image(systemName: "calendar").frame(width: 18)
                Text(locale.text("用量日历"))
            }
            .tag(WorkspaceRoute.calendar)
            HStack(spacing: 8) {
                Image(systemName: "square.grid.3x3").frame(width: 18)
                Text(locale.text("额度一览"))
            }
            .foregroundStyle(navigation.selection == .overview ? Color.white : .primary)
            .tag(WorkspaceRoute.overview)
            HStack(spacing: 8) {
                Image(systemName: "tray").frame(width: 18)
                Text(locale.text("消息"))
                let unread = store.credit.messages(at: fixedNow ?? .now).filter { store.credit.isUnread($0.id) }.count
                if unread > 0 {
                    Spacer()
                    Text(String(unread)).font(.caption.bold()).monospacedDigit()
                        .foregroundStyle(.red).accessibilityLabel(locale.text("%lld 条未读", unread))
                }
            }
            .foregroundStyle(navigation.selection == messagesRoute ? Color.white : .primary)
            .tag(messagesRoute)
            Section(locale.text("Agent 与登录")) {
                ForEach(Agent.allCases) { agent in
                    let status = store.accountStatus(for: agent, at: fixedNow ?? .now)
                    HStack(spacing: 8) {
                        AgentMark(agent: agent)
                            .foregroundStyle(Color(nsColor: agent.ink(dark: appearance == .dark)))
                            .frame(width: 18, height: 17)
                            .accessibilityHidden(true)
                        Text(agent.name).fixedSize(horizontal: true, vertical: false)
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
        case .connected, .sharedGrok: .green
        case .signIn, .permission: .orange
        default: .secondary
        }
    }
}

private struct AgentAccountPanel: View {
    let agent: Agent
    @ObservedObject var store: UsageStore
    @Environment(\.colorScheme) private var appearance
    @State private var copied = false
    private var locale: AppLocale { store.locale }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let status = store.accountStatus(for: agent, at: timeline.date)
            Form {
                HStack(spacing: 12) {
                    AgentMark(agent: agent)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(ink)
                        .frame(width: 25, height: 25)
                        .frame(width: 44, height: 44)
                        .background(ink.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(agent.name).font(.title2.bold())
                        Text(locale.text(status.label))
                            .foregroundStyle(status == .connected || status == .sharedGrok ? Color.green : Color.secondary)
                    }
                    Spacer()
                    Button(locale.text("重新检测")) { Task { await store.refresh(agent: agent) } }
                        .disabled(store.refreshing)
                }
                .padding(.vertical, 4)

                Section(locale.text("本机客户端")) {
                    if let client = store.clients[agent], client.installed {
                        if let app = client.app {
                            LabeledContent(locale.text("桌面应用")) {
                                Button(locale.text("打开 %@", app.deletingPathExtension().lastPathComponent)) {
                                    NSWorkspace.shared.open(app)
                                }
                            }
                        }
                        if let cli = client.cli {
                            LabeledContent(locale.text("命令行")) {
                                Text(cli.path(percentEncoded: false).replacingOccurrences(
                                    of: FileManager.default.homeDirectoryForCurrentUser.path + "/", with: "~/",
                                    options: .anchored
                                ))
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                            }
                        }
                    } else {
                        Text(locale.text("未检测到支持的桌面应用或命令行")).foregroundStyle(.secondary)
                    }
                }

                Section(locale.text("登录")) {
                    if agent == .claude, store.clients[.claude]?.cli != nil,
                       store.claudeSigningIn || status == .signIn || status == .permission {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(locale.text(store.claudeSigningIn ? "等待 Claude Code 登录…" : "复用 Claude Code 登录"))
                                    .fontWeight(.semibold)
                                Text(locale.text(store.claudeSignInMessage ?? "在终端和浏览器完成登录后，YUsage 会自动刷新。"))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if store.claudeSigningIn { ProgressView().controlSize(.small) }
                            Button(locale.text("授权登录 Claude Code…")) { Task { await store.signInClaude() } }
                                .buttonStyle(.borderedProminent)
                                .disabled(store.claudeSigningIn)
                        }
                        .padding(.vertical, 3)
                    } else if status == .permission {
                        Text(locale.text("请先在本机客户端确认登录和额度读取权限，再重新检测。"))
                            .foregroundStyle(.secondary)
                    }
                    if agent == .opencode {
                        Text(locale.text("OpenCode 按供应商维护登录配置。"))
                            .foregroundStyle(.secondary)
                    }
                    if store.clients[agent]?.cli != nil {
                        LabeledContent {
                            Button(locale.text(copied ? "已复制" : "复制命令")) {
                                let pasteboard = NSPasteboard.general
                                pasteboard.clearContents()
                                copied = pasteboard.setString(agent.loginCommand, forType: .string)
                            }
                        } label: {
                            Text(agent.loginCommand)
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                    Link(locale.text("官方登录说明"), destination: agent.loginGuide)
                }

                if agent.monitorsQuota {
                    Section(locale.text("额度监控")) {
                        Toggle(locale.text("显示额度并接收已开启的提醒"), isOn: Binding(
                            get: { store.isMonitoring(agent) },
                            set: { enabled in
                                store.setMonitoring(enabled, for: agent)
                                if enabled { Task { await store.refresh(agent: agent, monitoringOnly: true) } }
                            }
                        ))
                        if let reading = store.menuReading(for: agent) {
                            if reading.agent == .grok, let quota = store.group(for: agent) {
                                ForEach(Agent.grok.periods(in: quota)) { period in
                                    if let window = quota.windows[period] {
                                        LabeledContent("Grok Build · " + locale.period(period)) {
                                            HStack(spacing: 8) {
                                                Text(formatQuotaPercent(window.remaining, locale: locale))
                                                    .monospacedDigit()
                                                if let date = window.resetAt {
                                                    Text(locale.text("%@ 重置", PanelDate.reset(date, relativeTo: timeline.date, locale: locale)))
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            LabeledContent(locale.text("最近读数")) {
                                Text(reading.capturedAt, format: .dateTime.month().day().hour().minute())
                                    .monospacedDigit()
                            }
                            LabeledContent(locale.text("额度来源"), value: locale.text(reading.source.label))
                        }
                        if let issue = store.issues[agent] {
                            Text(locale.text(issue.label)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
    }

    private var ink: Color { Color(nsColor: agent.ink(dark: appearance == .dark)) }
}

private extension Agent {
    var loginCommand: String {
        switch self {
        case .codex: "codex login"
        case .claude: "claude auth login"
        case .antigravity: "agy"
        case .cursor: "cursor-agent login"
        case .grok: "grok login"
        case .opencode: "opencode auth login"
        case .kimi: "kimi login"
        case .copilot: "copilot"
        case .deepseek: "deepseek auth set --provider deepseek"
        }
    }

    var loginGuide: URL {
        let url: String = switch self {
        case .codex: "https://learn.chatgpt.com/docs/auth"
        case .claude: "https://code.claude.com/docs/en/authentication"
        case .antigravity: "https://antigravity.google/docs/cli/reference"
        case .cursor: "https://prod.cursor.com/docs/cli/reference/authentication"
        case .grok: "https://docs.x.ai/build/enterprise#authentication"
        case .opencode: "https://opencode.ai/docs/cli/"
        case .kimi: "https://moonshotai.github.io/kimi-cli/en/reference/kimi-command.html"
        case .copilot: "https://github.com/github/app"
        case .deepseek: "https://github.com/deepseek-ai/awesome-deepseek-agent/blob/main/docs/deepseek-tui.zh-CN.md"
        }
        return URL(string: url)!
    }
}

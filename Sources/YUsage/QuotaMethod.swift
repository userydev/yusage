import SwiftUI
import YUsageCore

struct QuotaStep: Identifiable {
    let title: String
    let explanation: String
    let value: String
    var id: String { title }

    init(_ title: String, _ explanation: String, _ value: String) {
        self.title = title
        self.explanation = explanation
        self.value = value
    }

    init(_ title: String, _ explanation: String, file: URL) {
        self.init(title, explanation, (file.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath)
    }
}

extension ClaudeQuotaMode {
    var title: String {
        switch self {
        case .automatic: "自动选择"
        case .desktop: "仅 Desktop"
        case .statusLine: "仅 CLI 状态栏"
        }
    }

    var detail: String {
        switch self {
        case .automatic: "优先读取 Desktop 缓存。Status Line 仅适用于 Claude Code CLI。重置卡来自 Desktop。"
        case .desktop: "读取 Claude Desktop 的本地缓存和用量历史，包括可用的重置卡。无需配置 CLI 状态栏。"
        case .statusLine: "只读 Claude Code CLI 传入的 5 小时和周额度。此模式不读取 Desktop 的模型详情和重置卡。"
        }
    }
}

extension Agent {
    var quotaNeedsNetwork: Bool { monitorsQuota && self != .claude && self != .gemini }

    var quotaMethod: String {
        switch self {
        case .gemini: "Chrome 扩展 · 每 10 分钟"
        case .claude: "Desktop 缓存 → Status Line → 用量历史"
        case .codex: "codex app-server → " + QuotaQuery.codexMethod
        case .antigravity: "agy -p " + QuotaQuery.agyQuota
        case .cursor, .grok: "grok " + QuotaQuery.grokUsage.joined(separator: " ")
        case .kimi: "GET " + QuotaQuery.kimi.absoluteString
        case .copilot: "copilot --headless --stdio → " + QuotaQuery.copilotMethod
        case .opencode: "仅检查登录配置"
        case .deepseek: "暂不支持额度查询"
        }
    }

    var quotaPrivacy: String {
        switch self {
        case .claude:
            "仅用本机账号与组织信息匹配快照。无需钥匙串、Cookie 或登录令牌。自动检查、唤醒和手动刷新均不启动 Claude CLI。公开公告另行订阅。"
        case .codex:
            "Codex App Server 使用自己的登录状态，查询时可能联网。YUsage 通过本机进程接收结果。"
        case .gemini:
            "扩展使用 Chrome 默认账号。退出 YUsage 或离线启动后，扩展仍会查询。关闭 Gemini 监控可暂停扩展。"
        case .antigravity, .grok, .cursor, .copilot:
            "由客户端管理登录凭据。YUsage 调用本机 CLI 查询额度，客户端可能联网。"
        case .kimi:
            "YUsage 使用 Kimi CLI 保存在本机的访问令牌向 Kimi 查询额度。令牌过期后请在 CLI 中重新登录。"
        case .opencode, .deepseek:
            "不向供应商发送额度请求。"
        }
    }

    func methodSummary(_ mode: ClaudeQuotaMode) -> String {
        self == .claude && mode != .automatic ? mode.title : quotaMethod
    }

    func quotaSteps(paths: ClaudeQuotaPaths, mode: ClaudeQuotaMode = .automatic) -> [QuotaStep] {
        switch self {
        case .gemini:
            [
                QuotaStep("Gemini · Chrome 扩展",
                          "每 10 分钟查询 5 小时和周额度、重置时间及网页返回的 AI 点数。立即查询请点扩展里的「刷新全部」。",
                          "GET gemini.google.com · GraphQL UsagePageQuery"),
                QuotaStep("Google AI 点数",
                          "扩展读取 Google One 的余额。与 Gemini 都返回 AI 点数时，使用较新的读数。",
                          "GET https://one.google.com/ai/activity?hl=en"),
                QuotaStep("Flow 可用点数",
                          "查询 Flow 可用总额和重置时间。总额可能包含 Google AI 点数，两项不能相加。",
                          "GET https://flow.google.com/ → POST batchexecute · nzlxg"),
                QuotaStep("Colab 计算单元",
                          "读取账号可用的计算单元，不打开笔记本或连接运行时。",
                          "GET https://colab.research.google.com/tun/m/ccu-info?authuser=0"),
                QuotaStep("扩展快照",
                          "「读取本地」重读扩展按来源保存的快照，不向 Google 发起请求。",
                          file: paths.statusLine.deletingLastPathComponent().appending(path: "chrome-*.json")),
                QuotaStep("已打开的用量面板",
                          "已有辅助功能权限时，「读取本地」也会检查 Gemini 用量限额、Flow 账号和 Colab 资源面板。请确认账号一致。",
                          "Gemini.app · Flow · Colab"),
                QuotaStep("手动导入",
                          "点「导入读数」，粘贴带原文标签的 Gemini 用量、Flow 点数或 Colab 计算单元。确认后点「保存快照」，不保存原文。",
                          file: paths.statusLine.deletingLastPathComponent().appending(path: "quota.json"))
            ]
        case .claude:
            [
                mode == .statusLine ? nil : QuotaStep("Claude Desktop 缓存",
                          "优先读取 15 分钟内的当前组织额度、模型限制、用量构成及消费设置。重置卡单独读取。",
                          file: paths.cache),
                mode == .desktop ? nil : QuotaStep("Claude Code Status Line（状态栏）",
                          "Claude Code CLI 更新状态栏时传入额度。YUsage 保存快照，超过 30 分钟会标为上次读数。",
                          file: paths.statusLine),
                mode == .statusLine ? nil : QuotaStep("Claude Desktop 用量历史",
                          "只补充额度比例。同一周期内保留缓存中有效的重置时间。",
                          file: paths.history),
                mode == .desktop ? nil : QuotaStep("可选接入 · 状态栏命令",
                          "安装到「应用程序」后，可在 Claude Code 现有状态栏管道开头添加此命令。由 Claude Code 传入数据，原始输入继续传给后续命令。",
                          "/Applications/YUsage.app/Contents/MacOS/YUsage --capture-claude-statusline")
            ].compactMap { $0 }
        case .codex:
            [
                QuotaStep("启动 Codex App Server",
                          "YUsage 通过标准输入输出与 Codex 通信，依次发送 initialize 和 initialized 完成握手。",
                          "codex " + QuotaQuery.codex.joined(separator: " ")),
                QuotaStep("查询额度 · RPC",
                          "读取套餐、订阅可用状态、各周期额度、重置卡和积分。",
                          QuotaQuery.codexMethod)
            ]
        case .antigravity:
            [
                QuotaStep("首次检查版本",
                          "仅使用 agy 1.1.11 或更高版本。旧版可能把斜杠命令当作模型提示词。",
                          "agy " + QuotaQuery.agyVersion.joined(separator: " ")),
                QuotaStep("查询模型额度",
                          "从 /quota 的 JSON 结果读取各模型组的额度和重置时间。",
                          "agy " + QuotaQuery.agy(QuotaQuery.agyQuota).joined(separator: " ")),
                QuotaStep("查询 Google AI 点数",
                          "积分单独查询。「刷新额度」只读模型额度，不会同时刷新积分。",
                          "agy " + QuotaQuery.agy("/credits").joined(separator: " "))
            ]
        case .cursor, .grok:
            [
                QuotaStep("检查可用命令",
                          "确认 Grok CLI 支持 whoami 和 usage。",
                          "grok " + QuotaQuery.grokHelp.joined(separator: " ")),
                QuotaStep("确认当前账号",
                          "用 whoami 确认当前账号已登录。",
                          "grok " + QuotaQuery.grokAccount.joined(separator: " ")),
                QuotaStep("共用额度 · Cursor / Grok",
                          "一次读取共享订阅额度及按量付费状态和金额。",
                          quotaMethod)
            ]
        case .kimi:
            [
                QuotaStep("额度请求 · HTTPS",
                          "使用本机 Kimi Code 的有效登录，只读取标明周期的额度。滚动 5 小时限额与会员月度积分分开，月度积分请到官网查看。",
                          quotaMethod)
            ]
        case .copilot:
            [
                QuotaStep("启动 Copilot CLI",
                          "以无界面模式运行 Copilot，通过标准输入和输出传递查询。",
                          "copilot " + QuotaQuery.copilot.joined(separator: " ")),
                QuotaStep("确认登录 · RPC",
                          "通过 Copilot CLI 检查当前账号的登录状态。",
                          QuotaQuery.copilotAuth),
                QuotaStep("查询月额度 · RPC",
                          "读取有明确上限的 AI 积分、高级请求、聊天及补全额度，显示剩余比例和重置时间。",
                          QuotaQuery.copilotMethod)
            ]
        case .opencode:
            [
                QuotaStep("本地配置文件",
                          "OpenCode 仅检查本机是否配置了供应商账号，不查询供应商额度。",
                          file: QuotaQuery.openCodeLogin)
            ]
        case .deepseek: []
        }
    }

    var quotaAccess: String {
        if self == .gemini { return "扩展联网 · 本机同步" }
        if self == .kimi { return "联网查询" }
        return quotaNeedsNetwork ? "可能联网" : "仅本地读取"
    }

    func refreshHelp(paths: ClaudeQuotaPaths, locale: AppLocale, mode: ClaudeQuotaMode = .automatic) -> String {
        let header = locale.text(self == .claude ? "只读本地文件，不执行命令，不联网" : quotaAccess)
        let lines = quotaSteps(paths: paths, mode: mode).map { locale.text($0.title) + "  " + $0.value }
        return ([header] + lines).joined(separator: "\n")
    }
}

struct QuotaMethodRow: View {
    let agent: Agent
    @ObservedObject var store: UsageStore
    let now: Date
    let showDetails: () -> Void

    private var locale: AppLocale { store.locale }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                method.fixedSize()
                Spacer(minLength: 4)
                controls.fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                method
                HStack { Spacer(minLength: 0); controls }
            }
        }
    }

    private var method: some View {
        let description = locale.text(agent.quotaAccess) + " · " + locale.text(agent.methodSummary(store.settings.claudeMode))
        return Button(action: showDetails) {
            HStack(spacing: 5) {
                Image(systemName: agent.quotaNeedsNetwork ? "network" : "internaldrive")
                Text(description)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .medium))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
        .help(agent.refreshHelp(paths: store.claudeQuotaPaths, locale: locale, mode: store.settings.claudeMode))
        .accessibilityLabel(locale.text("额度获取方式") + " · " + description)
    }

    @ViewBuilder private var controls: some View {
        if agent.monitorsQuota {
            let refresh = QuotaRefreshButton(agent: agent, store: store, now: now)
            HStack(spacing: 8) {
                if let message = refresh.feedback {
                    Text(message).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                if agent == .gemini { GoogleImportButton(store: store) }
                refresh
            }
        }
    }
}

/// The overview and the agent toolbar must honor the same cooldown and offline policy.
struct QuotaRefreshButton: View {
    let agent: Agent
    @ObservedObject var store: UsageStore
    let now: Date
    var compact = false

    private var locale: AppLocale { store.locale }
    private var owner: Agent { agent.quotaOwner }
    private var refreshHelp: String {
        agent.refreshHelp(paths: store.claudeQuotaPaths, locale: locale, mode: store.settings.claudeMode)
    }
    private var blocked: Bool { store.offline && (agent.quotaNeedsNetwork || agent == .gemini) }
    private var checking: Bool {
        if case .checking = store.manualChecks[owner] { return true }
        return false
    }

    private var retry: Date? { store.retryAt(owner, now: now) }

    var body: some View {
        let action = locale.text(agent == .gemini ? "读取本地" : agent == .claude ? "刷新本地" : "刷新额度")
        Button { Task { await store.refreshManually(owner) } } label: {
            HStack(spacing: 4) {
                if checking { ProgressView().controlSize(.mini) }
                else { Image(systemName: "arrow.clockwise") }
                if !compact { Text(checking ? locale.text("正在刷新…") : action) }
            }
            .frame(minWidth: compact ? 15 : nil, minHeight: compact ? 19 : nil)
        }
        .buttonStyle(.bordered).controlSize(compact ? .regular : .small)
        .disabled(blocked || checking || retry != nil)
        .accessibilityLabel(agent.name + " · " + (checking ? locale.text("正在刷新…") : action))
        .help(blocked ? locale.text("本次启动仅显示缓存，已暂停联网查询。") : action + "\n" + refreshHelp)
        .accessibilityHint(refreshHelp)
    }

    var feedback: String? {
        if blocked { return compact ? locale.text("本次启动仅显示缓存，已暂停联网查询。") : nil }
        if checking { return nil }
        if let retry { return locale.text("已限流，%@ 后重试", PanelDate.stamp(retry, relativeTo: now)) }
        if case let .finished(at, updated, issue) = store.manualChecks[owner], now.timeIntervalSince(at) < 60 {
            let time = PanelDate.stamp(at, relativeTo: now)
            if agent == .gemini, issue == .noLocalSnapshot {
                return locale.text("暂无扩展或面板读数")
            }
            if let issue { return locale.text(issue.label) + " · " + time }
            return locale.text(updated ? "已更新 · %@" : "已检查 · 无新数据 · %@", time)
        }
        if compact, let issue = store.issues[owner] { return locale.text(issue.label) }
        if !compact, let reading = store.menuReading(for: agent), reading.source != .geminiImport, !reading.isStale(at: now) {
            return locale.text("读数 %@", PanelDate.stamp(reading.capturedAt, relativeTo: now))
        }
        return nil
    }
}

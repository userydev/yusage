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

    func quotaSteps(paths: ClaudeQuotaPaths) -> [QuotaStep] {
        switch self {
        case .gemini:
            [
                QuotaStep("Gemini · Chrome 扩展",
                          "每 10 分钟查询 5 小时、周额度和重置时间。立即联网查询请点扩展里的「刷新全部」。",
                          "GET gemini.google.com · UsagePageQuery"),
                QuotaStep("Google AI 点数",
                          "读取 Google One 点数页的余额。未返回时保留上次读数和时间。",
                          "GET one.google.com/ai/activity"),
                QuotaStep("Flow 可用点数",
                          "查询 Flow 可用总额和重置时间。总额可能包含 Google AI 点数，两项不能相加。",
                          "GET flow.google.com → POST nzlxg"),
                QuotaStep("Colab 计算单元",
                          "读取账号可用的计算单元，不打开笔记本或连接运行时。",
                          "GET colab.research.google.com/tun/m/ccu-info"),
                QuotaStep("本地快照与备用面板",
                          "「读取本地」重读扩展快照。已有辅助功能权限时也会读取打开的用量面板。未授权仍可使用扩展或导入读数。",
                          "~/Library/Application Support/YUsage/chrome-*.json")
            ]
        case .claude:
            [
                QuotaStep("Claude Desktop 缓存",
                          "按组织读取额度、模型限制、用量构成及消费设置。重置卡单独读取。",
                          file: paths.cache),
                QuotaStep("Claude Code Status Line（状态栏）",
                          "接入后，Claude Code CLI 通过状态栏传入额度，YUsage 保存快照。Desktop 缓存过期或缺失时，使用 30 分钟内的快照。",
                          file: paths.statusLine),
                QuotaStep("Claude Desktop 用量历史",
                          "只补充额度比例。同一周期内保留缓存中有效的重置时间。",
                          file: paths.history)
            ]
        case .codex:
            [
                QuotaStep("启动 Codex App Server",
                          "YUsage 在本机启动 Codex，通过标准输入和输出传递查询。",
                          "codex " + QuotaQuery.codex.joined(separator: " ")),
                QuotaStep("查询额度 · RPC",
                          "读取套餐、订阅可用状态、各周期额度、重置卡和积分。",
                          QuotaQuery.codexMethod)
            ]
        case .antigravity:
            [
                QuotaStep("首次检查版本",
                          "确认 agy 版本为 1.1.11 或更高，支持直接执行 /quota。",
                          "agy " + QuotaQuery.agyVersion.joined(separator: " ")),
                QuotaStep("查询模型额度",
                          "从 /quota 的 JSON 结果读取各模型额度和重置时间。积分由 /credits 单独更新。",
                          "agy " + QuotaQuery.agy(QuotaQuery.agyQuota).joined(separator: " "))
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
                QuotaStep("查询月额度 · RPC",
                          "先确认当前账号，再向 Copilot 请求本月额度。",
                          QuotaQuery.copilotAuth + " → " + QuotaQuery.copilotMethod)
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

    func refreshHelp(paths: ClaudeQuotaPaths, locale: AppLocale) -> String {
        let header = locale.text(self == .claude ? "只读本地文件，不执行命令，不联网" : quotaAccess)
        let lines = quotaSteps(paths: paths).map { locale.text($0.title) + "  " + $0.value }
        return ([header] + lines).joined(separator: "\n")
    }
}

struct QuotaMethodRow: View {
    let agent: Agent
    @ObservedObject var store: UsageStore
    let now: Date
    var showDetails: (() -> Void)? = nil
    var expandedSteps: Binding<Bool>? = nil

    private var locale: AppLocale { store.locale }
    private var owner: Agent { agent.quotaOwner }
    private var refreshHelp: String { agent.refreshHelp(paths: store.claudeQuotaPaths, locale: locale) }
    private var blocked: Bool { store.offline && (agent.quotaNeedsNetwork || agent == .gemini) }
    private var checking: Bool {
        if case .checking = store.manualChecks[owner] { return true }
        return false
    }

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

    @ViewBuilder private var method: some View {
        let description = locale.text(agent.quotaAccess) + " · " + locale.text(agent.quotaMethod)
        let icon = agent.quotaNeedsNetwork ? "network" : "internaldrive"
        if let expandedSteps {
            let access = locale.text(agent == .claude ? "只读本地文件，不执行命令，不联网" : agent.quotaAccess)
            Button {
                expandedSteps.wrappedValue.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: expandedSteps.wrappedValue ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold)).frame(width: 10)
                    Text(locale.text("额度获取方式")).fontWeight(.medium)
                    Text(access).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).font(.callout).help(refreshHelp)
            .accessibilityValue(locale.text(expandedSteps.wrappedValue ? "已展开" : "已收起"))
        } else if let showDetails {
            Button(action: showDetails) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                    Text(description)
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .medium))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
            .help(refreshHelp)
            .accessibilityLabel(locale.text("额度获取方式") + " · " + description)
        } else {
            Label(locale.text(agent == .claude ? "只读本地文件，不执行命令，不联网" : agent.quotaAccess),
                  systemImage: icon).fontWeight(.medium)
        }
    }

    @ViewBuilder private var controls: some View {
        if agent.monitorsQuota {
            let retry = store.retryAt(owner, now: now)
            let action = locale.text(agent == .gemini ? "读取本地" : agent == .claude ? "刷新本地" : "刷新额度")
            HStack(spacing: 8) {
                if let message = feedback(retry: retry) {
                    Text(message).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                if agent == .gemini { GoogleImportButton(store: store) }
                Button { Task { await store.refreshManually(owner) } } label: {
                    HStack(spacing: 4) {
                        if checking { ProgressView().controlSize(.mini) }
                        else { Image(systemName: "arrow.clockwise") }
                        Text(checking ? locale.text("正在刷新…") : action)
                    }
                }
                .buttonStyle(.bordered).controlSize(.small)
                .disabled(blocked || checking || retry != nil)
                .accessibilityLabel(agent.name + " · " + action)
                .help(blocked ? locale.text("本次启动仅显示缓存，已暂停联网查询。") : refreshHelp)
                .accessibilityHint(refreshHelp)
            }
        }
    }

    private func feedback(retry: Date?) -> String? {
        if blocked || checking { return nil }
        if let retry { return locale.text("已限流，%@ 后重试", PanelDate.stamp(retry, relativeTo: now)) }
        if case let .finished(at, updated, issue) = store.manualChecks[owner], now.timeIntervalSince(at) < 60 {
            let time = PanelDate.stamp(at, relativeTo: now)
            if agent == .gemini, issue == .noLocalSnapshot {
                return locale.text("暂无扩展或面板读数")
            }
            if let issue { return locale.text(issue.label) + " · " + time }
            return locale.text(updated ? "已更新 · %@" : "已检查 · 无新数据 · %@", time)
        }
        if showDetails != nil, let reading = store.menuReading(for: agent), reading.source != .geminiImport, !reading.isStale(at: now) {
            return locale.text("读数 %@", PanelDate.stamp(reading.capturedAt, relativeTo: now))
        }
        return nil
    }
}

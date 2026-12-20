import SwiftUI
import YUsageCore

/// Disjoint buckets. Reasoning is a subset of output and is never stacked again.
struct SessionTokenBreakdown {
    let fresh, cached, written, output, unknown: Int64
    var input: Int64 { fresh + cached + written }
    var total: Int64 { input + output + unknown }

    init(_ detail: UsageSessionDetail) {
        let types = detail.tokenTypes
        fresh = types.uncachedInput.tokens
        cached = types.cacheRead.tokens
        written = types.cacheWrite.tokens
        output = types.output.tokens
        unknown = detail.unclassifiedTokens
    }

    init(_ usage: CodexSessionDiagnostics.Usage) {
        fresh = usage.input - usage.cached - usage.written
        cached = usage.cached
        written = usage.written
        output = usage.output
        unknown = usage.unclassified
    }
}

struct SessionTokenView: View {
    let tokens: SessionTokenBreakdown
    let locale: AppLocale

    var body: some View {
        let items: [(String, Int64, Color)] = [
            ("未缓存输入", tokens.fresh, .blue), ("缓存读取", tokens.cached, .teal),
            ("缓存写入", tokens.written, .indigo), ("输出", tokens.output, .orange), ("未分类", tokens.unknown, .secondary)
        ].filter { $0.1 > 0 }
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(UsageTokenFormat.compact(tokens.total, locale: locale) + " " + locale.text("Token"))
                    .font(.system(size: 17, weight: .semibold))
                    .help(UsageTokenFormat.full(tokens.total, locale: locale))
                Spacer(minLength: 4)
                if tokens.input > 0 {
                    Text(locale.text("输入缓存命中 %@", AnalysisFormat.percent(Double(tokens.cached), Double(tokens.input))))
                        .foregroundStyle(.secondary)
                }
            }
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    ForEach(items.indices, id: \.self) { i in
                        let item = items[i]
                        item.2.frame(width: geometry.size.width * CGFloat(item.1) / CGFloat(max(1, tokens.total)))
                    }
                }.clipShape(Capsule())
            }.frame(height: 7)
            AnalysisFlow(spacing: 10) {
                ForEach(items.indices, id: \.self) { i in
                    let item = items[i]
                    HStack(spacing: 4) {
                        Circle().fill(item.2).frame(width: 6, height: 6)
                        Text(locale.text(item.0)).foregroundStyle(.secondary)
                        Text(UsageTokenFormat.compact(item.1, locale: locale)).fontWeight(.medium)
                    }.fixedSize().help(UsageTokenFormat.full(item.1, locale: locale))
                }
            }
        }.font(.system(size: 11)).monospacedDigit()
    }
}

struct CodexContextSources: View {
    let snapshot: CodexSessionDiagnostics
    let locale: AppLocale

    var showsPartialWarning = true

    private func estimate(_ value: Int) -> String {
        "≈ " + UsageTokenFormat.compact(Int64(value), locale: locale)
    }
    private func row(_ name: String, _ amount: Int, note: String? = nil) -> some View {
        HStack(spacing: 5) {
            Text(name)
            if let note { Text(note).foregroundStyle(.secondary).lineLimit(1) }
            Spacer(minLength: 5)
            Text(estimate(amount)).fontWeight(.medium)
        }.help(UsageTokenFormat.full(Int64(amount), locale: locale))
    }
    private func section(_ title: String) -> some View {
        Text(locale.text(title)).font(.system(size: 12, weight: .semibold)).accessibilityAddTraits(.isHeader)
    }
    var body: some View {
        let e = snapshot.estimates
        let opening = e.base + e.developer + e.skills + e.project + e.environment + e.memory + e.tools
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                section("默认上下文")
                Spacer()
                if opening > 0 { Text(estimate(opening) + " " + locale.text("Token")).fontWeight(.semibold) }
            }
            if opening == 0 { Text(locale.text("日志未提供可拆分的开局指令。")).foregroundStyle(.secondary) }
            if e.base > 0 { row(locale.text("基础指令"), e.base) }
            if e.developer > 0 { row(locale.text("开发者指令"), e.developer) }
            if e.memory > 0 { row(locale.text("记忆与摘要"), e.memory) }
            if e.tools > 0 { row(locale.text("工具说明"), e.tools) }
            if e.project > 0 { row(locale.text("项目规则"), e.project, note: "AGENTS.md") }
            if e.skills > 0 {
                row(locale.text("Skill 目录"), e.skills, note: e.availableSkills > 0 ? locale.text("%lld 项可用", e.availableSkills) : nil)
            }
            if e.environment > 0 { row(locale.text("环境信息"), e.environment) }
            Divider()
            section("会话中新增的内容")
            if e.user > 0 { row(locale.text("用户消息"), e.user) }
            if e.toolOutput > 0 {
                row(locale.text("工具回传"), e.toolOutput, note: locale.text("%lld 次回传", e.toolCalls))
                if e.largestToolOutput > 0 {
                    row(locale.text("其中最大一次"), e.largestToolOutput, note: e.largestToolName)
                }
            }
            if e.toolOutput > max(e.user, opening), e.toolOutput > 0 {
                Text(locale.text("工具回传比开局指令和用户消息都长。限制检索行数或只读相关段落，能减小后续请求。"))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if e.loadedSkills.isEmpty {
                Text(locale.text("未检测到 Skill 正文读取。")).foregroundStyle(.secondary)
            } else {
                Text(locale.text("检测到读取的 Skill · %@", locale.list(e.loadedSkills)))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(locale.text("按可见文本每 4 个 UTF-8 字节约 1 Token 估算。目录仅列出可用 Skill。历史会重复带入，估算值不能与累计用量相加。"))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if snapshot.isFork {
                Text(locale.text("含继承的上下文，来源估算可能包含上游内容。"))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if showsPartialWarning && snapshot.isPartial {
                Text(locale.text("部分日志无法解析，明细可能不全。"))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.font(.system(size: 11)).monospacedDigit()
    }
}

struct CodexRequestView: View {
    let snapshot: CodexSessionDiagnostics
    let locale: AppLocale

    private func count(_ n: Int64) -> String { UsageTokenFormat.compact(n, locale: locale) }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let first = snapshot.openingInput {
                HStack {
                    Text(locale.text("首次请求输入"))
                    Spacer()
                    Text(count(first)).help(UsageTokenFormat.full(first, locale: locale))
                }
            }
            if let last = snapshot.last, last.unclassified == 0 {
                HStack {
                    Text(locale.text("最近请求输入"))
                    Spacer()
                    if let window = snapshot.contextWindow, window > 0 {
                        let percent = AnalysisFormat.percent(Double(last.input), Double(window))
                        Text(count(last.input) + " / " + count(window) + " · " + percent)
                            .help(locale.text("最近一次请求的输入占模型窗口的比例"))
                    } else { Text(count(last.input)) }
                }
                if let window = snapshot.contextWindow, window > 0 {
                    ProgressView(value: min(1, Double(last.input) / Double(window)))
                        .accessibilityLabel(locale.text("最近请求输入")).controlSize(.small)
                }
                Text(locale.text("其中缓存 %@ · 本次输出 %@", count(last.cached), count(last.output))).foregroundStyle(.secondary)
            }
            if snapshot.usage.reasoning > 0 {
                Text(locale.text("累计输出中含 %@ 推理 Token", count(snapshot.usage.reasoning))).foregroundStyle(.secondary)
            }
        }.font(.system(size: 11)).monospacedDigit()
    }
}

import AppKit
import SwiftUI
import YUsageCore

extension UsageDashboard {
    var sessionInspector: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                heading("会话详情", locale.text("完整会话"))
                Spacer()
                if !splitSessions { link(locale.text("返回列表")) { scroll(.sessions) } }
            }
            if let s = analysis.expandedSession {
                HStack {
                    mark(s.agent)
                    Text(sessionTitle(s)).lineLimit(2).fontWeight(.semibold).help(sessionTitle(s))
                }
                let project = projectName(s.project)
                note(project + " · " + stamp(s.start) + " – " + stamp(s.end))
                    .help(s.workingDirectory ?? project)
                if let detail = analysis.detail {
                    SessionInspectorContent(dashboard: self, detail: detail)
                } else {
                    note(locale.text(analysis.detailUnavailable ? "暂时无法读取会话日志" : "正在读取会话日志…"))
                }
            } else { note(locale.text("没有匹配的会话。")) }
        }
    }

    fileprivate func usageOverview(_ detail: UsageSessionDetail) -> some View {
        let s = detail.summary
        let shares = Self.causeShares(s.byCause, metric: metric)
        return VStack(alignment: .leading, spacing: 8) {
            SessionTokenView(tokens: SessionTokenBreakdown(detail), locale: locale)
            let model = modelName(s.model)
            AnalysisFlow(spacing: 8) {
                note(model)
                note(locale.text("%lld 次请求", s.requests))
                note(AnalysisFormat.sessionDuration(s, locale: locale))
                if s.amount.pricedTokens > 0 {
                    note("≈ " + amount(s.amount.cost, as: .cost))
                        .help(locale.text("已计价 %@ 的用量", pct(Double(s.amount.pricedTokens), Double(s.amount.tokens))))
                }
            }
            if !detail.points.isEmpty {
                ContextCurve(points: detail.points, threshold: analysis.dashboard.threshold, ink: color(s.agent),
                             hot: shade(.longContext), rebuild: shade(.cacheRebuild), locale: locale, peak: s.peakContext)
                    .frame(height: 106)
                AnalysisFlow(spacing: 8) {
                    note(locale.text("平均 / 峰值上下文") + " " + context(s.averageContext) + " / " + context(Double(s.peakContext)))
                    if s.cacheRebuilds > 0 {
                        HStack(spacing: 4) {
                            swatch(shade(.cacheRebuild))
                            note(locale.text("缓存重建 %lld 次", s.cacheRebuilds))
                        }
                    }
                    if s.compactions > 0 {
                        note(locale.text("上下文骤降 %lld 次", s.compactions)).help(locale.text("相邻请求的输入减少超过 40%，可能发生了压缩。"))
                    }
                    note(locale.text("虚线阈值 %@", limit))
                }
            }
            if let peak = detail.largestUncachedInput {
                let count = UsageTokenFormat.compact(peak.uncached, locale: locale)
                note(locale.text("未缓存输入最高 · 第 %lld 次请求 · %@ · %@", peak.index, stamp(peak.date), count))
                    .help(UsageTokenFormat.full(peak.uncached, locale: locale))
            }
            if s.byCause.classifiedTotal(for: metric) > 0 {
                AnalysisFlow(spacing: 8) {
                    note(locale.text(metric == .cost ? "已分类费用" : "已分类 Token"))
                    ForEach(UsageCause.allCases, id: \.self) { c in
                        if let percent = shares[c], (s.byCause[c]?.value(metric) ?? 0) > 0 {
                            HStack(spacing: 3) { swatch(shade(c)); note(causeName(c) + " " + percent) }
                        }
                    }
                }
            }
            if let explanation = SessionExplanation.summary(detail, locale: locale) {
                Label(explanation, systemImage: "lightbulb")
                    .font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct SessionInspectorContent: View {
    let dashboard: UsageDashboard
    let detail: UsageSessionDetail
    @State private var sources = false
    private var locale: AppLocale { dashboard.locale }

    var body: some View {
        let s = detail.summary
        let log = s.agent == .codex ? s.logURL : nil
        if log != nil {
            dashboard.segments([false, true], current: sources,
                               label: { locale.text($0 ? "上下文来源" : "消耗分析") }) { sources = $0 }
        }
        if sources, let log {
            CodexSourceInspector(log: log, summary: s, locale: locale).id(log)
        } else {
            dashboard.usageOverview(detail)
        }
        SessionActions(session: s, locale: locale).id(s.id)
    }
}

private struct CodexSourceInspector: View {
    let log: URL
    let summary: UsageSessionSummary
    @State private var reader = CodexSessionReader()
    let locale: AppLocale
    @State private var snapshot: CodexSessionDiagnostics?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let snapshot {
                CodexRequestView(snapshot: snapshot, locale: locale)
                Divider()
                CodexContextSources(snapshot: snapshot, locale: locale)
            } else {
                Text(locale.text(failed ? "暂时无法读取会话日志" : "正在读取会话日志…"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.task(id: summary) {
            do {
                let result = try await reader.read(log)
                if !Task.isCancelled { snapshot = result }
            } catch {
                if !Task.isCancelled { snapshot = nil; failed = true }
            }
        }
    }
}

/// Prefer a measured driver over a generic suggestion. A cause is a request
/// classification, not a measurement of how many tokens an action would save.
enum SessionExplanation {
    static func summary(_ detail: UsageSessionDetail, locale: AppLocale) -> String? {
        let s = detail.summary
        let tokens = SessionTokenBreakdown(detail)
        guard tokens.total > 0 else { return nil }
        if tokens.unknown > tokens.total / 2 { return locale.text("多数请求用量缺少分项，无法可靠判断主要来源。") }
        if s.kind == .subagent, let opening = s.openingContext {
            return locale.text("子代理开局输入 %@，共请求 %lld 次。可缩小传给子代理的背景范围。",
                               UsageTokenFormat.compact(Int64(opening), locale: locale), s.requests)
        }
        if s.overThreshold.tokens > tokens.total / 2, let first = s.firstOverThreshold {
            return locale.text("第 %lld 次请求首次超过阈值。长上下文请求占总量的 %@，可压缩历史或另开会话。",
                               first, AnalysisFormat.percent(Double(s.overThreshold.tokens), Double(tokens.total)))
        }
        if s.cacheRebuilds > 0, let n = s.byCause[.cacheRebuild]?.tokens, n > tokens.total / 4 {
            return locale.text("缓存重建请求占总量的 %@。可检查是否切换了模型或重写了开头的指令。",
                               AnalysisFormat.percent(Double(n), Double(tokens.total)))
        }
        return mix(tokens, requests: s.requests, locale: locale)
    }

    static func mix(_ t: SessionTokenBreakdown, requests: Int, locale: AppLocale) -> String? {
        guard t.total > 0, t.unknown <= t.total / 2 else { return nil }
        if t.cached > t.total / 2 {
            return locale.text("缓存读取占总量的 %@。多次复用历史也会累计 Token。", AnalysisFormat.percent(Double(t.cached), Double(t.total)))
        }
        if t.output > t.total / 2 { return locale.text("输出占总量过半，可限制生成篇幅或减少重复输出。") }
        guard requests > 0, t.input > 0, t.unknown == 0 else { return nil }
        let average = UsageTokenFormat.compact(t.input / Int64(requests), locale: locale)
        return locale.text("平均每次输入 %@。精简常驻指令、限制工具回传长度可以减少后续输入。", average)
    }
}

private struct SessionActions: View {
    let session: UsageSessionSummary, locale: AppLocale
    @State private var copied = false
    @State private var missingLog = false
    var body: some View {
        HStack {
            DashboardButton(locale.text("在访达中显示日志")) {
                guard let url = session.logURL, FileManager.default.fileExists(atPath: url.path) else {
                    missingLog = true
                    return
                }
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }.disabled(session.logURL == nil)
            .alert(locale.text("日志已移动或删除"), isPresented: $missingLog) {}
            if let command = session.resumeCommand {
                DashboardButton(locale.text(copied ? "已复制" : "复制恢复命令")) {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(command, forType: .string)
                }
            }
        }.controlSize(.small)
    }
}

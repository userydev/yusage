import AppKit
import SwiftUI
import YUsageCore

extension UsageDashboard {
    func sessions(_ r: DashboardReport) -> some View {
        let count = analysis.sessionRows.count
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                heading("会话", count.formatted())
                Spacer(minLength: 4)
                segments(SessionOrder.allCases, current: analysis.order, label: {
                    switch $0 {
                    case .recent: locale.text("最近")
                    case .value: metricName
                    case .context: locale.text("上下文")
                    case .duration: locale.text("时长")
                    }
                }, action: analysis.sortSessions)
            }
            HStack(spacing: 8) {
                Menu {
                    ForEach(AnalysisRange.allCases, id: \.self) { range in
                        DashboardButton(range == .day ? locale.text("日历选中日 · %@", day(selected)) : locale.text(range.rawValue)) {
                            selectRange(range)
                        }.disabled(range == .day && analysis.calendar.startOfDay(for: selected) > analysis.clock())
                    }
                } label: {
                    Label(periodTitle(analysis.period), systemImage: "calendar")
                }.fixedSize()
                Menu {
                    DashboardButton(locale.text("全部项目")) { analysis.project = nil }
                    Divider()
                    ForEach(r.projects, id: \.projectKey) { share in
                        let filter = ProjectFilter(share)
                        DashboardButton { analysis.project = filter } label: {
                            let title = projectName(share.project) + "  ·  " + locale.text("%lld 个会话", share.sessions)
                            if filter.key == analysis.project?.key { Label(title, systemImage: "checkmark") }
                            else { Text(title) }
                        }
                    }
                } label: {
                    Label(analysis.project.map { projectName($0.name) } ?? locale.text("全部项目"), systemImage: "folder")
                        .lineLimit(1)
                }.frame(maxWidth: 200, alignment: .leading)
            }.menuStyle(.borderlessButton).controlSize(.small)
            if let cause = analysis.cause {
                chip(locale.text("只看 %@", causeName(cause)), highlighted: true) { analysis.selectCause(nil) }
            }
            if count == 0 {
                note(analysis.cause.map { locale.text("这段时间没有「%@」类的会话。", causeName($0)) } ?? locale.text("这段时间没有会话。"))
            } else {
                tableHeader
                ForEach(analysis.pageRows) { session in
                    sessionRow(session, report: r)
                }
                if count > analysis.pageSize { pageControls(count) }
            }
            if analysis.order != .recent, let names = unpriced(r) { note(locale.text("%@ 没有标价，切到 Token 能看到它的会话", names)) }
        }
    }

    private func pageControls(_ count: Int) -> some View {
        let first = analysis.sessionPage * analysis.pageSize + 1
        let last = min(count, first + analysis.pageSize - 1)
        return HStack(spacing: 8) {
            note("\(first)–\(last) / \(count)")
            Spacer()
            step("chevron.left", "上一页") { analysis.changeSessionPage(-1) }.disabled(first == 1)
            step("chevron.right", "下一页") { analysis.changeSessionPage(1) }.disabled(last == count)
        }
    }

    func unpriced(_ r: DashboardReport) -> String? {
        let agents = r.agents.filter { $0.amount.tokens > 0 && $0.amount.pricedTokens == 0 }.map(\.agent.name)
        return metric == .cost && !agents.isEmpty ? locale.list(agents) : nil
    }

    private var sketchWidth: CGFloat { columnWidth >= 460 ? 78 : 54 }
    private var showPeak: Bool { columnWidth >= 450 }
    private var showCount: Bool { columnWidth >= 535 }
    private var valueWidth: CGFloat { analysis.cause == nil ? 72 : (locale == .english ? 114 : 88) }
    private var tableHeader: some View {
        HStack(spacing: 8) {
            note(locale.text("会话")).frame(maxWidth: .infinity, alignment: .leading)
            note(locale.text("上下文")).lineLimit(1).minimumScaleFactor(0.8).frame(width: sketchWidth)
            if showCount { note(locale.text("请求")).frame(width: 51, alignment: .trailing) }
            if showPeak { note(locale.text("峰值上下文")).frame(width: 75, alignment: .trailing) }
            note(analysis.cause.map { locale.text("%@部分", causeName($0)) } ?? metricName)
                .lineLimit(1).minimumScaleFactor(0.8).frame(width: valueWidth, alignment: .trailing)
        }.padding(.horizontal, 6)
    }

    private func sessionRow(_ s: UsageSessionSummary, report: DashboardReport) -> some View {
        let opened = analysis.expanded == s.id
        let value = analysis.value(s)
        let shares = Self.causeShares(s.byCause, metric: metric)
        let unpriced = metric == .cost && s.amount.pricedTokens == 0 && s.amount.tokens > 0
        let part = analysis.cause.map { locale.text("占本会话 %@", shares[$0, default: "0%"]) }
            ?? AnalysisFormat.precisePercent(value, report.amount.value(metric), locale: locale)
        let timing = stamp(s.latestRequest ?? s.end)
        let project = projectName(s.project)
        let subtitle = [project, timing, duration(s.activeDuration)] + tags(s, shares: shares)
        return DashboardButton {
            analysis.openSession(s.id)
            if !splitSessions { scroll(.detail) }
        } label: {
            HStack(spacing: 8) {
                mark(s.agent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(sessionTitle(s)).fontWeight(.semibold).lineLimit(1)
                    HStack(spacing: 4) {
                        Text(project).lineLimit(1)
                        Text("· " + timing).fixedSize()
                        if analysis.order == .duration { Text("· " + duration(s.activeDuration)).fixedSize() }
                    }.font(.system(size: 10)).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).clipped()
                Group {
                    if s.contextRequests > 0 {
                        UsageSparkline(values: s.contextSketch.map { Double($0) },
                                       ceiling: Double(max(s.peakContext, analysis.dashboard.threshold)),
                                       ink: color(s.agent), threshold: Double(analysis.dashboard.threshold), hot: shade(.longContext))
                            .accessibilityLabel(locale.text("上下文变化"))
                    } else { note("—") }
                }.frame(width: sketchWidth, height: 24)
                if showCount { Text(s.requests.formatted()).frame(width: 51, alignment: .trailing) }
                if showPeak {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(sessionContext(s, Double(s.peakContext)))
                        note(locale.text("平均 %@", sessionContext(s, s.averageContext))).lineLimit(1).minimumScaleFactor(0.8)
                    }.frame(width: 75, alignment: .trailing)
                }
                VStack(alignment: .trailing, spacing: 2) {
                    Text(unpriced ? UsageTokenFormat.compact(s.amount.tokens, locale: locale) : amount(value)).fontWeight(.medium)
                    note(unpriced ? "Token" : part).lineLimit(1).minimumScaleFactor(0.8)
                }.frame(width: valueWidth, alignment: .trailing)
            }.frame(minHeight: 40).padding(.horizontal, 6).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .background(opened ? selectionTint : .clear, in: RoundedRectangle(cornerRadius: 6))
            .accessibilityAddTraits(opened ? .isSelected : [])
            .accessibilityHint(locale.text("查看会话详情"))
            .help(sessionTitle(s) + "\n" + subtitle.joined(separator: " · "))
    }

    private func tags(_ s: UsageSessionSummary, shares: [UsageCause: String]) -> [String] {
        var result: [String] = []
        if s.kind == .subagent { result.append(causeName(.subagent)) }
        if s.kind == .script { result.append(locale.text("脚本任务")) }
        if s.kind != .subagent && (s.byCause[.longContext]?.value(metric) ?? 0) >= 0.3 * s.amount.value(metric) {
            result.append(locale.text("超长上下文 %@", shares[.longContext, default: "0%"]))
        }
        if s.cacheRebuilds > 0 { result.append(locale.text("缓存重建 %lld 次", s.cacheRebuilds)) }
        if s.compactions > 0 { result.append(locale.text("上下文骤降 %lld 次", s.compactions)) }
        if s.subagentsSpawned > 0 { result.append(locale.text("开了 %lld 个子代理", s.subagentsSpawned)) }
        return result
    }
}

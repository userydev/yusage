import AppKit
import SwiftUI
import YUsageCore

extension UsageDashboard {
    func sessions(_ r: DashboardReport) -> some View {
        let metric = metric
        let byValue = analysis.byValue
        let share = pct(byValue.prefix(10).reduce(0) { $0 + $1.amount.value(metric) }, r.amount.value(metric))
        let rows = analysis.order == .value && analysis.cause == nil ? byValue : analysis.ranked(byValue)
        let shown = Array(rows.prefix(analysis.visible))
        let pinned = analysis.expandedSession.flatMap { session in shown.contains { $0.id == session.id } ? nil : session }
        let controls = segments(SessionOrder.allCases, current: analysis.order, label: {
            switch $0 { case .value: metricName; case .context: locale.text("上下文"); case .duration: locale.text("时长") }
        }) { analysis.order = $0 }
        return VStack(alignment: .leading, spacing: 6) {
            let title = heading("会话", byValue.isEmpty ? "" : locale.text(metric == .cost ? "前 10 个占费用的 %@" : "前 10 个占 Token 的 %@", share))
            let sort = HStack(spacing: 5) {
                if let cause = analysis.cause { chip(locale.text("只看 %@", causeName(cause)), highlighted: true) { analysis.selectCause(nil) } }
                controls
            }
            ViewThatFits(in: .horizontal) {
                HStack { title; Spacer(minLength: 5); sort }
                VStack(alignment: .leading, spacing: 5) { title; sort }
            }
            if byValue.isEmpty { note(locale.text("这段时间没有会话。")) }
            else {
                if rows.isEmpty, let cause = analysis.cause { note(locale.text("这段时间没有「%@」类的会话。", causeName(cause))) }
                tableHeader
                let displayed = shown + (pinned.map { [$0] } ?? [])
                let counts = Dictionary(grouping: displayed, by: sessionLabel).mapValues(\.count)
                ForEach(displayed, id: \.rowAnchor) { s in
                    let row = sessionRow(s, report: r, needsDate: counts[sessionLabel(s), default: 0] > 1)
                    Group {
                        if pinned?.id == s.id {
                            row.alignmentGuide(.detailStart) { _ in -6 }.alignmentGuide(.detailEnd) { $0.height }
                        } else { row }
                    }
                    .onAppear { rowVisibility(s.id, true) }
                    .onDisappear { rowVisibility(s.id, false) }
                }
                let count = analysis.cause.map { locale.text("列出 %lld / %lld 个含「%@」的会话", shown.count, rows.count, causeName($0)) }
                    ?? locale.text("列出 %lld / %lld 个会话", shown.count, rows.count)
                if pinned != nil {
                    ZStack(alignment: .topLeading) {
                        sessionFooter(count, more: rows.count > shown.count, report: r)
                            .hidden().accessibilityHidden(true).alignmentGuide(.rankedFooterEnd) { $0.height }
                        sessionFooter(locale.text("%@，另显示 1 个所选会话", count), more: rows.count > shown.count, report: r)
                            .alignmentGuide(.pinnedFooterEnd) { $0.height }
                    }
                } else { sessionFooter(count, more: rows.count > shown.count, report: r) }
            }
        }
    }
    private struct SessionLabel: Hashable {
        let title: String
        let project: String
    }

    private func sessionLabel(_ session: UsageSessionSummary) -> SessionLabel {
        SessionLabel(title: sessionTitle(session), project: projectName(session.project))
    }

    private func sessionFooter(_ count: String, more: Bool, report: DashboardReport) -> some View {
        AnalysisFlow(spacing: 10) {
            if more { link(locale.text("再显示 8 个")) { analysis.visible += 8 } }
            note(count)
            if let names = unpriced(report) { note(locale.text("%@ 没有标价，切到 Token 能看到它的会话", names)) }
        }
    }
    func unpriced(_ r: DashboardReport) -> String? {
        let agents = r.agents.filter { $0.amount.tokens > 0 && $0.amount.pricedTokens == 0 }.map(\.agent.name)
        return metric == .cost && !agents.isEmpty ? locale.list(agents) : nil
    }
    private var sketchWidth: CGFloat { narrow ? 56 : 84 }
    private var peakWidth: CGFloat { locale == .english ? 77 : 62 }
    private var valueWidth: CGFloat {
        guard let cause = analysis.cause else { return locale == .english ? 82 : 70 }
        let labels = [locale.text("%@部分", causeName(cause)), locale.text("占本会话 %@", "100%")]
        let font = NSFont.systemFont(ofSize: 11)
        return ceil(labels.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0) + 6
    }
    private var sessionTitleWidth: CGFloat {
        let requests: CGFloat = narrow ? 0 : locale == .english ? 51 : 38
        let gaps: CGFloat = narrow ? 4 * 5 : 5 * 9
        return max(1, columnWidth - 8 - 13 - gaps - requests - peakWidth - sketchWidth - valueWidth)
    }
    private var tableHeader: some View {
        HStack(spacing: narrow ? 5 : 9) {
            Color.clear.frame(width: 13, height: 1)
            note(locale.text("会话")).frame(width: sessionTitleWidth, alignment: .leading)
            note(locale.text("上下文变化")).frame(width: sketchWidth)
            if !narrow { note(locale.text("请求")).frame(width: locale == .english ? 51 : 38, alignment: .trailing) }
            note(locale.text("峰值上下文")).frame(width: peakWidth, alignment: .trailing)
            note(analysis.cause.map { locale.text("%@部分", causeName($0)) } ?? metricName).frame(width: valueWidth, alignment: .trailing)
        }.padding(.horizontal, 4)
    }
    private func sessionRow(_ s: UsageSessionSummary, report: DashboardReport, needsDate: Bool) -> some View {
        let opened = analysis.expanded == s.id
        let value = analysis.value(s)
        let shares = Self.causeShares(s.byCause, metric: metric)
        let part = analysis.cause.map { locale.text("占本会话 %@", shares[$0, default: "0%"]) }
            ?? AnalysisFormat.precisePercent(value, report.amount.value(metric), locale: locale)
        return VStack(alignment: .leading, spacing: 5) {
            Divider()
            DashboardButton { if opened { analysis.closeSession() } else { analysis.openSession(s.id) } } label: {
                HStack(spacing: narrow ? 5 : 9) {
                    mark(s.agent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(sessionTitle(s)).fontWeight(.semibold).lineLimit(1).help(sessionTitle(s))
                        let project = projectName(s.project)
                        let timing = stamp(s.start) + " · " + duration(s.activeDuration)
                        let meta = project + " · " + timing
                        let badges = tags(s, shares: shares)
                        let description = ([meta] + badges.map(\.0)).joined(separator: " · ")
                        let date = analysis.calendar.dateComponents([.month, .day], from: s.start)
                        let shortDate = "\(date.month!)/\(date.day!)"
                        SessionMetadataLine(width: sessionTitleWidth, tagCount: badges.count, needsDate: needsDate) {
                            Text(project).lineLimit(1).truncationMode(.tail)
                            Text("· " + timing).fixedSize()
                            Text("· " + shortDate).fixedSize()
                            ForEach(badges, id: \.0) { label, color in
                                HStack(spacing: 2) {
                                    Circle().fill(color).frame(width: 4, height: 4)
                                    Text(label).lineLimit(1)
                                }.fixedSize()
                            }
                            ForEach(badges.indices, id: \.self) { i in Text("+\(i + 1)").fixedSize() }
                        }.font(.system(size: 10)).foregroundStyle(.secondary)
                        .clipped().help(description).accessibilityElement(children: .ignore).accessibilityLabel(description)
                    }.frame(width: sessionTitleWidth, alignment: .leading).clipped()
                    Group {
                        if s.contextRequests > 0 { UsageSparkline(values: s.contextSketch.map { Double($0) }, ceiling: 1_000_000, ink: color(s.agent),
                                                 threshold: Double(analysis.dashboard.threshold), hot: shade(.longContext))
                                .accessibilityLabel(locale.text("上下文变化")) }
                        else { note("—") }
                    }.frame(width: sketchWidth, height: 26)
                    if !narrow { Text(s.requests.formatted()).frame(width: locale == .english ? 51 : 38, alignment: .trailing) }
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(sessionContext(s, Double(s.peakContext))); Text(locale.text("平均 %@", sessionContext(s, s.averageContext))).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }.frame(width: peakWidth, alignment: .trailing)
                    VStack(alignment: .trailing, spacing: 2) { Text(amount(value)); note(part).lineLimit(1) }.frame(width: valueWidth, alignment: .trailing)
                }.frame(minHeight: 34).padding(.horizontal, 4).contentShape(Rectangle())
            }.buttonStyle(.plain)
            .accessibilityValue(locale.text(opened ? "已展开" : "已收起"))
            .accessibilityHint(locale.text(opened ? "收起会话详情" : "展开会话详情"))
            .onHover { inside in analysis.projectHover.track(s, inside: inside) }
            .onDisappear { analysis.projectHover.track(s, inside: false) }
            if opened {
                Group {
                    if let d = analysis.detail { detail(d) }
                    else { note(locale.text(analysis.detailUnavailable ? "暂时无法读取会话日志" : "正在读取会话日志…")).padding(8) }
                }
                .alignmentGuide(.detailStart) { _ in -5 }
                .alignmentGuide(.detailEnd) { $0.height }
            }
        }.background(opened ? tint : .clear)
    }
    private func tags(_ s: UsageSessionSummary, shares: [UsageCause: String]) -> [(String, Color)] {
        var result: [(String, Color)] = []
        if s.kind == .subagent { result.append((causeName(.subagent), shade(.subagent))) }
        let long = s.byCause[.longContext]?.value(metric) ?? 0
        if s.kind != .subagent && long >= 0.3 * s.amount.value(metric) {
            result.append((locale.text("超长上下文 %@", shares[.longContext, default: "0%"]), shade(.longContext)))
        }
        if s.cacheRebuilds >= 3 { result.append((locale.text("缓存重建 %lld 次", s.cacheRebuilds), shade(.cacheRebuild))) }
        if s.kind == .script { result.append((locale.text("脚本任务"), .secondary)) }
        if s.compactions > 0 { result.append((locale.text("压缩 %lld 次", s.compactions), .secondary)) }
        if s.subagentsSpawned > 0 { result.append((locale.text("开了 %lld 个子代理", s.subagentsSpawned), .secondary)) }
        return result
    }
    private func detail(_ d: UsageSessionDetail) -> some View {
        let s = d.summary
        let shares = Self.causeShares(s.byCause, metric: metric)
        let facts = [(locale.text("时长"), AnalysisFormat.sessionDuration(s, locale: locale)), (locale.text("请求"), s.requests.formatted()),
                     (locale.text("平均 / 峰值上下文"), sessionContext(s, s.averageContext) + " / " + sessionContext(s, Double(s.peakContext))), (locale.text("模型"), modelName(s.model))]
        return VStack(alignment: .leading, spacing: 8) {
            if !d.points.isEmpty {
                ContextCurve(points: d.points, threshold: analysis.dashboard.threshold, ink: color(s.agent), hot: shade(.longContext), rebuild: shade(.cacheRebuild), locale: locale, peak: s.peakContext)
                    .frame(height: 150)
                AnalysisFlow {
                    curveKey(locale.text("上下文")) { Capsule().fill(color(s.agent)).frame(width: 14, height: 2) }
                    if s.cacheRebuilds > 0 {
                        curveKey(causeName(.cacheRebuild)) { Circle().fill(shade(.cacheRebuild)).frame(width: 7, height: 7) }
                    }
                    if s.compactions > 0 {
                        curveKey(locale.text("压缩")) { Image(systemName: "arrowtriangle.down.fill").font(.system(size: 7)).foregroundStyle(color(s.agent)) }
                    }
                    curveKey(limit) {
                        Path { path in path.move(to: .zero); path.addLine(to: CGPoint(x: 14, y: 0)) }
                            .stroke(shade(.longContext), style: .init(lineWidth: 1, dash: [2, 3])).frame(width: 14, height: 1)
                    }
                    curveKey(locale.text("超过 %@ 的部分", limit)) {
                        RoundedRectangle(cornerRadius: 1).fill(shade(.longContext).opacity(0.4)).frame(width: 12, height: 8)
                    }
                    note(locale.text("横轴按请求顺序：%@ – %@", stamp(s.start), stamp(s.end)))
                }
            }
            let cols = narrow ? 2 : 4
            Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 6) {
                ForEach(0..<(4 / cols), id: \.self) { row in
                    GridRow { ForEach(0..<cols, id: \.self) { col in
                        let f = facts[row*cols+col]
                        VStack(alignment: .leading, spacing: 3) { note(f.0); Text(f.1).fontWeight(.medium) }.frame(maxWidth: .infinity, alignment: .leading)
                    } }
                }
            }
            AnalysisFlow {
                note(locale.text(metric == .cost ? "这个会话的费用 %@：" : "这个会话用了 %@ Token：", amount(s.amount.value(metric))))
                ForEach(UsageCause.allCases, id: \.self) { c in
                    if let percent = shares[c], (s.byCause[c]?.value(metric) ?? 0) > 0 {
                        HStack(spacing: 3) { swatch(shade(c)); note(causeName(c) + " " + percent) }
                    }
                }
            }
            Label(advice(s), systemImage: "lightbulb").font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
            SessionActions(session: s, locale: locale)
        }.padding(8).frame(width: columnWidth, alignment: .leading)
    }
    private func curveKey<S: View>(_ title: String, @ViewBuilder symbol: () -> S) -> some View {
        HStack(spacing: 4) { symbol(); Text(title).font(.system(size: 11)).foregroundStyle(.primary) }
    }
    private func advice(_ s: UsageSessionSummary) -> String {
        guard s.contextRequests > 0 else { return locale.text("没有可用的单次请求上下文记录。") }
        if s.kind == .subagent {
            return locale.text("子代理开局就带着 %@ 上下文，跑了 %lld 次请求。", context(Double(s.contextSketch.first ?? 0)), s.requests)
                + locale.text(s.requests < 15 ? "活很小，主会话上下文不长时留在主会话里做更省。" : "活不小，单开子代理是合理的。")
        }
        var text = s.kind == .script ? locale.text("codex exec 发起的脚本任务，") : ""
        if let n = s.firstOverThreshold {
            text += locale.text("第 %lld 次请求时上下文超过 %@，", n, limit)
            text += s.compactions > 0 ? locale.text("中间压缩了 %lld 次，但很快又涨回去", s.compactions) : locale.text("之后一直没有压缩")
            text += locale.text(metric == .cost ? "。超过 %@ 的请求合计占这个会话费用的 %@。" : "。超过 %@ 的请求合计占这个会话 Token 的 %@。",
                                limit, pct(s.overThreshold.value(metric), s.amount.value(metric)))
            text += s.kind == .script ? locale.text("任务书里写清要改的文件和验收命令，能少走几轮。") :
                locale.text("涨到 %@ 左右时%@，或者写下进度开新会话。", limit, locale.text(s.agent == .claude || s.agent == .codex ? "用 /compact 压缩" : "让 agent 压缩上下文"))
        } else { text += locale.text("上下文一直在 %@ 以内。", limit) }
        if s.cacheRebuilds > 0 {
            text += locale.text(s.agent == .claude
                ? "缓存重建 %lld 次，多是停下一阵后接着用（Claude Code 默认 5 分钟）；要离开较久，先写下进度，回来开新会话。"
                : "缓存重建 %lld 次，多是停下一阵后接着用；要离开较久，先写下进度，回来开新会话。", s.cacheRebuilds)
        }
        return text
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


private extension UsageSessionSummary {
    var rowAnchor: DashboardAnchor { .row(id) }
}

/// Allocate space by priority, then render the chosen elements in reading order.
private struct SessionMetadataLine: Layout {
    let width: CGFloat
    let tagCount: Int
    let needsDate: Bool
    private let gap: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: width, height: subviews[0].sizeThatFits(.unspecified).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        // Children are project, full timing, short date, tags, then +1 ... +N.
        let tagStart = 3
        func overflowIndex(_ visible: Int) -> Int? {
            let hidden = tagCount - visible
            return hidden > 0 ? tagStart + tagCount + hidden - 1 : nil
        }
        func overflowWidth(_ visible: Int) -> CGFloat {
            overflowIndex(visible).map { gap + sizes[$0].width } ?? 0
        }

        var visible = 0
        var tagWidth: CGFloat = 0
        if tagCount > 0, sizes[tagStart].width <= width {
            visible = 1
            tagWidth = sizes[tagStart].width + gap
        }
        let available = max(0, width - tagWidth - overflowWidth(visible))
        let fullProject = sizes[0].width
        var timingIndex: Int?
        if fullProject + gap + sizes[1].width <= available {
            timingIndex = 1
        } else if needsDate, sizes[2].width + gap <= available {
            timingIndex = 2
        }
        let timingWidth = timingIndex.map { gap + sizes[$0].width } ?? 0
        let projectWidth = min(fullProject, available - timingWidth)
        let tagBudget = width - projectWidth - timingWidth
        for index in visible..<tagCount {
            let count = index + 1
            tagWidth += gap + sizes[tagStart + index].width
            if tagWidth > tagBudget { break }
            if tagWidth + overflowWidth(count) <= tagBudget { visible = count }
        }

        let overflow = overflowIndex(visible)
        var x = bounds.minX
        for i in subviews.indices {
            let fitsOverflow = i == overflow && x + sizes[i].width <= bounds.maxX
            let shown = (i == 0 && projectWidth > 0) || i == timingIndex ||
                (tagStart..<(tagStart + visible)).contains(i) || fitsOverflow
            let size = CGSize(width: i == 0 ? projectWidth : sizes[i].width, height: sizes[i].height)
            subviews[i].place(at: CGPoint(x: shown ? x : bounds.maxX + gap, y: bounds.minY), proposal: .init(size))
            if shown { x += size.width + gap }
        }
    }
}

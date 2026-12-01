import AppKit
import SwiftUI
import Charts
import YUsageCore

extension UsageDashboard {
    func sessions(_ r: UsageAnalysisReport) -> some View {
        let byValue = r.sessions.filter { $0.amount.value(metric) > 0 }.sorted { a, b in
            let x = a.amount.value(metric), y = b.amount.value(metric)
            return x == y ? a.id < b.id : x > y
        }
        let plottable = byValue.filter { $0.contextRequests > 0 }
        let plotted = Array(plottable.prefix(400))
        let share = pct(byValue.prefix(10).reduce(0) { $0 + $1.amount.value(metric) }, r.totals.amount.value(metric))
        let rows = analysis.ranked(r.sessions), shown = Array(rows.prefix(analysis.visible))
        let pinned = r.sessions.first { $0.id == analysis.expanded && !shown.contains($0) }
        let controls = segments(SessionOrder.allCases, current: analysis.order, label: {
            switch $0 { case .value: metricName; case .context: locale.text("上下文"); case .duration: locale.text("时长") }
        }) { analysis.order = $0 }
        return VStack(alignment: .leading, spacing: 9) {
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
                if !plotted.isEmpty {
                    bubbleChart(plotted)
                    AnalysisFlow(spacing: 8) {
                        ForEach(r.agents.filter { agent in plotted.contains { $0.agent == agent.agent } }, id: \.agent) { a in
                            HStack(spacing: 3) { mark(a.agent); note(a.agent.name) }
                        }
                        note(locale.text(metric == .cost ? "横轴会话时长，纵轴平均上下文，圆越大折算费用越高" : "横轴会话时长，纵轴平均上下文，圆越大 Token 越多"))
                        if plottable.count > plotted.count {
                            note(locale.text(metric == .cost ? "图中显示有上下文记录且费用最高的 400 个会话" : "图中显示有上下文记录且 Token 最多的 400 个会话"))
                        }
                    }
                }
                if rows.isEmpty, let cause = analysis.cause { note(locale.text("这段时间没有「%@」类的会话。", causeName(cause))) }
                tableHeader
                ForEach(shown) { s in sessionRow(s, report: r) }
                if let pinned { note(locale.text("在图上选中的会话")); sessionRow(pinned, report: r) }
                AnalysisFlow(spacing: 10) {
                    if rows.count > shown.count { link(locale.text("再显示 8 个")) { analysis.visible += 8 } }
                    note(analysis.cause.map { locale.text("列出 %lld / %lld 个含「%@」的会话", shown.count, rows.count, causeName($0)) } ?? locale.text("列出 %lld / %lld 个会话", shown.count, rows.count))
                    if let names = unpriced(r) { note(locale.text("%@ 没有标价，切到 Token 能看到它的会话", names)) }
                }
            }
        }
    }
    func unpriced(_ r: UsageAnalysisReport) -> String? {
        let agents = r.agents.filter { $0.amount.tokens > 0 && $0.amount.pricedTokens == 0 }.map(\.agent.name)
        return metric == .cost && !agents.isEmpty ? locale.list(agents) : nil
    }
    private func bubbleChart(_ rows: [UsageSessionSummary]) -> some View {
        let maxValue = rows.first?.amount.value(metric) ?? 1
        let upper = max(400_000, Int(ceil(rows.map(\.averageContext).max() ?? 0)), analysis.threshold)
        let yTicks = ContextCurve.ticks(peak: upper, height: 189)
        let maxY = Double(yTicks.last!)
        let threshold = Double(analysis.threshold), xmax = log10(8640.0)
        let ticks = [1,10,60,360,1440,8640]
        let xLabels = ["1 分钟","10 分钟","1 小时","6 小时","1 天","6 天"]
        func x(_ s: UsageSessionSummary) -> Double { log10(min(8640, max(1, s.activeDuration/60))) }
        func radius(_ s: UsageSessionSummary) -> CGFloat { max(2.5, 13.5 * sqrt(s.amount.value(metric)/maxValue)) }
        func tip(_ s: UsageSessionSummary) -> String {
            [sessionTitle(s), s.agent.name + " · " + projectName(s.project), amount(s.amount.value(metric)) + " · " + duration(s.activeDuration),
             locale.text("%lld 次请求", s.requests), locale.text("平均 / 峰值上下文") + "  " + sessionContext(s, s.averageContext) + " / " + sessionContext(s, Double(s.peakContext))].joined(separator: "\n")
        }
        return Chart {
            RuleMark(y: .value("y", threshold)).foregroundStyle(shade(.longContext)).lineStyle(.init(lineWidth: 0.8, dash: [3,3]))
            ForEach(rows.reversed()) { s in
                let dim = analysis.cause.map { (s.byCause[$0]?.value(metric) ?? 0) < s.amount.value(metric) * 0.25 } ?? false
                PointMark(x: .value("x", x(s)), y: .value("y", s.averageContext))
                    .symbol {
                        Circle().fill(color(s.agent).opacity(dim ? 0.13 : 0.62))
                            .overlay { Circle().strokeBorder(analysis.expanded == s.id ? Color.primary : Color(nsColor: .windowBackgroundColor), lineWidth: analysis.expanded == s.id ? 1.5 : 0.8) }
                            .frame(width: radius(s)*2, height: radius(s)*2)
                    }
            }
        }.chartXScale(domain: 0...xmax, range: .plotDimension(padding: 12)).chartYScale(domain: 0...maxY)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .trailing, values: yTicks.map(Double.init)) { axis in
                AxisGridLine(); AxisValueLabel { if let y = axis.as(Double.self) { Text(context(y)).font(.system(size: 9)) } }
            }
        }
        .chartBackground { proxy in
            GeometryReader { geo in
                if let plot = proxy.plotFrame, let cutoff = proxy.position(forY: threshold) {
                    let rect = geo[plot]
                    Rectangle().fill(shade(.longContext).opacity(0.06))
                        .frame(width: rect.width, height: cutoff).position(x: rect.midX, y: rect.minY + cutoff / 2)
                }
            }.allowsHitTesting(false)
        }
        .chartOverlay { proxy in
            GeometryReader { g in
                if let f = proxy.plotFrame {
                    let rect = g[f]
                    ZStack(alignment: .topLeading) {
                        note(locale.text("平均上下文超过 %@", limit)).padding(4).allowsHitTesting(false)
                        ForEach(rows.reversed()) { s in
                            if let pos = proxy.position(for: (x: x(s), y: s.averageContext)) {
                                Button { analysis.openSession(s.id); scroll(.row(s.id)) } label: {
                                    Circle().fill(.clear).contentShape(Circle()).frame(width: max(9, radius(s)*2), height: max(9, radius(s)*2))
                                }.buttonStyle(.plain).usageHoverHelp(tip(s)).accessibilityLabel(tip(s)).position(pos)
                            }
                        }
                        ForEach(Array(ticks.enumerated()), id: \.offset) { i, tick in
                            if let px = proxy.position(forX: log10(Double(tick))) {
                                Text(locale.text(xLabels[i])).font(.system(size: 9)).foregroundStyle(.secondary)
                                    .fixedSize().position(x: min(rect.width - 13, max(16, px)), y: rect.height + 9)
                                    .allowsHitTesting(false)
                            }
                        }
                        let labels = bubbleLabels(rows, proxy: proxy, rect: rect, x: x, radius: radius)
                        ForEach(labels, id: \.0) { title, box in
                            Text(title).font(.system(size: 10, weight: .medium)).lineLimit(1)
                                .padding(.horizontal, 3).background(Color(nsColor: .controlBackgroundColor).opacity(0.92), in: Capsule())
                                .position(x: box.midX, y: box.midY).allowsHitTesting(false)
                        }
                    }.frame(width: rect.width, height: rect.height, alignment: .topLeading).offset(x: rect.minX, y: rect.minY)
                }
            }
        }.frame(height: 189).padding(.bottom, 16).accessibilityLabel(locale.text("会话时长和平均上下文"))
    }
    private func bubbleLabels(_ rows: [UsageSessionSummary], proxy: ChartProxy, rect: CGRect,
                              x: (UsageSessionSummary) -> Double, radius: (UsageSessionSummary) -> CGFloat) -> [(String, CGRect)] {
        var labels: [(String, CGRect)] = []
        let obstacles = rows.compactMap { s -> CGRect? in
            let r = radius(s) + 2
            guard r >= 7, let p = proxy.position(for: (x: x(s), y: s.averageContext)) else { return nil }
            return CGRect(x: p.x-r, y: p.y-r, width: 2*r, height: 2*r)
        }
        let strong = rows.filter { s in analysis.cause.map { (s.byCause[$0]?.value(metric) ?? 0) >= s.amount.value(metric)*0.25 } ?? true }
        for s in strong.prefix(4) {
            let full = sessionTitle(s)
            let title = full.count > 9 ? String(full.prefix(8)) + "…" : full
            guard !labels.contains(where: { $0.0 == title }), let p = proxy.position(for: (x: x(s), y: s.averageContext)) else { continue }
            let w = (title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 10)]).width + 7
            let gap = radius(s) + 3
            let candidates = [
                CGPoint(x: p.x + gap, y: p.y - 7), CGPoint(x: p.x - gap - w, y: p.y - 7),
                CGPoint(x: p.x - w / 2, y: p.y - gap - 14), CGPoint(x: p.x - w / 2, y: p.y + gap)
            ]
            for origin in candidates {
                let box = CGRect(origin: origin, size: CGSize(width: w, height: 14))
                if CGRect(origin: .zero, size: rect.size).contains(box), !obstacles.contains(where: { $0.intersects(box) }), !labels.contains(where: { $0.1.intersects(box) }) {
                    labels.append((title, box)); break
                }
            }
        }
        return labels
    }
    private var sketchWidth: CGFloat { narrow ? 56 : 84 }
    private var peakWidth: CGFloat { locale == .english ? 77 : 62 }
    private var valueWidth: CGFloat {
        guard let cause = analysis.cause else { return locale == .english ? 82 : 70 }
        let labels = [locale.text("%@部分", causeName(cause)), locale.text("占本会话 %@", "100%")]
        let font = NSFont.systemFont(ofSize: 11)
        return ceil(labels.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0) + 6
    }
    private var tableHeader: some View {
        HStack(spacing: narrow ? 5 : 9) {
            Color.clear.frame(width: 13, height: 1)
            note(locale.text("会话")).frame(maxWidth: .infinity, alignment: .leading)
            note(locale.text("上下文变化")).frame(width: sketchWidth)
            if !narrow { note(locale.text("请求")).frame(width: locale == .english ? 51 : 38, alignment: .trailing) }
            note(locale.text("峰值上下文")).frame(width: peakWidth, alignment: .trailing)
            note(analysis.cause.map { locale.text("%@部分", causeName($0)) } ?? metricName).frame(width: valueWidth, alignment: .trailing)
        }.padding(.horizontal, 4)
    }
    private func sessionRow(_ s: UsageSessionSummary, report: UsageAnalysisReport) -> some View {
        let opened = analysis.expanded == s.id
        let value = analysis.value(s)
        let shares = causeShares(s.byCause)
        let part = analysis.cause.map { locale.text("占本会话 %@", shares[$0, default: "0%"]) }
            ?? AnalysisFormat.precisePercent(value, report.totals.amount.value(metric), locale: locale)
        return VStack(alignment: .leading, spacing: 5) {
            Divider()
            Button { if opened { analysis.closeSession() } else { analysis.openSession(s.id) } } label: {
                HStack(spacing: narrow ? 5 : 9) {
                    mark(s.agent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(sessionTitle(s)).fontWeight(.semibold).lineLimit(2).help(sessionTitle(s))
                        if s.dashboardTitle == nil {
                            note(locale.text("实际用时 %@", duration(s.activeDuration)))
                        } else {
                            note(projectName(s.project) + " · " + stamp(s.start) + " · " + duration(s.activeDuration))
                        }
                        AnalysisFlow(spacing: 5) { ForEach(tags(s, shares: shares), id: \.0) { label, color in
                            HStack(spacing: 3) { Circle().fill(color).frame(width: 5, height: 5); Text(label).font(.system(size: 10)) }
                        } }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Group {
                        if s.contextRequests > 0 { ContextCurve(points: sketch(s), threshold: analysis.threshold, ink: color(s.agent), hot: shade(.longContext), rebuild: shade(.cacheRebuild), locale: locale, small: true) }
                        else { note("—") }
                    }.frame(width: sketchWidth, height: 26)
                    if !narrow { Text(s.requests.formatted()).frame(width: locale == .english ? 51 : 38, alignment: .trailing) }
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(sessionContext(s, Double(s.peakContext))); Text(locale.text("平均 %@", sessionContext(s, s.averageContext))).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }.frame(width: peakWidth, alignment: .trailing)
                    VStack(alignment: .trailing, spacing: 2) { Text(amount(value)); note(part).lineLimit(1) }.frame(width: valueWidth, alignment: .trailing)
                }.padding(.horizontal, 4).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if opened {
                if let d = analysis.detail { detail(d) }
                else { note(locale.text(analysis.detailUnavailable ? "暂时无法读取会话日志" : "正在读取会话日志…")).padding(8) }
            }
        }.background(opened ? tint : .clear).id(DashboardAnchor.row(s.id))
    }
    private func tags(_ s: UsageSessionSummary, shares: [UsageCause: String]) -> [(String, Color)] {
        var result: [(String, Color)] = []
        if s.kind == .subagent { result.append((causeName(.subagent), shade(.subagent))) }
        if s.kind == .script { result.append((locale.text("脚本任务"), .secondary)) }
        let long = s.byCause[.longContext]?.value(metric) ?? 0
        if s.kind != .subagent && long >= 0.3 * s.amount.value(metric) {
            result.append((locale.text("超长上下文 %@", shares[.longContext, default: "0%"]), shade(.longContext)))
        }
        if s.cacheRebuilds >= 3 { result.append((locale.text("缓存重建 %lld 次", s.cacheRebuilds), shade(.cacheRebuild))) }
        if s.compactions > 0 { result.append((locale.text("压缩 %lld 次", s.compactions), .secondary)) }
        if s.subagentsSpawned > 0 { result.append((locale.text("开了 %lld 个子代理", s.subagentsSpawned), .secondary)) }
        return result
    }
    private func sketch(_ s: UsageSessionSummary) -> [UsageSessionDetail.Point] {
        s.contextSketch.enumerated().map { i, n in
            var p = UsageSessionDetail.Point(); p.index = i+1; p.context = n; return p
        }
    }
    private func detail(_ d: UsageSessionDetail) -> some View {
        let s = d.summary
        let shares = causeShares(s.byCause)
        let facts = [(locale.text("时长"), AnalysisFormat.sessionDuration(s, locale: locale)), (locale.text("请求"), s.requests.formatted()),
                     (locale.text("平均 / 峰值上下文"), sessionContext(s, s.averageContext) + " / " + sessionContext(s, Double(s.peakContext))), (locale.text("模型"), modelName(s.model))]
        return VStack(alignment: .leading, spacing: 8) {
            if !d.points.isEmpty {
                ContextCurve(points: d.points, threshold: analysis.threshold, ink: color(s.agent), hot: shade(.longContext), rebuild: shade(.cacheRebuild), locale: locale, small: false, peak: s.peakContext)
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
        }.padding(8)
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
        if s.cacheRebuilds > 0 { text += locale.text("缓存重建 %lld 次，多是停下一阵后接着用；要离开较久，先写下进度，回来开新会话。", s.cacheRebuilds) }
        return text
    }
}

private struct SessionActions: View {
    let session: UsageSessionSummary, locale: AppLocale
    @State private var copied = false
    var body: some View {
        HStack {
            Button(locale.text("在访达中显示日志")) {
                if let url = session.logURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }.disabled(session.logURL == nil)
            if let command = session.resumeCommand {
                Button(locale.text(copied ? "已复制" : "复制恢复命令")) {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(command, forType: .string)
                }
            }
        }.controlSize(.small)
    }
}


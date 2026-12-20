import SwiftUI
import YUsageCore

enum AnalysisFormat {
    static func amount(_ value: Double, metric: UsageMetric, locale: AppLocale) -> String {
        if metric == .tokens { return UsageTokenFormat.compact(Int64(value.rounded()), locale: locale) }
        let digits = value == 0 || value >= 100 ? 0 : value >= 1 ? 1 : 2
        return "$" + value.formatted(.number.precision(.fractionLength(digits)).locale(locale.foundation))
    }
    static func percent(_ value: Double, _ total: Double) -> String {
        guard total > 0 else { return "—" }
        let share = 100 * value / total
        if share > 0 && share < 0.5 { return "<1%" }
        return String(Int(share.rounded())) + "%"
    }
    /// Tiny positive shares are shown separately. Apportion 100 points among the remaining categories.
    static func shareLabels(_ values: [Double]) -> [String] {
        let total = values.reduce(0, +)
        var labels = values.map { $0 > 0 ? "<1%" : "0%" }
        guard total > 0 else { return Array(repeating: "—", count: values.count) }
        let eligible = values.indices.filter { values[$0] / total >= 0.005 }
        let subtotal = eligible.reduce(0.0) { $0 + values[$1] }
        guard subtotal > 0 else { return labels }
        let exact = eligible.map { values[$0] / subtotal * 100 }
        var points = exact.map { Int($0.rounded(.down)) }
        let order = points.indices.sorted {
            let a = exact[$0] - Double(points[$0]), b = exact[$1] - Double(points[$1])
            return a == b ? $0 < $1 : a > b
        }
        for i in order.prefix(100 - points.reduce(0, +)) { points[i] += 1 }
        for (index, share) in zip(eligible, points) where share > 0 { labels[index] = "\(share)%" }
        return labels
    }

    static func precisePercent(_ value: Double, _ total: Double, locale: AppLocale) -> String {
        guard total > 0 else { return "—" }
        let share = 100 * value / total
        return share.formatted(.number.precision(.fractionLength(1)).locale(locale.foundation)) + "%"
    }
    static func duration(_ seconds: TimeInterval, locale: AppLocale) -> String {
        if seconds == 0 { return locale.text("%lld 分钟", 0) }
        if seconds < 3600 { return locale.text("%lld 分钟", max(1, Int((seconds / 60).rounded()))) }
        let days = seconds >= 86_400
        let n = (seconds / (days ? 86_400 : 3600)).formatted(.number.precision(.fractionLength(0...1)).locale(locale.foundation))
        if n == "1" { return locale.text(days ? "1 天" : "1 小时") }
        return locale.text(days ? "%@ 天" : "%@ 小时", n)
    }
    static func tokenHelp(_ description: String, missingDetails: Int, locale: AppLocale) -> String {
        guard missingDetails > 0 else { return description }
        return description + "\n" + locale.text("%lld 次请求没有分项明细，按未缓存输入算", missingDetails)
    }

    static func sessionDuration(_ session: UsageSessionSummary, locale: AppLocale) -> String {
        let active = duration(session.activeDuration, locale: locale)
        let elapsed = session.end.timeIntervalSince(session.start)
        guard elapsed > 86_400 else { return active }
        return locale.text("%@（跨 %lld 天）", active, Int(ceil(elapsed / 86_400)))
    }

    static func comparison(_ r: UsageAnalysisReport, current: Double, prior: Double?, cost: Bool, label: String, locale: AppLocale) -> String {
        guard let previous = r.query.previous else { return "" }
        if !r.indexing.isEmpty { return locale.text("读完后显示对比") }
        if let first = r.earliestRecord.values.min(), first > r.query.interval.start { return locale.text("数据不足，暂不对比") }
        guard r.previousComplete else { return locale.text("上期数据不全，暂不对比") }
        guard previous.duration > 0, let prior, prior > 0 else { return locale.text("上期没有用量") }
        func coverage(_ a: UsageAmount) -> Double { a.tokens == 0 ? 1 : Double(a.pricedTokens) / Double(a.tokens) }
        if cost, let p = r.previousTotals, abs(coverage(p.amount) - coverage(r.totals.amount)) > 0.100000001 {
            return locale.text("两段计价比例不同，不对比")
        }
        let diff = Int(((current / prior - 1) * 100).rounded())
        if diff == 0 { return locale.text("与%@持平", label) }
        return locale.text("比%@ %@ %@", label, diff > 0 ? "↑" : "↓", "\(abs(diff))%")
    }
}

extension UsageDashboard {
    static func metricTrends(_ report: UsageAnalysisReport) -> [[Double?]] {
        let first = report.query.agent.flatMap { report.earliestRecord[$0] } ?? report.earliestRecord.values.min()
        var series = Array(repeating: [Double?](), count: 4)
        for bucket in report.buckets {
            let sum = bucket.byAgent.values.reduce(UsageAmount(), +)
            let days = report.query.unit == .week ? 7 : 1
            let end = report.query.calendar.date(byAdding: .day, value: days, to: bucket.start)!
            let observed = first.map { $0 < end } != false && (!bucket.byAgent.isEmpty || bucket.sessions > 0 || bucket.contextRequests > 0)
            let priced = sum.pricedTokens > 0 || sum.cost > 0
            series[0].append(observed && priced ? sum.cost : nil)
            series[1].append(observed ? Double(sum.tokens) : nil)
            series[2].append(observed ? Double(bucket.sessions) : nil)
            series[3].append(observed && bucket.contextRequests > 0 ? bucket.averageContext : nil)
        }
        return series
    }

    func metrics(_ r: UsageAnalysisReport) -> some View {
        let keys = ["等价 API 费用", "Token", "会话", "平均上下文"]
        let t = r.totals, p = r.previousTotals
        let values = [t.amount.cost, Double(t.amount.tokens), Double(t.sessions), t.averageContext]
        let prior = [p?.amount.cost, p.map { Double($0.amount.tokens) }, p.map { Double($0.sessions) }, p.flatMap { $0.contextRequests > 0 ? $0.averageContext : nil }]
        let unpriced = t.amount.tokens > 0 && t.amount.pricedTokens == 0 && t.amount.cost == 0
        let formatted = [unpriced ? locale.text("无标价") : "≈ " + amount(values[0], as: .cost), amount(values[1], as: .tokens), (r.indexing.isEmpty || analysis.indexIssue != nil) ? t.sessions.formatted() : locale.text("统计中"), t.contextRequests > 0 ? context(t.averageContext) : "—"]
        let longSessions = analysis.sessionCount(for: .longContext)
        let explanations = [t.amount.tokens == 0 ? locale.text("暂无可计价用量") : locale.text("已计价 %@ 的用量", pct(Double(t.amount.pricedTokens), Double(t.amount.tokens))),
                            t.amount.tokens == 0 ? locale.text("缓存读取 —") : locale.text("缓存读取占 %@", AnalysisFormat.precisePercent(Double(t.tokenTypes.cacheRead.tokens), Double(t.amount.tokens), locale: locale)),
                            longSessions == 1 ? locale.text("1 个会话有超长上下文") : locale.text("%lld 个会话有超长上下文", longSessions),
                            locale.text("每次请求平均带的上下文")]
        let tokenHelp = AnalysisFormat.tokenHelp(explanations[1], missingDetails: t.requestsWithoutDetails, locale: locale)
        let trends = Self.metricTrends(r)
        let cols = narrow ? 2 : 4
        return Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 12) {
            ForEach(0..<(4/cols), id: \.self) { row in
                GridRow {
                    ForEach(0..<cols, id: \.self) { col in
                        let i = row * cols + col
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 4) {
                                note(locale.text(keys[i]))
                                if (i == 0 && metric == .cost) || (i == 1 && metric == .tokens) {
                                    Circle().fill(Color.accentColor).frame(width: 5, height: 5)
                                }
                            }
                            Text(formatted[i]).font(.system(size: 24, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.72)
                            note(i == 3 && t.contextRequests == 0 ? "" : i == 0 && unpriced ? locale.text("所选模型没有公开标价") : analysis.indexIssue != nil ? locale.text("数据不足，暂不对比") : AnalysisFormat.comparison(r, current: values[i], prior: prior[i], cost: i == 0, label: locale.text((analysis.reportPeriod ?? analysis.period).comparison), locale: locale))
                            if i == 2 && longSessions > 0 { link(explanations[i]) { jump(.longContext) } }
                            else { note(explanations[i]) }
                            Spacer(minLength: 0)
                            let series = trends[i]
                            UsageSparkline(values: series, ceiling: series.compactMap { $0 }.max() ?? 1, ink: .accentColor)
                                .frame(height: 26).accessibilityLabel(locale.text(keys[i]))
                        }
                        .dashboardCard(metric: true)
                        .frame(width: (width - CGFloat(cols - 1) * 12) / CGFloat(cols), alignment: .leading)
                        .help(i == 0 ? locale.text("没有标价的模型不计入") : i == 3 ? locale.text("每次请求发给模型的上下文长度，按请求次数平均") : i == 1 ? tokenHelp : explanations[i])
                    }
                }
            }
        }
    }

    func findings(_ r: DashboardReport) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            heading("发现与建议", locale.text("按影响从大到小"))
            coverageNote(r)
            if analysis.indexIssue != nil { note(locale.text("日志未读全，暂不提供建议。")) }
            else if !r.indexing.isEmpty { note(locale.text("正在读取本机日志，读完后再给建议，现在的数字还不全。")) }
            else if r.amount.tokens == 0 { note(locale.text("这段时间没有用量。")) }
            else {
                let cards = analysis.insights
                let shares = Self.causeShares(r.causes, metric: metric)
                let cols = columnWidth < 600 ? 1 : 2
                ForEach(0..<((cards.count + cols - 1) / cols), id: \.self) { row in
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(0..<cols, id: \.self) { col in
                            let i = row * cols + col
                            if i < cards.count { card(cards[i], shares: shares).frame(width: (columnWidth - CGFloat(cols-1)*12)/CGFloat(cols), alignment: .leading) }
                        }
                    }.fixedSize(horizontal: false, vertical: true)
                }
                if r.activeDays == 2 { note(locale.text("只有两天数据，建议仅供参考。")) }
            }
        }
    }
    private func card(_ insight: UsageInsight, shares: [UsageCause: String]) -> some View {
        let title: String, body: String, foot: String, action: String, icon: String, ink: Color
        let perform: () -> Void
        func sessionLink(_ n: Int) -> String {
            n == 1 ? locale.text("看 1 个会话 ›") : locale.text("看 %lld 个会话 ›", n)
        }
        func estimate(_ a: UsageAmount) -> String { locale.text(metric == .cost ? "折算约 %@" : "%@ Token", amount(a.value(metric))) }
        switch insight.kind {
        case let .longContext(_, a, sessions):
            title = locale.text(metric == .cost ? "超长上下文占费用的 %@" : "超长上下文占 Token 的 %@", shares[.longContext, default: "0%"])
            body = locale.text("上下文越长，每次请求要重读的内容越多，越往后越贵。涨到 %@ 左右时让 agent 压缩上下文（Claude Code、Codex 里是 /compact），或者把进度写进文档后开新会话。", limit)
            foot = estimate(a); action = sessions > 0 ? sessionLink(sessions) : ""; perform = { jump(.longContext) }
            icon = "exclamationmark.triangle"; ink = shade(.longContext)
        case .contextUnderControl:
            title = locale.text("上下文控制得不错")
            body = locale.text(metric == .cost ? "超长上下文仅占费用的 %@。" : "超长上下文仅占 Token 的 %@。", shares[.longContext, default: "0%"])
            foot = ""; action = ""; perform = {}; icon = "checkmark.circle"; ink = .green
        case let .subagents(_, a, _, median, short):
            title = locale.text("子代理占 %@", shares[.subagent, default: "0%"])
            body = locale.text("每个子代理开局就要读约 %@ 上下文（本机中位数）。几次请求就结束的小活不值得单开；主会话已经很长时，交给子代理反而更省。", context(Double(median)))
            foot = short > 0 ? locale.text("其中 %lld 个不到 15 次请求就结束", short) : estimate(a)
            action = locale.text("看 %lld 个子代理 ›", analysis.sessionCount(for: .subagent)); perform = { jump(.subagent) }
            icon = "arrow.triangle.branch"; ink = shade(.subagent)
        case let .cacheRebuilds(n, _, a, _):
            title = locale.text(metric == .cost ? "缓存重建 %lld 次，占费用 %@" : "缓存重建 %lld 次，占 Token %@", n, shares[.cacheRebuild, default: "0%"])
            body = locale.text(analysis.claudeOwnsMostRebuilds
                ? "停下一阵再接着用（Claude Code 默认 5 分钟），缓存就过期了，整段上下文要重新写入；中途换模型也一样。要离开较久，先把进度写下来，回来开新会话。"
                : "停下一阵再接着用，缓存就过期了，整段上下文要重新写入；中途换模型也一样。要离开较久，先把进度写下来，回来开新会话。")
            foot = estimate(a); action = sessionLink(analysis.sessionCount(for: .cacheRebuild)); perform = { jump(.cacheRebuild) }
            icon = "arrow.clockwise"; ink = shade(.cacheRebuild)
        case let .longestSession(s):
            let active = duration(s.activeDuration)
            title = locale.text("用时最长的会话：累计 %@", active)
            body = locale.text("「%@」从 %@ 开始，累计用了 %@（不算停下超过 30 分钟的时间），%lld 次请求，平均上下文 %@。换了任务就开新会话，上下文从头算。", sessionTitle(s), stamp(s.start), active, s.requests, sessionContext(s, s.averageContext))
            foot = estimate(s.amount); action = locale.text("打开这个会话 ›")
            perform = { analysis.openSession(s.id); scroll(splitSessions ? .sessions : .detail) }; icon = "clock"; ink = .accentColor
        case let .quotaTight(agent, period, n, hits, wait, spare, peak):
            let group = analysis.quotaSummaries.first { $0.agent == agent && $0.period == period }
            let unit = group.map(quotaUnit) ?? locale.text("个完整周期")
            title = locale.text("%@ %@近 %lld %@用满 %lld 次", agent.name, locale.period(period), n, unit, hits)
            var text = wait.map { locale.text("用满后平均要等 %@才恢复。", duration($0)) } ?? ""
            if let spare, let peak { text += locale.text("同期 %@ 的%@最高只用到 %@，重活可以多分给它。", spare.name, locale.period(period), pct(peak, 100)) }
            body = text
            foot = group?.recent.last.map { locale.text("截至 %@，不随筛选变化", day($0.end)) } ?? ""
            action = locale.text("看额度周期 ›")
            perform = { scroll(.quota) }; icon = "gauge.with.dots.needle.67percent"; ink = .accentColor
        }
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: icon).foregroundStyle(ink).font(.system(size: 14, weight: .medium)).frame(width: 16)
                Text(title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).help(title)
            }
            Text(body).font(.system(size: 11.5)).foregroundStyle(.secondary)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true).help(body).padding(.leading, 21)
            HStack(spacing: 5) {
                if !foot.isEmpty { Text(foot).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1) }
                Spacer(minLength: 0)
                if !action.isEmpty { link(action, perform).fixedSize() }
            }.padding(.leading, 21)
        }
    }
}

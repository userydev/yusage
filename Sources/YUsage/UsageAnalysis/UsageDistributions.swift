import SwiftUI
import YUsageCore

struct AgentRingBreakdown {
    let visible: [UsageAgentShare]
    let alternatives: [UsageAgentShare]

    init(_ rows: [UsageAgentShare], agent: Agent?, model: String?, metric: UsageMetric) {
        visible = rows.compactMap { row -> UsageAgentShare? in
            guard agent == nil || row.agent == agent else { return nil }
            var group = row
            group.models = row.models.filter { (model == nil || $0.model == model) && $0.amount.value(metric) > 0 }
            guard !group.models.isEmpty else { return nil }
            group.amount = group.models.reduce(UsageAmount()) { $0 + $1.amount }
            return group
        }.sorted { $0.amount.value(metric) > $1.amount.value(metric) }
        let included = Set(visible.map(\.agent))
        alternatives = rows.filter { row in
            (agent != nil || model != nil) && !included.contains(row.agent) && row.agent != agent
                && (row.amount.tokens > 0 || row.models.contains { $0.amount.tokens > 0 })
        }
    }
}

extension UsageDashboard {
    func agents(_ r: DashboardReport) -> some View {
        let breakdown = AgentRingBreakdown(r.agents, agent: r.agent, model: r.model, metric: metric)
        let sorted = breakdown.visible
        let total = sorted.reduce(0) { $0 + $1.amount.value(metric) }
        let agentShares = AnalysisFormat.shareLabels(sorted.map { $0.amount.value(metric) })
        let modelRows = sorted.flatMap { $0.models }
        let modelShares = Dictionary(uniqueKeysWithValues: zip(modelRows, AnalysisFormat.shareLabels(modelRows.map { $0.amount.value(metric) })).map {
            ($0.0.agent.rawValue + "/" + $0.0.model, $0.1)
        })
        let inner = sorted.map { a in
            RingSlice(id: a.agent.rawValue, value: a.amount.value(metric), color: color(a.agent),
                      hint: a.agent.name + " · " + amount(a.amount.value(metric)) + "\n" + locale.list(a.models.map { modelName($0.model) }),
                      select: { analysis.agent = analysis.agent == a.agent ? nil : a.agent })
        }
        func models(_ a: UsageAgentShare) -> [RingSlice] {
            a.models.filter { $0.amount.value(metric) > 0 }.sorted { $0.amount.value(metric) > $1.amount.value(metric) }
                .enumerated().map { i, m in
                    let id = a.agent.rawValue + "/" + m.model
                    return RingSlice(id: id, value: m.amount.value(metric), color: color(a.agent).opacity([1,0.62,0.4,0.26][min(i,3)]),
                              hint: modelName(m.model) + " · " + amount(m.amount.value(metric)) + " · " + modelShares[id, default: "0%"],
                              select: { analysis.model = analysis.model == m.model ? nil : m.model })
                }
        }
        return VStack(alignment: .leading, spacing: 9) {
            heading("Agent 和模型", locale.text("内圈 Agent，外圈模型"))
            if sorted.isEmpty { note(locale.text(metric == .cost ? "没有能计价的用量。" : "没有用量。")) }
            else {
                let stacked = columnWidth < 112 + 16 + 150
                let arrangement = stacked ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 16))
                arrangement {
                    ZStack {
                        AnalysisRing(slices: sorted.flatMap(models), inner: 0.79, outer: 1, label: locale.text("模型"))
                        AnalysisRing(slices: inner, inner: 0.52, outer: 0.77, label: "Agent")
                    }.frame(width: 112, height: 112)
                    let columns = max(1, Int((columnWidth - (stacked ? 0 : 128) + 16) / 186))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .topLeading), count: columns), spacing: 9) {
                        ForEach(Array(sorted.enumerated()), id: \.element.agent) { i, a in
                            VStack(alignment: .leading, spacing: 5) {
                                DashboardButton(action: inner[i].select) {
                                    HStack(spacing: 4) { mark(a.agent); Text(a.agent.name).fontWeight(.semibold); Spacer(minLength: 2); Text(agentShares[i]) }.contentShape(Rectangle())
                                }.buttonStyle(.plain).help(inner[i].hint)
                                ForEach(Array(models(a).prefix(2)).filter { $0.value / total >= 0.01 }) { m in
                                    DashboardButton(action: m.select) {
                                        HStack(spacing: 4) {
                                            swatch(m.color)
                                            Text(modelName(String(m.id.dropFirst(a.agent.rawValue.count+1)))).lineLimit(1).minimumScaleFactor(0.8)
                                            Spacer(minLength: 1); Text(modelShares[m.id, default: "0%"])
                                        }.font(.system(size: 11)).contentShape(Rectangle())
                                    }.buttonStyle(.plain).padding(.leading, 7).help(m.hint)
                                }
                            }
                        }
                    }
                }
            }
            if !breakdown.alternatives.isEmpty {
                AnalysisFlow(spacing: 12) {
                    ForEach(breakdown.alternatives, id: \.agent) { other in
                        DashboardButton {
                            if other.amount.tokens == 0 { analysis.model = nil }
                            analysis.agent = other.agent
                        } label: {
                            HStack(spacing: 4) { mark(other.agent); Text(other.agent.name) }
                        }.buttonStyle(.plain).foregroundStyle(.secondary).opacity(0.8)
                    }
                }
            }
            if let names = unpriced(r) { note(locale.text("%@ 没有公开标价，不计入费用。", names)) }
        }
    }
    func rhythm(_ r: DashboardReport) -> some View {
        let full = (0..<7).map { w in (0..<24).map { h in
            r.rhythm.indices.contains(w) && r.rhythm[w].indices.contains(h) ? r.rhythm[w][h].value(metric) : 0
        } }
        let short = r.activeDays <= 2
        let grid = short ? [(0..<24).map { h in full.reduce(0) { $0 + $1[h] } }] : full
        let values = grid.flatMap { $0 }
        let scale = UsageHeatScale(values)
        let weekday = ["周一","周二","周三","周四","周五","周六","周日"].map { locale.text($0) }
        let cell = max(1, (columnWidth - (short ? 0 : 26))/24)
        let rowHeight: CGFloat = 16
        let markSize = max(1, min(cell, rowHeight) - 2)
        let best = values.firstIndex(of: values.max() ?? 0) ?? 0, hour = best % 24
        var facts: [String] = []
        if short && r.activeDays > 0 { facts.append(locale.text("只有 %lld 天数据，先按小时看", r.activeDays)) }
        if values.contains(where: { $0 > 0 }) {
            facts.append(locale.text("最忙 %@%lld–%lld 点", short ? "" : weekday[best/24] + " ", hour, hour+1))
        }
        if !short {
            let total = values.reduce(0, +)
            facts.append(locale.text("0–6 点占 %@", pct(full.reduce(0) { $0 + $1.prefix(6).reduce(0,+) }, total)))
            facts.append(locale.text("周末占 %@", pct(full.suffix(2).flatMap { $0 }.reduce(0,+), total)))
        }
        let summary = Text(facts.joined(separator: "   ")).font(.system(size: 10.5)).foregroundStyle(.secondary)
        let title = heading("什么时候用").fixedSize()
        let legend = Group { if r.activeDays > 0 { heatLegend(levels: 0...5) } }
        return VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    title
                    summary.fixedSize()
                    Spacer(minLength: 0)
                    legend
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack { title; Spacer(minLength: 4); legend }
                    summary.fixedSize(horizontal: false, vertical: true)
                }
            }
            if r.activeDays == 0 {
                note(locale.text("这段时间没有用量。"))
            } else {
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    if !short {
                        GridRow {
                            Color.clear.frame(width: 26, height: 1)
                            ForEach(0..<24) { h in Text(h % 3 == 0 ? String(h) : "").font(.system(size: 8)).frame(width: cell) }
                        }
                    }
                    ForEach(grid.indices, id: \.self) { w in
                        GridRow {
                            if !short { Text(weekday[w]).font(.system(size: 9)).foregroundStyle(.secondary).frame(width: 26, alignment: .leading) }
                            ForEach(0..<24) { h in
                                let v = grid[w][h], level = scale.level(v)
                                let tip = (short ? "" : weekday[w] + " ") + "\(h):00–\(h+1):00 · " + amount(v)
                                PixelMark(shape: shape, color: heatColor(level), size: markSize)
                                    .frame(width: cell, height: rowHeight)
                                    .contentShape(Rectangle())
                                    .usageHoverHelp(tip)
                                    .accessibilityLabel(tip)
                            }
                        }
                    }
                    if short {
                        GridRow {
                            ForEach(0..<24) { h in
                                Color.clear.frame(width: cell, height: rowHeight)
                                    .overlay {
                                        if h.isMultiple(of: 3) {
                                            Text(locale.text("%lld 点", h)).font(.system(size: 9)).foregroundStyle(.secondary).fixedSize()
                                        }
                                    }
                            }
                        }
                    }
                }.accessibilityLabel(locale.text("什么时候用"))
            }
        }
    }
    var quotas: some View {
        let groups = analysis.quotaSummaries.filter { analysis.dashboard.agent == nil || analysis.dashboard.agent == $0.agent }
        let enough = groups.contains { $0.completed.count >= 2 }
        let start = groups.compactMap(\.start).min()
        return VStack(alignment: .leading, spacing: 9) {
            heading("额度周期", enough ? locale.text("最近 8 个周期，虚线是上限，红色是用满") : "")
            if let error = analysis.cycleError { note(locale.text("额度读取失败")).help(error) }
            else if groups.allSatisfy({ $0.completed.isEmpty }) {
                note(locale.text("记录不足"))
                note(start.map { locale.text("从 %@ 开始记录每个额度周期最高用到多少、有没有用满。", day($0)) } ?? locale.text(groups.isEmpty ? "从今天开始记录每个额度周期最高用到多少、有没有用满。" : "正在记录每个额度周期最高用到多少、有没有用满。"))
                note(locale.text("满两个完整周期后，这里会显示每个 Agent 的额度是偏紧、合适还是富余。"))
            } else {
                let columns = max(1, Int((columnWidth + 12) / 442))
                let itemWidth = (columnWidth - CGFloat(columns - 1) * 12) / CGFloat(columns)
                Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 8) {
                    ForEach(0..<((groups.count + columns - 1) / columns), id: \.self) { row in
                        GridRow {
                            ForEach(0..<columns, id: \.self) { col in
                                let i = row * columns + col
                                if i < groups.count {
                                    quotaRow(groups[i], explainLimitedRow: enough).frame(width: itemWidth, alignment: .leading)
                                }
                            }
                        }
                    }
                }
                if !enough {
                    note(locale.text("满两个完整周期后，这里会显示每个 Agent 的额度是偏紧、合适还是富余。"))
                }
                if let start { note(locale.text("不随上面的时间范围变化。%@起记录，只含 YUsage 运行时读到的额度。", day(start))) }
            }
        }
    }
    func quotaUnit(_ group: QuotaCycleSummary) -> String {
        guard group.usesCalendarUnit(at: analysis.clock()) else { return locale.text("个完整周期") }
        return locale.text(group.period == .month ? "个完整月" : "个完整周")
    }
    private func quotaRow(_ group: QuotaCycleSummary, explainLimitedRow: Bool) -> some View {
        let a = group.agent, shown = group.shown, last = group.recent, hits = group.hits
        let low = last.reduce(0) { $0+$1.peakUsedPercent } / Double(max(1,last.count)) < 40
        let status = last.count < 2 ? "记录不足" : hits.count >= 2 ? "偏紧" : low ? "富余" : "合适"
        let period = group.period
        let unit = quotaUnit(group)
        var message: String
        if last.count >= 2, let end = last.last?.end {
            let window = locale.text("近 %lld %@（截至 %@）", last.count, unit, day(end))
            message = hits.isEmpty ? locale.text("%@最高 %@", window, pct(last.map(\.peakUsedPercent).max() ?? 0, 100)) :
                locale.text("%@用满 %lld 次", window, hits.count)
            if let wait = group.averageWait { message += locale.text("，平均等 %@后恢复", duration(wait)) }
        } else if let end = last.last?.end {
            message = locale.text("已记录 1 个完整周期（截至 %@）", day(end))
        } else {
            message = locale.text("已记录 %lld 个完整周期", 0)
        }
        if group.shortHits > 0 { message += locale.text(" · 5 小时额度用满 %lld 次", group.shortHits) }
        if last.count < 2 && explainLimitedRow { message += locale.text("。满两个完整周期后给出判断。") }
        let stateColor: Color
        switch status {
        case "偏紧": stateColor = scheme == .dark ? Color(red: 1, green: 0.41, blue: 0.38) : Color(red: 0.84, green: 0, blue: 0.08)
        case "富余": stateColor = scheme == .dark ? Color(red: 0.36, green: 0.84, blue: 0.60) : Color(red: 0.12, green: 0.48, blue: 0.30)
        case "记录不足": stateColor = .secondary
        default: stateColor = .primary
        }
        let layout = columnWidth < 430 ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            HStack(spacing: 5) {
                HStack(spacing: 4) {
                    mark(a)
                    let name = Text(a.name).fontWeight(.medium).fixedSize()
                    let cadence = Text(locale.period(period)).font(.system(size: 10)).foregroundStyle(.secondary).fixedSize()
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 4) { name; cadence }
                        VStack(alignment: .leading, spacing: 1) { name; cadence }
                    }
                }.frame(width: 122, alignment: .leading)
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(0..<(8-shown.count), id: \.self) { _ in Color.secondary.opacity(0.18).frame(width: 10,height: 1) }
                    ForEach(shown, id: \.end) { c in
                        let ink = c.current ? color(a) : c.peakUsedPercent >= 99.5 ? .red : color(a).opacity(0.65)
                        RoundedRectangle(cornerRadius: 1).fill(c.current ? Color.clear : ink)
                            .overlay { if c.current { RoundedRectangle(cornerRadius: 1).strokeBorder(ink,lineWidth: 1) } }
                            .frame(width: 10,height: max(2,min(24,c.peakUsedPercent*0.24)))
                            .help((c.current ? locale.text("本周期进行中") : day(c.end)) + " · " + pct(c.peakUsedPercent,100))
                    }
                }.frame(height: 24, alignment: .bottom)
                .overlay(alignment: .top) { Path { p in p.move(to: .zero); p.addLine(to: CGPoint(x: 94,y: 0)) }.stroke(.secondary,style: .init(lineWidth: 0.7,dash: [2,2])).frame(height: 1) }
            }
            (Text(locale.text(status)).foregroundColor(stateColor).bold() + Text(" · " + message))
                .font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Lay out descending positive weights in strips, minimizing the worst aspect ratio.
func projectRects(weights: [Double], size: CGSize) -> [CGRect] {
    let total = weights.reduce(0,+)
    guard total > 0, size.width > 0, size.height > 0 else { return Array(repeating: .zero,count: weights.count) }
    let areas = weights.map { $0 / total * size.width * size.height }
    var result: [CGRect] = [], remaining = CGRect(origin: .zero,size: size), i = 0
    func worst(_ strip: ArraySlice<Double>, _ side: Double) -> Double {
        let sum = strip.reduce(0,+), square = side * side
        return max(square * (strip.first ?? 0) / (sum*sum), sum*sum / (square * (strip.last ?? 1)))
    }
    while i < areas.count {
        let vertical = remaining.width >= remaining.height, side = vertical ? remaining.height : remaining.width
        var end = i+1
        while end < areas.count && worst(areas[i...end],side) <= worst(areas[i..<end],side) { end += 1 }
        let thickness = areas[i..<end].reduce(0,+)/side
        var along = vertical ? remaining.minY : remaining.minX
        for a in areas[i..<end] {
            let length = a / thickness
            result.append(vertical ? CGRect(x: remaining.minX,y: along,width: thickness,height: length) : CGRect(x: along,y: remaining.minY,width: length,height: thickness))
            along += length
        }
        remaining = remaining.divided(atDistance: thickness, from: vertical ? .minXEdge : .minYEdge).remainder
        i = end
    }
    return result
}

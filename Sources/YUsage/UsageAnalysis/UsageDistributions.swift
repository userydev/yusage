import SwiftUI
import YUsageCore

extension UsageDashboard {
    func agents(_ r: UsageAnalysisReport) -> some View {
        let sorted = r.agents.filter { $0.amount.value(metric) > 0 }.sorted { $0.amount.value(metric) > $1.amount.value(metric) }
        let total = r.totals.amount.value(metric)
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
                HStack(alignment: .top, spacing: 9) {
                    ZStack {
                        AnalysisRing(slices: sorted.flatMap(models), inner: 0.79, outer: 1, label: locale.text("模型"))
                        AnalysisRing(slices: inner, inner: 0.52, outer: 0.77, label: "Agent")
                    }.frame(width: 112, height: 112)
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(sorted.enumerated()), id: \.element.agent) { i, a in
                            Button(action: inner[i].select) {
                                HStack(spacing: 4) { mark(a.agent); Text(a.agent.name).fontWeight(.semibold); Spacer(minLength: 2); Text(agentShares[i]) }.contentShape(Rectangle())
                            }.buttonStyle(.plain).help(inner[i].hint)
                            ForEach(Array(models(a).prefix(2)).filter { $0.value / total >= 0.01 }) { m in
                                Button(action: m.select) {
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
                if let names = unpriced(r) { note(locale.text("%@ 没有公开标价，不计入费用。", names)) }
            }
        }
    }
    private struct Tile {
        let label: String, share: UsageProjectShare
        var shortLabel: String? = nil
    }
    private func tiles(_ r: UsageAnalysisReport) -> [Tile] {
        let sorted = r.projects.filter { $0.amount.value(metric) > 0 }.sorted { $0.amount.value(metric) > $1.amount.value(metric) }
        let named = sorted.filter { $0.project != nil }
        var list = named.prefix(6).map { Tile(label: projectName($0.project), share: $0) }
        if named.count > 6 {
            var rest = UsageProjectShare()
            for p in named.dropFirst(6) {
                rest.amount += p.amount; rest.sessions += p.sessions
                for (agent,a) in p.byAgent { rest.byAgent[agent,default: UsageAmount()] += a }
            }
            list.append(Tile(label: locale.text("其他 %lld 个项目", named.count-6), share: rest, shortLabel: locale.text("其他 %lld 项", named.count-6)))
        }
        if let p = sorted.first(where: { $0.project == nil }) { list.append(Tile(label: projectName(nil), share: p)) }
        return list.sorted { $0.share.amount.value(metric) > $1.share.amount.value(metric) }
    }
    func projects(_ r: UsageAnalysisReport) -> some View {
        let list = tiles(r)
        let shares = AnalysisFormat.shareLabels(list.map { $0.share.amount.value(metric) })
        return VStack(alignment: .leading, spacing: 9) {
            heading("项目", locale.text("同仓库的工作树合并，缺少目录的会话归入「未关联项目」"))
            if list.isEmpty { note(locale.text("没有用量。")) }
            else {
                GeometryReader { geo in
                    let boxes = projectRects(weights: list.map { $0.share.amount.value(metric) }, size: geo.size)
                    ZStack(alignment: .topLeading) {
                        ForEach(list.indices, id: \.self) { i in
                            let tile = list[i], p = tile.share, rect = boxes[i].insetBy(dx: 1, dy: 1)
                            let v = p.amount.value(metric), second = amount(v) + " · " + shares[i]
                            let agents = Agent.allCases.filter { (p.byAgent[$0]?.value(metric) ?? 0) > 0 }
                            let mix = AnalysisFormat.shareLabels(agents.map { p.byAgent[$0]?.value(metric) ?? 0 })
                            let breakdown = zip(agents, mix).map { "\($0.name) \($1)" }.joined(separator: " · ")
                            let tip = [tile.label, second, locale.text("%lld 个会话",p.sessions), breakdown,
                                       p.project == nil && tile.shortLabel == nil ? locale.text("这些 Agent 的日志里没有项目目录") : ""].filter { !$0.isEmpty }.joined(separator: "\n")
                            Button {
                                guard tile.shortLabel == nil else { return }
                                let key = p.project ?? ""
                                analysis.project = analysis.project == key ? nil : key
                            } label: {
                                ZStack(alignment: .topLeading) {
                                    RoundedRectangle(cornerRadius: 3).fill(tint)
                                    VStack(alignment: .leading, spacing: 3) {
                                        if rect.width > 52 && rect.height > 26 {
                                            if let shortLabel = tile.shortLabel {
                                                ViewThatFits(in: .horizontal) {
                                                    Text(tile.label).fixedSize()
                                                    Text(shortLabel).minimumScaleFactor(0.75)
                                                }.fontWeight(.semibold).lineLimit(1)
                                            } else {
                                                Text(tile.label).fontWeight(.semibold).lineLimit(1).truncationMode(.tail)
                                            }
                                        }
                                        if rect.width > 64 && rect.height > 36 { note(second).lineLimit(1).minimumScaleFactor(0.75) }
                                    }.padding(5)
                                    HStack(spacing: 0) {
                                        ForEach(Agent.allCases) { a in
                                            if let part = p.byAgent[a], part.value(metric) > 0 {
                                                color(a).frame(width: max(0,rect.width)*part.value(metric)/max(v,0.000001))
                                            }
                                        }
                                    }.frame(height: 4).frame(maxHeight: .infinity, alignment: .bottom)
                                }.frame(width: max(0, rect.width), height: max(0, rect.height)).clipped().contentShape(Rectangle())
                            }.buttonStyle(.plain).focusable(tile.shortLabel == nil).usageHoverHelp(tip).accessibilityLabel(tip)
                            .offset(x: rect.minX, y: rect.minY)
                        }
                    }
                }.frame(height: 236).accessibilityLabel(locale.text("项目"))
            }
        }
    }
    func rhythm(_ r: UsageAnalysisReport) -> some View {
        let full = (0..<7).map { w in (0..<24).map { h in
            r.rhythm.indices.contains(w) && r.rhythm[w].indices.contains(h) ? r.rhythm[w][h].value(metric) : 0
        } }
        let short = r.totals.activeDays <= 2
        let grid = short ? [(0..<24).map { h in full.reduce(0) { $0 + $1[h] } }] : full
        let values = grid.flatMap { $0 }, nz = values.filter { $0 > 0 }.sorted()
        let cuts = [0.2,0.4,0.6,0.8].map { q in nz.isEmpty ? 1 : nz[min(nz.count-1,Int(Double(nz.count)*q))] }
        let weekday = ["周一","周二","周三","周四","周五","周六","周日"].map { locale.text($0) }
        let cell = min(16, (columnWidth - (short ? 0 : 26))/24)
        let best = values.firstIndex(of: values.max() ?? 0) ?? 0, hour = best % 24
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                heading("什么时候用"); Spacer()
                if r.totals.activeDays > 0 {
                    HStack(spacing: 3) { note(locale.text("少")); ForEach(0..<6) { n in PixelMark(shape: shape, color: heatColor(n), size: 8) }; note(locale.text("多")) }
                }
            }
            if r.totals.activeDays == 0 {
                note(locale.text("这段时间没有用量。"))
            } else {
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    if !short {
                        GridRow {
                            Color.clear.frame(width: 26, height: 1)
                            ForEach(0..<24) { h in Text(h % 6 == 0 ? String(h) : "").font(.system(size: 8)).frame(width: cell) }
                        }
                    }
                    ForEach(grid.indices, id: \.self) { w in
                        GridRow {
                            if !short { Text(weekday[w]).font(.system(size: 9)).foregroundStyle(.secondary).frame(width: 26, alignment: .leading) }
                            ForEach(0..<24) { h in
                                let v = grid[w][h], level = v == 0 ? 0 : 1 + cuts.filter { v > $0 }.count
                                let tip = (short ? "" : weekday[w] + " ") + "\(h):00–\(h+1):00 · " + amount(v)
                                PixelMark(shape: shape, color: heatColor(level), size: max(2,cell-2)).frame(width: cell,height: cell).usageHoverHelp(tip).accessibilityLabel(tip)
                            }
                        }
                    }
                }.accessibilityLabel(locale.text("什么时候用"))
                if short {
                    HStack {
                        ForEach([0, 6, 12, 18, 23], id: \.self) { h in
                            if h > 0 { Spacer(minLength: 0) }
                            note(locale.text("%lld 点", h))
                        }
                    }.frame(width: 24 * cell)
                }
                AnalysisFlow(spacing: 8) {
                    if short { note(locale.text("只有 %lld 天数据，先按小时看", r.totals.activeDays)) }
                    if !nz.isEmpty { note(locale.text("最忙 %@%lld–%lld 点", short ? "" : weekday[best/24] + " ", hour, hour+1)) }
                    if !short {
                        note(locale.text("0–6 点占 %@", pct(full.reduce(0) { $0 + $1.prefix(6).reduce(0,+) }, values.reduce(0,+))))
                        note(locale.text("周末占 %@", pct(full.suffix(2).flatMap { $0 }.reduce(0,+), values.reduce(0,+))))
                    }
                }
            }
        }
    }
    var quotas: some View {
        let records = analysis.cycles.filter { analysis.agent == nil || analysis.agent == $0.agent }
        let periods = records.filter { $0.period != .fiveHours }
        let enough = Agent.allCases.contains { a in periods.filter { $0.agent == a && !$0.current }.count >= 2 }
        let start = analysis.cycles.compactMap(\.start).min() ?? analysis.cycles.map(\.end).min()
        return VStack(alignment: .leading, spacing: 9) {
            heading("额度周期", enough ? locale.text("最近 8 个周期，虚线是上限，红色是用满") : "")
            if let error = analysis.cycleError { note(locale.text("额度读取失败")).help(error) }
            else if !enough {
                note(start.map { locale.text("从 %@ 开始记录每个额度周期最高用到多少、有没有用满。", day($0)) } ?? locale.text("从今天开始记录每个额度周期最高用到多少、有没有用满。"))
                note(locale.text("满两个完整周期后，这里会显示每个 Agent 的额度是偏紧、合适还是富余。"))
            } else {
                ForEach(Agent.allCases) { a in
                    let cycles = periods.filter { $0.agent == a }.sorted { $0.end < $1.end }
                    if !cycles.isEmpty { quotaRow(a, cycles: cycles, records: records) }
                }
                if let start { note(locale.text("不随上面的时间范围变化。%@起记录，只含 YUsage 运行时读到的额度。", day(start))) }
            }
        }
    }
    private func quotaRow(_ a: Agent, cycles: [QuotaCycleRecord], records: [QuotaCycleRecord]) -> some View {
        let shown = cycles.suffix(8), last = Array(cycles.filter { !$0.current }.suffix(4))
        let hits = last.filter { $0.reachedLimitAt != nil || $0.peakUsedPercent >= 99.5 }
        let low = last.reduce(0) { $0+$1.peakUsedPercent } / Double(max(1,last.count)) < 40
        let status = last.count < 2 ? "记录不足" : hits.count >= 2 ? "偏紧" : low ? "富余" : "合适"
        let period = cycles.last?.period ?? .week
        let unit = locale.text(period == .month ? "个月" : "周")
        var message = last.count < 2 ? locale.text("已记录 %lld 个完整周期", last.count) :
            hits.isEmpty ? locale.text("近 %lld %@最高 %@", last.count, unit, pct(last.map(\.peakUsedPercent).max() ?? 0,100)) :
            locale.text("近 %lld %@用满 %lld 次", last.count, unit, hits.count)
        let waits = hits.compactMap { c in c.reachedLimitAt.map { c.end.timeIntervalSince($0) } }
        if !waits.isEmpty { message += locale.text("，平均等 %@ 恢复", duration(waits.reduce(0,+)/Double(waits.count))) }
        let shortHits = records.filter { c in c.agent == a && c.period == .fiveHours && !c.current && c.end >= (last.first?.start ?? .distantPast) && (c.reachedLimitAt != nil || c.peakUsedPercent >= 99.5) }.count
        if shortHits > 0 { message += locale.text(" · 5 小时额度用满 %lld 次",shortHits) }
        let stateColor: Color
        switch status {
        case "偏紧": stateColor = scheme == .dark ? Color(red: 1, green: 0.41, blue: 0.38) : Color(red: 0.84, green: 0, blue: 0.08)
        case "富余": stateColor = scheme == .dark ? Color(red: 0.36, green: 0.84, blue: 0.60) : Color(red: 0.12, green: 0.48, blue: 0.30)
        case "记录不足": stateColor = .secondary
        default: stateColor = .primary
        }
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                mark(a)
                Text(a.name).fontWeight(.medium)
                note(locale.period(period))
                Spacer(minLength: 4)
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(0..<(8-shown.count), id: \.self) { _ in Color.secondary.opacity(0.18).frame(width: 5,height: 1) }
                    ForEach(shown, id: \.end) { c in
                        let ink = c.current ? color(a) : c.peakUsedPercent >= 99.5 ? .red : color(a).opacity(0.65)
                        RoundedRectangle(cornerRadius: 1).fill(c.current ? Color.clear : ink)
                            .overlay { if c.current { RoundedRectangle(cornerRadius: 1).strokeBorder(ink,lineWidth: 1) } }
                            .frame(width: 5,height: max(2,min(24,c.peakUsedPercent*0.24)))
                            .help((c.current ? locale.text("本周期进行中") : day(c.end)) + " · " + pct(c.peakUsedPercent,100))
                    }
                }.frame(height: 24, alignment: .bottom)
                .overlay(alignment: .top) { Path { p in p.move(to: .zero); p.addLine(to: CGPoint(x: 54,y: 0)) }.stroke(.secondary,style: .init(lineWidth: 0.7,dash: [2,2])).frame(height: 1) }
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

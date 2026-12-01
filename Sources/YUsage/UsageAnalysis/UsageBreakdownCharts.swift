import SwiftUI
import Charts
import YUsageCore

struct RingSlice: Identifiable {
    let id: String
    let value: Double
    let color: Color
    let hint: String
    let select: () -> Void
}

private struct RingHitArea: Shape {
    var start: Double, end: Double, inner: CGFloat, outer: CGFloat
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY), r = min(rect.width, rect.height)/2
        return Path { p in
            p.addArc(center: center, radius: r*outer, startAngle: .degrees(start-90), endAngle: .degrees(end-90), clockwise: false)
            p.addArc(center: center, radius: r*inner, startAngle: .degrees(end-90), endAngle: .degrees(start-90), clockwise: true)
            p.closeSubpath()
        }
    }
}

struct AnalysisRing: View {
    let slices: [RingSlice]
    let inner: CGFloat, outer: CGFloat
    let label: String
    var body: some View {
        let total = slices.reduce(0) { $0 + $1.value }
        Chart(slices) { s in
            SectorMark(angle: .value("Share", s.value), innerRadius: .ratio(inner), outerRadius: .ratio(outer), angularInset: 0.75)
                .foregroundStyle(s.color)
        }.accessibilityLabel(label).allowsHitTesting(false)
        .overlay {
            ForEach(Array(slices.enumerated()), id: \.element.id) { i, s in
                let start = total > 0 ? slices.prefix(i).reduce(0) { $0 + $1.value } / total * 360 : 0
                let area = RingHitArea(start: start, end: start + (total > 0 ? s.value / total * 360 : 0), inner: inner, outer: outer)
                Button(action: s.select) { Color.clear.contentShape(area) }.buttonStyle(.plain).usageHoverHelp(s.hint).accessibilityLabel(s.hint)
            }
        }
    }
}

extension UsageDashboard {
    func causes(_ r: UsageAnalysisReport) -> some View {
        let totals = UsageCause.allCases.map { r.causes[$0]?.value(metric) ?? 0 }
        let sum = totals.reduce(0, +), selected = analysis.cause
        let shares = causeShares(r.causes)
        let slices = zip(UsageCause.allCases, totals).compactMap { c, v -> RingSlice? in
            guard v > 0 else { return nil }
            return RingSlice(id: c.rawValue, value: v, color: shade(c).opacity(selected == nil || selected == c ? 1 : 0.22),
                             hint: causeName(c) + " · " + amount(v) + " · " + shares[c, default: "0%"], select: { analysis.toggleCause(c) })
        }
        let size: CGFloat = columnWidth < 330 ? 86 : 118
        return VStack(alignment: .leading, spacing: 10) {
            AnalysisFlow {
                heading("消耗原因")
                note(locale.text("点一类筛选下面的会话"))
                Menu {
                    ForEach([100_000, 200_000, 400_000], id: \.self) { value in
                        Button { setThreshold(value) } label: {
                            if value == analysis.threshold { Label(context(Double(value)), systemImage: "checkmark") }
                            else { Text(context(Double(value))) }
                        }
                    }
                } label: { Text(locale.text("超长线 %@", limit)).font(.system(size: 10)) }
                .fixedSize().menuStyle(.borderlessButton)
            }
            if sum == 0 { note(locale.text("没有用量。")) }
            else {
                HStack(spacing: 12) {
                    ZStack {
                        AnalysisRing(slices: slices, inner: 0.69, outer: 1, label: locale.text("消耗原因占比"))
                        VStack(spacing: 1) {
                            Text(selected.map { shares[$0, default: "0%"] } ?? amount(sum)).font(.system(size: 15, weight: .semibold))
                            note(selected.map(causeName) ?? locale.text("合计"))
                        }.frame(width: size * 0.65).allowsHitTesting(false)
                    }.frame(width: size, height: size)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(UsageCause.allCases, id: \.self) { c in
                            let v = r.causes[c]?.value(metric) ?? 0
                            Button { analysis.toggleCause(c) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 4) {
                                        swatch(shade(c))
                                        Text(causeName(c)).fontWeight(.semibold)
                                        Spacer(minLength: 2)
                                        Text(amount(v))
                                        note(shares[c, default: "0%"])
                                    }.font(.system(size: 11))
                                    note(definition(c)).padding(.leading, 12)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).background(selected == c ? selectionTint : .clear, in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                }
            }
        }
    }
    func swatch(_ color: Color) -> some View { RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8) }
    func definition(_ c: UsageCause) -> String {
        switch c {
        case .longContext: locale.text("上下文超过 %@，不含子代理和缓存重建", limit)
        case .subagent: locale.text("子代理的请求，开局就带着一段上下文")
        case .cacheRebuild: locale.text("缓存过期或换模型后整段重新写入")
        case .normal: locale.text("其余请求，含模型输出")
        }
    }
    func histogram(_ r: UsageAnalysisReport) -> some View {
        let bins = r.contextBins, threshold = analysis.threshold
        let maxY = axisMax((bins.map { $0.amount.value(metric) }.max() ?? 0) * 1.15)
        let cut = Double(bins.firstIndex(where: { $0.lower >= threshold }) ?? bins.count) - 0.5
        let total = r.totals.amount.value(metric)
        let share = total > 0 ? pct(r.totals.overThreshold.value(metric) / total) : "—"
        let thresholdLabel = locale.text(metric == .cost ? "超过 %@ · 占本期费用 %@" : "超过 %@ · 占本期 Token %@", limit, share)
        let labels = locale == .english ? ["<50K","50–100K","100–200K","200–400K","400–600K",">600K"] : ["<5","5–10","10–20","20–40","40–60",">60"]
        let types = r.totals.tokenTypes
        let typeShares = AnalysisFormat.shareLabels([types.cacheRead, types.output, types.uncachedInput, types.cacheWrite].map { $0.value(metric) })
        return VStack(alignment: .leading, spacing: 8) {
            heading("按上下文长度", locale.text("每次请求带多长的上下文，单位万"))
            Chart {
                if !bins.isEmpty {
                    RectangleMark(xStart: .value("x", cut), xEnd: .value("x", 5.5), yStart: .value("y", 0), yEnd: .value("y", maxY))
                        .foregroundStyle(shade(.longContext).opacity(0.06))
                    RuleMark(x: .value("x", cut)).foregroundStyle(shade(.longContext)).lineStyle(.init(lineWidth: 1, dash: [3,3]))
                        .annotation(position: .overlay, alignment: cut > 2.5 ? .topTrailing : .topLeading, overflowResolution: .init(x: .fit(to: .plot), y: .disabled)) {
                            Text(thresholdLabel).font(.system(size: 9)).fixedSize().padding(.horizontal, 3)
                        }
                }
                ForEach(Array(bins.enumerated()), id: \.offset) { i, b in
                    BarMark(x: .value("x", Double(i)), y: .value("y", b.amount.value(metric)), width: .fixed((columnWidth - 42) / 6 * 0.75))
                        .cornerRadius(2).foregroundStyle(shade(b.lower >= threshold ? .longContext : .normal))
                        .accessibilityLabel(i < labels.count ? labels[i] : "").accessibilityValue(amount(b.amount.value(metric)))
                }
            }.chartXScale(domain: -0.5...5.5, range: .plotDimension(padding: 0)).chartYScale(domain: 0...maxY)
            .chartXAxis(.hidden)
            .chartYAxis { amountAxis(maxY) }
            .chartOverlay { proxy in
                GeometryReader { g in
                    if let f = proxy.plotFrame {
                        let rect = g[f]
                        ForEach(labels.indices, id: \.self) { i in
                            barAxisLabel(labels[i], index: i, proxy: proxy, rect: rect)
                        }
                        HStack(spacing: 0) {
                            ForEach(Array(bins.enumerated()), id: \.offset) { i, b in
                                let v = b.amount.value(metric)
                                Color.clear.contentShape(Rectangle()).help((i < labels.count ? labels[i] : "") + " · " + amount(v) + " · " + pct(v, r.totals.amount.value(metric)))
                            }
                        }.frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
                    }
                }
            }.frame(height: 115).padding(.bottom, 15).accessibilityLabel(locale.text("按上下文长度"))
            AnalysisFlow(spacing: 6) {
                note(locale.text("按 token 类型："))
                ForEach(Array(zip(["缓存读取","输出","未缓存输入","缓存写入"], typeShares)), id: \.0) { k, a in
                    note(locale.text(k) + " " + a)
                }
            }
        }
    }
    private func barAxisLabel(_ text: String, index: Int, proxy: ChartProxy, rect: CGRect) -> some View {
        Text(text).font(.system(size: 9)).foregroundStyle(.secondary).fixedSize()
            .position(x: rect.minX + (proxy.position(forX: Double(index)) ?? 0), y: rect.maxY + 9)
            .allowsHitTesting(false)
    }

    func axisMax(_ value: Double) -> Double {
        guard value > 0 else { return 1 }
        let e = pow(10, floor(log10(value)))
        return ([1.0,2,2.5,5,10].first { $0 * e >= value } ?? 10) * e
    }
    @AxisContentBuilder func amountAxis(_ maxY: Double) -> some AxisContent {
        AxisMarks(position: .trailing, values: [0, maxY/2, maxY]) { v in
            AxisGridLine()
            AxisValueLabel { if let n = v.as(Double.self) { Text(amount(n)).font(.system(size: 9)) } }
        }
    }

    func trend(_ r: UsageAnalysisReport) -> some View {
        let p = analysis.period
        var buckets = r.buckets
        var next = buckets.last.map { analysis.calendar.date(byAdding: .day, value: p.weekly ? 7 : 1, to: $0.start)! } ?? p.display.start
        while next < p.display.end {
            var b = UsageBucket(); b.start = next; buckets.append(b)
            next = analysis.calendar.date(byAdding: .day, value: p.weekly ? 7 : 1, to: next)!
        }
        let totals = buckets.map { $0.byAgent.values.reduce(UsageAmount(), +).value(metric) }
        let previous = r.previousComplete ? r.previousBuckets.map { $0.byAgent.values.reduce(UsageAmount(), +).value(metric) } : []
        let maxY = axisMax(max(totals.max() ?? 0, previous.max() ?? 0))
        let availableAgents = r.agents.filter { $0.amount.value(metric) > 0 }
        let parts = analysis.grouping == .cause ? UsageCause.allCases.map { (causeName($0), shade($0)) } : availableAgents.map { ($0.agent.name, color($0.agent)) }
        let days = buckets, calendar = analysis.calendar
        func bucketEnd(_ day: Date) -> Date {
            calendar.date(byAdding: .day, value: p.weekly ? 7 : 1, to: day)!
        }
        let selectedIndex = days.firstIndex { selected >= $0.start && selected < bucketEnd($0.start) }
        let firstRecord = r.earliestRecord.values.min()
        let firstRecordedIndex = firstRecord.flatMap { first in days.firstIndex { first < bucketEnd($0.start) } }
        let labels = trendLabels(days: days, weekly: p.weekly, end: r.query.interval.end)
        func values(_ b: UsageBucket) -> [Double] {
            analysis.grouping == .cause ? UsageCause.allCases.map { b.byCause[$0]?.value(metric) ?? 0 } : availableAgents.map { b.byAgent[$0.agent]?.value(metric) ?? 0 }
        }
        let title = locale.text(p.weekly ? "每周%@" : "每天%@", metricName)
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                heading(title, analysis.effective != analysis.metric ? locale.text("没有能计价的用量，改按 Token 显示") : "")
                Spacer()
                segments([TrendGrouping.agent, .cause], current: analysis.grouping, label: { locale.text($0 == .agent ? "按 Agent" : "按原因") }) { analysis.grouping = $0 }
            }
            Chart {
                ForEach(Array(days.enumerated()), id: \.offset) { i, b in
                    if selectedIndex == i {
                        RectangleMark(xStart: .value("x", Double(i)-0.48), xEnd: .value("x", Double(i)+0.48), yStart: .value("y", 0), yEnd: .value("y", maxY))
                            .foregroundStyle(Color.accentColor.opacity(0.10))
                    }
                    ForEach(Array(values(b).enumerated()), id: \.offset) { j, v in
                        BarMark(x: .value("x", i), y: .value("y", v), width: .fixed((width - 42) / CGFloat(max(1, days.count)) * 0.78))
                            .foregroundStyle(parts[j].1)
                    }
                }
            }.chartXScale(domain: -0.5...max(0.5, Double(days.count)-0.5), range: .plotDimension(padding: 0))
            .chartYScale(domain: 0...maxY).chartXAxis(.hidden).chartYAxis { amountAxis(maxY) }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    if let frame = proxy.plotFrame {
                        let rect = geo[frame]
                        // Draw the comparison over the complete stack, including the tallest bars.
                        Path { path in
                            for i in previous.indices where days.indices.contains(i) {
                                guard let pos = proxy.position(for: (x: Double(i), y: previous[i])) else { continue }
                                let point = CGPoint(x: rect.minX + pos.x, y: rect.minY + pos.y)
                                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                            }
                        }.stroke(Color.primary.opacity(0.64), style: .init(lineWidth: 1.2, dash: [3, 3])).allowsHitTesting(false)
                        if let i = selectedIndex, let x = proxy.position(forX: Double(i)) {
                            Capsule().fill(Color.accentColor).frame(width: 6, height: 2)
                                .position(x: rect.minX + x, y: rect.maxY + 2).allowsHitTesting(false)
                        }
                        ForEach(labels, id: \.index) { label in
                            barAxisLabel(label.text, index: label.index, proxy: proxy, rect: rect)
                        }
                        HStack(spacing: 0) {
                            ForEach(Array(days.enumerated()), id: \.offset) { i, b in
                                let tip = ([day(b.start)] + zip(parts, values(b)).map { $0.0 + "  " + amount($1) } + [locale.text("合计") + "  " + amount(totals[i])] + (i < previous.count ? [locale.text(p.comparison) + "  " + amount(previous[i])] : [])).joined(separator: "\n")
                                Button {
                                    if p.weekly { analysis.enterWeek(b.start) } else { selectDay(b.start) }
                                } label: { Color.clear.contentShape(Rectangle()) }
                                    .buttonStyle(.plain).disabled(b.start > analysis.clock()).usageHoverHelp(tip).accessibilityLabel(tip)
                            }
                        }.frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
                        if let first = firstRecord, let i = firstRecordedIndex, i > 3,
                           let boundary = proxy.position(forX: Double(i) - 0.5) {
                            note(locale.text("%@起有记录", day(first))).fixedSize()
                                .padding(.horizontal, 3).background(Color(nsColor: .controlBackgroundColor))
                                .position(x: rect.minX + boundary / 2, y: rect.midY).allowsHitTesting(false)
                        }
                    }
                }
            }
            .frame(height: 133).padding(.bottom, 17).accessibilityLabel(title)
            AnalysisFlow(spacing: 10) {
                ForEach(parts, id: \.0) { name, ink in HStack(spacing: 3) { swatch(ink); note(name) } }
                if !previous.isEmpty { note("┄ " + locale.text(p.comparison)) }
            }
        }
    }
    private func trendLabels(days: [UsageBucket], weekly: Bool, end: Date) -> [(index: Int, text: String)] {
        let calendar = analysis.calendar
        var result: [(index: Int, text: String)] = []
        var lastMonth: Int?
        for (i, bucket) in days.enumerated() {
            let date = bucket.start
            let label: String
            if weekly {
                let weekEnd = calendar.date(byAdding: .day, value: 7, to: date)!
                if i == days.count - 1 && end < weekEnd {
                    let included = end > date ? end.addingTimeInterval(-0.001) : date
                    let gap = narrow ? 4 : 3
                    result.removeAll { i - $0.index < gap }
                    result.append((i, "\(calendar.component(.month, from: included))/\(calendar.component(.day, from: included))"))
                    continue
                }
                let end = calendar.date(byAdding: .day, value: 6, to: date)!
                let month = calendar.component(.month, from: end)
                guard lastMonth != month else { continue }
                lastMonth = month
                label = end.formatted(.dateTime.month(.abbreviated).locale(locale.foundation))
            } else if days.count <= 7 {
                label = date.formatted(.dateTime.weekday(.abbreviated).locale(locale.foundation))
            } else {
                let day = calendar.component(.day, from: date)
                guard day == 1 || calendar.component(.weekday, from: date) == 2 else { continue }
                label = "\(calendar.component(.month, from: date))/\(day)"
            }
            let gap = days.count <= 7 ? 1 : narrow ? 4 : 3
            if let last = result.last, i - last.index < gap { continue }
            result.append((i, label))
        }
        return result
    }

}

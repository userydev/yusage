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
                DashboardButton(action: s.select) { Color.clear.contentShape(area) }.buttonStyle(.plain).usageHoverHelp(s.hint).accessibilityLabel(s.hint)
            }
        }
    }
}

extension UsageDashboard {
    func causes(_ r: DashboardReport) -> some View {
        let totals = UsageCause.allCases.map { r.causes[$0]?.value(metric) ?? 0 }
        let sum = r.causes.classifiedTotal(for: metric), selected = analysis.cause
        let shares = Self.causeShares(r.causes, metric: metric)
        let slices = zip(UsageCause.allCases, totals).compactMap { c, v -> RingSlice? in
            guard v > 0 else { return nil }
            return RingSlice(id: c.rawValue, value: v, color: shade(c).opacity(selected == nil || selected == c ? 1 : 0.22),
                             hint: causeName(c) + " · " + amount(v) + " · " + shares[c, default: "0%"], select: { analysis.toggleCause(c); scroll(.sessions) })
        }
        let size: CGFloat = 124
        let layout = columnWidth < 330 ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                heading("消耗原因")
                Spacer(minLength: 4)
                Menu {
                    ForEach([100_000, 200_000, 400_000], id: \.self) { value in
                        DashboardButton { setThreshold(value) } label: {
                            if value == analysis.dashboard.threshold { Label(context(Double(value)), systemImage: "checkmark") }
                            else { Text(context(Double(value))) }
                        }
                    }
                } label: { Text(locale.text("超长线 %@", limit)).font(.system(size: 10)) }
                .fixedSize().menuStyle(.borderlessButton).disabled(analysis.reportIsStale)
            }
            coverageNote(r)
            if sum > 0 { note(locale.text("点选原因查看对应会话")) }
            if sum == 0 { note(locale.text(r.amount.value(metric) > 0 ? "没有可分类的用量。" : "没有用量。")) }
            else {
                layout {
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
                            DashboardButton { analysis.toggleCause(c); scroll(.sessions) } label: {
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
                }.frame(maxHeight: .infinity)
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
    func histogram(_ r: DashboardReport) -> some View {
        let bins = r.bins, threshold = analysis.dashboard.threshold
        let maxY = axisMax((bins.map { $0.amount.value(metric) }.max() ?? 0) * 1.15)
        let cut = Double(bins.firstIndex(where: { $0.lower >= threshold }) ?? bins.count) - 0.5
        let total = r.amount.value(metric)
        let share = total > 0 ? pct(r.overThreshold.value(metric) / total) : "—"
        let thresholdLabel = locale.text(metric == .cost ? "超过 %@ · 占本期费用 %@" : "超过 %@ · 占本期 Token %@", limit, share)
        let labels = locale == .english ? ["<50K","50–100K","100–200K","200–400K","400–600K",">600K"] : ["<5","5–10","10–20","20–40","40–60",">60"]
        let types = r.tokenTypes
        let typeShares = AnalysisFormat.shareLabels([types.cacheRead, types.output, types.uncachedInput, types.cacheWrite].map { $0.value(metric) })
        return VStack(alignment: .leading, spacing: 8) {
            heading("按上下文长度", locale.text("每次请求带多长的上下文，单位万"))
            if bins.contains(where: { $0.amount.value(metric) > 0 }) {
                Chart {
                    if !bins.isEmpty {
                        RectangleMark(xStart: .value("x", cut), xEnd: .value("x", 5.5), yStart: .value("y", 0), yEnd: .value("y", maxY))
                            .foregroundStyle(shade(.longContext).opacity(0.06))
                        RuleMark(x: .value("x", cut)).foregroundStyle(shade(.longContext)).lineStyle(.init(lineWidth: 1, dash: [3,3]))
                            .annotation(position: .overlay, alignment: cut > 2.5 ? .topTrailing : .topLeading, overflowResolution: .init(x: .fit(to: .plot), y: .disabled)) {
                                Text(thresholdLabel).font(.system(size: 9)).fixedSize().padding(.horizontal, 3)
                            }
                    }
                    ForEach(Array(bins.enumerated()).filter { $0.element.amount.value(metric) > 0 }, id: \.offset) { i, b in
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
                                    Color.clear.contentShape(Rectangle()).help((i < labels.count ? labels[i] : "") + " · " + amount(v) + " · " + pct(v, r.amount.value(metric)))
                                }
                            }.frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
                        }
                    }
                }.frame(height: 115).padding(.bottom, 15).accessibilityLabel(locale.text("按上下文长度"))
            } else { note(locale.text("没有用量。")) }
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

    static func causeStack(_ bucket: UsageBucket, total: Double, metric: UsageMetric) -> [Double] {
        let classified = UsageCause.allCases.map { bucket.byCause[$0]?.value(metric) ?? 0 }
        return classified + [max(0, total - classified.reduce(0, +))]
    }

    func trend(_ r: DashboardReport) -> some View {
        let p = analysis.reportPeriod ?? analysis.period
        var buckets = r.buckets
        var next = buckets.last.map { analysis.calendar.date(byAdding: .day, value: p.weekly ? 7 : 1, to: $0.start)! } ?? p.display.start
        while next < p.display.end {
            var b = UsageBucket(); b.start = next; buckets.append(b)
            next = analysis.calendar.date(byAdding: .day, value: p.weekly ? 7 : 1, to: next)!
        }
        let totals = buckets.map { $0.byAgent.values.reduce(UsageAmount(), +).value(metric) }
        let previous = r.previousBuckets.map { $0.byAgent.values.reduce(UsageAmount(), +).value(metric) }
        let maxY = axisMax(max(totals.max() ?? 0, previous.max() ?? 0))
        let availableAgents = r.agents.filter { $0.amount.value(metric) > 0 }
        let parts: [(String, Color)] = switch analysis.grouping {
        case .cause: UsageCause.allCases.map { (causeName($0), shade($0)) } + [(locale.text("未分类"), .gray)]
        case .agent: availableAgents.map { ($0.agent.name, color($0.agent)) }
        }
        let days = buckets, calendar = analysis.calendar
        func bucketEnd(_ day: Date) -> Date {
            calendar.date(byAdding: .day, value: p.weekly ? 7 : 1, to: day)!
        }
        let selectedIndex = days.firstIndex { selected >= $0.start && selected < bucketEnd($0.start) }
        let firstRecord = r.firstRecord
        let firstRecordedIndex = firstRecord.flatMap { first in days.firstIndex { first < bucketEnd($0.start) } }
        let labels = trendLabels(days: days, weekly: p.weekly, end: p.current.end)
        let stacks = zip(days, totals).map { bucket, total in
            analysis.grouping == .cause
                ? Self.causeStack(bucket, total: total, metric: metric)
                : availableAgents.map { bucket.byAgent[$0.agent]?.value(metric) ?? 0 }
        }
        let title = locale.text(p.weekly ? "每周%@" : "每天%@", metricName)
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                heading(title, analysis.effective != analysis.metric ? locale.text("没有能计价的用量，改按 Token 显示") : "")
                Spacer()
                segments([TrendGrouping.agent, .cause], current: analysis.grouping, label: { locale.text($0 == .agent ? "按 Agent" : "按原因") }) { analysis.grouping = $0 }
            }
            if totals.contains(where: { $0 > 0 }) || previous.contains(where: { $0 > 0 }) {
                HStack(spacing: 4) {
                    GeometryReader { geo in
                        let size = geo.size, pitch = size.width / CGFloat(max(1, days.count))
                        ZStack(alignment: .topLeading) {
                            Path { path in
                                for y in [0, size.height / 2, size.height] {
                                    path.move(to: CGPoint(x: 0, y: y))
                                    path.addLine(to: CGPoint(x: size.width, y: y))
                                }
                            }.stroke(.secondary.opacity(0.28), lineWidth: 0.6)
                            TrendBars(stacks: stacks, colors: parts.map(\.1), maximum: maxY, selected: selectedIndex)
                            Path { path in
                                for i in previous.indices where days.indices.contains(i) {
                                    let point = CGPoint(x: (CGFloat(i) + 0.5) * pitch, y: size.height * (1 - previous[i] / maxY))
                                    if days.count == 1 {
                                        path.move(to: CGPoint(x: 0, y: point.y))
                                        path.addLine(to: CGPoint(x: size.width, y: point.y))
                                    } else if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                                }
                            }.stroke(Color.primary.opacity(0.64), style: .init(lineWidth: 1.2, dash: [3, 3]))
                            if let i = selectedIndex {
                                Capsule().fill(Color.accentColor).frame(width: 6, height: 2)
                                    .position(x: (CGFloat(i) + 0.5) * pitch, y: size.height + 2)
                            }
                            ForEach(labels, id: \.index) { label in
                                Text(label.text).font(.system(size: 9)).foregroundStyle(.secondary).fixedSize()
                                    .position(x: min(size.width - 10, max(10, (CGFloat(label.index) + 0.5) * pitch)), y: size.height + 9)
                            }
                            if let first = firstRecord, let i = firstRecordedIndex, i > 3 {
                                note(locale.text("%@起有记录", day(first))).fixedSize()
                                    .padding(.horizontal, 3).background(DashboardPalette.card(dark: scheme == .dark))
                                    .position(x: CGFloat(i) * pitch / 2, y: size.height / 2)
                            }
                            TrendHitArea(count: days.count, width: size.width, available: { days[$0].start <= analysis.clock() }) { i in
                                let lines = [day(days[i].start)] + zip(parts, stacks[i]).map { $0.0 + "  " + amount($1) }
                                let total = locale.text("合计") + "  " + amount(totals[i])
                                let prior = i < previous.count ? [locale.text(p.comparison) + "  " + amount(previous[i])] : []
                                return (lines + [total] + prior).joined(separator: "\n")
                            } select: { i in
                                guard !analysis.reportIsStale else { return }
                                if p.weekly { analysis.enterWeek(days[i].start) } else { selectDay(days[i].start) }
                            }
                        }
                    }
                    // Reserve label width, then center each label on its grid line.
                    ZStack {
                        ForEach([maxY, maxY / 2, 0], id: \.self) { y in
                            Text(amount(y)).font(.system(size: 9)).fixedSize().hidden()
                        }
                    }.frame(maxHeight: .infinity)
                    .overlay {
                        GeometryReader { geo in
                            ForEach([maxY, maxY / 2, 0], id: \.self) { y in
                                Text(amount(y)).font(.system(size: 9)).foregroundStyle(.secondary).fixedSize()
                                    .frame(width: geo.size.width, alignment: .leading)
                                    .position(x: geo.size.width / 2, y: geo.size.height * (1 - y / maxY))
                            }
                        }
                    }
                }
                .frame(minHeight: 150, idealHeight: 150, maxHeight: .infinity).padding(.bottom, 17).accessibilityLabel(title)
                AnalysisFlow(spacing: 10) {
                    ForEach(parts, id: \.0) { name, ink in HStack(spacing: 3) { swatch(ink); note(name) } }
                    if !previous.isEmpty { note("┄ " + locale.text(p.comparison)) }
                }
            } else { note(locale.text("这段时间没有用量。")) }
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

/// One filled path per series keeps the number of drawing layers independent of the number of weeks.
private struct TrendBars: View {
    let stacks: [[Double]]
    let colors: [Color]
    let maximum: Double
    let selected: Int?

    var body: some View {
        GeometryReader { geo in
            let size = geo.size, pitch = size.width / CGFloat(max(1, stacks.count))
            if let selected {
                Rectangle().fill(Color.accentColor.opacity(0.10))
                    .frame(width: pitch * 0.96, height: size.height)
                    .offset(x: (CGFloat(selected) + 0.02) * pitch)
            }
            let paths = paths(size: size, pitch: pitch)
            ForEach(colors.indices, id: \.self) { i in paths[i].fill(colors[i]) }
        }
    }

    private func paths(size: CGSize, pitch: CGFloat) -> [Path] {
        var paths = Array(repeating: Path(), count: colors.count)
        for (i, stack) in stacks.enumerated() {
            var y = size.height
            for (j, value) in stack.enumerated() where value > 0 {
                let height = size.height * value / max(maximum, .leastNonzeroMagnitude)
                y -= height
                paths[j].addRect(CGRect(x: (CGFloat(i) + 0.11) * pitch, y: y, width: pitch * 0.78, height: height))
            }
        }
        return paths
    }
}

private struct TrendHitArea: View {
    let count: Int
    let width: CGFloat
    let available: (Int) -> Bool
    let tip: (Int) -> String
    let select: (Int) -> Void
    @State private var hovered: Int?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private func bucket(at point: CGPoint) -> Int? {
        guard width > 0, count > 0, point.x >= 0, point.x < width else { return nil }
        return min(count - 1, Int(point.x / width * CGFloat(count)))
    }
    var body: some View {
        if voiceOver || NSApplication.shared.isFullKeyboardAccessEnabled {
            HStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { i in
                    DashboardButton { select(i) } label: { Color.clear.contentShape(Rectangle()) }
                        .buttonStyle(.plain).disabled(!available(i)).usageHoverHelp(tip(i)).accessibilityLabel(tip(i))
                }
            }
        } else {
            Color.clear.contentShape(Rectangle())
                .onTapGesture { point in if let i = bucket(at: point), available(i) { select(i) } }
                .onContinuousHover { phase in
                    let next: Int?
                    switch phase { case .active(let point): next = bucket(at: point); case .ended: next = nil }
                    if next != hovered { hovered = next }
                }
                .overlay(alignment: .topLeading) {
                    if let i = hovered, i < count {
                        let pitch = width / CGFloat(count)
                        Color.clear.frame(width: pitch, height: 1).usageHoverAnchor(tip(i))
                            .offset(x: CGFloat(i) * pitch).allowsHitTesting(false)
                    }
                }
                .accessibilityChildren {
                    ForEach(0..<count, id: \.self) { i in DashboardButton(tip(i)) { select(i) }.disabled(!available(i)) }
                }
        }
    }
}

import SwiftUI
import Charts
import YUsageCore

enum DashboardAnchor: Hashable { case sessions, quota, detail }

struct UsageDashboard: View {
    let analysis: UsageAnalysisStore
    let locale: AppLocale
    let pageWidth: CGFloat
    let width: CGFloat
    let shape: PixelShape
    @Binding var selected: Date
    let selectDay: (Date) -> Void
    let scroll: (DashboardAnchor) -> Void
    let setThreshold: (Int) -> Void
    let heatColor: (Int) -> Color
    var retryIndex: () -> Void = {}
    var snapshotDate: Date? = nil
    var fullPage = false
    @State private var indexChartsReady = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) var scheme
    var metric: UsageMetric { analysis.effective }
    var limit: String { context(Double(analysis.dashboard.threshold)) }
    var metricName: String { locale.text(metric == .cost ? "费用" : "Token") }
    var selectionTint: Color { Color.accentColor.opacity(scheme == .dark ? 0.26 : 0.14) }
    var tint: Color { Color.secondary.opacity(scheme == .dark ? 0.12 : 0.075) }
    var cardWidth: CGFloat? = nil
    var narrow: Bool { cardWidth == nil ? pageWidth < 520 : columnWidth < 520 }
    var columnWidth: CGFloat { (cardWidth ?? width) - 28 }

    var body: some View {
        DashboardStack(fullPage: fullPage, spacing: 12) { sections }
        .font(.system(size: 12)).monospacedDigit()
        .frame(width: width, alignment: .leading)
    }

    @ViewBuilder private var sections: some View {
        DashboardSection { header }
        if let issue = analysis.indexIssue {
            AnalysisFlow {
                note(issue.message(locale))
                link(locale.text("重试"), retryIndex)
            }
        }
        if let error = analysis.error, analysis.indexIssue == nil {
            Text(locale.text("用量读取失败")).help(error)
            DashboardButton(locale.text("重试")) { analysis.refresh(debounce: false) }
        } else if analysis.dashboard.loaded {
            DashboardStack(fullPage: fullPage, spacing: 12) { reportSections }
                .modifier(ReportAvailability(analysis: analysis))
        } else if analysis.indexIssue == nil { note(locale.text("正在读取本机记录…")) }
    }

    @ViewBuilder private var reportSections: some View {
        let r = analysis.dashboard
        let indexing = analysis.indexIssue == nil && !r.indexing.isEmpty
        if indexing {
            HStack(spacing: 7) {
                indexingIndicator.task {
                    guard !fullPage, !indexChartsReady else { return }
                    // Present progress and metrics before laying out the first chart row.
                    do { try await Task.sleep(for: .milliseconds(20)) } catch { return }
                    indexChartsReady = true
                }
                note(locale.text("正在读取本机日志，%@ 读完后数字会更新", locale.list(Agent.allCases.filter(r.indexing.contains).map(\.name))))
            }
        }
        if r.amount.tokens == 0 && !indexing && analysis.indexIssue == nil {
            if r.agent != nil || r.model != nil || r.project != nil {
                AnalysisFlow {
                    note(locale.text("所选的 Agent、模型和项目在这段时间没有共同的用量。"))
                    link(locale.text("清除筛选")) { analysis.clearFilters() }
                }
            } else { note(locale.text("这段时间没有读到用量。")) }
        }
        DashboardSection { if let report = analysis.report { metrics(report) } }
        if fullPage || !indexing || indexChartsReady { gridAndFooter }
    }

    @ViewBuilder private var gridAndFooter: some View {
        if splitSessions { row(.sessions, .detail).id(DashboardAnchor.sessions) }
        else {
            card(.sessions).id(DashboardAnchor.sessions)
            card(.detail).id(DashboardAnchor.detail)
        }
        card(.findings)
        if pageWidth >= 1000 {
            row(.trend, .causes, span: 8)
            row(.agents, .histogram)
            row(.rhythm, .quota).id(DashboardAnchor.quota)
        } else {
            card(.trend)
            if pageWidth >= 700 { row(.causes, .agents) }
            else { card(.causes); card(.agents) }
            if pageWidth >= 700 { row(.histogram, .rhythm) }
            else { card(.histogram); card(.rhythm) }
            card(.quota).id(DashboardAnchor.quota)
        }
        VStack(alignment: .leading, spacing: 3) {
            note(locale.text("等价 API 费用按各模型的公开 API 标价折算（价格表随版本更新），反映各家额度消耗的相对轻重，不是实际账单；没有公开标价的模型不计入。"))
            note(locale.text("消耗原因按每次请求归类：先看是不是子代理，再看是不是缓存重建（缓存过期或换模型后整段重新写入），再看上下文是否超过 %@（在设置里可选 10 万、20 万或 40 万），其余算常规。可识别 Codex 和 Claude Code 子代理。各家日志记录缓存的方式不同，没有缓存记录的按未缓存输入算。", limit))
            note(locale.text("Grok 按轮次记录，不计入上下文统计。"))
        }
    }

    var splitSessions: Bool { pageWidth >= 690 }
    private enum Block { case findings, trend, causes, sessions, detail, agents, histogram, rhythm, quota }

    private func card(_ kind: Block, at proposedWidth: CGFloat? = nil) -> some View {
        let outer = proposedWidth ?? width
        var scoped = self
        scoped.cardWidth = outer
        return CardContents(dashboard: scoped, kind: kind)
            .frame(width: outer, alignment: .topLeading)
    }

    private struct CardContents: View {
        let dashboard: UsageDashboard
        let kind: Block

        var body: some View {
            let report = dashboard.analysis.dashboard
            Group {
                switch kind {
                case .findings: dashboard.findings(report)
                case .trend: dashboard.trend(report)
                case .causes: dashboard.causes(report)
                case .sessions: dashboard.sessions(report)
                case .detail: dashboard.sessionInspector
                case .agents: dashboard.agents(report)
                case .histogram: dashboard.histogram(report)
                case .rhythm: dashboard.rhythm(report)
                case .quota: dashboard.quotas
                }
            }.dashboardCard()
        }
    }

    private func row(_ first: Block, _ second: Block, span: Int = 6) -> some View {
        let left = (width + 12) * CGFloat(span) / 12 - 12
        return DashboardRow() {
            card(first, at: left)
            card(second, at: width - left - 12)
        }
    }

    private var indexingIndicator: some View {
        IndexingIndicator(date: snapshotDate, reduceMotion: reduceMotion)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            let range = HStack(spacing: 5) {
                Text(locale.text("用量分析")).font(.system(size: 15, weight: .semibold))
                step("chevron.left", "上一段") { changePeriod(1) }
                step("chevron.right", "下一段") { changePeriod(-1) }.disabled(!analysis.canAdvance)
                segments(AnalysisRange.allCases, current: analysis.range, label: { locale.text($0.rawValue) }, action: selectRange)
            }
            let metric = segments([UsageMetric.cost, .tokens], current: analysis.metric,
                                  label: { locale.text($0 == .cost ? "费用" : "Token") }) { analysis.metric = $0 }
            ViewThatFits(in: .horizontal) {
                HStack { range; Spacer(minLength: 4); metric }
                VStack(alignment: .leading, spacing: 6) { range; metric }
            }
            let p = analysis.period
            AnalysisFlow(spacing: 8) {
                Text(periodTitle(p)).fontWeight(.medium)
                note(p.weekly ? locale.text("按周汇总") : locale.text("对比%@", locale.text(p.comparison)))
                if self.metric == .cost { note(locale.text("费用按 API 标价折算")).help(locale.text("反映各家额度消耗的相对轻重，不是实际账单")) }
                if analysis.drill != nil { link(locale.text("返回一年"), analysis.returnToYear) }
                if let a = analysis.agent { chip(locale.text("只看 %@", a.name)) { analysis.agent = nil } }
                if let m = analysis.model { chip(locale.text("模型 %@", modelName(m))) { analysis.model = nil } }
                if let p = analysis.project { chip(locale.text("项目 %@", projectName(p.name))) { analysis.project = nil } }
            }
        }
    }
    private func changePeriod(_ delta: Int) {
        if analysis.range == .day {
            if let date = analysis.calendar.date(byAdding: .day, value: -delta, to: analysis.period.current.start) {
                selectDay(date)
            }
        } else { analysis.page(delta) }
    }
    func selectRange(_ range: AnalysisRange) {
        if range == .day {
            let day = min(selected, analysis.clock())
            if analysis.range != .day { analysis.showDay(day) }
            if day != selected { selectDay(day) }
        }
        else { analysis.changeRange(range) }
    }
    func periodTitle(_ p: AnalysisPeriod) -> String {
        if analysis.range == .day { return day(p.display.start) }
        if analysis.range == .month { return p.display.start.formatted(.dateTime.year().month(.wide).locale(locale.foundation)) }
        let end = p.weekly ? p.current.end : p.display.end.addingTimeInterval(-1)
        if !analysis.calendar.isDate(p.display.start, equalTo: end, toGranularity: .year) {
            let format = Date.FormatStyle.dateTime.year().month(.abbreviated).day().locale(locale.foundation)
            return p.display.start.formatted(format) + " – " + end.formatted(format)
        }
        return day(p.display.start) + " – " + day(end)
    }
    func day(_ date: Date) -> String { date.formatted(.dateTime.month(.abbreviated).day().locale(locale.foundation)) }
    func stamp(_ date: Date) -> String {
        let time = date.formatted(.verbatim("\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
                                            locale: locale.foundation, timeZone: analysis.calendar.timeZone, calendar: analysis.calendar))
        return day(date) + " " + time
    }
    func context(_ value: Double) -> String {
        let step = value >= 100_000 ? 10_000.0 : value >= 10_000 ? 1_000.0 : 1.0
        return UsageTokenFormat.compact(Int64((value / step).rounded() * step), locale: locale)
    }
    func sessionContext(_ session: UsageSessionSummary, _ value: Double) -> String {
        session.contextRequests > 0 ? context(value) : "—"
    }
    @ViewBuilder func coverageNote(_ r: DashboardReport) -> some View {
        let total = r.amount.value(metric)
        let classified = r.causes.classifiedTotal(for: metric)
        if total > 0 && classified < total * 0.5 {
            note(locale.text("只有 %@ 的用量有明细，占比按这部分算。", pct(classified, total)))
        }
    }
    static func causeShares(_ amounts: [UsageCause: UsageAmount], metric: UsageMetric) -> [UsageCause: String] {
        let classified = amounts.classifiedTotal(for: metric)
        return Dictionary(uniqueKeysWithValues: UsageCause.allCases.map { cause in
            (cause, AnalysisFormat.percent(amounts[cause]?.value(metric) ?? 0, classified))
        })
    }
    func amount(_ value: Double, as m: UsageMetric? = nil) -> String { AnalysisFormat.amount(value, metric: m ?? metric, locale: locale) }
    func pct(_ part: Double, _ total: Double = 1) -> String { AnalysisFormat.percent(part, total) }
    func duration(_ s: TimeInterval) -> String { AnalysisFormat.duration(s, locale: locale) }
    func modelName(_ model: String?) -> String {
        guard let name = model?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return locale.text("未记录模型")
        }
        return name
    }
    func projectName(_ p: String?) -> String { (p ?? "").isEmpty ? locale.text("未关联项目") : p! }
    func sessionTitle(_ s: UsageSessionSummary) -> String {
        s.dashboardTitle ?? (projectName(s.project) + " · " + stamp(s.start))
    }
    func color(_ agent: Agent) -> Color { Color(nsColor: agent.ink(dark: scheme == .dark)) }
    func mark(_ agent: Agent) -> some View { AgentMark(agent: agent).foregroundStyle(color(agent)).frame(width: 13, height: 13) }
    func shade(_ cause: UsageCause) -> Color {
        let rgb: Int
        switch cause {
        case .longContext: rgb = scheme == .dark ? 0xe2671f : 0xe8590c
        case .subagent: rgb = scheme == .dark ? 0x1b97aa : 0x1098ad
        case .cacheRebuild: rgb = scheme == .dark ? 0xb8850f : 0xd49b00
        case .normal: rgb = scheme == .dark ? 0x58585d : 0xc7c7cc
        }
        return Color(red: Double(rgb >> 16)/255, green: Double((rgb >> 8) & 255)/255, blue: Double(rgb & 255)/255)
    }
    func causeName(_ c: UsageCause) -> String {
        switch c {
        case .longContext: locale.text("超长上下文")
        case .subagent: locale.text("子代理")
        case .cacheRebuild: locale.text("缓存重建")
        case .normal: locale.text("常规")
        }
    }
    func heading(_ key: String, _ hint: String = "") -> some View {
        AnalysisFlow(spacing: 7) {
            Text(locale.text(key)).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
            if !hint.isEmpty { note(hint) }
        }
    }
    func note(_ value: String) -> some View { Text(value).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
    func link(_ name: String, _ action: @escaping () -> Void) -> some View {
        DashboardButton(name, action: action).buttonStyle(.link).font(.system(size: 11))
    }
    func step(_ icon: String, _ key: String, _ action: @escaping () -> Void) -> some View {
        DashboardButton(action: action) { Image(systemName: icon).frame(width: 16, height: 18) }
            .buttonStyle(.plain).accessibilityLabel(locale.text(key))
    }
    func chip(_ label: String, highlighted: Bool = false, _ action: @escaping () -> Void) -> some View {
        DashboardButton(action: action) { Text(label + "  ×").font(.system(size: 11)).padding(.horizontal, 5).padding(.vertical, 2).background(highlighted ? selectionTint : tint, in: Capsule()) }
            .buttonStyle(.plain).fixedSize().accessibilityLabel(locale.text("清除筛选") + " " + label)
    }
    func segments<T: Hashable>(_ items: [T], current: T, label: @escaping (T) -> String, action: @escaping (T) -> Void) -> some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                DashboardButton { action(item) } label: {
                    Text(label(item)).font(.system(size: 11, weight: item == current ? .medium : .regular))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background {
                            if item == current {
                                let shape = RoundedRectangle(cornerRadius: 4)
                                shape.fill(scheme == .dark ? Color(red: 91/255, green: 91/255, blue: 96/255) : Color(nsColor: .controlBackgroundColor))
                                    .overlay { if scheme == .dark { shape.strokeBorder(.black.opacity(0.5), lineWidth: 0.5) } }
                                    .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.16), radius: 1)
                            }
                        }
                }.buttonStyle(.plain).accessibilityAddTraits(item == current ? .isSelected : [])
            }
        }.padding(2).background(scheme == .dark ? Color(red: 51/255, green: 51/255, blue: 54/255) : tint, in: RoundedRectangle(cornerRadius: 5)).fixedSize()
    }
    func heatLegend(levels: ClosedRange<Int>, palette: ((Int) -> Color)? = nil) -> some View {
        HStack(spacing: 2) {
            note(locale.text("少"))
            ForEach(levels, id: \.self) { level in PixelMark(shape: shape, color: (palette ?? heatColor)(level), size: 8) }
            note(locale.text("多"))
        }.fixedSize()
    }
    func jump(_ cause: UsageCause) { analysis.selectCause(cause); scroll(.sessions) }
}

/// Wrap legends, filter chips and section titles at their intrinsic widths.
struct AnalysisFlow: Layout {
    var spacing: CGFloat = 6
    private func layout(_ width: CGFloat, _ views: Subviews) -> ([CGPoint], CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, right: CGFloat = 0
        var points: [CGPoint] = []
        for v in views {
            let s = v.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x > 0 && x + s.width > width { x = 0; y += row + 4; row = 0 }
            points.append(CGPoint(x: x, y: y))
            right = max(right, x + s.width)
            x += s.width + spacing; row = max(row, s.height)
        }
        return (points, CGSize(width: right, height: y + row))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        layout(proposal.width ?? .infinity, subviews).1
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let points = layout(bounds.width + 0.1, subviews).0
        for (v, p) in zip(subviews, points) {
            let size = v.sizeThatFits(.init(width: bounds.width, height: nil))
            v.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .init(size))
        }
    }
}

extension UsageSessionSummary {
    var dashboardTitle: String? {
        guard let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
        return title
    }
}


/// Evaluate a section inside its own SwiftUI observation and layout scope.
struct DashboardSection<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View { content() }
}

struct DashboardStack<Content: View>: View {
    let fullPage: Bool
    let spacing: CGFloat
    @ViewBuilder var content: () -> Content

    var body: some View {
        if fullPage { VStack(alignment: .leading, spacing: spacing, content: content) }
        else { LazyVStack(alignment: .leading, spacing: spacing, content: content) }
    }
}

private struct UsageReportStoreKey: EnvironmentKey {
    static let defaultValue: UsageAnalysisStore? = nil
}
private extension EnvironmentValues {
    var usageReport: UsageAnalysisStore? {
        get { self[UsageReportStoreKey.self] }
        set { self[UsageReportStoreKey.self] = newValue }
    }
}

/// Check again at activation so a previously focused button or menu item cannot
/// act on a report that has since been superseded.
struct DashboardButton<Label: View>: View {
    @Environment(\.usageReport) private var report
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    init(action: @escaping () -> Void, @ViewBuilder label: @escaping () -> Label) {
        self.action = action
        self.label = label
    }

    init(_ title: String, action: @escaping () -> Void) where Label == Text {
        self.init(action: action) { Text(title) }
    }

    var body: some View {
        Button {
            if report?.reportIsStale != true { action() }
        } label: { label() }
    }
}

private struct ReportAvailability: ViewModifier {
    let analysis: UsageAnalysisStore
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let stale = analysis.reportIsStale
        content.environment(\.usageReport, analysis)
            .disabled(stale && NSApplication.shared.isFullKeyboardAccessEnabled)
            .accessibilityHidden(stale)
            .overlay {
                DashboardPalette.canvas(dark: scheme == .dark)
                    .opacity(stale ? 0.5 : 0)
                    .allowsHitTesting(stale)
                    .accessibilityHidden(true)
            }
    }
}

private struct IndexingIndicator: View {
    let date: Date?
    let reduceMotion: Bool
    @State private var moving = false

    var body: some View {
        let phase = reduceMotion ? 0.5 : date.map { (1 - cos($0.timeIntervalSinceReferenceDate * .pi)) / 2 } ?? (moving ? 1 : 0)
        Capsule().fill(Color.accentColor.opacity(0.17))
            .overlay(alignment: .leading) {
                Capsule().fill(Color.accentColor).frame(width: 16).offset(x: 26 * phase)
            }.frame(width: 42, height: 4)
            .task(id: reduceMotion) {
                guard date == nil, !reduceMotion else { moving = false; return }
                withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { moving = true }
            }.accessibilityHidden(true)
    }
}

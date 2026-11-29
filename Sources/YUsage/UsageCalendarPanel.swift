import SwiftUI
import YUsageCore

struct UsageCalendarPanel: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var tokens: TokenCalendarStore
    @Environment(\.colorScheme) private var appearance
    @State private var range: UsageCalendarRange
    @State private var leadingWeek: Int
    @State private var scrollViewportWidth: CGFloat?
    @State private var selected = Date.now
    @State private var showMissing = false
    private var shape: PixelShape { store.settings.shape }
    private var dark: Bool { appearance == .dark }
    private var ink: Color { Color(nsColor: Agent.codex.ink(dark: dark)) }
    private var paper: Color { Color(nsColor: .controlBackgroundColor) }
    private let calendarScrollSpace = "usageCalendarScroll"

    init(store: UsageStore, tokens: TokenCalendarStore) {
        self.store = store
        self.tokens = tokens
        let range = UsageCalendarRange(anchoredOn: .now)
        _range = State(initialValue: range)
        _leadingWeek = State(initialValue: range.initialWeeks.lowerBound)
    }

    var body: some View {
        GeometryReader { geometry in
            let now = Date.now
            let today = range.calendar.startOfDay(for: now)
            let compact = geometry.size.width < 670
            let inspectorWidth = min(252, max(compact ? 154 : 202, geometry.size.width * 0.31))
            let available = geometry.size.width - inspectorWidth - 1
            let inset: CGFloat = compact ? 12 : 17
            let amounts = tokens.snapshot.days.mapValues { $0.values.reduce(0, +) }
            let visibleDays = range.weeks.flatMap { $0 }.filter(range.includes)
            let peak = visibleDays.compactMap { amounts[range.key($0)] }.max() ?? 0
            let events = calendarEvents(now: now)
            VStack(spacing: 0) {
                header
                Divider()
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        ScrollViewReader { scroll in
                            let layout = CalendarHeatmapLayout(width: available - 2 * inset, visibleWeeks: range.initialWeeks.count)
                            VStack(alignment: .leading, spacing: 9) {
                                rangeHeading { scroll.scrollTo(CalendarWeek(index: $0), anchor: .leading) }
                                calendarGrid(amounts: amounts, peak: peak, events: events, layout: layout, today: today) {
                                    scroll.scrollTo(CalendarWeek(index: $0), anchor: .leading)
                                }
                                .onChange(of: range.monthStarts[0]) {
                                    scroll.scrollTo(CalendarWeek(index: range.initialWeeks.lowerBound), anchor: .leading)
                                }
                                legend
                            }
                            .padding(.horizontal, inset).padding(.vertical, compact ? 11 : 14)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    Divider()
                    ScrollView {
                        dayDetails(events[range.key(selected)] ?? CalendarDayEvents(), compact: inspectorWidth < 220, now: now)
                            .padding(.horizontal, inset).padding(.vertical, compact ? 17 : 22)
                    }
                    .frame(width: inspectorWidth)
                    .background(Color.secondary.opacity(dark ? 0.065 : 0.035))
                }
            }
            .background(paper)
            .overlayPreferenceValue(UsageHoverKey.self) { value in
                if let value { hoverTip(value) }
            }
        }
        .task {
            while !Task.isCancelled {
                tokens.refresh()
                do { try await Task.sleep(for: .seconds(180)) } catch { break }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "calendar").foregroundStyle(ink).accessibilityHidden(true)
            Text("用量日历").font(.system(size: 19, weight: .bold)).accessibilityAddTraits(.isHeader)
            Spacer()
            if tokens.loading {
                ProgressView().controlSize(.small)
                Text("正在汇总本机记录").font(.caption).foregroundStyle(.secondary)
                    .help("\(tokens.snapshot.indexed) / \(tokens.snapshot.fileCount) 个来源文件")
            } else if tokens.failed || tokens.snapshot.unreadable > 0 {
                Text(tokens.failed ? "用量读取失败" : "部分记录暂不可读").font(.caption).foregroundStyle(.secondary)
            }
            Button { tokens.refresh() } label: {
                Image(systemName: "arrow.clockwise").frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(tokens.loading).help("刷新 token 用量").accessibilityLabel("刷新 token 用量")
            Menu {
                PixelShapePicker(store: store).pickerStyle(.inline)
            } label: {
                Image(nsImage: shape.toolbarImage).frame(width: 26, height: 26)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("全局像素形状").accessibilityLabel("全局像素形状").accessibilityValue(shape.name)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
    }

    private func rangeHeading(scrollTo: @escaping (Int) -> Void) -> some View {
        let first = range.calendar.dateComponents([.year, .month], from: range.monthStarts.first!)
        let last = range.calendar.dateComponents([.year, .month], from: range.monthStarts.last!)
        let title = first.year == last.year
            ? "\(first.year!) 年 \(first.month!)–\(last.month!) 月"
            : String(format: "%04d.%02d–%04d.%02d", first.year!, first.month!, last.year!, last.month!)
        let week = leadingWeek
        let previous = range.monthStartWeeks.last { $0 < week } ?? 0
        let nextMonth = range.monthStartWeeks.first { $0 > week } ?? range.lastLeadingWeek
        let next = min(nextMonth, range.lastLeadingWeek)
        return HStack(spacing: 4) {
            Text(title).font(.system(size: 17, weight: .semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.83).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            monthButton("chevron.left", "向左查看月份") { scrollTo(previous) }.disabled(week <= 0)
            Button("今天") {
                let today = Date.now
                let current = UsageCalendarRange(anchoredOn: today)
                if current.monthStarts != range.monthStarts { range = current }
                select(today)
                scrollTo(range.initialWeeks.lowerBound)
            }
            .controlSize(.small).accessibilityLabel("返回今天")
            monthButton("chevron.right", "向右查看月份") { scrollTo(next) }.disabled(week >= range.lastLeadingWeek)
        }
    }

    private func monthButton(_ symbol: String, _ title: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) { Image(systemName: symbol).font(.caption.weight(.semibold)).frame(width: 24, height: 24) }
            .buttonStyle(.plain).help(title).accessibilityLabel(title)
    }

    private func calendarGrid(amounts: [String: Int64], peak: Int64, events: [String: CalendarDayEvents],
                              layout: CalendarHeatmapLayout, today: Date, scrollTo: @escaping (Int) -> Void) -> some View {
        let lastLeadingWeek = range.lastLeadingWeek
        let totals = Dictionary(grouping: range.weeks.flatMap { $0 }.filter(range.includes)) { date in
            range.calendar.dateInterval(of: .month, for: date)!.start
        }.mapValues { days in days.reduce(0) { $0 + (amounts[range.key($1)] ?? 0) } }

        return HStack(alignment: .top, spacing: layout.axisGap) {
            VStack(alignment: .leading, spacing: layout.rowGap) {
                Color.clear.frame(height: layout.headingHeight).accessibilityHidden(true)
                ForEach(["周一", "周二", "周三", "周四", "周五", "周六", "周日"], id: \.self) { day in
                    Text(day).font(.system(size: 10)).foregroundStyle(.secondary)
                        .frame(height: layout.rowHeight)
                }
            }
            .frame(width: layout.axisWidth)
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: layout.rowGap) {
                    HStack(alignment: .top, spacing: layout.columnGap) {
                        ForEach(range.monthStarts.indices, id: \.self) { index in
                            let date = range.monthStarts[index]
                            let next = index + 1 < range.monthStarts.count ? range.monthStartWeeks[index + 1] : range.weeks.count
                            monthLabel(date, calendar: range.calendar, total: totals[date] ?? 0, today: today)
                                .frame(width: layout.width(for: next - range.monthStartWeeks[index]), height: layout.headingHeight,
                                       alignment: .topLeading)
                        }
                    }
                    HStack(alignment: .top, spacing: layout.columnGap) {
                        ForEach(range.weeks.indices, id: \.self) { column in
                            VStack(spacing: layout.rowGap) {
                                ForEach(range.weeks[column], id: \.self) { date in
                                    if range.includes(date) {
                                        let key = range.key(date)
                                        dayCell(date, count: amounts[key] ?? 0, peak: peak,
                                                events: events[key] ?? CalendarDayEvents(), layout: layout, today: today)
                                    } else {
                                        Color.clear.frame(width: layout.columnWidth, height: layout.rowHeight)
                                            .accessibilityHidden(true)
                                    }
                                }
                            }
                            .id(CalendarWeek(index: column))
                        }
                    }
                }
                .frame(width: layout.width(for: range.weeks.count), alignment: .leading)
                .onGeometryChange(for: CalendarScrollMetrics.self) { geometry in
                    let offset = -geometry.frame(in: .named(calendarScrollSpace)).minX
                    let week = min(lastLeadingWeek, max(0, Int((offset + 0.5) / layout.columnStride)))
                    return CalendarScrollMetrics(width: layout.plotWidth, leadingWeek: week)
                } action: { metrics in
                    if scrollViewportWidth != metrics.width {
                        scrollViewportWidth = metrics.width
                        scrollTo(min(leadingWeek, lastLeadingWeek))
                    } else if leadingWeek != metrics.leadingWeek {
                        leadingWeek = metrics.leadingWeek
                    }
                }
            }
            .coordinateSpace(name: calendarScrollSpace)
            .scrollIndicators(.visible)
            .frame(width: layout.plotWidth, height: layout.plotHeight)
            .accessibilityLabel("可横向滚动的一年用量日历")
        }
    }

    private func monthLabel(_ date: Date, calendar: Calendar, total: Int64, today: Date) -> some View {
        let current = calendar.isDate(date, equalTo: today, toGranularity: .month)
        return VStack(alignment: .leading, spacing: 3) {
            Text("\(calendar.component(.month, from: date)) 月")
                .font(.system(size: 12, weight: current ? .semibold : .medium))
                .foregroundStyle(current ? Color.primary : .secondary)
            if total > 0 {
                Text(UsageTokenFormat.compact(total) + " tokens")
                    .font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.78)
                    .accessibilityLabel(UsageTokenFormat.full(total))
                    .usageHoverHelp(UsageTokenFormat.full(total))
            }
        }
    }

    private func dayCell(_ date: Date, count: Int64, peak: Int64, events: CalendarDayEvents,
                         layout: CalendarHeatmapLayout, today: Date) -> some View {
        let resetAgents = Agent.allCases.filter { agent in events.resets.contains { $0.agent == agent } }
        let expiryAgents = Agent.allCases.filter { agent in events.expirations.contains { $0.agent == agent } }
        let isSelected = range.calendar.isDate(date, inSameDayAs: selected)
        let isToday = range.calendar.isDate(date, inSameDayAs: today)
        let isFuture = date > today
        let level = count > 0 && peak > 0 ? min(5, max(1, Int(ceil(sqrt(Double(count) / Double(peak)) * 5)))) : 0
        let label = "用量 " + range.key(date) + "，" + (count > 0 ? UsageTokenFormat.full(count) : "暂无记录") +
            (resetAgents.isEmpty ? "" : "，额度重置：" + resetAgents.map(\.name).joined(separator: "、")) +
            (expiryAgents.isEmpty ? "" : "，重置卡到期：" + expiryAgents.map(\.name).joined(separator: "、"))
        return Button { select(date) } label: {
            ZStack {
                let color = isFuture && level == 0 ? Color.secondary.opacity(dark ? 0.055 : 0.045) : heatColor(level)
                PixelMark(shape: shape, color: color, size: layout.markSize)
                if !resetAgents.isEmpty {
                    resetBorder(resetAgents).frame(width: layout.markSize + 5, height: layout.markSize + 5)
                }
            }
            .frame(width: layout.columnWidth, height: layout.rowHeight)
            .background(ink.opacity(isSelected ? 0.11 : 0), in: RoundedRectangle(cornerRadius: 4))
            .overlay {
                if isSelected || isToday {
                    RoundedRectangle(cornerRadius: 4).strokeBorder(ink, lineWidth: isSelected ? 1.5 : 0.75)
                }
            }
            .overlay(alignment: .topTrailing) {
                if !expiryAgents.isEmpty {
                    expiryMark.font(.system(size: layout.columnWidth < 24 ? 7 : 8, weight: .bold))
                        .padding(1).background(paper, in: RoundedRectangle(cornerRadius: 2))
                        .padding(.trailing, layout.columnWidth < 24 ? 0 : 2)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .usageHoverHelp(label)
    }

    private var expiryMark: some View {
        Image(systemName: "ticket.fill")
            .foregroundStyle(dark ? Color(red: 1, green: 0.70, blue: 0.35) : Color(red: 0.70, green: 0.36, blue: 0.10))
    }

    private func resetBorder(_ agents: [Agent]) -> some View {
        let outline = PixelOutline(shape: shape)
        return ZStack {
            outline.strokeBorder(paper, lineWidth: 2.5)
            ForEach(Array(agents.enumerated()), id: \.element) { index, agent in
                let part = 1 / CGFloat(agents.count)
                outline.inset(by: 1)
                    .trim(from: CGFloat(index) * part, to: CGFloat(index + 1) * part - (agents.count > 1 ? 0.025 : 0))
                    .stroke(Color(nsColor: agent.ink(dark: dark)), lineWidth: 1.75)
            }
        }
    }

    private func calendarEvents(now: Date) -> [String: CalendarDayEvents] {
        var events: [String: CalendarDayEvents] = [:]
        for reset in store.quota.calendarResets(now: now) where range.includes(reset.time) && store.isMonitoring(reset.agent) {
            events[range.key(reset.time), default: CalendarDayEvents()].resets.append(reset)
        }
        for expiry in store.credit.calendarExpirations() where range.includes(expiry.time) && store.isMonitoring(expiry.agent) {
            events[range.key(expiry.time), default: CalendarDayEvents()].expirations.append(expiry)
        }
        return events
    }

    private func heatColor(_ level: Int) -> Color {
        if level == 0 { return Color.secondary.opacity(dark ? 0.09 : 0.06) }
        return ink.opacity((dark ? [0.0,0.14,0.23,0.32,0.41,0.50] : [0.0,0.10,0.22,0.38,0.77,1.0])[level])
    }

    private var heatLegend: some View {
        HStack(spacing: 4) {
            Text("用量低").fixedSize()
            ForEach(1...5, id: \.self) { level in
                PixelMark(shape: shape, color: heatColor(level), size: 10)
            }
            Text("高")
        }
    }

    private var legend: some View {
        HStack(spacing: 9) {
            heatLegend
            Spacer(minLength: 6)
            HStack(spacing: 4) {
                PixelOutline(shape: shape).strokeBorder(ink, lineWidth: 1.5).frame(width: 10, height: 10)
                Text("额度重置")
            }
            HStack(spacing: 4) {
                expiryMark
                Text("重置卡到期")
            }
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    private func dayDetails(_ events: CalendarDayEvents, compact: Bool, now: Date) -> some View {
        let key = range.key(selected)
        let amounts = tokens.snapshot.days[key] ?? [:]
        let sorted = amounts.sorted { $0.value == $1.value ? $0.key.rawValue < $1.key.rawValue : $0.value > $1.value }
        let total = amounts.values.reduce(0, +)
        let components = range.calendar.dateComponents([.month,.day,.weekday], from: selected)
        let weekday = ["周日","周一","周二","周三","周四","周五","周六"][components.weekday! - 1]
        let future = range.calendar.startOfDay(for: selected) > range.calendar.startOfDay(for: .now)
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text("\(components.month!) 月 \(components.day!) 日 · " + weekday)
                    .font(.system(size: 16, weight: .semibold)).accessibilityAddTraits(.isHeader)
                if total > 0 {
                    Text("当日已记录 tokens").font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                    Text(UsageTokenFormat.compact(total))
                        .font(.system(size: 25, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                        .accessibilityLabel("当日合计 " + UsageTokenFormat.full(total))
                        .usageHoverHelp(UsageTokenFormat.full(total))
                } else {
                    Text(future ? "当日用量尚未产生" : tokens.loading ? "正在读取当天记录…" : "当天暂无 token 记录")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            if !events.resets.isEmpty {
                Divider()
                Text("额度重置").font(.headline)
                ForEach(events.resets, id: \.self) { reset in
                    HStack(alignment: .top, spacing: 6) {
                        AgentMark(agent: reset.agent).foregroundStyle(Color(nsColor: reset.agent.ink(dark: dark)))
                            .frame(width: 14, height: 14)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(reset.agent.name + " · " + reset.period.name).font(.system(size: 12, weight: .medium))
                            if let group = reset.group { Text(group).font(.caption).foregroundStyle(.secondary) }
                            let status = reset.status == .confirmed ? "已确认" : reset.status == .scheduled ? "预计" : "待确认"
                            Text(status + " " + PanelDate.clock.string(from: reset.time)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if !events.expirations.isEmpty {
                Divider()
                Text("重置卡到期").font(.headline)
                ForEach(events.expirations, id: \.self) { expiry in
                    HStack(alignment: .top, spacing: 6) {
                        expiryMark.font(.system(size: 12)).frame(width: 14, height: 14).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            let quantity = expiry.quantity.map { " · \($0) 张" } ?? ""
                            Text(expiry.agent.name + quantity).font(.system(size: 12, weight: .medium))
                            let time = PanelDate.clock.string(from: expiry.time)
                            let status = expiry.time <= now ? "原定到期 " : expiry.scheduled ? "计划到期 " : "到期 "
                            Text(status + time).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if !sorted.isEmpty {
                Divider()
                Text("Agent 用量").font(.headline)
            }
            ForEach(sorted, id: \.key) { agent, value in
                let color = Color(nsColor: agent.ink(dark: dark))
                VStack(alignment: .leading, spacing: 4) {
                    let identity = HStack(spacing: 5) {
                        AgentMark(agent: agent).foregroundStyle(color).frame(width: 14, height: 14)
                        Text(agent.name).font(.system(size: 12, weight: .semibold))
                    }
                    .accessibilityHidden(true)
                    let quantity = Text(UsageTokenFormat.compact(value))
                        .font(.callout).monospacedDigit()
                        .accessibilityLabel(agent.name + "，" + UsageTokenFormat.full(value))
                        .usageHoverHelp(UsageTokenFormat.full(value))
                    if compact {
                        VStack(alignment: .leading, spacing: 3) {
                            identity
                            quantity
                        }
                    } else {
                        HStack {
                            identity
                            Spacer(minLength: 6)
                            quantity.lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.13))
                            Capsule().fill(color).frame(width: max(2, proxy.size.width * CGFloat(value) / CGFloat(total)))
                        }
                    }
                    .frame(height: 4)
                    .accessibilityHidden(true)
                }
            }
            let missing = Agent.allCases.filter { amounts[$0] == nil && (store.clients[$0]?.installed == true || store.quota.readings[$0] != nil) }
            if !missing.isEmpty && !future {
                DisclosureGroup("未取得记录（\(missing.count)）", isExpanded: $showMissing) {
                    Text(missing.map(\.name).joined(separator: "、"))
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 3)
                }.font(.caption).foregroundStyle(.secondary).padding(.leading, 15)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func hoverTip(_ target: UsageHoverTarget) -> some View {
        GeometryReader { proxy in
            let bounds = proxy[target.bounds]
            let width = min(max(105, CGFloat(target.text.count) * 6.8 + 20), 280, proxy.size.width - 16)
            let x = max(8, min(bounds.midX - width / 2, proxy.size.width - width - 8))
            Text(target.text)
                .font(.caption).monospacedDigit()
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(paper, in: RoundedRectangle(cornerRadius: 5))
                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.secondary.opacity(0.24)) }
                .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                .frame(width: width)
                .offset(x: x, y: max(6, bounds.minY - 38))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func select(_ date: Date) { selected = date; showMissing = false }
}

private struct CalendarWeek: Hashable {
    let index: Int
}

private struct CalendarScrollMetrics: Equatable, Sendable {
    let width: CGFloat
    let leadingWeek: Int
}

private struct CalendarDayEvents {
    var resets: [CalendarReset] = []
    var expirations: [CalendarCreditExpiration] = []
}

private struct CalendarHeatmapLayout {
    let width: CGFloat
    let visibleWeeks: Int
    let axisWidth: CGFloat = 22
    let axisGap: CGFloat = 6
    let headingHeight: CGFloat = 30
    let rowGap: CGFloat = 2

    var plotWidth: CGFloat { max(150, width - axisWidth - axisGap) }
    var columnGap: CGFloat { plotWidth < 400 ? 2 : 3 }
    var columnWidth: CGFloat { (plotWidth - CGFloat(visibleWeeks - 1) * columnGap) / CGFloat(visibleWeeks) }
    var columnStride: CGFloat { columnWidth + columnGap }
    var rowHeight: CGFloat { min(22, max(15, (columnWidth * 0.59).rounded())) }
    var markSize: CGFloat { rowHeight - 5 }
    var plotHeight: CGFloat { headingHeight + 7 * (rowHeight + rowGap) + 10 }

    func width(for columns: Int) -> CGFloat {
        CGFloat(columns) * (columnWidth + columnGap) - columnGap
    }
}

private struct UsageHoverTarget {
    let text: String
    let bounds: Anchor<CGRect>
}

private struct UsageHoverKey: PreferenceKey {
    static var defaultValue: UsageHoverTarget? { nil }

    static func reduce(value: inout UsageHoverTarget?, nextValue: () -> UsageHoverTarget?) {
        value = nextValue() ?? value
    }
}

private struct UsageHoverHelp: ViewModifier {
    let text: String
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering = $0 }
            .anchorPreference(key: UsageHoverKey.self, value: .bounds) { bounds in
                hovering ? UsageHoverTarget(text: text, bounds: bounds) : nil
            }
    }
}

private extension View {
    func usageHoverHelp(_ text: String) -> some View {
        modifier(UsageHoverHelp(text: text))
    }
}

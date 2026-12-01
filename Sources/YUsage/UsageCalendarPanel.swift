import SwiftUI
import YUsageCore

struct UsageCalendarPanel: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var tokens: TokenCalendarStore
    @StateObject private var analysis: UsageAnalysisStore
    private let snapshotWidth: CGFloat?
    private let fixedNow: Date?
    private let fixtureAgents: [Agent]?
    @Environment(\.colorScheme) private var appearance
    @State private var range = UsageCalendarRange(anchoredOn: .now)
    @State private var selected = Date.now
    @State private var showMissing = false
    private var locale: AppLocale { store.locale }
    private var shape: PixelShape { store.settings.shape }
    private var dark: Bool { appearance == .dark }
    private var ink: Color { Color(nsColor: Agent.codex.ink(dark: dark)) }
    private var paper: Color { Color(nsColor: .controlBackgroundColor) }

    init(store: UsageStore, tokens: TokenCalendarStore, analysis: UsageAnalysisStore? = nil,
         snapshotWidth: CGFloat? = nil, fixedNow: Date? = nil, fixtureAgents: [Agent]? = nil) {
        self.store = store
        self.tokens = tokens
        self.snapshotWidth = snapshotWidth
        self.fixedNow = fixedNow
        self.fixtureAgents = fixtureAgents
        _analysis = StateObject(wrappedValue: analysis ?? UsageAnalysisStore(provider: tokens.makeUsageAnalysisProvider(),
            insights: UsageInsights.make(report:metric:cycles:now:), threshold: store.settings.longContextThreshold))
        _selected = State(initialValue: fixedNow ?? .now)
        _range = State(initialValue: UsageCalendarRange(anchoredOn: fixedNow ?? .now))
    }

    var body: some View {
        Group {
            if let snapshotWidth {
                content(width: snapshotWidth, scroll: { _ in })
            } else {
                GeometryReader { geometry in
                    ScrollViewReader { proxy in
                        ScrollView {
                            content(width: geometry.size.width) { anchor in
                                Task { @MainActor in
                                    await Task.yield()
                                    withAnimation { proxy.scrollTo(anchor, anchor: .top) }
                                }
                            }
                        }
                    }
                }
                .onReceive(tokens.$snapshot) { _ in analysis.refresh() }
                .onChange(of: store.settings.longContextThreshold) { _, value in analysis.threshold = value }
                .task {
                    while !Task.isCancelled {
                        tokens.refresh()
                        do { try await Task.sleep(for: .seconds(180)) } catch { break }
                    }
                }
            }
        }
        .background(paper)
        .overlayPreferenceValue(UsageHoverKey.self) { value in
            if let value { hoverTip(value) }
        }
    }

    private func content(width: CGFloat, scroll: @escaping (DashboardAnchor) -> Void) -> some View {
        let now = fixedNow ?? Date.now
        let inset: CGFloat = width < 520 ? 12 : 17
        let inner = max(1, width - 2 * inset)
        let amounts = tokens.snapshot.days.mapValues { $0.values.reduce(0, +) }
        let peak = range.weeks.flatMap { $0 }.filter(range.includes).compactMap { amounts[range.key($0)] }.max() ?? 0
        let events = calendarEvents(now: now)
        let layout = CalendarHeatmapLayout(width: inner, weeks: range.weeks.count, axisWidth: locale == .english ? 24 : 20)
        return VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            VStack(alignment: .leading, spacing: 9) {
                rangeHeading
                calendarGrid(amounts: amounts, peak: peak, events: events, layout: layout, narrow: width < 520, today: range.calendar.startOfDay(for: now))
                legend
                dayDetails(events[range.key(selected)] ?? CalendarDayEvents(), cardWidth: inner - 28, now: now)
                    .padding(.vertical, 12).padding(.horizontal, 14)
                    .background(Color.secondary.opacity(dark ? 0.065 : 0.035), in: RoundedRectangle(cornerRadius: 8))
                    .padding(.vertical, 8)
                Divider()
                UsageDashboard(analysis: analysis, locale: locale, pageWidth: width, width: inner, shape: shape, selected: selected,
                               selectDay: select, scroll: scroll, setThreshold: store.setLongContextThreshold, heatColor: heatColor, snapshotDate: fixedNow)
                    .padding(.vertical, 5)
            }.padding(.horizontal, inset).padding(.vertical, 14)
        }.frame(width: width, alignment: .leading)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "calendar").foregroundStyle(ink).accessibilityHidden(true)
            Text(locale.text("用量日历")).font(.system(size: 19, weight: .bold)).accessibilityAddTraits(.isHeader)
            Spacer()
            if tokens.loading {
                ProgressView().controlSize(.small)
                Text(locale.text("正在汇总本机记录")).font(.caption).foregroundStyle(.secondary)
                    .help(locale.text("%lld / %lld 个来源文件", tokens.snapshot.indexed, tokens.snapshot.fileCount))
            } else if tokens.failed || tokens.snapshot.unreadable > 0 {
                Text(locale.text(tokens.failed ? "用量读取失败" : "部分记录暂不可读"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button { tokens.refresh() } label: {
                Image(systemName: "arrow.clockwise").frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(tokens.loading).help(locale.text("刷新 token 用量")).accessibilityLabel(locale.text("刷新 token 用量"))
            Menu {
                PixelShapePicker(store: store).pickerStyle(.inline)
            } label: {
                Image(nsImage: shape.toolbarImage).frame(width: 26, height: 26)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help(locale.text("全局像素形状")).accessibilityLabel(locale.text("全局像素形状"))
            .accessibilityValue(locale.text(shape.name))
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
    }

    private var rangeHeading: some View {
        HStack(spacing: 4) {
            Text(rangeTitle).font(.system(size: 17, weight: .semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.83).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            Button(locale.text("今天")) {
                let today = fixedNow ?? Date.now
                let current = UsageCalendarRange(anchoredOn: today)
                if current.monthStarts != range.monthStarts { range = current }
                select(today)
            }
            .controlSize(.small).accessibilityLabel(locale.text("返回今天"))
        }
    }

    private var rangeTitle: String {
        let start = range.monthStarts.first!
        let end = range.monthStarts.last!
        let first = range.calendar.dateComponents([.year, .month], from: start)
        let last = range.calendar.dateComponents([.year, .month], from: end)
        if locale == .english {
            let month = Date.FormatStyle().month(.abbreviated).locale(locale.foundation)
            let startText = start.formatted(first.year == last.year ? month : month.year())
            return startText + " – " + end.formatted(month.year())
        }
        return first.year == last.year
            ? "\(first.year!) 年 \(first.month!)–\(last.month!) 月"
            : String(format: "%04d.%02d–%04d.%02d", first.year!, first.month!, last.year!, last.month!)
    }

    private func calendarGrid(amounts: [String: Int64], peak: Int64, events: [String: CalendarDayEvents],
                              layout: CalendarHeatmapLayout, narrow: Bool, today: Date) -> some View {
        let totals = Dictionary(grouping: range.weeks.flatMap { $0 }.filter(range.includes)) { date in
            range.calendar.dateInterval(of: .month, for: date)!.start
        }.mapValues { days in days.reduce(0) { $0 + (amounts[range.key($1)] ?? 0) } }

        return HStack(alignment: .top, spacing: layout.axisGap) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: layout.headingHeight).accessibilityHidden(true)
                let weekdays = locale == .simplifiedChinese
                    ? ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
                    : ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
                ForEach(weekdays.indices, id: \.self) { i in
                    let day = weekdays[i]
                    if narrow && i % 2 == 1 {
                        Color.clear.frame(height: layout.cellPitch)
                    } else {
                        Text(narrow && locale == .simplifiedChinese ? String(day.suffix(1)) : day)
                            .font(.system(size: narrow ? 10 : min(10, layout.cellPitch * 0.78)))
                            .foregroundStyle(.secondary).fixedSize()
                            .frame(height: layout.cellPitch).accessibilityLabel(day)
                    }
                }
            }
            .frame(width: layout.axisWidth)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(range.monthStarts.indices, id: \.self) { index in
                        let date = range.monthStarts[index]
                        let next = index + 1 < range.monthStarts.count ? range.monthStartWeeks[index + 1] : range.weeks.count
                        monthLabel(date, calendar: range.calendar, total: totals[date] ?? 0, narrow: narrow, today: today)
                            .padding(.leading, layout.markInset)
                            .frame(width: layout.width(for: next - range.monthStartWeeks[index]), height: layout.headingHeight,
                                   alignment: .topLeading)
                    }
                }
                HStack(alignment: .top, spacing: 0) {
                    ForEach(range.weeks.indices, id: \.self) { column in
                        VStack(spacing: 0) {
                            ForEach(range.weeks[column], id: \.self) { date in
                                if range.includes(date) {
                                    let key = range.key(date)
                                    dayCell(date, count: amounts[key] ?? 0, peak: peak,
                                            events: events[key] ?? CalendarDayEvents(), layout: layout, today: today)
                                } else {
                                    Color.clear.frame(width: layout.cellPitch, height: layout.cellPitch)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(locale.text("一年用量日历"))
    }

    private func monthLabel(_ date: Date, calendar: Calendar, total: Int64, narrow: Bool, today: Date) -> some View {
        let current = calendar.isDate(date, equalTo: today, toGranularity: .month)
        let name = locale == .simplifiedChinese ? "\(calendar.component(.month, from: date))月"
            : date.formatted(.dateTime.month(.abbreviated).locale(locale.foundation))
        return VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.system(size: 11, weight: current ? .semibold : .medium))
                .foregroundStyle(current ? Color.primary : .secondary)
                .lineLimit(1).minimumScaleFactor(0.75)
            if total > 0 {
                Group {
                    if narrow {
                        ViewThatFits(in: .horizontal) {
                            Text(UsageTokenFormat.compact(total, locale: locale, fractionDigits: 1, rounding: .toNearestOrAwayFromZero)).fixedSize()
                            Text(locale.text("约%@", UsageTokenFormat.compact(total, locale: locale, fractionDigits: 0, rounding: .toNearestOrAwayFromZero)))
                        }
                    } else { Text(UsageTokenFormat.compact(total, locale: locale)) }
                }
                    .font(.system(size: 9)).foregroundStyle(.secondary).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(narrow ? 0.9 : 0.72)
                    .accessibilityLabel(UsageTokenFormat.full(total, locale: locale))
                    .usageHoverHelp(UsageTokenFormat.full(total, locale: locale))
            }
        }
    }

    private func dayCell(_ date: Date, count: Int64, peak: Int64, events: CalendarDayEvents,
                         layout: CalendarHeatmapLayout, today: Date) -> some View {
        let resetAgents = Agent.allCases.filter { agent in events.resets.contains { $0.agent == agent } }
        let expiryAgents = Agent.allCases.filter { agent in events.expirations.contains { $0.agent == agent } }
        let hasExpiry = !expiryAgents.isEmpty
        let isSelected = range.calendar.isDate(date, inSameDayAs: selected)
        let isFuture = date > today
        let level = count > 0 && peak > 0 ? min(5, max(1, Int(ceil(sqrt(Double(count) / Double(peak)) * 5)))) : 0
        let usage = count > 0 ? UsageTokenFormat.full(count, locale: locale) : locale.text("暂无记录")
        let label = locale.text("用量 %@，%@", range.key(date), usage) +
            (resetAgents.isEmpty ? "" : locale.text("，额度重置：%@", locale.list(resetAgents.map(\.name)))) +
            (expiryAgents.isEmpty ? "" : locale.text("，重置卡到期：%@", locale.list(expiryAgents.map(\.name))))
        let usageColor = isFuture && level == 0
            ? Color.secondary.opacity(dark ? 0.055 : 0.045)
            : heatColor(level)
        return Button { select(date) } label: {
            ZStack(alignment: .topTrailing) {
                PixelMark(shape: shape, color: isSelected ? .accentColor : usageColor, size: layout.markSize)
                if !resetAgents.isEmpty {
                    resetBorder(resetAgents).frame(width: layout.markSize, height: layout.markSize)
                }
                if hasExpiry {
                    expiryMark.font(.system(size: layout.badgeSize, weight: .bold))
                        .padding(0.5)
                        .background(paper, in: RoundedRectangle(cornerRadius: 1))
                        .accessibilityHidden(true)
                }
            }
            .frame(width: layout.cellPitch, height: layout.cellPitch)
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
            outline.strokeBorder(paper, lineWidth: 1.5)
            ForEach(Array(agents.enumerated()), id: \.element) { index, agent in
                let part = 1 / CGFloat(agents.count)
                outline.inset(by: 0.5)
                    .trim(from: CGFloat(index) * part, to: CGFloat(index + 1) * part - (agents.count > 1 ? 0.025 : 0))
                    .stroke(Color(nsColor: agent.ink(dark: dark)), lineWidth: 1)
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
            Text(locale.text("用量低")).fixedSize()
            ForEach(1...5, id: \.self) { level in
                PixelMark(shape: shape, color: heatColor(level), size: 10)
            }
            Text(locale.text("高"))
        }
    }

    private var legend: some View {
        HStack(spacing: 9) {
            heatLegend
            Spacer(minLength: 6)
            HStack(spacing: 4) {
                PixelOutline(shape: shape).strokeBorder(ink, lineWidth: 1.5).frame(width: 10, height: 10)
                Text(locale.text("额度重置"))
            }
            HStack(spacing: 4) {
                expiryMark
                Text(locale.text("重置卡到期"))
            }
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    private struct ResetGroup: Hashable {
        let agent: Agent
        let period: QuotaPeriod
        let group: String?

        init(_ reset: CalendarReset) {
            agent = reset.agent
            period = reset.period
            group = reset.group
        }
    }

    private func resetDetails(_ group: ResetGroup, records: [CalendarReset]) -> some View {
        HStack(alignment: .top, spacing: 6) {
            AgentMark(agent: group.agent).foregroundStyle(Color(nsColor: group.agent.ink(dark: dark)))
                .frame(width: 14, height: 14)
            VStack(alignment: .leading, spacing: 2) {
                Text(group.agent.name + " · " + locale.period(group.period)).font(.system(size: 12, weight: .medium))
                if let name = group.group { Text(locale.group(name)).font(.caption).foregroundStyle(.secondary) }
                ForEach([CalendarReset.Status.confirmed, .awaiting, .scheduled], id: \.self) { status in
                    let times = records.filter { $0.status == status }.map { PanelDate.clock.string(from: $0.time) }
                    if !times.isEmpty {
                        let key = status == .confirmed ? "已确认 %@" : status == .scheduled ? "预计 %@" : "待确认 %@"
                        Text(locale.text(key, locale.list(times))).font(.caption).monospacedDigit()
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func dayDetails(_ events: CalendarDayEvents, cardWidth: CGFloat, now: Date) -> some View {
        let compact = cardWidth < 600
        let key = range.key(selected)
        let amounts = tokens.snapshot.days[key] ?? [:]
        let sorted = amounts.sorted { $0.value == $1.value ? $0.key.rawValue < $1.key.rawValue : $0.value > $1.value }
        let total = amounts.values.reduce(0, +)
        let future = range.calendar.startOfDay(for: selected) > range.calendar.startOfDay(for: now)
        let summary = VStack(alignment: .leading, spacing: 5) {
            Text(dayHeading)
                .font(.system(size: 14, weight: .semibold)).accessibilityAddTraits(.isHeader)
            if total > 0 {
                Text(locale.text("当日已记录 tokens")).font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                Text(UsageTokenFormat.compact(total, locale: locale, rounding: .toNearestOrAwayFromZero))
                    .font(.system(size: 23, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                    .accessibilityLabel(locale.text("当日合计 %@", UsageTokenFormat.full(total, locale: locale)))
                    .usageHoverHelp(UsageTokenFormat.full(total, locale: locale))
            } else {
                Text(locale.text(future ? "当日用量尚未产生" : tokens.loading ? "正在读取当天记录…" : "当天暂无 token 记录"))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        let resets = Dictionary(grouping: events.resets, by: ResetGroup.init)
        // The ledger returns chronological events. Keep the order of first appearance.
        var seen = Set<ResetGroup>()
        let groups = events.resets.map(ResetGroup.init).filter { seen.insert($0).inserted }
        let wideEvents = events.resets.count + events.expirations.count > 2
        // Four equal columns fit the 640pt window. Smaller cards wrap in pairs.
        let columns = cardWidth >= 560 ? 4 : 2
        let itemWidth = wideEvents ? (cardWidth - CGFloat(columns - 1) * 12) / CGFloat(columns) : nil
        let eventLayout = wideEvents ? AnyLayout(AnalysisFlow(spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
        let resetHeading = Text(locale.text("额度重置")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        let expiryHeading = Text(locale.text("重置卡到期")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        let eventList = VStack(alignment: .leading, spacing: 5) {
            if wideEvents {
                HStack {
                    if !groups.isEmpty { resetHeading }
                    if !events.expirations.isEmpty { expiryHeading }
                }
            }
            eventLayout {
                if !wideEvents && !groups.isEmpty { resetHeading }
                ForEach(groups, id: \.self) { group in
                    resetDetails(group, records: resets[group] ?? []).frame(width: itemWidth, alignment: .leading)
                }
                if !wideEvents && !events.expirations.isEmpty { expiryHeading }
                ForEach(events.expirations, id: \.self) { expiry in
                    HStack(alignment: .top, spacing: 6) {
                        expiryMark.font(.system(size: 12)).frame(width: 14, height: 14).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            let quantity = expiry.quantity.map { " · " + locale.cardCount($0) } ?? ""
                            Text(expiry.agent.name + quantity).font(.system(size: 12, weight: .medium))
                            let time = PanelDate.clock.string(from: expiry.time)
                            let status = expiry.time <= now ? "原定到期 %@" : expiry.scheduled ? "计划到期 %@" : "到期 %@"
                            Text(locale.text(status, time)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }.frame(width: itemWidth, alignment: .leading)
                }
            }
        }
        let hasEvents = !events.resets.isEmpty || !events.expirations.isEmpty
        let agentList = { (columns: Int) in
            VStack(alignment: .leading, spacing: 6) {
                if !sorted.isEmpty {
                    Text(locale.text("Agent 用量")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 7) {
                    ForEach(0..<((sorted.count + columns - 1) / columns), id: \.self) { row in
                        GridRow {
                            ForEach(0..<columns, id: \.self) { column in
                                let index = row * columns + column
                                if index < sorted.count {
                                    let (agent, value) = sorted[index]
                                    agentRow(agent, value: value, total: total)
                                }
                            }
                        }
                    }
                }
                let monitored = fixtureAgents ?? Agent.allCases.filter { store.clients[$0]?.installed == true || store.quota.readings[$0] != nil }
                let missing = monitored.filter { amounts[$0] == nil }
                if !missing.isEmpty && !future {
                    DisclosureGroup(locale.text("未取得记录（%lld）", missing.count), isExpanded: $showMissing) {
                        Text(locale.list(missing.map(\.name)))
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 3)
                    }.font(.caption).foregroundStyle(.secondary).padding(.leading, 15)
                }
            }
        }
        let layout = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 18))
        return VStack(alignment: .leading, spacing: 12) {
            layout {
                summary.frame(width: compact ? nil : 150, alignment: .leading)
                let agentWidth = compact ? cardWidth : cardWidth - 168 - (hasEvents && !wideEvents ? 168 : 0)
                let columns = max(1, min(sorted.count, Int((agentWidth + 18) / 168)))
                agentList(columns).frame(maxWidth: .infinity, alignment: .leading)
                if hasEvents && !wideEvents { eventList.frame(width: compact ? nil : 150, alignment: .leading) }
            }
            if wideEvents { eventList.frame(maxWidth: .infinity, alignment: .leading) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func agentRow(_ agent: Agent, value: Int64, total: Int64) -> some View {
        let color = Color(nsColor: agent.ink(dark: dark))
        return VStack(alignment: .leading, spacing: 4) {
            let identity = HStack(spacing: 5) {
                AgentMark(agent: agent).foregroundStyle(color).frame(width: 14, height: 14)
                Text(agent.name).font(.system(size: 12, weight: .semibold))
            }
            .accessibilityHidden(true)
            let quantity = Text(UsageTokenFormat.compact(value, locale: locale, rounding: .toNearestOrAwayFromZero))
                .font(.callout).monospacedDigit()
                .accessibilityLabel(locale.text("%@，%@", agent.name, UsageTokenFormat.full(value, locale: locale)))
                .usageHoverHelp(UsageTokenFormat.full(value, locale: locale))
            HStack {
                identity
                Spacer(minLength: 6)
                quantity.lineLimit(1).minimumScaleFactor(0.8)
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

    private var dayHeading: String {
        if locale == .english {
            return selected.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().locale(locale.foundation))
        }
        let components = range.calendar.dateComponents([.month, .day, .weekday], from: selected)
        let weekday = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][components.weekday! - 1]
        return "\(components.month!) 月 \(components.day!) 日 · " + weekday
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

    private func select(_ date: Date) {
        if !range.includes(date) { range = UsageCalendarRange(anchoredOn: date) }
        selected = date
        showMissing = false
    }
}

private struct CalendarDayEvents {
    var resets: [CalendarReset] = []
    var expirations: [CalendarCreditExpiration] = []
}

private struct CalendarHeatmapLayout {
    let width: CGFloat
    let weeks: Int
    let axisWidth: CGFloat
    let axisGap: CGFloat = 6
    let headingHeight: CGFloat = 27
    private let referenceMark: CGFloat = 22
    private let referencePitch: CGFloat = 28.4

    var cellPitch: CGFloat {
        let gridWidth = width - axisWidth - axisGap
        return min(referencePitch, max(1, gridWidth / CGFloat(weeks)))
    }
    var markSize: CGFloat { cellPitch * referenceMark / referencePitch }
    var markInset: CGFloat { (cellPitch - markSize) / 2 }
    var badgeSize: CGFloat { min(9, max(4.5, markSize * 0.49)) }

    func width(for columns: Int) -> CGFloat { CGFloat(columns) * cellPitch }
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

extension View {
    func usageHoverHelp(_ text: String) -> some View {
        modifier(UsageHoverHelp(text: text))
    }
}

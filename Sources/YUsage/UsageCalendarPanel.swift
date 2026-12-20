import SwiftUI
import YUsageCore

struct UsageCalendarPanel: View {
    let store: UsageStore
    let tokens: TokenCalendarStore
    @StateObject private var eventCache: CalendarEventCache
    @State private var analysis: UsageAnalysisStore
    private let snapshotWidth: CGFloat?
    private let fixedNow: Date?
    private let fixtureAgents: [Agent]?
    @Environment(\.colorScheme) private var appearance
    @State private var range: UsageCalendarRange
    @State private var selected: Date
    @State private var showMissing = false
    @State private var locale: AppLocale
    @State private var shape: PixelShape
    private var dark: Bool { appearance == .dark }
    private var ink: Color { Color(nsColor: Agent.codex.ink(dark: dark)) }
    private var paper: Color { Color(nsColor: .controlBackgroundColor) }

    init(store: UsageStore, tokens: TokenCalendarStore, analysis: UsageAnalysisStore? = nil,
         snapshotWidth: CGFloat? = nil, fixedNow: Date? = nil, fixtureAgents: [Agent]? = nil) {
        self.store = store
        _locale = State(initialValue: store.locale)
        _shape = State(initialValue: store.settings.shape)
        self.tokens = tokens
        self.snapshotWidth = snapshotWidth
        self.fixedNow = fixedNow
        self.fixtureAgents = fixtureAgents
        _eventCache = StateObject(wrappedValue: CalendarEventCache(store: store))
        _analysis = State(wrappedValue: analysis ?? UsageAnalysisStore(provider: tokens.makeUsageAnalysisProvider(),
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
                                withAnimation { proxy.scrollTo(anchor, anchor: .top) }
                            }
                        }
                    }
                }
                .onReceive(tokens.$snapshot) { snapshot in
                    if tokens.loading {
                        analysis.indexProgress(snapshot)
                    } else if tokens.failed || tokens.hasInitialIndex || snapshot.revision > 0 || !snapshot.days.isEmpty {
                        analysis.indexUpdated(snapshot, failed: tokens.failed)
                    }
                }
                .onReceive(tokens.$loading.removeDuplicates().dropFirst()) { loading in
                    if !loading {
                        analysis.indexUpdated(tokens.snapshot, scanFinished: true, failed: tokens.failed)
                        Task { await analysis.refreshCycles() }
                    }
                }
                .task {
                    while !Task.isCancelled {
                        tokens.refresh()
                        do { try await Task.sleep(for: .seconds(180)) } catch { break }
                    }
                }
            }
        }
        .onReceive(store.$settings) { settings in
            let language = settings.selectedLanguage.resolved()
            if locale != language { locale = language }
            if shape != settings.shape { shape = settings.shape }
            if analysis.threshold != settings.longContextThreshold { analysis.threshold = settings.longContextThreshold }
        }
        .background(paper)
        .overlayPreferenceValue(UsageHoverKey.self) { value in
            if let value { hoverTip(value) }
        }
    }

    private func content(width: CGFloat, scroll: @escaping (DashboardAnchor) -> Void) -> some View {
        let inset: CGFloat = width < 520 ? 12 : 17
        let inner = max(1, width - 2 * inset)
        return VStack(alignment: .leading, spacing: 0) {
            CalendarHeader(store: store, tokens: tokens)
            Divider()
            VStack(alignment: .leading, spacing: 9) {
                CalendarDaysSection(store: store, tokens: tokens) { days in
                    calendarOverview(days: days, width: width, inner: inner, now: fixedNow ?? .now, scroll: scroll)
                }
            }.padding(.horizontal, inset).padding(.top, 14).padding(.bottom, 9)
            Divider()
            UsageDashboard(analysis: analysis, locale: locale, pageWidth: width, width: inner, shape: shape, selected: $selected,
                           selectDay: select, scroll: scroll, setThreshold: store.setLongContextThreshold, heatColor: heatColor, retryIndex: { tokens.refresh() }, snapshotDate: fixedNow, fullPage: snapshotWidth != nil)
                .padding(.horizontal, inset).padding(.vertical, 14)
                .background(DashboardPalette.canvas(dark: dark))
        }.frame(width: width, alignment: .leading)
        .coordinateSpace(name: "usageCalendarContent")
    }

    @ViewBuilder private func calendarOverview(days: [String: [Agent: Int64]], width: CGFloat, inner: CGFloat, now: Date, scroll: @escaping (DashboardAnchor) -> Void) -> some View {
        let amounts = tokens.amounts
        let firstMonth = range.key(range.monthStarts[0]).prefix(7)
        let lastMonth = range.key(range.monthStarts.last!).prefix(7)
        let peak = tokens.monthlyPeaks.filter { firstMonth...lastMonth ~= $0.key[...] }.values.max() ?? 0
        let events = eventCache.events(in: range, now: now)
        let layout = CalendarHeatmapLayout(width: inner, weeks: range.weeks.count, axisWidth: locale == .english ? 24 : 20)
        rangeHeading
        calendarGrid(amounts: amounts, peak: peak, events: events, layout: layout, narrow: width < 520, today: range.calendar.startOfDay(for: now))
        legend
        dayDetails(days: days, events[range.key(selected)] ?? CalendarDayEvents(), cardWidth: inner - 28, now: now, scroll: scroll)
            .padding(.vertical, 12).padding(.horizontal, 14)
            .background(Color.secondary.opacity(dark ? 0.065 : 0.035), in: RoundedRectangle(cornerRadius: 8))
            .padding(.vertical, 8)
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
                        monthLabel(date, calendar: range.calendar, total: tokens.monthlyTotals[String(range.key(date).prefix(7))] ?? 0, narrow: narrow, today: today)
                            .padding(.leading, layout.markInset)
                            .frame(width: layout.width(for: next - range.monthStartWeeks[index]), height: layout.headingHeight,
                                   alignment: .topLeading)
                    }
                }
                let cells = heatDays(amounts: amounts, peak: peak, events: events, today: today)
                CalendarMarks(cells: cells, layout: layout, shape: shape, color: { level in
                    switch level {
                    case .selected: .accentColor
                    case .future: Color.secondary.opacity(dark ? 0.055 : 0.045)
                    case .usage(let level): heatColor(level)
                    }
                }, label: dayLabel, select: select) { cell in
                    dayCell(cell.date, count: cell.count, peak: peak, events: cell.events, layout: layout, today: today)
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
                            Text(UsageTokenFormat.compact(total, locale: locale, fractionDigits: 1)).fixedSize()
                            Text(locale.text("约%@", UsageTokenFormat.compact(total, locale: locale, fractionDigits: 0)))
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

    private func heatDays(amounts: [String: Int64], peak: Int64, events: [String: CalendarDayEvents], today: Date) -> [HeatDay] {
        let selectedDay = range.calendar.startOfDay(for: selected)
        return range.weeks.enumerated().flatMap { column, week in
            week.enumerated().compactMap { row, date in
                guard range.includes(date) else { return nil }
                let key = range.key(date), amount = amounts[key] ?? 0
                let level = Self.level(amount, peak)
                let tone: HeatDay.Tone
                if date == selectedDay { tone = .selected }
                else if date > today && level == 0 { tone = .future }
                else { tone = .usage(level) }
                return HeatDay(date: date, key: key, count: amount, events: events[key] ?? CalendarDayEvents(),
                               column: column, row: row, tone: tone)
            }
        }
    }

    private static func level(_ count: Int64, _ peak: Int64) -> Int {
        count > 0 && peak > 0 ? min(5, max(1, Int(ceil(sqrt(Double(count) / Double(peak)) * 5)))) : 0
    }

    private func dayLabel(_ day: HeatDay) -> String {
        dayLabel(key: day.key, count: day.count, resetAgents: day.events.resetAgents, expiryAgents: day.events.expiryAgents)
    }

    private func dayLabel(key: String, count: Int64, resetAgents: [Agent], expiryAgents: [Agent]) -> String {
        let usage = count > 0 ? UsageTokenFormat.full(count, locale: locale) : locale.text("暂无记录")
        return locale.text("用量 %@，%@", key, usage) +
            (resetAgents.isEmpty ? "" : locale.text("，额度重置：%@", locale.list(resetAgents.map(\.name)))) +
            (expiryAgents.isEmpty ? "" : locale.text("，重置卡到期：%@", locale.list(expiryAgents.map(\.name))))
    }

    private func dayCell(_ date: Date, count: Int64, peak: Int64, events: CalendarDayEvents,
                         layout: CalendarHeatmapLayout, today: Date) -> some View {
        let resetAgents = events.resetAgents, expiryAgents = events.expiryAgents
        let hasExpiry = !expiryAgents.isEmpty
        let isSelected = range.calendar.isDate(date, inSameDayAs: selected)
        let isFuture = date > today
        let level = Self.level(count, peak)
        let label = dayLabel(key: range.key(date), count: count, resetAgents: resetAgents, expiryAgents: expiryAgents)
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
            agent = reset.agent.quotaOwner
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

    private func dayDetails(days: [String: [Agent: Int64]], _ events: CalendarDayEvents, cardWidth: CGFloat, now: Date, scroll: @escaping (DashboardAnchor) -> Void) -> some View {
        let compact = cardWidth < 600
        let key = range.key(selected)
        let amounts = (days[key] ?? [:]).reduce(into: [Agent: Int64]()) { totals, row in
            totals[row.key.quotaOwner, default: 0] += row.value
        }
        let sorted = amounts.sorted { $0.value == $1.value ? $0.key.rawValue < $1.key.rawValue : $0.value > $1.value }
        let total = amounts.values.reduce(0, +)
        let future = range.calendar.startOfDay(for: selected) > range.calendar.startOfDay(for: now)
        let summary = VStack(alignment: .leading, spacing: 5) {
            Text(dayHeading)
                .font(.system(size: 14, weight: .semibold)).accessibilityAddTraits(.isHeader)
            if total > 0 {
                Text(locale.text("当日已记录 tokens")).font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                Text(UsageTokenFormat.compact(total, locale: locale))
                    .font(.system(size: 23, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                    .accessibilityLabel(locale.text("当日合计 %@", UsageTokenFormat.full(total, locale: locale)))
                    .usageHoverHelp(UsageTokenFormat.full(total, locale: locale))
                if !future {
                    Button(locale.text("查看当日会话")) {
                        analysis.showDay(selected)
                        scroll(.sessions)
                    }.font(.caption).buttonStyle(.link)
                }
            } else {
                CalendarDayStatus(tokens: tokens, future: future, locale: locale)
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
                            Text(expiry.agent.quotaOwner.name + quantity).font(.system(size: 12, weight: .medium))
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
                let monitored = fixtureAgents.map(MenuSelection.quotaAgents) ?? store.availableAgents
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
            let quantity = Text(UsageTokenFormat.compact(value, locale: locale))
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
        if analysis.range == .day { analysis.showDay(date) }
        showMissing = false
    }
}

private struct CalendarDaysSection<Content: View>: View {
    @ObservedObject var store: UsageStore
    let tokens: TokenCalendarStore
    @ViewBuilder var content: ([String: [Agent: Int64]]) -> Content
    @State private var days: [String: [Agent: Int64]]

    init(store: UsageStore, tokens: TokenCalendarStore, @ViewBuilder content: @escaping ([String: [Agent: Int64]]) -> Content) {
        self.store = store
        self.tokens = tokens
        self.content = content
        _days = State(initialValue: tokens.snapshot.days)
    }

    var body: some View {
        content(days)
            .onReceive(tokens.$snapshot.map(\.days).removeDuplicates()) { if days != $0 { days = $0 } }
    }
}

private struct CalendarDayStatus: View {
    @ObservedObject var tokens: TokenCalendarStore
    let future: Bool, locale: AppLocale
    var body: some View {
        Text(locale.text(future ? "当日用量尚未产生" : tokens.loading ? "正在读取当天记录…" : "当天暂无 token 记录"))
    }
}

private struct CalendarHeader: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var tokens: TokenCalendarStore
    @Environment(\.colorScheme) private var scheme
    var locale: AppLocale { store.locale }
    var shape: PixelShape { store.settings.shape }
    var ink: Color { Color(nsColor: Agent.codex.ink(dark: scheme == .dark)) }
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "calendar").foregroundStyle(ink).accessibilityHidden(true)
            Text(locale.text("用量日历")).font(.system(size: 19, weight: .bold)).accessibilityAddTraits(.isHeader)
            Spacer()
            if tokens.loading {
                ProgressView().controlSize(.small)
                Text(locale.text("正在汇总本机记录")).font(.caption).foregroundStyle(.secondary)
                    .help(locale.text("%lld / %lld 个来源文件", tokens.snapshot.indexed, tokens.snapshot.fileCount))
            } else if tokens.failed || tokens.snapshot.unreadable > 0 {
                Text(tokens.failed ? locale.text("用量读取失败") : IndexReadIssue.unreadable(tokens.snapshot.unreadable).message(locale))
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
            AppSettingsButton(store: store)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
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

extension View {
    func usageHoverAnchor(_ text: String) -> some View {
        anchorPreference(key: UsageHoverKey.self, value: .bounds) { UsageHoverTarget(text: text, bounds: $0) }
    }

    func usageHoverHelp(_ text: String) -> some View {
        modifier(UsageHoverHelp(text: text))
    }
}

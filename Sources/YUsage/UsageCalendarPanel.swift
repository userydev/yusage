import SwiftUI
import YUsageCore

struct UsageCalendarPanel: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var tokens: TokenCalendarStore
    @Environment(\.colorScheme) private var appearance
    @State private var selected = Date.now
    @State private var showMissing = false
    private var dark: Bool { appearance == .dark }
    private var ink: Color { Color(nsColor: Agent.codex.ink(dark: dark)) }
    private var paper: Color { Color(nsColor: .controlBackgroundColor) }

    var body: some View {
        GeometryReader { geometry in
            let month = UsageCalendarMonth(containing: selected)
            let compact = geometry.size.width < 670
            let inspectorWidth = min(252, max(compact ? 154 : 202, geometry.size.width * 0.31))
            let available = geometry.size.width - inspectorWidth - 1
            let amounts = tokens.snapshot.days.mapValues { $0.values.reduce(0, +) }
            let visibleDays = month.dates.filter(month.includes).compactMap { amounts[month.key($0)] }
            let resets = Dictionary(grouping: store.quota.calendarResets(now: .now).filter { store.isMonitoring($0.agent) }) {
                month.key($0.time)
            }
            let markedAgents = Set(month.dates.flatMap { resets[month.key($0)] ?? [] }.map(\.agent))
            let rowBudget = (geometry.size.height - (available < 490 ? 235 : 226)) / CGFloat(month.dates.count / 7)
            let cellHeight = min(66, max(30, floor(rowBudget)))
            VStack(spacing: 0) {
                header
                Divider()
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: compact ? 12 : 17) {
                            monthHeading(month, total: visibleDays.reduce(0, +), compact: available < 420)
                            calendarGrid(month, amounts: amounts, peak: visibleDays.max() ?? 0, resets: resets, width: available, cellHeight: cellHeight)
                            legend(Agent.allCases.filter(markedAgents.contains))
                        }
                        .padding(.horizontal, compact ? 12 : 17).padding(.vertical, compact ? 16 : 21)
                    }
                    .frame(maxWidth: .infinity)
                    Divider()
                    ScrollView {
                        dayDetails(month, resets: resets[month.key(selected)] ?? [], compact: inspectorWidth < 220)
                            .padding(.horizontal, compact ? 12 : 17).padding(.vertical, compact ? 17 : 22)
                    }
                    .frame(width: inspectorWidth)
                    .background(Color.secondary.opacity(dark ? 0.065 : 0.035))
                }
            }
            .background(paper)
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
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
    }

    private func monthHeading(_ month: UsageCalendarMonth, total: Int64, compact: Bool) -> some View {
        let c = month.calendar.dateComponents([.year,.month], from: month.start)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text("\(String(c.year!)) 年 \(c.month!) 月")
                    .font(.system(size: compact ? 18 : 23, weight: .semibold)).fixedSize()
                Spacer(minLength: 2)
                monthButton("chevron.left", "上个月") { select(month.moving(selected, months: -1)) }
                Button("今天") { select(.now) }.controlSize(.small).accessibilityLabel("返回今天")
                monthButton("chevron.right", "下个月") { select(month.moving(selected, months: 1)) }
            }
            Text(total > 0 ? "本月已记录 " + abbreviated(total) + " tokens" : tokens.loading ? "正在汇总本月用量…" : "本月暂无用量记录")
                .font(.callout).foregroundStyle(.secondary).monospacedDigit().help("\(total.formatted()) tokens")
        }
    }

    private func monthButton(_ symbol: String, _ title: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) { Image(systemName: symbol).font(.caption.weight(.semibold)).frame(width: 23, height: 25) }
            .buttonStyle(.plain).help(title).accessibilityLabel(title)
    }

    private func calendarGrid(_ month: UsageCalendarMonth, amounts: [String:Int64], peak: Int64,
                              resets: [String:[CalendarReset]], width: CGFloat, cellHeight: CGFloat) -> some View {
        let gap: CGFloat = width < 405 ? 3 : 5
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: gap), count: 7)
        return LazyVGrid(columns: columns, spacing: gap) {
            ForEach(["一","二","三","四","五","六","日"], id: \.self) { day in
                Text("周" + day).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.bottom, 3)
            }
            ForEach(month.dates, id: \.self) { date in
                let key = month.key(date)
                let count = amounts[key] ?? 0
                let events = resets[key] ?? []
                let agents = Agent.allCases.filter { agent in events.contains { $0.agent == agent } }
                let inside = month.includes(date)
                let isSelected = month.calendar.isDate(date, inSameDayAs: selected)
                let level = count > 0 && peak > 0 ? min(5, max(1, Int(ceil(sqrt(Double(count) / Double(peak)) * 5)))) : 0
                let label = "用量 " + key + "，" + (count > 0 ? count.formatted() + " tokens" : "暂无记录") +
                    (agents.isEmpty ? "" : "，额度重置：" + agents.map(\.name).joined(separator: "、"))
                Button { select(date) } label: {
                    VStack(spacing: 3) {
                        ZStack {
                            if !agents.isEmpty { resetRing(agents) }
                            Text(String(month.calendar.component(.day, from: date)))
                                .font(.system(size: width < 380 ? 12 : 14, weight: isSelected ? .bold : .medium))
                        }
                        .frame(width: width < 380 ? 23 : 27, height: width < 380 ? 23 : 27)
                        if width >= 354 && cellHeight >= 40 {
                            Text(inside && count > 0 ? abbreviated(count) : " ")
                                .font(.system(size: width < 445 ? 9 : 10)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                    .monospacedDigit()
                    .foregroundStyle(inside && level >= 4 && !dark ? Color.white : inside ? Color.primary : Color.secondary)
                    .frame(maxWidth: .infinity).frame(height: cellHeight)
                    .background(inside ? heatColor(level) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 6).strokeBorder(ink, lineWidth: 2)
                            RoundedRectangle(cornerRadius: 4).inset(by: 2).strokeBorder(paper.opacity(0.8), lineWidth: 1)
                        }
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(label).accessibilityAddTraits(isSelected ? .isSelected : []).help(label)
            }
        }
    }

    private func resetRing(_ agents: [Agent]) -> some View {
        ZStack {
            Circle().strokeBorder(paper.opacity(0.92), lineWidth: 3.7)
            ForEach(Array(agents.enumerated()), id: \.element) { index, agent in
                let part = 1 / CGFloat(agents.count)
                Circle().inset(by: 1.8)
                    .trim(from: CGFloat(index) * part, to: CGFloat(index + 1) * part - (agents.count > 1 ? 0.022 : 0))
                    .stroke(Color(nsColor: agent.ink(dark: dark)), lineWidth: 2.3).rotationEffect(.degrees(-90))
            }
        }
    }

    private func heatColor(_ level: Int) -> Color {
        if level == 0 { return Color.secondary.opacity(dark ? 0.09 : 0.06) }
        return ink.opacity((dark ? [0.0,0.14,0.23,0.32,0.41,0.50] : [0.0,0.10,0.22,0.38,0.77,1.0])[level])
    }

    private var heatLegend: some View {
        HStack(spacing: 4) {
            Text("用量低")
            ForEach(1...5, id: \.self) { level in
                RoundedRectangle(cornerRadius: 2).fill(heatColor(level)).frame(width: 10, height: 10)
            }
            Text("高")
        }
    }

    private func legend(_ agents: [Agent]) -> some View {
        let resetLabels = HStack(spacing: 9) {
            Text("重置")
            ForEach(agents) { agent in
                HStack(spacing: 3) {
                    Circle().strokeBorder(Color(nsColor: agent.ink(dark: dark)), lineWidth: 1.8).frame(width: 10, height: 10)
                    Text(agent.name)
                }
            }
        }
        return ViewThatFits(in: .horizontal) {
            HStack {
                heatLegend
                Spacer(minLength: 10)
                if !agents.isEmpty { resetLabels.fixedSize() }
            }
            VStack(alignment: .leading, spacing: 6) {
                heatLegend
                if !agents.isEmpty { resetLabels }
            }
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    private func dayDetails(_ month: UsageCalendarMonth, resets: [CalendarReset], compact: Bool) -> some View {
        let key = month.key(selected)
        let amounts = tokens.snapshot.days[key] ?? [:]
        let sorted = amounts.sorted { $0.value == $1.value ? $0.key.rawValue < $1.key.rawValue : $0.value > $1.value }
        let total = amounts.values.reduce(0, +)
        let components = month.calendar.dateComponents([.month,.day,.weekday], from: selected)
        let weekday = ["周日","周一","周二","周三","周四","周五","周六"][components.weekday! - 1]
        let future = month.calendar.startOfDay(for: selected) > month.calendar.startOfDay(for: .now)
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text("\(components.month!) 月 \(components.day!) 日 · " + weekday)
                    .font(.system(size: 16, weight: .semibold)).accessibilityAddTraits(.isHeader)
                if total > 0 {
                    Text("当日已记录 tokens").font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                    Text(total.formatted(.number.locale(Locale(identifier: "en_US"))))
                        .font(.system(size: 25, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                        .accessibilityLabel("当日合计 \(total) tokens")
                } else {
                    Text(future ? "当日用量尚未产生" : tokens.loading ? "正在读取当天记录…" : "当天暂无 token 记录")
                        .font(.callout).foregroundStyle(.secondary)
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
                    let quantity = Text(value.formatted(.number.locale(Locale(identifier: "en_US"))))
                        .font(.callout).monospacedDigit()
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
                    }.frame(height: 4)
                }.accessibilityElement(children: .ignore).accessibilityLabel("\(agent.name)，\(value) tokens")
            }
            let missing = Agent.allCases.filter { amounts[$0] == nil && (store.clients[$0]?.installed == true || store.quota.readings[$0] != nil) }
            if !missing.isEmpty && !future {
                DisclosureGroup("未取得记录（\(missing.count)）", isExpanded: $showMissing) {
                    Text(missing.map(\.name).joined(separator: "、"))
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 3)
                }.font(.caption).foregroundStyle(.secondary).padding(.leading, 15)
            }
            if !resets.isEmpty {
                Divider()
                Text("额度重置").font(.headline)
                ForEach(resets, id: \.self) { reset in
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
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func select(_ date: Date) { selected = date; showMissing = false }

    private func abbreviated(_ count: Int64) -> String {
        let n = Double(count)
        let unit: (Double,String) = count >= 1_000_000_000 ? (1e9,"B") : count >= 1_000_000 ? (1e6,"M") : count >= 1_000 ? (1e3,"K") : (1,"")
        return (n / unit.0).formatted(.number.precision(.fractionLength(0...1))) + unit.1
    }
}

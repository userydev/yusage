import Foundation
import Combine
import YUsageCore

enum AnalysisRange: String, CaseIterable {
    case seven = "7 天", thirty = "30 天", month = "本月", year = "一年"
}
enum SessionOrder: String, CaseIterable { case value, context, duration }
enum TrendGrouping { case agent, cause }

struct AnalysisPeriod {
    let display: DateInterval
    let current: DateInterval
    let previous: DateInterval?
    let comparison: String
    let weekly: Bool

    init(range: AnalysisRange, offset: Int, drill: Date?, now: Date, calendar c: Calendar) {
        let today = c.startOfDay(for: now)
        func day(_ n: Int, _ d: Date) -> Date { c.date(byAdding: .day, value: n, to: d)! }
        let start: Date, end: Date, prior: Date
        weekly = range == .year && drill == nil
        if let drill {
            start = day(-7 * offset, drill)
            end = day(7, start)
            prior = day(-7, start)
            comparison = "上一周"
        } else if range == .month {
            start = c.date(byAdding: .month, value: -offset, to: c.dateInterval(of: .month, for: today)!.start)!
            end = c.date(byAdding: .month, value: 1, to: start)!
            prior = c.date(byAdding: .month, value: -1, to: start)!
            comparison = "上月同期"
        } else if weekly {
            let monday = day(-((c.component(.weekday, from: today) + 5) % 7), today)
            end = day(7 - 364 * offset, monday)
            start = day(-364, end)
            prior = start
            comparison = ""
        } else {
            let n = range == .seven ? 7 : 30
            end = day(1 - n * offset, today)
            start = day(-n, end)
            prior = day(-n, start)
            comparison = n == 7 ? "前 7 天" : "前 30 天"
        }
        display = DateInterval(start: start, end: end)
        current = DateInterval(start: start, end: min(now, end))
        let elapsed = c.dateComponents([.day, .hour, .minute, .second], from: start, to: current.end)
        previous = weekly ? nil : DateInterval(start: prior, end: min(start, c.date(byAdding: elapsed, to: prior)!))
    }
}

@MainActor
final class UsageAnalysisStore: ObservableObject {
    typealias Insights = (UsageAnalysisReport, UsageMetric, [QuotaCycleRecord], Date) -> [UsageInsight]
    let provider: any UsageAnalysisProviding
    private let makeInsights: Insights
    let clock: () -> Date
    let calendar: Calendar
    @Published private(set) var range = AnalysisRange.thirty
    @Published private(set) var offset = 0
    @Published private(set) var drill: Date?
    private var yearOffset = 0
    @Published var agent: Agent? { didSet { filtersChanged() } }
    @Published var model: String? { didSet { filtersChanged() } }
    @Published var project: String? { didSet { filtersChanged() } }
    @Published var threshold: Int { didSet { if threshold != oldValue { filtersChanged() } } }
    @Published var metric = UsageMetric.cost { didSet { visible = 8; updateInsights() } }
    @Published var cause: UsageCause?
    @Published var order = SessionOrder.value { didSet { visible = 8 } }
    @Published var grouping = TrendGrouping.agent
    @Published var visible = 8
    @Published private(set) var report: UsageAnalysisReport?
    @Published private(set) var cycles: [QuotaCycleRecord] = []
    @Published private(set) var insights: [UsageInsight] = []
    @Published private(set) var expanded: String?
    @Published private(set) var detail: UsageSessionDetail?
    @Published private(set) var detailUnavailable = false
    @Published private(set) var error: String?
    @Published private(set) var cycleError: String?
    private var pending: Task<Void, Never>?
    private var detailTask: Task<Void, Never>?

    init(provider: any UsageAnalysisProviding, insights: @escaping Insights,
         threshold: Int = 200_000, calendar: Calendar = .current, clock: @escaping () -> Date = { .now }) {
        self.provider = provider
        self.makeInsights = insights
        self.threshold = threshold
        self.calendar = calendar
        self.clock = clock
    }

    var period: AnalysisPeriod { AnalysisPeriod(range: range, offset: offset, drill: drill, now: clock(), calendar: calendar) }
    var canAdvance: Bool {
        drill != nil ? calendar.date(byAdding: .day, value: 7, to: period.display.start)! <= clock() : offset > 0
    }
    var effective: UsageMetric {
        guard metric == .cost, let amount = report?.totals.amount, amount.tokens > 0, amount.cost == 0 else { return metric }
        return .tokens
    }
    func changeRange(_ value: AnalysisRange) { range = value; offset = 0; drill = nil; filtersChanged() }
    func page(_ delta: Int) {
        guard delta > 0 || canAdvance else { return }
        offset += delta
        filtersChanged()
    }
    func enterWeek(_ start: Date) {
        yearOffset = offset
        drill = calendar.startOfDay(for: start)
        offset = 0
        filtersChanged()
    }
    func returnToYear() { drill = nil; offset = yearOffset; filtersChanged() }
    func clearFilters() { agent = nil; model = nil; project = nil }
    func selectCause(_ value: UsageCause?) { cause = value; order = .value; visible = 8; closeSession() }
    func toggleCause(_ value: UsageCause) { selectCause(cause == value ? nil : value) }

    private func filtersChanged() { visible = 8; closeSession(); refresh() }
    func refresh(debounce: Bool = true) {
        pending?.cancel()
        var q = UsageAnalysisQuery()
        let period = period
        q.interval = period.current
        q.previous = period.previous
        q.unit = period.weekly ? .week : .day
        q.calendar = calendar
        q.agent = agent
        q.project = project
        q.model = model
        q.longContextThreshold = threshold
        pending = Task { [weak self, provider] in
            do {
                if debounce { try await Task.sleep(for: .milliseconds(120)) }
                async let records = provider.quotaCycles()
                let report = try await provider.analysis(q)
                let cycles: [QuotaCycleRecord]
                var cycleError: String?
                do { cycles = try await records } catch { cycles = []; cycleError = error.localizedDescription }
                try Task.checkCancellation()
                guard let self else { return }
                self.report = report
                self.cycles = cycles
                self.cycleError = cycleError
                self.error = nil
                self.updateInsights()
                if let id = self.expanded {
                    if report.sessions.contains(where: { $0.id == id }) { self.openSession(id) }
                    else { self.closeSession() }
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.report = nil
                self?.error = error.localizedDescription
            }
        }
    }
    func waitForReport() async { await pending?.value }
    func waitForDetail() async { await detailTask?.value }
    private func updateInsights() {
        insights = report.map { Array(makeInsights($0, effective, cycles, clock()).prefix(4)) } ?? []
    }
    func openSession(_ id: String) {
        detailTask?.cancel()
        expanded = id
        detail = nil
        detailUnavailable = false
        detailTask = Task { [weak self, provider, threshold] in
            let result = try? await provider.sessionDetail(id: id, threshold: threshold)
            guard !Task.isCancelled, self?.expanded == id else { return }
            self?.detail = result
            self?.detailUnavailable = result == nil
        }
    }
    func closeSession() { detailTask?.cancel(); expanded = nil; detail = nil; detailUnavailable = false }
    private func value(_ s: UsageSessionSummary, cause: UsageCause?) -> Double {
        if let cause { return s.byCause[cause]?.value(effective) ?? 0 }
        return s.amount.value(effective)
    }
    func value(_ s: UsageSessionSummary) -> Double { value(s, cause: cause) }

    func sessionCount(for cause: UsageCause) -> Int {
        report?.sessions.reduce(0) { $0 + (value($1, cause: cause) > 0 ? 1 : 0) } ?? 0
    }

    func ranked(_ rows: [UsageSessionSummary]) -> [UsageSessionSummary] {
        func score(_ s: UsageSessionSummary) -> Double {
            switch order {
            case .value: return value(s)
            case .context: return s.averageContext
            case .duration: return s.activeDuration
            }
        }
        return rows.filter { value($0) > 0 }.sorted {
            let a = score($0), b = score($1)
            return a == b ? $0.id < $1.id : a > b
        }
    }
}

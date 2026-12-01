import Foundation
import Observation
import YUsageCore

enum AnalysisRange: String, CaseIterable {
    case seven = "7 天", thirty = "30 天", month = "本月", year = "一年"
}
enum SessionOrder: String, CaseIterable { case value, context, duration }
enum TrendGrouping { case agent, cause }

enum IndexReadIssue: Equatable {
    case failed
    case unreadable(Int)

    func message(_ locale: AppLocale) -> String {
        switch self {
        case .failed: locale.text("未能读完本机日志，数据可能不完整。")
        case .unreadable(1): locale.text("有 1 个日志暂时读不了")
        case .unreadable(let count): locale.text("有 %lld 个日志暂时读不了", count)
        }
    }
}

struct AnalysisPeriod: Equatable {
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

struct ProjectFilter {
    let key: String
    let name: String?

    init(_ share: UsageProjectShare) {
        key = share.projectKey ?? ""
        name = share.project
    }
}

private struct ReportSelection: Equatable {
    let range: AnalysisRange
    let display: DateInterval
    let drill: Date?
    let agent: Agent?
    let model: String?
    let project: String?
    let threshold: Int
}

private struct SessionRanking: Sendable {
    let rows: [UsageSessionSummary]
    let counts: [UsageCause: Int]

    init(_ sessions: [UsageSessionSummary], metric: UsageMetric) {
        let sorted = sessions.filter { $0.amount.value(metric) > 0 }.sorted {
            let lhs = $0.amount.value(metric), rhs = $1.amount.value(metric)
            return lhs == rhs ? $0.id < $1.id : lhs > rhs
        }
        rows = sorted
        counts = Dictionary(uniqueKeysWithValues: UsageCause.allCases.map { cause in
            (cause, sorted.reduce(0) { $0 + (($1.byCause[cause]?.value(metric) ?? 0) > 0 ? 1 : 0) })
        })
    }
}

private struct PreparedAnalysis {
    let claudeRebuildMajority: Bool
    let rankings: [UsageMetric: SessionRanking]
    let insights: [UsageMetric: [UsageInsight]]
}

func claudeRebuildMajority(in sessions: [UsageSessionSummary]) -> Bool {
    let balance = sessions.reduce(0) { $0 + ($1.agent == .claude ? $1.cacheRebuilds : -$1.cacheRebuilds) }
    return balance > 0
}

private func prepareAnalysis(_ report: UsageAnalysisReport, previous: UsageAnalysisReport?, cycles: [QuotaCycleRecord],
                             now: Date, insights: UsageAnalysisStore.Insights) async -> PreparedAnalysis? {
    if let previous {
        var comparable = report
        // For a running period the end advances on every refresh. Retain the report
        // if the calendar intervals and all displayed data are otherwise identical.
        let calendar = report.query.calendar
        if report.query.interval.start == previous.query.interval.start, calendar.isDate(report.query.interval.end, inSameDayAs: previous.query.interval.end) {
            comparable.query.interval.end = previous.query.interval.end
        }
        if report.query.previous?.start == previous.query.previous?.start, let end = report.query.previous?.end, let old = previous.query.previous?.end,
           calendar.isDate(end, inSameDayAs: old) { comparable.query.previous?.end = old }
        if comparable == previous { return nil }
    }
    let metrics: [UsageMetric] = [.cost, .tokens]
    let rankings = Dictionary(uniqueKeysWithValues: metrics.map { ($0, SessionRanking(report.sessions, metric: $0)) })
    let suggestions = Dictionary(uniqueKeysWithValues: metrics.map { ($0, Array(insights(report, $0, cycles, now).prefix(4))) })
    return PreparedAnalysis(claudeRebuildMajority: claudeRebuildMajority(in: report.sessions), rankings: rankings, insights: suggestions)
}

@MainActor @Observable
final class UsageAnalysisStore {
    typealias Insights = @Sendable (UsageAnalysisReport, UsageMetric, [QuotaCycleRecord], Date) -> [UsageInsight]
    let provider: any UsageAnalysisProviding
    @ObservationIgnored private var preparedInsights: [UsageMetric: [UsageInsight]] = [:]
    private let makeInsights: Insights
    let clock: () -> Date
    let calendar: Calendar
    private(set) var range = AnalysisRange.thirty
    private(set) var offset = 0
    private(set) var drill: Date?
    private var yearOffset = 0
    var agent: Agent? { didSet { filtersChanged() } }
    var model: String? { didSet { filtersChanged() } }
    var project: ProjectFilter? {
        didSet { if project?.key != oldValue?.key { filtersChanged() } }
    }
    func toggleProject(_ filter: ProjectFilter) {
        project = project?.key == filter.key ? nil : filter
    }
    var threshold: Int { didSet { if threshold != oldValue { filtersChanged() } } }
    var metric = UsageMetric.cost { didSet { visible = 8; updateEffective(); updateInsights() } }
    var cause: UsageCause?
    var order = SessionOrder.value { didSet { visible = 8 } }
    var grouping = TrendGrouping.agent
    var visible = 8
    let projectHover = ProjectHover()
    private var sessionRankings: [UsageMetric: SessionRanking] = [:]
    let dashboard = DashboardReport()
    private(set) var report: UsageAnalysisReport? { didSet { dashboard.apply(report) } }
    @ObservationIgnored private var displayedSelection: ReportSelection?
    private(set) var reportIsStale = false
    private(set) var indexIssue: IndexReadIssue?
    private(set) var reportPeriod: AnalysisPeriod?
    private(set) var quotaSummaries: [QuotaCycleSummary] = []
    private(set) var cycles: [QuotaCycleRecord] = []
    private(set) var claudeOwnsMostRebuilds = false
    private(set) var insights: [UsageInsight] = []
    private(set) var expandedSession: UsageSessionSummary?
    var expanded: String? { expandedSession?.id }
    private(set) var detail: UsageSessionDetail?
    private(set) var detailUnavailable = false
    private(set) var error: String?
    private(set) var cycleError: String?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var detailTask: Task<Void, Never>?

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
    private(set) var effective = UsageMetric.cost
    private func updateEffective() {
        let amount = report?.totals.amount
        effective = metric == .cost && (amount?.tokens ?? 0) > 0 && amount?.cost == 0 ? .tokens : metric
    }
    func changeRange(_ value: AnalysisRange) { range = value; offset = 0; drill = nil; filtersChanged() }
    func page(_ delta: Int) {
        guard delta > 0 || canAdvance else { return }
        offset += delta
        filtersChanged()
    }
    func enterWeek(_ start: Date) {
        guard range == .year, drill == nil, !reportIsStale, period.display.start <= start, start < period.current.end else { return }
        yearOffset = offset
        drill = calendar.startOfDay(for: start)
        offset = 0
        filtersChanged()
    }
    func returnToYear() { drill = nil; offset = yearOffset; filtersChanged() }
    func clearFilters() { agent = nil; model = nil; project = nil }
    func selectCause(_ value: UsageCause?) { cause = value; order = .value; visible = 8; closeSession() }
    func toggleCause(_ value: UsageCause) { selectCause(cause == value ? nil : value) }

    private func filtersChanged() { refresh() }
    private var lastRevision: Int?
    private var lastQueryDay: Date?
    @ObservationIgnored private var lastProgressQuery: Date?
    @ObservationIgnored private var queuedProgressRevision: Int?

    func indexProgress(_ snapshot: DailyTokenSnapshot) {
        // The final snapshot is handled once, by the scan completion callback.
        guard snapshot.indexed < snapshot.fileCount else { return }
        guard !snapshot.days.isEmpty else { return }
        let firstImportSample = lastProgressQuery == nil && !snapshot.indexing.isEmpty
        guard firstImportSample || snapshot.revision != lastRevision else { return }
        queuedProgressRevision = snapshot.revision
        refreshFromProgressIfDue()
    }

    private func refreshFromProgressIfDue() {
        guard pending == nil, let revision = queuedProgressRevision else { return }
        let now = clock()
        if let lastProgressQuery {
            guard revision != lastRevision, now.timeIntervalSince(lastProgressQuery) >= 15 else { return }
        }
        queuedProgressRevision = nil
        lastProgressQuery = now
        lastRevision = revision
        refresh(debounce: false)
    }

    func indexUpdated(_ snapshot: DailyTokenSnapshot, scanFinished: Bool = false, failed: Bool = false) {
        let issue: IndexReadIssue? = failed ? .failed : snapshot.unreadable > 0 ? .unreadable(snapshot.unreadable) : nil
        let issueChanged = issue != indexIssue
        if issueChanged { indexIssue = issue }
        let day = calendar.startOfDay(for: clock())
        queuedProgressRevision = nil
        lastProgressQuery = nil
        guard scanFinished || lastRevision != snapshot.revision || lastQueryDay != day ||
              issueChanged || error != nil else { return }
        lastRevision = snapshot.revision
        lastQueryDay = day
        refresh()
    }

    @ObservationIgnored private var cycleTask: Task<Void, Never>?
    func refreshCycles() async {
        if let cycleTask { await cycleTask.value; return }
        let task = Task {
            defer { cycleTask = nil }
            await readCycles()
        }
        cycleTask = task
        await task.value
    }

    private func readCycles() async {
        do {
            let value = try await provider.quotaCycles()
            let summaries = QuotaCycleSummary.make(value, now: clock())
            if cycles != value || quotaSummaries != summaries {
                if quotaSummaries != summaries { quotaSummaries = summaries }
                cycles = value
                preparedInsights = [:]
                updateInsights()
            }
            if cycleError != nil { cycleError = nil }
        } catch {
            if !cycles.isEmpty { quotaSummaries = []; cycles = []; preparedInsights = [:]; updateInsights() }
            cycleError = error.localizedDescription
        }
    }

    func refresh(debounce: Bool = true) {
        pending?.cancel()
        var q = UsageAnalysisQuery()
        let period = period
        let selection = ReportSelection(range: range, display: period.display, drill: drill, agent: agent, model: model,
                                        project: project?.key, threshold: threshold)
        let stale = displayedSelection != nil && displayedSelection != selection
        if reportIsStale != stale { reportIsStale = stale }
        q.interval = period.current
        q.previous = period.previous
        q.unit = period.weekly ? .week : .day
        q.calendar = calendar
        q.agent = agent
        q.project = project?.key
        q.model = model
        q.longContextThreshold = threshold
        pending = Task { [weak self, provider] in
            guard let self else { return }
            defer {
                // A superseded task must leave its replacement in place.
                if !Task.isCancelled {
                    self.pending = nil
                    self.refreshFromProgressIfDue()
                }
            }
            do {
                if debounce { try await Task.sleep(for: .milliseconds(120)) }
                async let readCycles: Void = self.refreshCycles()
                let report = try await provider.analysis(q)
                await readCycles
                try Task.checkCancellation()
                let cycles = self.cycles
                let prepared = await prepareAnalysis(report, previous: self.report, cycles: cycles, now: self.clock(), insights: self.makeInsights)
                try Task.checkCancellation()
                let changed = prepared != nil
                if self.displayedSelection != selection {
                    self.visible = 8
                    self.closeSession()
                }
                if let prepared {
                    if self.claudeOwnsMostRebuilds != prepared.claudeRebuildMajority { self.claudeOwnsMostRebuilds = prepared.claudeRebuildMajority }
                    self.sessionRankings = prepared.rankings
                    self.preparedInsights = self.cycles == cycles ? prepared.insights : [:]
                    if self.reportPeriod != period { self.reportPeriod = period }
                    if let selected = self.project,
                       let share = report.projects.first(where: { ($0.projectKey ?? "") == selected.key }),
                       share.project != selected.name {
                        self.project = ProjectFilter(share)
                    }
                    self.report = report
                    self.updateEffective()
                    self.updateInsights()
                }
                self.displayedSelection = selection
                if self.reportIsStale { self.reportIsStale = false }
                if self.error != nil { self.error = nil }
                if changed, let id = self.expanded {
                    if report.sessions.contains(where: { $0.id == id }) { self.openSession(id) }
                    else { self.closeSession() }
                }
            } catch {
                guard !Task.isCancelled else { return }
                if self.indexIssue == nil {
                    self.report = nil
                    self.displayedSelection = nil
                    self.updateEffective()
                }
                self.error = error.localizedDescription
            }
        }
    }
    func waitForReport() async { while let pending { await pending.value } }
    func waitForDetail() async { await detailTask?.value }
    private func updateInsights() {
        let next = report.map { report in
            preparedInsights[effective] ?? Array(makeInsights(report, effective, cycles, clock()).prefix(4))
        } ?? []
        if next != insights { insights = next }
    }
    func openSession(_ id: String) {
        detailTask?.cancel()
        guard let session = report?.sessions.first(where: { $0.id == id }) else { closeSession(); return }
        if expanded != id {
            detail = nil
            detailUnavailable = false
        }
        expandedSession = session
        detailTask = Task { [weak self, provider, threshold] in
            let result = try? await provider.sessionDetail(id: id, threshold: threshold)
            guard !Task.isCancelled, self?.expanded == id else { return }
            self?.detail = result
            self?.detailUnavailable = result == nil
        }
    }
    func closeSession() { detailTask?.cancel(); expandedSession = nil; detail = nil; detailUnavailable = false }
    private func value(_ s: UsageSessionSummary, cause: UsageCause?) -> Double {
        if let cause { return s.byCause[cause]?.value(effective) ?? 0 }
        return s.amount.value(effective)
    }
    func value(_ s: UsageSessionSummary) -> Double { value(s, cause: cause) }

    func sessionCount(for cause: UsageCause) -> Int {
        sessionRankings[effective]?.counts[cause] ?? 0
    }

    var byValue: [UsageSessionSummary] { sessionRankings[effective]?.rows ?? [] }

    func ranked(_ rows: [UsageSessionSummary]) -> [UsageSessionSummary] {
        let order = order, cause = cause, metric = effective
        func amount(_ row: UsageSessionSummary) -> Double {
            cause.map { row.byCause[$0]?.value(metric) ?? 0 } ?? row.amount.value(metric)
        }
        func score(_ s: UsageSessionSummary) -> Double {
            switch order {
            case .value: return amount(s)
            case .context: return s.averageContext
            case .duration: return s.activeDuration
            }
        }
        return rows.filter { amount($0) > 0 }.sorted {
            let a = score($0), b = score($1)
            return a == b ? $0.id < $1.id : a > b
        }
    }
}

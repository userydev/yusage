import Foundation

// Contract between the token index (data side) and the usage-analysis UI.
// The data side implements `UsageAnalysisProviding`; the UI depends only on the types in this file.
// Design: docs/design/usage-dashboard/ (prototype.html, spec.md).
// Every struct has an empty public init and public vars so fixtures can be built field by field.

/// Why a request was expensive. Each detailed request gets exactly one cause, checked in this order:
/// subagent → cacheRebuild → longContext → normal.
public enum UsageCause: String, CaseIterable, Codable, Hashable, Sendable {
    case longContext, subagent, cacheRebuild, normal
}

public enum UsageSessionKind: String, Codable, Hashable, Sendable {
    /// Started by the user (Claude Code main session, Codex desktop/CLI thread, …).
    case main
    /// Claude Code subagent (`…/<session>/subagents/*.jsonl`) or a Codex subagent thread.
    case subagent
    /// Non-interactive run such as `codex exec`.
    case script
}

public enum UsageMetric: String, Codable, Hashable, Sendable { case cost, tokens }

public enum UsageBucketUnit: String, Codable, Hashable, Sendable { case day, week }

public struct UsageAnalysisQuery: Hashable, Sendable {
    /// Current range, local time, `[start, end)`. `end` may be "now".
    public var interval = DateInterval()
    /// Same-length range right before `interval`; nil = no comparison (year view).
    public var previous: DateInterval?
    public var unit: UsageBucketUnit = .day
    /// Filters. nil = no filter. `project == ""` selects sessions without a project directory.
    public var agent: Agent?
    public var model: String?
    /// Canonical projectKey from a project share or session.
    public var project: String?
    /// Context size (tokens) above which a request counts as long context. Settings offer 100k / 200k / 400k.
    public var longContextThreshold = 200_000
    public var calendar = Calendar.current
    public init() {}
}

/// Every amount is reported in both metrics; the UI shows one of them.
public struct UsageAmount: Hashable, Codable, Sendable {
    public var tokens: Int64 = 0
    /// Part of `tokens` whose model has a public API price.
    public var pricedTokens: Int64 = 0
    /// USD at public API prices, priced part only.
    public var cost: Double = 0
    public init() {}
    public func value(_ metric: UsageMetric) -> Double { metric == .cost ? cost : Double(tokens) }
    public static func + (l: Self, r: Self) -> Self {
        var s = Self(); s.tokens = l.tokens + r.tokens; s.pricedTokens = l.pricedTokens + r.pricedTokens; s.cost = l.cost + r.cost; return s
    }
    public static func += (l: inout Self, r: Self) { l = l + r }
}

public struct UsageTokenTypes: Hashable, Sendable {
    public var uncachedInput = UsageAmount()
    public var cacheRead = UsageAmount()
    public var cacheWrite = UsageAmount()
    public var output = UsageAmount()
    public init() {}
}

public struct UsageTotals: Hashable, Sendable {
    public var amount = UsageAmount()
    /// Requests whose log supplied only a total, and their token/cost contribution.
    public var requestsWithoutDetails = 0
    public var amountWithoutDetails = UsageAmount()
    public var tokenTypes = UsageTokenTypes()
    public var sessions = 0
    public var requests = 0
    /// Number of requests with an individual, measurable context.
    public var contextRequests = 0
    /// Mean input context, weighted only by eligible requests.
    public var averageContext: Double = 0
    /// Amount from every eligible request strictly above the query threshold, regardless of cause.
    public var overThreshold = UsageAmount()
    /// main/script sessions whose peak context exceeded the threshold.
    public var longContextSessions = 0
    public var activeDays = 0
    public init() {}
}

public struct UsageBucket: Hashable, Sendable {
    /// Start of the day, or Monday of the week.
    public var start = Date(timeIntervalSince1970: 0)
    public var byAgent: [Agent: UsageAmount] = [:]
    public var byCause: [UsageCause: UsageAmount] = [:]
    public var sessions = 0
    /// Number of requests with an individual, measurable context.
    public var contextRequests = 0
    public var averageContext: Double = 0
    public init() {}
}

/// Fixed bins: [0, 50k) [50k, 100k) [100k, 200k) [200k, 400k) [400k, 600k) [600k, ∞).
public struct UsageContextBin: Hashable, Sendable {
    public var lower = 0
    public var upper: Int?
    public var amount = UsageAmount()
    public init() {}
}

public struct UsageModelShare: Hashable, Sendable {
    public var model = ""
    public var agent: Agent = .codex
    public var amount = UsageAmount()
    public var priced = false
    public init() {}
}

public struct UsageAgentShare: Hashable, Sendable {
    public var agent: Agent = .codex
    public var amount = UsageAmount()
    /// Same agent in the previous range; nil when there is no comparison.
    public var previous: UsageAmount?
    public var firstRecord: Date?
    /// Sorted by amount, largest first.
    public var models: [UsageModelShare] = []
    public init() {}
}

public struct UsageProjectShare: Hashable, Sendable {
    /// Git repository name (worktrees of one repo are merged). nil = sessions without a project directory.
    public var project: String?
    /// Normalized remote identity, or the absolute Git common directory.
    public var projectKey: String?
    public var amount = UsageAmount()
    public var sessions = 0
    public var worktrees = 0
    public var byAgent: [Agent: UsageAmount] = [:]
    public init() {}
}

public struct UsageSessionSummary: Identifiable, Hashable, Sendable {
    /// Stable id, e.g. the log file path.
    public var id = ""
    public var agent: Agent = .codex
    public var workingDirectory: String?
    public var parentSessionID: String?
    /// First request in the complete session, including requests before the selected interval.
    public var openingContext: Int?
    public var kind: UsageSessionKind = .main
    /// Claude Code custom/auto title, Codex thread name; nil → UI falls back to project and time.
    public var title: String?
    public var project: String?
    /// Normalized remote identity, or the absolute Git common directory.
    public var projectKey: String?
    /// Model with the most tokens in this session.
    public var model: String?
    public var start = Date(timeIntervalSince1970: 0)
    public var end = Date(timeIntervalSince1970: 0)
    /// Last request matching the report interval and model, even for a multi-day session.
    public var latestRequest: Date?
    /// Whole-session sum of consecutive request gaps of at most 30 minutes, in seconds.
    public var activeDuration: TimeInterval = 0
    public var requests = 0
    public var contextRequests = 0
    public var averageContext: Double = 0
    public var peakContext = 0
    public var amount = UsageAmount()
    public var overThreshold = UsageAmount()
    public var byCause: [UsageCause: UsageAmount] = [:]
    public var cacheRebuilds = 0
    /// Context dropped by more than 40 % between consecutive requests.
    public var compactions = 0
    /// Claude Code main sessions: number of subagent logs under this session.
    public var subagentsSpawned = 0
    /// 1-based index of the first request whose context exceeded the threshold.
    public var firstOverThreshold: Int?
    /// Context size sampled at 48 evenly spaced requests, for the row sparkline.
    public var contextSketch: [Int] = []
    /// e.g. `claude --resume <id>`, `codex resume <id>`; nil for subagents and agents without resume.
    public var resumeCommand: String?
    public var logURL: URL?
    public init() {}
}

public struct UsageSessionDetail: Hashable, Sendable {
    public struct Point: Hashable, Sendable {
        /// 1-based request index.
        public var index = 0
        public var date = Date(timeIntervalSince1970: 0)
        public var context = 0
        public var cacheRebuild = false
        public var compaction = false
        public init() {}
    }
    public var summary = UsageSessionSummary()
    /// Only measured categories. Missing breakdowns are kept separate from uncached input.
    public var tokenTypes = UsageTokenTypes()
    public var unclassifiedTokens: Int64 = 0
    public struct InputPeak: Hashable, Sendable {
        public let index: Int
        public let date: Date
        public let uncached: Int64
    }
    public var largestUncachedInput: InputPeak?
    /// One point per request, downsampled to at most 400 (keep rebuild and compaction points).
    public var points: [Point] = []
    public init() {}
}

public struct UsageAnalysisReport: Hashable, Sendable {
    public var query = UsageAnalysisQuery()
    public var totals = UsageTotals()
    public var previousTotals: UsageTotals?
    /// False when records start after the previous range begins; the UI then skips the comparison.
    public var previousComplete = false
    public var buckets: [UsageBucket] = []
    public var previousBuckets: [UsageBucket] = []
    public var causes: [UsageCause: UsageAmount] = [:]
    public var contextBins: [UsageContextBin] = []
    public var agents: [UsageAgentShare] = []
    public var projects: [UsageProjectShare] = []
    /// All sessions in range after filters, sorted by cost then tokens, largest first.
    public var sessions: [UsageSessionSummary] = []
    /// [weekday 0 = Monday][hour 0…23].
    public var rhythm: [[UsageAmount]] = []
    /// Agents still being indexed for the first time.
    public var indexing: Set<Agent> = []
    public var earliestRecord: [Agent: Date] = [:]
    public init() {}
}

/// One finished (or current) quota cycle, recorded from quota readings while YUsage runs.
public struct QuotaCycleRecord: Hashable, Codable, Sendable {
    public var agent: Agent = .codex
    public var period: QuotaPeriod = .week
    public var start: Date?
    /// Absent in older ledgers, which stored inferred and provider starts in the same field.
    var hasProviderStart: Bool?
    /// Reset time.
    public var end = Date(timeIntervalSince1970: 0)
    public var group: String?
    public var peakUsedPercent: Double = 0
    /// First reading at or above 99.5 %.
    public var reachedLimitAt: Date?
    public var current = false
    public init() {}
}

public struct UsageInsight: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// share of the metric from requests over the threshold.
        case longContext(share: Double, amount: UsageAmount, sessions: Int)
        case contextUnderControl(share: Double)
        case subagents(share: Double, amount: UsageAmount, count: Int, medianOpeningContext: Int, shortCount: Int)
        case cacheRebuilds(count: Int, share: Double, amount: UsageAmount, sessions: Int)
        case longestSession(UsageSessionSummary)
        /// limitHits within the last `cycles` finished cycles; spare = another agent with a low peak in the same weeks.
        case quotaTight(agent: Agent, period: QuotaPeriod, cycles: Int, limitHits: Int, averageWait: TimeInterval?, spareAgent: Agent?, sparePeak: Double?)
    }
    public var kind: Kind
    /// Ranking weight (metric value of the affected usage).
    public var weight: Double
    public init(kind: Kind, weight: Double) { self.kind = kind; self.weight = weight }
}

public protocol UsageAnalysisProviding: Sendable {
    func analysis(_ query: UsageAnalysisQuery) async throws -> UsageAnalysisReport
    func sessionDetail(id: String, threshold: Int) async throws -> UsageSessionDetail?
    func quotaCycles() async throws -> [QuotaCycleRecord]
}

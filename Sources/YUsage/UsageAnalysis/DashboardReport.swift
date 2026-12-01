import Foundation
import Observation
import YUsageCore

/// Independently observed inputs for the cards. A report can update one
/// breakdown without invalidating the other charts or the calendar above.
@MainActor @Observable
final class DashboardReport {
    private(set) var agent: Agent?
    private(set) var model: String?
    private(set) var project: String?
    private(set) var threshold = 200_000
    private(set) var loaded = false
    private(set) var amount = UsageAmount()
    private(set) var overThreshold = UsageAmount()
    private(set) var tokenTypes = UsageTokenTypes()
    private(set) var activeDays = 0
    private(set) var indexing: Set<Agent> = []
    private(set) var causes: [UsageCause: UsageAmount] = [:]
    private(set) var bins: [UsageContextBin] = []
    private(set) var agents: [UsageAgentShare] = []
    private(set) var projects: [UsageProjectShare] = []
    private(set) var buckets: [UsageBucket] = []
    private(set) var previousBuckets: [UsageBucket] = []
    private(set) var firstRecord: Date?
    private(set) var rhythm: [[UsageAmount]] = []

    func apply(_ report: UsageAnalysisReport?) {
        if loaded != (report != nil) { loaded = report != nil }
        guard let r = report else { return }
        if agent != r.query.agent { agent = r.query.agent }
        if model != r.query.model { model = r.query.model }
        if project != r.query.project { project = r.query.project }
        if threshold != r.query.longContextThreshold { threshold = r.query.longContextThreshold }
        if amount != r.totals.amount { amount = r.totals.amount }
        if overThreshold != r.totals.overThreshold { overThreshold = r.totals.overThreshold }
        if tokenTypes != r.totals.tokenTypes { tokenTypes = r.totals.tokenTypes }
        if activeDays != r.totals.activeDays { activeDays = r.totals.activeDays }
        if indexing != r.indexing { indexing = r.indexing }
        if causes != r.causes { causes = r.causes }
        if bins != r.contextBins { bins = r.contextBins }
        if agents != r.agents { agents = r.agents }
        if projects != r.projects { projects = r.projects }
        if buckets != r.buckets { buckets = r.buckets }
        let previous = r.previousComplete ? r.previousBuckets : []
        if previousBuckets != previous { previousBuckets = previous }
        let first = r.earliestRecord.values.min()
        if firstRecord != first { firstRecord = first }
        if rhythm != r.rhythm { rhythm = r.rhythm }
    }
}

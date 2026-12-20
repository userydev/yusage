import Foundation
import SQLite3

/// Each refresh reads the bounded file so atomic rewrites, removal and corruption
/// are visible immediately. Repeated snapshots reuse the decoded quota history.
private actor AnalysisQuotaHistory {
    let url: URL
    private var previous: Data?
    private var cycles: [QuotaCycleRecord] = []

    init(url: URL) { self.url = url }

    func read() -> [QuotaCycleRecord] {
        let data = boundedData(url, maximum: 12_000_000)
        if data != previous {
            previous = data
            cycles = data.flatMap { try? JSONDecoder().decode(QuotaLedger.self, from: $0) }?.quotaCycles() ?? []
        }
        return cycles
    }
}

public struct UsageAnalysisService: UsageAnalysisProviding {
    private let index: DailyTokenIndex
    private let quotaHistory: AnalysisQuotaHistory

    public init(index: DailyTokenIndex, files: UsageFiles) {
        self.index = index
        self.quotaHistory = AnalysisQuotaHistory(url: files.directory.appending(path: "quota.json"))
    }

    public func analysis(_ query: UsageAnalysisQuery) async throws -> UsageAnalysisReport {
        let indexing = index.indexing
        return try withDatabase { db in
            var report = UsageAnalysisReport()
            report.query = query
            report.query.agent = query.agent?.quotaOwner
            report.indexing = Set(indexing.map(\.quotaOwner))
            for agent in Agent.allCases {
                try db?.run("SELECT stamp FROM requests WHERE agent=? ORDER BY stamp LIMIT 1", [.text(agent.rawValue)]) {
                    let first = $0.date(0)
                    let owner = agent.quotaOwner
                    report.earliestRecord[owner] = min(report.earliestRecord[owner] ?? first, first)
                }
            }
            var current = AnalysisPeriod(query, range: query.interval)
            try current.read(db)
            report.totals = current.totals
            report.buckets = current.buckets
            report.sessions = current.sessions.map { row in
                var session = row
                session.agent = row.agent.quotaOwner
                return session
            }.sorted(by: sessionOrder)
            report.projects = current.projects.values.sorted { ranksBefore($0.amount, $1.amount, tie: ($0.project ?? "") < ($1.project ?? "")) }
            report.contextBins = current.bins
            report.rhythm = current.rhythm
            report.causes = current.causes
            var previous: AnalysisPeriod?
            if let range = query.previous {
                var comparisonQuery = query
                comparisonQuery.project = current.selectedProject
                var period = AnalysisPeriod(comparisonQuery, range: range)
                try period.read(db, comparison: true)
                report.previousTotals = period.totals
                report.previousBuckets = period.buckets
                let starts = report.query.agent.map { report.earliestRecord[$0].map { [$0] } ?? [] } ?? Array(report.earliestRecord.values)
                report.previousComplete = !starts.isEmpty && starts.allSatisfy { $0 <= range.start }
                previous = period
            }
            report.agents = Agent.displayedAgents.map { agent in
                var row = UsageAgentShare()
                row.agent = agent
                row.firstRecord = report.earliestRecord[agent]
                row.amount = current.agentAmounts[agent] ?? UsageAmount()
                row.previous = previous.map { $0.agentAmounts[agent] ?? UsageAmount() }
                row.models = (current.models[agent] ?? [:]).map { name, amount in
                    var model = UsageModelShare()
                    model.agent = agent
                    model.model = name
                    model.amount = amount
                    model.priced = amount.pricedTokens > 0
                    return model
                }.sorted { ranksBefore($0.amount, $1.amount, tie: $0.model < $1.model) }
                return row
            }.sorted { ranksBefore($0.amount, $1.amount, tie: $0.agent.rawValue < $1.agent.rawValue) }
            return report
        }
    }

    public func sessionDetail(id: String, threshold: Int) async throws -> UsageSessionDetail? {
        try withDatabase { db in
            guard let db else { return nil }
            var bounds: (Int64, Date, Date)?
            try db.run("""
                SELECT id,request_start,request_end FROM sources WHERE path=? AND request_start IS NOT NULL
                """, [.text(id)]) {
                bounds = (sqlite3_column_int64($0, 0), $0.date(1), $0.date(2))
            }
            guard let (file, start, end) = bounds else { return nil }
            var query = UsageAnalysisQuery()
            query.longContextThreshold = threshold
            query.interval = DateInterval(start: start, end: end.addingTimeInterval(1))
            var period = AnalysisPeriod(query, range: query.interval, detail: true)
            try period.read(db, only: file)
            guard let summary = period.sessions.first else { return nil }
            var detail = UsageSessionDetail()
            detail.summary = summary
            detail.tokenTypes = period.totals.tokenTypes
            detail.unclassifiedTokens = period.totals.amountWithoutDetails.tokens
            detail.summary.agent = summary.agent.quotaOwner
            var previous: Int?
            guard summary.contextRequests > 0 else { return detail }
            // Reserve one slot for the measured peak, even when events exhaust the sample budget.
            let peak = period.peak
            let important = period.importantPoints - (peak.isEvent ? 1 : 0)
            let normal = summary.contextRequests - important - 1
            let keepImportant = min(399, important)
            let keepNormal = min(399 - keepImportant, normal)
            var rowIndex = 0, eventIndex = 0, ordinaryIndex = 0
            var eventKept = 0, ordinaryKept = 0
            try db.run("SELECT stamp,context,rebuild,detailed,input FROM requests WHERE file_id=? ORDER BY stamp,key", [.integer(file)]) {
                rowIndex += 1
                let context = $0.int(1), rebuild = $0.int(2) != 0
                let fresh = sqlite3_column_int64($0, 4)
                if $0.int(3) != 0 && fresh > (detail.largestUncachedInput?.uncached ?? 0) {
                    detail.largestUncachedInput = .init(index: rowIndex, date: $0.date(0), uncached: fresh)
                }
                guard $0.int(3) != 0, RequestContext.eligible(agent: summary.agent, size: context) else { previous = nil; return }
                let compaction = previous.map { compacts($0, context) } ?? false
                previous = context
                if rowIndex != peak.request {
                    if rebuild || compaction {
                        defer { eventIndex += 1 }
                        guard eventKept < keepImportant,
                              eventIndex == sampleIndex(eventKept, count: important, limit: keepImportant) else { return }
                        eventKept += 1
                    } else {
                        defer { ordinaryIndex += 1 }
                        guard ordinaryKept < keepNormal,
                              ordinaryIndex == sampleIndex(ordinaryKept, count: normal, limit: keepNormal) else { return }
                        ordinaryKept += 1
                    }
                }
                var point = UsageSessionDetail.Point()
                point.index = rowIndex
                point.date = $0.date(0)
                point.context = context
                point.cacheRebuild = rebuild
                point.compaction = compaction
                detail.points.append(point)
            }
            return detail
        }
    }

    public func quotaCycles() async throws -> [QuotaCycleRecord] {
        await quotaHistory.read()
    }

    private func withDatabase<T>(_ body: (SQL?) throws -> T) throws -> T {
        let url = index.directory.appending(path: "daily-tokens.sqlite")
        guard FileManager.default.fileExists(atPath: url.path) else { return try body(nil) }
        let db = try SQL(url)
        try db.run("BEGIN")
        var version: Int32 = 0
        try db.run("PRAGMA user_version") { version = sqlite3_column_int($0, 0) }
        if (3..<Int32(SQL.tokenSchemaVersion)).contains(version) {
            try db.run("COMMIT")
            try SQL(url, write: true).prepareTokenSchema()
            try db.run("BEGIN")
            version = Int32(SQL.tokenSchemaVersion)
        }
        let result = try body(version == SQL.tokenSchemaVersion ? db : nil)
        try db.run("COMMIT")
        return result
    }
}

private func ranksBefore(_ a: UsageAmount, _ b: UsageAmount, tie: Bool) -> Bool {
    if a.cost != b.cost { return a.cost > b.cost }
    return a.tokens == b.tokens ? tie : a.tokens > b.tokens
}

private func sessionOrder(_ a: UsageSessionSummary, _ b: UsageSessionSummary) -> Bool {
    ranksBefore(a.amount, b.amount, tie: a.id < b.id)
}

private func sampleIndex(_ i: Int, count: Int, limit: Int) -> Int {
    limit <= 1 ? 0 : i * (count - 1) / (limit - 1)
}

private func contextSketch(_ values: [Int], peak: Int, limit: Int) -> [Int] {
    guard values.count > limit else { return values }
    var indices = (0..<(limit - 1)).map { i in
        let index = sampleIndex(i, count: values.count - 1, limit: limit - 1)
        return index < peak ? index : index + 1
    }
    indices.append(peak)
    return indices.sorted().map { values[$0] }
}

private func compacts(_ before: Int, _ after: Int) -> Bool { Double(after) < Double(before) * 0.6 }

private extension OpaquePointer {
    func int(_ col: Int32) -> Int { Int(sqlite3_column_int64(self, col)) }
    func date(_ col: Int32) -> Date { Date(timeIntervalSince1970: sqlite3_column_double(self, col)) }
    func optionalText(_ col: Int32) -> String? { sqlite3_column_type(self, col) == SQLITE_NULL ? nil : SQL.text(self, col) }
}

private struct SessionAccumulator {
    var row = UsageSessionSummary()
    var contexts: [Int] = []
    var models: [String: Int64] = [:]
    var peak = (request: 0, offset: 0, isEvent: false)
    var importantPoints = 0
    var previousContext: Int?
    var sum: Int64 = 0
    var bucket = -1

    mutating func append(context: Int, index: Int, threshold: Int, rebuild: Bool) {
        let compaction = previousContext.map { compacts($0, context) } ?? false
        if compaction { row.compactions += 1 }
        if compaction || rebuild { importantPoints += 1 }
        previousContext = context
        if context == row.peakContext {
            peak = (index, contexts.count, compaction || rebuild)
        }
        contexts.append(context)
        if context > threshold && row.firstOverThreshold == nil { row.firstOverThreshold = index }
    }
}

private struct HourSlot {
    let day: Date
    let bucket, weekday, hour: Int
}

private struct AnalysisPeriod {
    let query: UsageAnalysisQuery
    let range: DateInterval
    let detail: Bool
    var totals = UsageTotals()
    var buckets: [UsageBucket] = []
    var bins: [UsageContextBin]
    var rhythm = Array(repeating: Array(repeating: UsageAmount(), count: 24), count: 7)
    var causes: [UsageCause: UsageAmount] = [:]
    var sessions: [UsageSessionSummary] = []
    var projects: [String: UsageProjectShare] = [:]
    var models: [Agent: [String: UsageAmount]] = [:]
    var agentAmounts: [Agent: UsageAmount] = [:]
    private var trees: [String: Set<String>] = [:]
    private var activeDays: Set<Date> = []
    private var bucketAt: [Date: Int] = [:]
    private var slots: [Double: HourSlot] = [:]
    private var contextSum: Int64 = 0
    private var prices: [String: ModelTariff] = [:]
    private var unknown: Set<String> = []
    private var current = SessionAccumulator()
    var importantPoints: Int { current.importantPoints }
    var peak: (request: Int, offset: Int, isEvent: Bool) { current.peak }
    private(set) var selectedProject: String?
    private var projectCounted = false
    private var worktree: String?

    init(_ query: UsageAnalysisQuery, range: DateInterval, detail: Bool = false) {
        self.query = query
        selectedProject = query.project
        self.range = range
        self.detail = detail
        let limits = [0, 50_000, 100_000, 200_000, 400_000, 600_000]
        bins = limits.indices.map { i in
            var bin = UsageContextBin()
            bin.lower = limits[i]
            bin.upper = i + 1 < limits.count ? limits[i + 1] : nil
            return bin
        }
        if !detail {
            var day = query.calendar.startOfDay(for: range.start)
            if query.unit == .week {
                let offset = (query.calendar.component(.weekday, from: day) + 5) % 7
                day = query.calendar.date(byAdding: .day, value: -offset, to: day) ?? day
            }
            while day < range.end && range.duration > 0 {
                var bucket = UsageBucket()
                bucket.start = day
                bucketAt[day] = buckets.count
                buckets.append(bucket)
                guard let next = query.calendar.date(byAdding: .day, value: query.unit == .week ? 7 : 1, to: day), next > day else { break }
                day = next
            }
        }
    }

    mutating func read(_ db: SQL?, only file: Int64? = nil, comparison: Bool = false) throws {
        guard let db, range.duration > 0 else { return }
        let start = range.start.timeIntervalSince1970, end = range.end.timeIntervalSince1970
        let spanFilter = file == nil ? "first>=? AND first<? AND last>=?" : "file_id=?"
        let args: [SQLValue] = file.map { [.integer($0)] } ?? [.real(start - 900), .real(end), .real(start)]
        let threshold = Int64(query.longContextThreshold)
        // A partial span or a custom threshold needs original requests for that one file.
        var raw = Set<Int64>()
        if [100_000, 200_000, 400_000].contains(threshold) {
            // The built-in thresholds already split spans. Only the two partial quarters
            // at the ends of a report can need raw rows.
            if file == nil {
                for edge in [start, end] {
                    let quarter = floor(edge / 900) * 900
                    if quarter < edge {
                        try db.run("SELECT DISTINCT file_id FROM request_spans WHERE first>=? AND first<? AND last>=?",
                                   [.real(quarter), .real(edge), .real(edge)]) { raw.insert(sqlite3_column_int64($0, 0)) }
                    }
                }
            }
        } else {
            try db.run("""
                SELECT DISTINCT file_id FROM request_spans WHERE \(spanFilter)
                  AND (first<? OR last>=? OR (low<=? AND high>?))
                """, args + [.real(start), .real(end), .integer(threshold), .integer(threshold)]) { raw.insert(sqlite3_column_int64($0, 0)) }
        }

        var names: [String: String] = [:]
        var sources: [Int64: (UsageSessionSummary, String?)] = [:]
        try db.run("""
            SELECT s.id,path,agent,kind,coalesce(t.title,s.title),project,start,end,resume_id,parent,worktree,
              json_extract(metadata,'$.cwd'),
              CASE WHEN agent='claude' AND kind='main' THEN
                (SELECT count(*) FROM sources child WHERE child.agent='claude' AND child.parent=s.resume_id) ELSE 0 END,s.opening_context,s.active_duration,s.project_key
            FROM sources s LEFT JOIN thread_titles t ON s.agent='codex' AND t.id=s.resume_id
            WHERE \(file == nil ? "s.request_end>=? AND s.request_start<?" : "s.id=?")
            """, file.map { [.integer($0)] } ?? [.real(start), .real(end)]) { r in
                var s = UsageSessionSummary()
                s.id = SQL.text(r, 1)
                guard let agent = Agent(rawValue: SQL.text(r, 2)) else { return }
                s.agent = agent
                s.kind = UsageSessionKind(rawValue: SQL.text(r, 3)) ?? .main
                s.title = r.optionalText(4)
                s.project = r.optionalText(5)
                s.projectKey = r.optionalText(15) ?? s.project
                if let key = s.projectKey, let name = s.project { names[key] = name }
                s.start = r.date(6)
                s.end = r.date(7)
                s.activeDuration = sqlite3_column_double(r, 14)
                if s.kind != .subagent, let id = r.optionalText(8), id.utf8.count == 36, UUID(uuidString: id) != nil {
                    if agent == .codex { s.resumeCommand = "codex resume " + id }
                    if agent == .claude { s.resumeCommand = "claude --resume " + id }
                }
                s.parentSessionID = r.optionalText(9)
                s.workingDirectory = r.optionalText(11)
                s.subagentsSpawned = r.int(12)
                s.openingContext = sqlite3_column_type(r, 13) != SQLITE_NULL && RequestContext.eligible(agent: agent, size: r.int(13)) ? r.int(13) : nil
                s.logURL = URL(fileURLWithPath: s.id)
                sources[sqlite3_column_int64(r, 0)] = (s, r.optionalText(10))
            }
        for group in Dictionary(grouping: names.keys, by: { names[$0]! }).values where group.count > 1 {
            let paths = group.map { key -> [Substring] in
                var parts = key.split(separator: "/")
                if parts.last == ".git" { parts.removeLast() }
                return parts
            }
            var depth = 2
            var labels = paths.map { $0.suffix(depth).joined(separator: "/") }
            while Set(labels).count < group.count && depth < (paths.map(\.count).max() ?? 0) {
                depth += 1
                labels = paths.map { $0.suffix(depth).joined(separator: "/") }
            }
            let unique = Set(labels).count == group.count
            for (key, label) in zip(group, labels) { names[key] = unique ? label : key }
        }
        // Existing menu clients pass the displayed label. Resolve it once before aggregating.
        if let filter = query.project, names[filter] == nil,
           let match = names.first(where: { $0.value == filter }) { selectedProject = match.key }
        // Visit each matching session in primary-key order. Its quarter-addressed spans
        // can be streamed directly, without sorting the whole report into a temporary table.
        let rows: String, rowArgs: [SQLValue]
        if let file {
            rows = "FROM request_spans WHERE file_id=? ORDER BY seq"
            rowArgs = [.integer(file)]
        } else {
            rows = """
                FROM sources s CROSS JOIN request_spans r ON r.file_id=s.id
                WHERE s.request_end>=?1 AND s.request_start<?2 AND r.last>=?1 AND r.first<?2
                  AND r.seq>=CAST(floor(?1/900) AS INTEGER)*\(SQL.quarterStride)
                  AND r.seq<(CAST(floor(?2/900) AS INTEGER)+1)*\(SQL.quarterStride)
                ORDER BY s.id,r.seq
                """
            rowArgs = [.real(start), .real(end)]
        }
        var previousID: Int64?
        try db.run("""
            SELECT file_id,first,model,detailed,rebuild,n,input,read,write,output,low,high,contexts,last
            \(rows)
            """, rowArgs) { row in
                try Task.checkCancellation()
                let id = sqlite3_column_int64(row, 0)
                if previousID != id {
                    guard let source = sources[id] else { return }
                    finish(comparison: comparison)
                    current = SessionAccumulator(row: source.0)
                    if let key = current.row.projectKey { current.row.project = names[key] }
                    projectCounted = false
                    worktree = source.1
                    previousID = id
                    if raw.contains(id) {
                        try db.run("""
                            SELECT file_id,stamp,model,detailed,rebuild,1,input,read,write,output,context,context,NULL,stamp
                            FROM requests WHERE file_id=? AND stamp>=? AND stamp<? ORDER BY stamp,key
                            """, [.integer(id), .real(start), .real(end)]) { consume($0, comparison: comparison) }
                    }
                }
                if !raw.contains(id) { consume(row, comparison: comparison) }
            }
        finish(comparison: comparison)
        totals.activeDays = activeDays.count
        if totals.contextRequests > 0 { totals.averageContext = Double(contextSum) / Double(totals.contextRequests) }
        for i in buckets.indices where buckets[i].contextRequests > 0 { buckets[i].averageContext /= Double(buckets[i].contextRequests) }
        for (name, paths) in trees { projects[name]?.worktrees = paths.count }
    }

    private mutating func finish(comparison: Bool) {
        guard current.row.requests > 0 else { return }
        totals.sessions += 1
        if current.row.kind != .subagent && current.row.peakContext > query.longContextThreshold { totals.longContextSessions += 1 }
        if !comparison {
            current.row.contextSketch = contextSketch(current.contexts, peak: current.peak.offset, limit: 48)
            current.row.averageContext = Double(current.sum) / Double(max(1, current.row.contextRequests))
            let dominant = current.models.max { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }?.key
            current.row.model = dominant == "" ? nil : dominant
            sessions.append(current.row)
        }
    }

    private mutating func slot(_ time: Double) -> HourSlot {
        let key = floor(time / 900)
        if let found = slots[key] { return found }
        let date = Date(timeIntervalSince1970: time), cal = query.calendar
        let day = cal.startOfDay(for: date)
        let weekday = (cal.component(.weekday, from: date) + 5) % 7
        let beginning = query.unit == .week ? cal.date(byAdding: .day, value: -weekday, to: day) ?? day : day
        let result = HourSlot(day: day, bucket: bucketAt[beginning] ?? 0, weekday: weekday, hour: cal.component(.hour, from: date))
        slots[key] = result
        return result
    }

    private mutating func consume(_ r: OpaquePointer, comparison: Bool) {
        let agent = current.row.agent.quotaOwner, project = current.row.projectKey ?? "", model = SQL.text(r, 2)
        let a = query.agent == nil || query.agent?.quotaOwner == agent
        let m = query.model == nil || query.model == model
        let p = selectedProject == nil || selectedProject == project
        guard (m && p) || (a && p) || (a && m) else { return }
        var tariff = prices[model]
        if tariff == nil && !unknown.contains(model) {
            tariff = ModelPrices.tariff(for: model)
            if let tariff { prices[model] = tariff } else { unknown.insert(model) }
        }
        // A total below the threshold is enough to establish the short tier even without a breakdown.
        let detailed = r.int(3) != 0, minContext = r.int(10), peak = r.int(11)
        let stamp = sqlite3_column_double(r, 1)
        let measured = detailed || peak <= (tariff?.promptLimit ?? 0)
        let price = tariff?.price(at: stamp, context: measured ? minContext : nil)
        func amount(_ col: Int32, _ rate: Double?) -> UsageAmount {
            var value = UsageAmount()
            value.tokens = sqlite3_column_int64(r, col)
            if let rate { value.pricedTokens = value.tokens; value.cost = Double(value.tokens) * rate / 1_000_000 }
            return value
        }
        let input = amount(6, price?.input), read = amount(7, price?.cacheRead)
        let write = amount(8, price?.cacheWrite), output = amount(9, price?.output)
        let sum = input + read + write + output
        if m && p { agentAmounts[agent, default: UsageAmount()] += sum }
        if a && p && !comparison { models[agent, default: [:]][model, default: UsageAmount()] += sum }
        if a && m && !comparison && !detail {
            if projects[project] == nil {
                var share = UsageProjectShare()
                share.project = current.row.project
                share.projectKey = current.row.projectKey
                projects[project] = share
            }
            projects[project]?.amount += sum
            projects[project]?.byAgent[agent, default: UsageAmount()] += sum
            if !projectCounted {
                projects[project]?.sessions += 1
                if let worktree { trees[project, default: []].insert(worktree) }
                projectCounted = true
            }
        }
        guard a && m && p else { return }
        let n = r.int(5)
        let eligible = detailed && RequestContext.eligible(agent: current.row.agent, size: peak)
        let rebuild = eligible && r.int(4) != 0
        let cause: UsageCause
        if !eligible { cause = .normal }
        else if current.row.kind == .subagent { cause = .subagent }
        else if rebuild { cause = .cacheRebuild }
        else if minContext > query.longContextThreshold { cause = .longContext }
        else { cause = .normal }
        let context = sum.tokens - output.tokens
        current.row.requests += n
        if eligible {
            current.row.contextRequests += n
            current.row.peakContext = max(current.row.peakContext, peak)
        } else {
            current.previousContext = nil
        }
        if !comparison {
            current.row.latestRequest = max(current.row.latestRequest ?? .distantPast, r.date(13))
            if eligible { current.sum += context }
            if eligible && minContext > query.longContextThreshold { current.row.overThreshold += sum }
            current.row.amount += sum
            if detailed { current.row.byCause[cause, default: UsageAmount()] += sum }
            if rebuild { current.row.cacheRebuilds += n }
            current.models[model, default: 0] += sum.tokens
            var index = current.row.requests - n + 1
            if eligible && n == 1 { current.append(context: minContext, index: index, threshold: query.longContextThreshold, rebuild: rebuild) }
            else if eligible, let chars = sqlite3_column_text(r, 12) {
                var value = 0
                for byte in UnsafeBufferPointer(start: chars, count: Int(sqlite3_column_bytes(r, 12))) {
                    if byte == 44 { current.append(context: value, index: index, threshold: query.longContextThreshold, rebuild: rebuild); index += 1; value = 0 }
                    else { value = value * 10 + Int(byte - 48) }
                }
                current.append(context: value, index: index, threshold: query.longContextThreshold, rebuild: rebuild)
            }
        }
        // Aggregate reports retain their historical fallback. In an individual
        // session, show missing usage as a separate, unclassified bucket.
        if !detail || detailed {
            totals.tokenTypes.uncachedInput += input
            totals.tokenTypes.cacheRead += read
            totals.tokenTypes.cacheWrite += write
            totals.tokenTypes.output += output
        }
        if !detailed { totals.requestsWithoutDetails += n; totals.amountWithoutDetails += sum }
        guard !detail else { return }
        let time = slot(stamp)
        activeDays.insert(time.day)
        totals.requests += n
        totals.amount += sum
        if eligible {
            totals.contextRequests += n
            contextSum += context
            buckets[time.bucket].averageContext += Double(context)
            buckets[time.bucket].contextRequests += n
            if minContext > query.longContextThreshold { totals.overThreshold += sum }
        }
        buckets[time.bucket].byAgent[agent, default: UsageAmount()] += sum
        if detailed { buckets[time.bucket].byCause[cause, default: UsageAmount()] += sum }
        if time.bucket != current.bucket { buckets[time.bucket].sessions += 1; current.bucket = time.bucket }
        if !comparison {
            if detailed { causes[cause, default: UsageAmount()] += sum }
            if eligible {
                let bin = bins.lastIndex { $0.lower <= minContext } ?? 0
                bins[bin].amount += sum
            }
            rhythm[time.weekday][time.hour] += sum
        }
    }
}

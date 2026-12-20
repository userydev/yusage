import Foundation
import YUsageCore

/// Deterministic sample records for dashboard tests and screenshots.
actor UsageAnalysisFixtureProvider: UsageAnalysisProviding {
    enum State { case normal, indexing, fewDays, noQuota, empty, failed, skewedProjects, limitedDetails }
    let state: State
    private let fixedNow: Date?
    private var now: Date { fixedNow ?? .now }
    private let logs = FileManager.default.temporaryDirectory.appendingPathComponent("YUsage-fixture-" + UUID().uuidString, isDirectory: true)
    private var latest: [String: UsageSessionSummary] = [:]
    init(state: State = .normal, now: Date? = nil) { self.state = state; self.fixedNow = now }
    deinit { try? FileManager.default.removeItem(at: logs) }

    private static let models = [["gpt-6.2-sol", "gpt-6-astra", "gpt-6.2-astra"],
                                 ["claude-opus-5-5", "claude-sonnet-5-5"], ["gemini-4-hydrogen-high", "gemini-4-neon-high"],
                                 ["cursor-auto"], ["grok-4.7-build"]]
    private static let agents: [Agent] = [.codex, .claude, .antigravity, .cursor, .grok]
    private static let projects = ["web-app", "yusage", "api-server", "web-app", "data-pipeline", "infra", "cli-tools", "notes", "benchmarks", "billing", "mobile", "search", "docs"]
    private static let titles = ["键盘快捷键", "首页骨架屏", "依赖升级", "离线草稿", "界面文案统一", "用量面板原型", "重写同步队列", "优化首页加载"]

    private func sessions(day: Date, index: Int, query: UsageAnalysisQuery) -> [UsageSessionSummary] {
        if state == .limitedDetails {
            let date = query.calendar.component(.day, from: day)
            guard index == 0, date == 10 || date == 11 else { return [] }
            // The 10th is mixed, the 11th has totals only. One tenth is classified.
            return (date == 10 ? [true, false] : [false]).map { detailed in
                var s = UsageSessionSummary()
                s.start = day.addingTimeInterval(detailed ? 3600 : 7200)
                s.end = s.start.addingTimeInterval(60)
                s.activeDuration = 60
                s.id = String(Int(s.start.timeIntervalSince1970))
                s.requests = 2
                s.model = "gpt-6.2-sol"
                s.amount.tokens = date == 10 ? 500_000 : 4_000_000
                s.amount.pricedTokens = s.amount.tokens
                s.amount.cost = Double(s.amount.tokens) / 1e6
                if detailed {
                    s.contextRequests = 2
                    s.averageContext = 240_000
                    s.peakContext = 240_000
                    s.contextSketch = Array(repeating: s.peakContext, count: 48)
                    let long = s.peakContext > query.longContextThreshold
                    s.byCause[long ? .longContext : .normal] = s.amount
                    if long { s.overThreshold = s.amount; s.firstOverThreshold = 1 }
                }
                return s
            }
        }
        let agent = Self.agents[index]
        let ordinal = Int(day.timeIntervalSince1970 / 86_400)
        let variation = Int((sin(Double(ordinal * (index+1))) * 1.9).rounded())
        let count = max(1, [7, 6, 3, 1, 1][index] + (index < 3 ? variation : 0))
        return (0..<count).compactMap { slot in
            var seed = UInt64(truncatingIfNeeded: ordinal &* 10993 + index * 557 + slot * 13)
            func random() -> Double {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return Double(seed >> 11) / 9_007_199_254_740_992
            }
            var s = UsageSessionSummary()
            s.id = "\(ordinal)-\(index)-\(slot)"
            s.agent = agent
            s.kind = agent == .claude && slot == 1 ? .subagent : agent == .codex && slot < 3 ? .script : .main
            s.model = Self.models[index][Int(pow(random(), 2) * Double(Self.models[index].count))]
            s.project = index > 1 ? nil : Self.projects[Int(random() * Double(Self.projects.count))]
            if state == .skewedProjects, s.project != nil { s.project = slot == 0 ? "tiny" : "large" }
            s.projectKey = s.project.map { "example.test/sample/\($0)" }
            guard query.project == nil || query.project == (s.projectKey ?? "") else { return nil }
            let title = Self.titles[Int(random() * Double(Self.titles.count))]
            s.title = s.kind == .subagent ? "查找调用点" : s.kind == .script ? "代码审查" : title
            let hour = Int(pow(random(), 0.75) * 24)
            s.start = query.calendar.date(bySettingHour: hour, minute: Int(random() * 60), second: 0, of: day) ?? day
            guard s.start < now else { return nil }
            let featured = agent == .claude && slot == 0 && query.calendar.component(.day, from: day) == 23
            if featured { s.title = "键盘快捷键" }
            let peak = featured ? 960_000 : Int((0.2 + random() * 0.8) * [380_000, 960_000, 320_000, 110_000, 660_000][index])
            let compacts = featured ? 2 : peak > 510_000 && s.kind == .main && random() > 0.45 ? 1 + Int(random() * 3) : 0
            let opening = s.kind == .subagent ? 74_000 : 24_000
            s.contextSketch = (0..<48).map { i in
                let ramp = Double((i * (compacts + 1)) % 48) / 47
                return Int(0.865 * (Double(opening) + Double(max(0, peak - opening)) * ramp * (0.96 + 0.04 * random())))
            }
            s.peakContext = s.contextSketch.max() ?? 0
            let sum = s.contextSketch.reduce(0, +)
            s.averageContext = Double(sum) / 48
            s.requests = featured ? 365 : max(3, Int(pow(random(), 2) * (s.kind == .script ? 100 : s.kind == .subagent ? 250 : 370)))
            let seconds = featured ? 100_800.0 : Double(s.requests) * (s.kind == .main ? 30 + 650 * pow(random(), 3) : 5 + 24 * random())
            s.end = min(now, s.start.addingTimeInterval(seconds))
            s.activeDuration = s.end.timeIntervalSince(s.start)
            s.compactions = compacts
            s.cacheRebuilds = s.kind == .main ? Int(seconds / 12_000) : 0
            s.subagentsSpawned = agent == .claude && s.kind == .main ? Int(Double(s.requests) / 165) : 0
            s.firstOverThreshold = s.contextSketch.firstIndex(where: { $0 > query.longContextThreshold }).map { 1 + $0 * (s.requests - 1) / 47 }
            if s.kind == .main && (agent == .codex || agent == .claude) {
                s.resumeCommand = (agent == .claude ? "claude --resume " : "codex resume ") + s.id
            }
            s.amount.tokens = Int64(s.averageContext * Double(s.requests))
            // Grok reports one aggregated usage record per turn.
            if agent == .grok { s.amount.tokens = Int64(s.requests) * 22_000 }
            if state == .skewedProjects, s.project == "tiny" { s.amount.tokens = 1 }
            s.amount.pricedTokens = agent == .cursor ? 0 : s.amount.tokens
            s.amount.cost = Double(s.amount.pricedTokens) * [0.27, 0.71, 0.51, 0, 0.82][index] / 1e6
            let long = Double(s.contextSketch.filter { $0 > query.longContextThreshold }.reduce(0, +)) / Double(sum)
            if agent != .grok { s.overThreshold = s.amount.scaled(long) }
            let rebuild = min(0.45, Double(s.cacheRebuilds) * 1.34 / (Double(s.requests) * 0.12 + Double(s.cacheRebuilds) * 1.34))
            let shares: [Double] = s.kind == .subagent ? [0, 1, 0] : [long * (1 - rebuild), 0, rebuild]
            var rest = s.amount
            for (cause, share) in zip(UsageCause.allCases, shares) {
                let part = s.amount.scaled(share)
                s.byCause[cause] = part
                rest.tokens -= part.tokens
                rest.pricedTokens -= part.pricedTokens
                rest.cost -= part.cost
            }
            s.byCause[.normal] = rest
            if agent == .grok {
                s.byCause = [.normal: s.amount]
                s.contextSketch = []
                s.peakContext = 0
                s.averageContext = 0
                s.firstOverThreshold = nil
                s.cacheRebuilds = 0
                s.compactions = 0
            } else { s.contextRequests = s.requests }
            return s
        }
    }

    private func aggregate(_ q: UsageAnalysisQuery, interval: DateInterval) throws -> UsageAnalysisReport {
        var r = UsageAnalysisReport()
        r.query = q
        r.rhythm = Array(repeating: Array(repeating: UsageAmount(), count: 24), count: 7)
        let cuts = [0, 50_000, 100_000, 200_000, 400_000, 600_000]
        r.contextBins = cuts.enumerated().map { i, cut in
            var b = UsageContextBin(); b.lower = cut; b.upper = i + 1 < cuts.count ? cuts[i + 1] : nil; return b
        }
        let c = q.calendar, today = c.startOfDay(for: now)
        var agents: [Agent: UsageAgentShare] = [:], projects: [String: UsageProjectShare] = [:]
        var buckets: [Date: UsageBucket] = [:], weightedContext = 0.0
        for (i, agent) in Self.agents.enumerated() {
            r.earliestRecord[agent] = c.date(byAdding: .day, value: state == .fewDays ? -1 : -[286, 208, 48, 27, 77][i], to: today)
        }
        if state == .indexing { r.indexing = [.claude, .antigravity] }
        var day = c.startOfDay(for: interval.start)
        while day < interval.end {
            try Task.checkCancellation()
            let weekday = (c.component(.weekday, from: day) + 5) % 7
            let key = q.unit == .week ? c.date(byAdding: .day, value: -weekday, to: day)! : day
            var b = buckets[key] ?? UsageBucket()
            b.start = key
            var active = false
            for (i, agent) in Self.agents.enumerated() {
                guard state != .empty, let first = r.earliestRecord[agent], day >= first,
                      !r.indexing.contains(agent) else { continue }
                for s in sessions(day: day, index: i, query: q) where s.start >= interval.start && s.start < interval.end {
                    let matchesAgent = q.agent == nil || q.agent == agent
                    let model = s.model ?? ""
                    let matchesModel = q.model == nil || q.model == model
                    var a = agents[agent] ?? UsageAgentShare()
                    a.agent = agent
                    a.firstRecord = first
                    if matchesModel { a.amount += s.amount }
                    if matchesAgent {
                        if let j = a.models.firstIndex(where: { $0.model == model }) { a.models[j].amount += s.amount }
                        else {
                            var m = UsageModelShare()
                            m.model = model; m.agent = agent; m.amount = s.amount; m.priced = s.amount.pricedTokens > 0
                            a.models.append(m)
                        }
                    }
                    agents[agent] = a
                    guard matchesAgent && matchesModel else { continue }
                    active = true
                    r.sessions.append(s)
                    r.totals.amount += s.amount
                    if s.byCause.isEmpty {
                        r.totals.amountWithoutDetails += s.amount
                        r.totals.requestsWithoutDetails += s.requests
                    }
                    r.totals.requests += s.requests
                    r.totals.contextRequests += s.contextRequests
                    weightedContext += Double(s.contextRequests) * s.averageContext
                    if s.kind != .subagent && s.peakContext > q.longContextThreshold { r.totals.longContextSessions += 1 }
                    b.byAgent[agent, default: UsageAmount()] += s.amount
                    b.sessions += 1
                    for (cause, part) in s.byCause {
                        b.byCause[cause, default: UsageAmount()] += part
                        r.causes[cause, default: UsageAmount()] += part
                    }
                    let sum = Double(s.contextSketch.reduce(0, +))
                    for context in s.contextSketch {
                        let bin = cuts.lastIndex(where: { $0 <= context }) ?? 0
                        let part = s.amount.scaled(Double(context) / sum)
                        r.contextBins[bin].amount += part
                        if context > q.longContextThreshold { r.totals.overThreshold += part }
                    }
                    r.rhythm[weekday][c.component(.hour, from: s.start)] += s.amount
                    let key = s.projectKey ?? ""
                    var p = projects[key] ?? UsageProjectShare()
                    p.projectKey = s.projectKey
                    p.project = s.project; p.sessions += 1; p.amount += s.amount
                    p.byAgent[agent, default: UsageAmount()] += s.amount
                    p.worktrees = ["web-app": 4, "yusage": 3, "api-server": 2][s.project ?? ""] ?? (key.isEmpty ? 0 : 1)
                    projects[key] = p
                }
            }
            if active { r.totals.activeDays += 1 }
            buckets[key] = b
            day = c.date(byAdding: .day, value: 1, to: day)!
        }
        r.totals.sessions = r.sessions.count
        r.totals.averageContext = weightedContext / Double(max(1, r.totals.contextRequests))
        var total = r.totals.amount
        let missing = r.totals.amountWithoutDetails
        total.tokens -= missing.tokens
        total.pricedTokens -= missing.pricedTokens
        total.cost -= missing.cost
        r.totals.tokenTypes.cacheRead = total.scaled(0.971, cost: 0.75)
        r.totals.tokenTypes.output = total.scaled(0.005, cost: 0.12)
        r.totals.tokenTypes.uncachedInput = total.scaled(0.017, cost: 0.06) + missing
        r.totals.tokenTypes.cacheWrite = total.scaled(0.007, cost: 0.07)
        let groups = Dictionary(grouping: r.sessions) { s in
            let d = c.startOfDay(for: s.start)
            return q.unit == .week ? c.date(byAdding: .day, value: -((c.component(.weekday, from: d) + 5) % 7), to: d)! : d
        }
        r.buckets = buckets.values.sorted { $0.start < $1.start }.map { bucket in
            var b = bucket
            let rows = groups[b.start] ?? []
            b.contextRequests = rows.reduce(0) { $0 + $1.contextRequests }
            b.averageContext = rows.reduce(0) { $0 + $1.averageContext * Double($1.contextRequests) } / Double(max(1, b.contextRequests))
            return b
        }
        r.agents = agents.values.sorted { $0.agent.rawValue < $1.agent.rawValue }
        r.projects = projects.values.sorted { ($0.project ?? "") < ($1.project ?? "") }
        r.sessions.sort { $0.amount.cost == $1.amount.cost ? $0.id < $1.id : $0.amount.cost > $1.amount.cost }
        return r
    }
    func analysis(_ query: UsageAnalysisQuery) async throws -> UsageAnalysisReport {
        if state == .failed { throw CocoaError(.fileReadUnknown) }
        var r = try aggregate(query, interval: query.interval)
        if let prior = query.previous {
            let p = try aggregate(query, interval: prior)
            r.previousTotals = p.totals
            r.previousBuckets = p.buckets
            r.previousComplete = r.earliestRecord.values.min().map { $0 <= prior.start } ?? false
            for i in r.agents.indices { r.agents[i].previous = p.agents.first { $0.agent == r.agents[i].agent }?.amount }
        }
        latest = Dictionary(uniqueKeysWithValues: r.sessions.map { ($0.id, $0) })
        return r
    }
    func sessionDetail(id: String, threshold: Int) async throws -> UsageSessionDetail? {
        guard let s = latest[id] else { return nil }
        var detail = UsageSessionDetail()
        detail.summary = s
        if s.byCause.isEmpty { detail.unclassifiedTokens = s.amount.tokens }
        else {
            detail.tokenTypes.cacheRead.tokens = s.amount.tokens * 92 / 100
            detail.tokenTypes.output.tokens = s.amount.tokens / 100
            detail.tokenTypes.uncachedInput.tokens = s.amount.tokens - detail.tokenTypes.cacheRead.tokens - detail.tokenTypes.output.tokens
        }
        guard s.contextRequests > 0 else { return detail }
        for i in 0..<s.requests {
            let position = Double(i) / Double(s.requests - 1) * 47
            let j = Int(position), f = position - Double(j)
            var p = UsageSessionDetail.Point()
            p.index = i + 1
            p.date = s.start.addingTimeInterval(s.end.timeIntervalSince(s.start) * position / 47)
            let before = s.contextSketch[j], after = s.contextSketch[min(47, j + 1)]
            // Compaction happens between two requests, without interpolated requests on the drop.
            p.context = after * 5 < before * 3 ? before : Int(Double(before) * (1 - f) + Double(after) * f)
            p.compaction = detail.points.last.map { p.context * 5 < $0.context * 3 } ?? false
            detail.points.append(p)
        }
        let drops = detail.points.indices.filter { detail.points[$0].compaction }
        let margin = max(1, s.requests / 40)
        let candidates = detail.points.indices.dropFirst().filter { index in
            drops.allSatisfy { abs($0 - index) > margin }
        }
        let rebuilds = min(s.cacheRebuilds, candidates.count)
        for i in 0..<rebuilds {
            let index = candidates[(2 * i + 1) * candidates.count / (2 * rebuilds)]
            detail.points[index].cacheRebuild = true
        }
        detail.summary.compactions = drops.count
        detail.summary.cacheRebuilds = rebuilds
        detail.summary.firstOverThreshold = detail.points.first(where: { $0.context > threshold })?.index
        // The demo has no installed client logs. Materialize only the opened synthetic session.
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        let file = logs.appendingPathComponent(s.id + ".jsonl")
        let lines = try detail.points.map { point in
            try JSONSerialization.data(withJSONObject: ["session": s.id, "request": point.index, "context": point.context,
                                                         "cacheRebuild": point.cacheRebuild, "compaction": point.compaction],
                                       options: [.sortedKeys])
        }
        try Data(lines.joined(separator: Data([10]))).write(to: file)
        detail.summary.logURL = file
        return detail
    }
    func quotaCycles() async throws -> [QuotaCycleRecord] {
        let levels = [[45,52,61,58,70,66,74,38], [72,88,100,95,100,81,100,64], [22,35,41,30,12], [34,18], [5,8,3,2,6,4,3,1]]
        var result: [QuotaCycleRecord] = []
        for (i, agent) in Self.agents.enumerated() {
            let values = state == .noQuota || state == .fewDays ? [18] : levels[i]
            for (j, v) in values.enumerated() {
                var r = QuotaCycleRecord()
                r.agent = agent; r.period = agent == .cursor ? .month : .week
                let seconds = Double(r.period.windowMinutes) * 60
                r.end = now.addingTimeInterval(86400 - Double(values.count - j - 1) * seconds)
                r.start = values.count == 1 ? now : r.end.addingTimeInterval(-seconds)
                r.current = j == values.count - 1
                r.peakUsedPercent = Double(v)
                if v == 100 { r.reachedLimitAt = r.end.addingTimeInterval(-11 * 3600) }
                result.append(r)
            }
            if values.count > 1 && i < 2 {
                for j in 1...(i == 1 ? 9 : 1) {
                    var r = QuotaCycleRecord()
                    r.agent = agent; r.period = .fiveHours; r.end = now.addingTimeInterval(-Double(j) * 86400)
                    r.start = r.end.addingTimeInterval(-18000); r.reachedLimitAt = r.end.addingTimeInterval(-3600)
                    r.peakUsedPercent = 100; result.append(r)
                }
            }
        }
        return result
    }

}

private extension UsageAmount {
    func scaled(_ share: Double, cost costShare: Double? = nil) -> Self {
        var r = Self()
        r.tokens = Int64(Double(tokens) * share)
        r.pricedTokens = Int64(Double(pricedTokens) * share)
        r.cost = cost * (costShare ?? share)
        return r
    }
}

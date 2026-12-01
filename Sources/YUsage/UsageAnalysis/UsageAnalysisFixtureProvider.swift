import Foundation
import YUsageCore

/// Synthetic records for the dashboard until the index-backed provider is integrated.
actor UsageAnalysisFixtureProvider: UsageAnalysisProviding {
    enum State { case normal, indexing, fewDays, noQuota, empty, failed }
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
    private static let projects = ["web-app", "yusage", "api-server", "web-app", "data-pipeline", "infra", "cli-tools", "notes", "benchmarks"]
    private static let titles = ["键盘快捷键", "首页骨架屏", "依赖升级", "离线草稿", "界面文案统一", "用量面板原型", "重写同步队列", "优化首页加载"]

    private func sessions(day: Date, index: Int, query: UsageAnalysisQuery) -> [UsageSessionSummary] {
        let agent = Self.agents[index]
        guard query.agent == nil || query.agent == agent else { return [] }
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
            guard query.model == nil || query.model == s.model, query.project == nil || query.project == (s.project ?? "") else { return nil }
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
            s.compactions = compacts
            s.cacheRebuilds = s.kind == .main ? Int(seconds / 12_000) : 0
            s.subagentsSpawned = agent == .claude && s.kind == .main ? Int(Double(s.requests) / 165) : 0
            s.firstOverThreshold = s.contextSketch.firstIndex(where: { $0 > query.longContextThreshold }).map { 1 + $0 * (s.requests - 1) / 47 }
            if s.kind == .main && (agent == .codex || agent == .claude) {
                s.resumeCommand = (agent == .claude ? "claude --resume " : "codex resume ") + s.id
            }
            s.amount.tokens = Int64(s.averageContext * Double(s.requests))
            s.amount.pricedTokens = agent == .cursor ? 0 : s.amount.tokens
            s.amount.cost = Double(s.amount.pricedTokens) * [0.27, 0.71, 0.51, 0, 0.82][index] / 1e6
            let long = Double(s.contextSketch.filter { $0 > query.longContextThreshold }.reduce(0, +)) / Double(sum)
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
        for (i, agent) in Self.agents.enumerated() where q.agent == nil || q.agent == agent {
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
                    active = true
                    r.sessions.append(s)
                    r.totals.amount += s.amount
                    r.totals.requests += s.requests
                    weightedContext += Double(s.requests) * s.averageContext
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
                        r.contextBins[bin].amount += s.amount.scaled(Double(context) / sum)
                    }
                    r.rhythm[weekday][c.component(.hour, from: s.start)] += s.amount
                    var a = agents[agent] ?? UsageAgentShare()
                    a.agent = agent; a.amount += s.amount; a.firstRecord = first
                    let model = s.model ?? ""
                    if let j = a.models.firstIndex(where: { $0.model == model }) { a.models[j].amount += s.amount }
                    else {
                        var m = UsageModelShare()
                        m.model = model; m.agent = agent; m.amount = s.amount; m.priced = s.amount.pricedTokens > 0
                        a.models.append(m)
                    }
                    agents[agent] = a
                    let name = s.project ?? ""
                    var p = projects[name] ?? UsageProjectShare()
                    p.project = s.project; p.sessions += 1; p.amount += s.amount
                    p.byAgent[agent, default: UsageAmount()] += s.amount
                    p.worktrees = ["web-app": 4, "yusage": 3, "api-server": 2][name] ?? (name.isEmpty ? 0 : 1)
                    projects[name] = p
                }
            }
            if active { r.totals.activeDays += 1 }
            buckets[key] = b
            day = c.date(byAdding: .day, value: 1, to: day)!
        }
        r.totals.sessions = r.sessions.count
        r.totals.averageContext = weightedContext / Double(max(1, r.totals.requests))
        let total = r.totals.amount
        r.totals.tokenTypes.cacheRead = total.scaled(0.971, cost: 0.75)
        r.totals.tokenTypes.output = total.scaled(0.005, cost: 0.12)
        r.totals.tokenTypes.uncachedInput = total.scaled(0.017, cost: 0.06)
        r.totals.tokenTypes.cacheWrite = total.scaled(0.007, cost: 0.07)
        let groups = Dictionary(grouping: r.sessions) { s in
            let d = c.startOfDay(for: s.start)
            return q.unit == .week ? c.date(byAdding: .day, value: -((c.component(.weekday, from: d) + 5) % 7), to: d)! : d
        }
        r.buckets = buckets.values.sorted { $0.start < $1.start }.map { bucket in
            var b = bucket
            let rows = groups[b.start] ?? []
            b.averageContext = rows.reduce(0) { $0 + $1.averageContext * Double($1.requests) } / Double(max(1, rows.reduce(0) { $0 + $1.requests }))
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
        for i in 0..<s.requests {
            let position = Double(i) / Double(s.requests - 1) * 47
            let j = Int(position), f = position - Double(j)
            var p = UsageSessionDetail.Point()
            p.index = i + 1
            p.date = s.start.addingTimeInterval(s.end.timeIntervalSince(s.start) * position / 47)
            p.context = Int(Double(s.contextSketch[j]) * (1-f) + Double(s.contextSketch[min(47, j+1)]) * f)
            p.cacheRebuild = i > 0 && i * (s.cacheRebuilds + 1) / s.requests != (i - 1) * (s.cacheRebuilds + 1) / s.requests
            p.compaction = i > 0 && i * (s.compactions + 1) / s.requests != (i - 1) * (s.compactions + 1) / s.requests
            detail.points.append(p)
        }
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
    nonisolated static func insights(_ r: UsageAnalysisReport, _ metric: UsageMetric, _ cycles: [QuotaCycleRecord], _ now: Date) -> [UsageInsight] {
        let total = r.totals.amount.value(metric)
        guard total > 0, r.indexing.isEmpty else { return [] }
        var cards: [UsageInsight] = []
        for c in [UsageCause.longContext, .cacheRebuild, .subagent] {
            let amount = r.causes[c] ?? UsageAmount(), v = amount.value(metric), share = v / total
            let rows = r.sessions.filter { ($0.byCause[c]?.value(metric) ?? 0) > 0 }
            let kind: UsageInsight.Kind
            switch c {
            case .longContext: kind = share >= 0.15 ? .longContext(share: share, amount: amount, sessions: rows.count) : .contextUnderControl(share: share)
            case .cacheRebuild:
                let count = rows.reduce(0) { $0 + $1.cacheRebuilds }
                guard count >= 3 else { continue }
                kind = .cacheRebuilds(count: count, share: share, amount: amount, sessions: rows.count)
            case .subagent:
                guard share >= 0.05 else { continue }
                let openings = rows.compactMap { $0.contextSketch.first }.sorted()
                kind = .subagents(share: share, amount: amount, count: rows.count, medianOpeningContext: openings[openings.count/2], shortCount: rows.filter { $0.requests < 15 }.count)
            case .normal: continue
            }
            cards.append(.init(kind: kind, weight: c == .subagent ? v / 2 : v))
        }
        if let longest = r.sessions.filter({ $0.kind == .main }).max(by: { $0.end.timeIntervalSince($0.start) < $1.end.timeIntervalSince($1.start) }),
           longest.end.timeIntervalSince(longest.start) >= 72000 {
            cards.append(.init(kind: .longestSession(longest), weight: longest.amount.value(metric) * 0.6))
        }
        cards.sort { $0.weight > $1.weight }
        if r.query.model == nil, r.query.project == nil, r.query.agent == nil || r.query.agent == .claude,
           cycles.contains(where: { $0.agent == .claude && $0.reachedLimitAt != nil }) {
            cards = Array(cards.prefix(3))
            cards.append(.init(kind: .quotaTight(agent: .claude, period: .week, cycles: 4, limitHits: 2, averageWait: 39600, spareAgent: .codex, sparePeak: 74), weight: 0))
        }
        return Array(cards.prefix(4))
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
